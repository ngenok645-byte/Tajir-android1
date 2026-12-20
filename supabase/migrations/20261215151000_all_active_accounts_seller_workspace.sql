-- Allow every active TAJIR account to open the marketplace seller workspace.
-- The caller can only enable selling for their own authenticated profile.
create or replace function public.ensure_my_marketplace_seller_account()
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_profile public.profiles%rowtype;
  v_customer_id uuid;
  v_customer_active boolean;
  v_phone text;
  v_name text;
begin
  if v_uid is null then
    raise exception 'Please sign in before opening your seller dashboard.';
  end if;

  select * into v_profile
    from public.profiles
   where id = v_uid
   for update;

  if not found or coalesce(v_profile.status::text, '') <> 'active' then
    raise exception 'Your TAJIR account must be active before you can sell.';
  end if;

  v_name := regexp_replace(btrim(coalesce(v_profile.display_name, '')), '[[:space:]]+', ' ', 'g');
  v_phone := regexp_replace(coalesce(v_profile.phone, ''), '[^0-9]', '', 'g');
  if v_phone like '0%' and length(v_phone) = 10 then
    v_phone := '254' || substr(v_phone, 2);
  end if;
  if length(v_name) < 2 then
    raise exception 'Complete your full name in your TAJIR account before selling.';
  end if;
  if v_phone !~ '^254[0-9]{9}$' then
    raise exception 'Update your registered Kenyan phone number before selling.';
  end if;

  if exists (
    select 1 from public.customers c
     where regexp_replace(c.phone, '[^0-9]', '', 'g') in (v_phone, '0' || substr(v_phone, 4))
       and c.profile_id is distinct from v_uid
       and c.permanently_deleted_at is null
  ) then
    raise exception 'This phone number is already linked to another TAJIR customer account.';
  end if;

  select id, active into v_customer_id, v_customer_active
    from public.customers
   where profile_id = v_uid
     and permanently_deleted_at is null
     and deleted_at is null
   for update;

  if v_customer_id is not null then
    if v_customer_active is distinct from true then
      raise exception 'Your marketplace account is inactive. Contact TAJIR support.';
    end if;
    update public.customers
       set full_name = v_name,
           phone = '+' || v_phone,
           marketplace_can_sell = true,
           customer_type = case when marketplace_can_buy then 'both'::public.customer_type
                                else 'seller'::public.customer_type end
     where id = v_customer_id;
  else
    if exists (select 1 from public.customers where profile_id = v_uid) then
      raise exception 'Your marketplace account is archived. Contact TAJIR support to restore it.';
    end if;
    insert into public.customers
      (profile_id, customer_type, full_name, phone, active, marketplace_can_buy, marketplace_can_sell)
    values
      (v_uid, 'seller'::public.customer_type, v_name, '+' || v_phone, true, false, true)
    returning id into v_customer_id;
  end if;

  return v_customer_id;
exception
  when unique_violation then
    raise exception 'This phone number or marketplace identity is already registered. Contact TAJIR support.';
end;
$function$;

revoke all on function public.ensure_my_marketplace_seller_account() from public, anon;
grant execute on function public.ensure_my_marketplace_seller_account() to authenticated;
