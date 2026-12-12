-- TAJIR shared farm registry: one physical farm, many independent service jobs.
-- Requires the PostGIS extension available on Supabase.
create schema if not exists extensions;
create extension if not exists postgis with schema extensions;

create table if not exists public.tajir_farms (
  id uuid primary key default gen_random_uuid(),
  registered_by_user_id uuid not null references auth.users(id) on delete restrict,
  boundary extensions.geometry(Polygon, 4326) not null,
  area_m2 double precision not null check (area_m2 > 0),
  perimeter_m double precision not null default 0 check (perimeter_m >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists tajir_farms_boundary_gix
  on public.tajir_farms using gist (boundary);

create table if not exists public.tajir_farm_members (
  farm_id uuid not null references public.tajir_farms(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  first_linked_at timestamptz not null default now(),
  primary key (farm_id, user_id)
);

alter table public.land_measurements
  add column if not exists farm_id uuid references public.tajir_farms(id) on delete set null;
alter table public.tractor_land_measurements
  add column if not exists farm_id uuid references public.tajir_farms(id) on delete set null;
alter table public.tractor_owner_service_bookings
  add column if not exists farm_id uuid references public.tajir_farms(id) on delete set null;
alter table public.tractor_service_jobs
  add column if not exists farm_id uuid references public.tajir_farms(id) on delete set null;

create index if not exists land_measurements_farm_time_idx
  on public.land_measurements(farm_id, measured_at desc);
create index if not exists tractor_land_measurements_farm_time_idx
  on public.tractor_land_measurements(farm_id, measured_at desc);

alter table public.tajir_farms enable row level security;
alter table public.tajir_farm_members enable row level security;

drop policy if exists tajir_farms_member_read on public.tajir_farms;
create policy tajir_farms_member_read on public.tajir_farms
  for select to authenticated
  using (
    exists (select 1 from public.tajir_farm_members m
      where m.farm_id = tajir_farms.id and m.user_id = auth.uid())
    or private.is_director()
  );

drop policy if exists tajir_farm_members_read on public.tajir_farm_members;
create policy tajir_farm_members_read on public.tajir_farm_members
  for select to authenticated
  using (user_id = auth.uid() or private.is_director());

revoke all on public.tajir_farms from anon, authenticated;
revoke all on public.tajir_farm_members from anon, authenticated;
grant select on public.tajir_farms, public.tajir_farm_members to authenticated;

-- Serializes farm matching/creation so two phones cannot create the same farm
-- in parallel. The 5m buffered-boundary overlap is deliberately conservative:
-- a candidate must overlap at least 65% of the smaller buffered polygon and
-- have a broadly compatible measured area before it is reused.
create or replace function public.tajir_register_or_match_farm(
  p_boundary jsonb,
  p_area_m2 double precision,
  p_perimeter_m double precision default 0,
  p_service_booking_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_user_id uuid := auth.uid();
  v_points extensions.geometry[];
  v_polygon extensions.geometry;
  v_buffer extensions.geometry;
  v_farm_id uuid;
  v_created boolean := false;
  v_overlap double precision;
  v_best_overlap double precision := 0;
  v_candidate record;
  v_count integer;
  v_booking_updated integer := 0;
begin
  if v_user_id is null then
    raise exception 'Sign in is required to register a farm';
  end if;
  if p_area_m2 is null or p_area_m2 <= 0 or p_area_m2 > 100000000 then
    raise exception 'Farm area is outside the accepted range';
  end if;
  if jsonb_typeof(p_boundary) <> 'array' then
    raise exception 'A GPS boundary is required';
  end if;

  select array_agg(
    extensions.st_setsrid(
      extensions.st_makepoint((point->>'lng')::double precision,
                              (point->>'lat')::double precision), 4326
    ) order by ordinality
  )
  into v_points
  from jsonb_array_elements(p_boundary) with ordinality as b(point, ordinality)
  where (point ? 'lat') and (point ? 'lng')
    and (point->>'lat')::double precision between -90 and 90
    and (point->>'lng')::double precision between -180 and 180;

  v_count := coalesce(array_length(v_points, 1), 0);
  if v_count < 3 then
    raise exception 'At least three valid GPS boundary points are required';
  end if;

  v_polygon := extensions.st_makevalid(
    extensions.st_makepolygon(extensions.st_makeline(array_append(v_points, v_points[1])))
  );
  if extensions.st_isempty(v_polygon)
     or extensions.st_geometrytype(v_polygon) <> 'ST_Polygon'
     or extensions.st_area(v_polygon::extensions.geography) <= 0 then
    raise exception 'GPS points do not form a valid farm boundary';
  end if;
  v_buffer := extensions.st_buffer(v_polygon::extensions.geography, 5)::extensions.geometry;

  -- One transaction-level lock prevents concurrent check-then-insert duplicates.
  perform pg_advisory_xact_lock(hashtextextended('tajir_global_farm_registry', 0));

  for v_candidate in
    select f.id, f.area_m2, f.boundary,
      extensions.st_distance(f.boundary::extensions.geography,
                             v_polygon::extensions.geography) as boundary_distance
    from public.tajir_farms f
    where f.area_m2 between p_area_m2 * 0.5 and p_area_m2 * 2.0
      and extensions.st_dwithin(f.boundary::extensions.geography,
                                v_polygon::extensions.geography, 30)
      and extensions.st_intersects(
        extensions.st_buffer(f.boundary::extensions.geography, 5)::extensions.geometry,
        v_buffer
      )
  loop
    v_overlap :=
      extensions.st_area(extensions.st_intersection(
        extensions.st_buffer(v_candidate.boundary::extensions.geography, 5)::extensions.geometry,
        v_buffer
      )::extensions.geography)
      / nullif(least(
        extensions.st_area(extensions.st_buffer(v_candidate.boundary::extensions.geography, 5)),
        extensions.st_area(v_buffer::extensions.geography)
      ), 0);

    if coalesce(v_overlap, 0) >= 0.65 and v_overlap > v_best_overlap then
      v_farm_id := v_candidate.id;
      v_best_overlap := v_overlap;
    end if;
  end loop;

  if v_farm_id is null then
    insert into public.tajir_farms
      (registered_by_user_id, boundary, area_m2, perimeter_m)
    values
      (v_user_id, v_polygon::extensions.geometry(Polygon,4326), p_area_m2,
       greatest(coalesce(p_perimeter_m, 0), 0))
    returning id into v_farm_id;
    v_created := true;
  else
    update public.tajir_farms
      set updated_at = now()
      where id = v_farm_id;
  end if;

  insert into public.tajir_farm_members(farm_id, user_id)
  values (v_farm_id, v_user_id)
  on conflict (farm_id, user_id) do nothing;

  if p_service_booking_id is not null then
    update public.tractor_owner_service_bookings b
      set farm_id = v_farm_id
      where b.id = p_service_booking_id
        and (b.assigned_driver_profile_id = v_user_id or exists (
          select 1 from public.tractor_owner_profiles o
          where o.id = b.owner_profile_id and o.profile_id = v_user_id
        ));
    get diagnostics v_booking_updated = row_count;
    if v_booking_updated = 0 then
      raise exception 'The selected tractor service booking is not assigned to this account';
    end if;
  end if;

  return jsonb_build_object('farm_id', v_farm_id, 'created', v_created);
end;
$$;

revoke all on function public.tajir_register_or_match_farm(jsonb, double precision, double precision, uuid) from public, anon;
grant execute on function public.tajir_register_or_match_farm(jsonb, double precision, double precision, uuid) to authenticated;
