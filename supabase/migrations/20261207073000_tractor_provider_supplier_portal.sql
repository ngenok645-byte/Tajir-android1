-- Give tractor owners and drivers a dedicated TAJIR supplier workspace.
-- Supplier applications are separate from the customer marketplace: providers submit
-- proposed product quantities and prices for TAJIR review; they do not gain Buyer access.

create unique index if not exists suppliers_one_account_per_creator
  on public.suppliers(created_by)
  where created_by is not null;

create table if not exists public.supplier_product_offers (
  id uuid primary key default gen_random_uuid(),
  supplier_id uuid not null references public.suppliers(id) on delete cascade,
  product_name text not null check (length(trim(product_name)) >= 2),
  quantity numeric(14,3) not null check (quantity > 0),
  unit text not null check (length(trim(unit)) > 0),
  proposed_price_per_unit numeric(14,2) not null check (proposed_price_per_unit >= 0),
  notes text,
  status text not null default 'pending'
    check (status in ('pending','accepted','declined','withdrawn')),
  reviewed_by uuid references public.profiles(id),
  reviewed_at timestamptz,
  review_notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists supplier_product_offers_supplier_created_idx
  on public.supplier_product_offers(supplier_id, created_at desc);
create index if not exists supplier_product_offers_status_created_idx
  on public.supplier_product_offers(status, created_at desc);

alter table public.supplier_product_offers enable row level security;
grant select, insert on public.supplier_product_offers to authenticated;

drop policy if exists supplier_offer_read_own on public.supplier_product_offers;
create policy supplier_offer_read_own on public.supplier_product_offers
  for select to authenticated
  using (
    exists (
      select 1 from public.suppliers s
      where s.id = supplier_product_offers.supplier_id
        and s.created_by = (select auth.uid())
    )
  );

drop policy if exists supplier_offer_submit_own on public.supplier_product_offers;
create policy supplier_offer_submit_own on public.supplier_product_offers
  for insert to authenticated
  with check (
    status = 'pending'
    and exists (
      select 1 from public.suppliers s
      where s.id = supplier_product_offers.supplier_id
        and s.created_by = (select auth.uid())
        and s.approval_status = 'active'
        and s.is_active = true
    )
  );

drop policy if exists director_all_supplier_offers on public.supplier_product_offers;
create policy director_all_supplier_offers on public.supplier_product_offers
  for all to authenticated
  using (private.is_director())
  with check (private.is_director());

create or replace function public.tajir_register_my_supplier(
  p_business_name text,
  p_contact_name text,
  p_phone text,
  p_location text default null
) returns jsonb
language plpgsql
security definer
set search_path = public, private
as $$
declare
  v_uid uuid := auth.uid();
  v_supplier public.suppliers%rowtype;
  v_supplier_role_id smallint;
begin
  if v_uid is null then
    raise exception 'Please sign in before registering as a supplier.';
  end if;

  if not exists (
    select 1
    from public.user_role_assignments ura
    join public.app_roles ar on ar.id = ura.role_id
    where ura.user_id = v_uid
      and ura.is_active = true
      and ar.code in ('tractor_owner','driver')
  ) then
    raise exception 'Only registered tractor owners and drivers can use this supplier registration.';
  end if;

  if length(trim(coalesce(p_business_name,''))) < 2
     or length(trim(coalesce(p_contact_name,''))) < 2
     or length(trim(coalesce(p_phone,''))) < 7 then
    raise exception 'Enter a business name, contact name and valid phone number.';
  end if;

  select * into v_supplier
  from public.suppliers
  where created_by = v_uid
  limit 1;

  if v_supplier.id is null then
    insert into public.suppliers(
      supplier_code, business_name, contact_name, phone, location,
      approval_status, is_active, created_by
    ) values (
      'SUP-' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,10)),
      trim(p_business_name), trim(p_contact_name), trim(p_phone),
      nullif(trim(coalesce(p_location,'')), ''),
      'pending', true, v_uid
    )
    returning * into v_supplier;
  else
    update public.suppliers
    set business_name = trim(p_business_name),
        contact_name = trim(p_contact_name),
        phone = trim(p_phone),
        location = nullif(trim(coalesce(p_location,'')), ''),
        updated_at = now()
    where id = v_supplier.id
    returning * into v_supplier;
  end if;

  select id into v_supplier_role_id
  from public.app_roles where code = 'supplier' limit 1;

  if v_supplier_role_id is not null then
    update public.user_role_assignments
    set is_active = true
    where user_id = v_uid and role_id = v_supplier_role_id and is_active = false;

    if not exists (
      select 1 from public.user_role_assignments
      where user_id = v_uid and role_id = v_supplier_role_id
    ) then
      insert into public.user_role_assignments(user_id, role_id, is_active)
      values (v_uid, v_supplier_role_id, true);
    end if;
  end if;

  return jsonb_build_object(
    'supplier_id', v_supplier.id,
    'supplier_code', v_supplier.supplier_code,
    'business_name', v_supplier.business_name,
    'approval_status', v_supplier.approval_status
  );
end;
$$;

revoke all on function public.tajir_register_my_supplier(text,text,text,text) from public;
grant execute on function public.tajir_register_my_supplier(text,text,text,text) to authenticated;

-- Suppliers can see their own accepted purchase records and remittances only.
drop policy if exists supplier_read_own_purchases on public.purchases;
create policy supplier_read_own_purchases on public.purchases
  for select to authenticated
  using (
    exists (
      select 1 from public.suppliers s
      where s.id = purchases.supplier_id and s.created_by = (select auth.uid())
    )
  );

drop policy if exists supplier_read_own_purchase_items on public.purchase_items;
create policy supplier_read_own_purchase_items on public.purchase_items
  for select to authenticated
  using (
    exists (
      select 1 from public.purchases p
      join public.suppliers s on s.id = p.supplier_id
      where p.id = purchase_items.purchase_id and s.created_by = (select auth.uid())
    )
  );

drop policy if exists supplier_read_own_payments on public.supplier_payments;
create policy supplier_read_own_payments on public.supplier_payments
  for select to authenticated
  using (
    exists (
      select 1 from public.suppliers s
      where s.id = supplier_payments.supplier_id and s.created_by = (select auth.uid())
    )
  );
