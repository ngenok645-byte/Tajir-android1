-- Shared land measurements for tractor owners and their assigned drivers.
-- Driver writes are accepted only while the driver is assigned to the selected owner booking.
create table if not exists public.tractor_land_measurements (
  id text primary key,
  owner_profile_id uuid not null references public.tractor_owner_profiles(id) on delete cascade,
  measured_by_user_id uuid not null references auth.users(id) on delete cascade,
  service_booking_id uuid references public.tractor_owner_service_bookings(id) on delete set null,
  measurement_type text not null check (measurement_type in ('area','distance')),
  distance_m double precision not null default 0,
  distance_km double precision not null default 0,
  area_m2 double precision not null default 0,
  area_acres double precision not null default 0,
  perimeter_m double precision not null default 0,
  points jsonb not null default '[]'::jsonb,
  point_count integer not null default 0,
  max_accuracy_m double precision,
  measured_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);
create index if not exists tractor_land_measurements_owner_time_idx
  on public.tractor_land_measurements(owner_profile_id, measured_at desc);
create index if not exists tractor_land_measurements_driver_time_idx
  on public.tractor_land_measurements(measured_by_user_id, measured_at desc);
alter table public.tractor_land_measurements enable row level security;
drop policy if exists tractor_land_measurements_owner_read on public.tractor_land_measurements;
create policy tractor_land_measurements_owner_read on public.tractor_land_measurements
  for select to authenticated
  using (
    exists (select 1 from public.tractor_owner_profiles o
      where o.id = owner_profile_id and o.profile_id = auth.uid())
    or private.is_director()
  );
drop policy if exists tractor_land_measurements_driver_read on public.tractor_land_measurements;
create policy tractor_land_measurements_driver_read on public.tractor_land_measurements
  for select to authenticated using (measured_by_user_id = auth.uid());
drop policy if exists tractor_land_measurements_driver_insert on public.tractor_land_measurements;
create policy tractor_land_measurements_driver_insert on public.tractor_land_measurements
  for insert to authenticated
  with check (
    measured_by_user_id = auth.uid()
    and (
      exists (select 1 from public.tractor_owner_profiles o
        where o.id = owner_profile_id and o.profile_id = auth.uid())
      or exists (select 1 from public.tractor_owner_service_bookings b
        where b.id = tractor_land_measurements.service_booking_id
          and b.owner_profile_id = tractor_land_measurements.owner_profile_id
          and b.assigned_driver_profile_id = auth.uid())
    )
  );
drop policy if exists tractor_land_measurements_driver_update on public.tractor_land_measurements;
create policy tractor_land_measurements_driver_update on public.tractor_land_measurements
  for update to authenticated
  using (measured_by_user_id = auth.uid())
  with check (
    measured_by_user_id = auth.uid()
    and (
      exists (select 1 from public.tractor_owner_profiles o
        where o.id = tractor_land_measurements.owner_profile_id and o.profile_id = auth.uid())
      or exists (select 1 from public.tractor_owner_service_bookings b
        where b.id = tractor_land_measurements.service_booking_id
          and b.owner_profile_id = tractor_land_measurements.owner_profile_id
          and b.assigned_driver_profile_id = auth.uid())
    )
  );
grant select, insert, update on public.tractor_land_measurements to authenticated;
