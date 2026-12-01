-- Let Directors remove mistaken, unpaid, unfulfilled orders without erasing financial history.
-- Sales-order item rows are removed only after the order is proven to have no linked
-- payments, sale, delivery, or refund. Every successful deletion is audit logged.
create or replace function public.tajir_director_permanently_delete_cancelled_order(
  p_source_table text,
  p_order_id uuid
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_row jsonb;
  v_status text;
begin
  if auth.uid() is null or not private.is_director() then
    raise exception 'Only an authorised TAJIR Director can permanently delete an order.';
  end if;

  if p_source_table not in ('sales_orders','marketplace_purchase_requests','customer_product_requests') then
    raise exception 'This order type cannot be permanently deleted here.';
  end if;

  execute format('select to_jsonb(t) from public.%I t where t.id = $1 for update', p_source_table)
    into v_row using p_order_id;
  if v_row is null then raise exception 'The order no longer exists. Refresh the order list.'; end if;

  v_status := lower(coalesce(v_row->>'status',''));
  if p_source_table = 'sales_orders' then
    if v_status not in ('draft','submitted','awaiting_payment','cancelled') then
      raise exception 'Only unpaid draft, submitted, awaiting-payment, or cancelled sales orders can be deleted.';
    end if;
    if exists(select 1 from public.customer_payments where order_id=p_order_id)
       or exists(select 1 from public.sales where order_id=p_order_id)
       or exists(select 1 from public.deliveries where order_id=p_order_id)
       or exists(select 1 from public.refunds where order_id=p_order_id) then
      raise exception 'This order has linked payment, sale, delivery or refund records. It has been retained to protect the financial audit trail.';
    end if;
  elsif p_source_table = 'marketplace_purchase_requests' then
    if v_status not in ('pending','cancelled','declined') then
      raise exception 'Only pending, cancelled, or declined marketplace requests can be deleted.';
    end if;
  elsif p_source_table = 'customer_product_requests' then
    if v_status not in ('pending','cancelled','declined') then
      raise exception 'Only pending, cancelled, or declined product requests can be deleted.';
    end if;
  end if;

  insert into public.audit_logs(actor_user_id,action,entity_schema,entity_table,entity_id,reason,before_data,after_data)
  values(auth.uid(),'director_mistaken_order_deleted','public',p_source_table,p_order_id::text,
    'Director removed an unpaid and unfulfilled mistaken order after checking linked financial and fulfilment records.',
    v_row,jsonb_build_object('permanently_deleted',true));

  if p_source_table = 'sales_orders' then
    delete from public.sales_order_items where order_id = p_order_id;
  end if;

  execute format('delete from public.%I where id = $1', p_source_table) using p_order_id;
  if not found then raise exception 'The order could not be deleted. Refresh and try again.'; end if;
end;
$function$;

revoke all on function public.tajir_director_permanently_delete_cancelled_order(text, uuid) from public, anon;
grant execute on function public.tajir_director_permanently_delete_cancelled_order(text, uuid) to authenticated;

comment on function public.tajir_director_permanently_delete_cancelled_order(text, uuid) is
  'Director-only deletion of unpaid/unfulfilled mistaken orders. Refuses linked financial records and writes an audit log.';
