
create or replace function public.tajir_get_extra_linked_contacts()
returns table(profile_id uuid, display_name text, phone text, relationship text, reference text)
language plpgsql
stable
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'Sign in to view linked contacts.';
  end if;

  return query
  with linked as (
    select
      case when b.assigned_driver_profile_id = v_uid
        then owner_profile.profile_id else b.assigned_driver_profile_id end as other_id,
      'Assigned driver / tractor owner'::text as relation,
      b.job_number::text as ref
    from public.tractor_owner_service_bookings b
    join public.tractor_owner_profiles owner_profile
      on owner_profile.id = b.owner_profile_id
    where b.assigned_driver_profile_id is not null
      and (b.assigned_driver_profile_id = v_uid or owner_profile.profile_id = v_uid)

    union all

    select
      case when coalesce(j.owner_user_id, owner_profile.profile_id) = v_uid
        then shop.profile_id else coalesce(j.owner_user_id, owner_profile.profile_id) end,
      'Tractor owner / auto-spares supplier'::text,
      j.job_number::text
    from public.tractor_repair_jobs j
    join public.tractor_owner_profiles owner_profile
      on owner_profile.id = j.owner_profile_id
    join public.repair_part_requests request
      on request.repair_job_id = j.id
    join public.auto_spares_profiles shop
      on shop.id = request.shop_id
    where coalesce(j.owner_user_id, owner_profile.profile_id) is not null
      and shop.profile_id is not null
      and (coalesce(j.owner_user_id, owner_profile.profile_id) = v_uid
        or shop.profile_id = v_uid)
  )
  select distinct p.id, p.display_name, p.phone, linked.relation, linked.ref
  from linked
  join public.profiles p on p.id = linked.other_id
  where linked.other_id is not null
    and p.id <> v_uid
    and p.status::text = 'active'
    and coalesce(trim(p.phone), '') <> ''
  order by p.display_name, linked.relation, linked.ref;
end;
$function$;

create or replace function public.tajir_get_support_contacts()
returns table(profile_id uuid, display_name text, phone text)
language plpgsql
stable
security definer
set search_path = ''
as $function$
begin
  if auth.uid() is null then
    raise exception 'Sign in to view TAJIR support contacts.';
  end if;

  return query
  select p.id, coalesce(nullif(trim(p.display_name), ''), 'TAJIR Director')::text, p.phone
  from public.profiles p
  join public.user_role_assignments ura
    on ura.user_id = p.id and ura.is_active = true
  join public.app_roles ar on ar.id = ura.role_id and ar.code = 'director'
  where p.status::text = 'active'
    and coalesce(trim(p.phone), '') <> ''
  order by case
    when lower(coalesce(p.display_name, '')) like '%mercy%' then 1
    when lower(coalesce(p.display_name, '')) like '%edwin%' then 2
    else 3
  end, p.display_name;
end;
$function$;

create or replace function public.tajir_start_direct_conversation(
  p_recipient_user_id uuid,
  p_message text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_is_director boolean := false;
  v_is_customer boolean := false;
  v_recipient_is_director boolean := false;
  v_recipient_is_customer boolean := false;
  v_notification_id uuid;
  v_message text := coalesce(nullif(trim(p_message), ''), 'Conversation started.');
begin
  if v_uid is null then
    raise exception 'Sign in before starting a conversation.';
  end if;
  if p_recipient_user_id is null or p_recipient_user_id = v_uid then
    raise exception 'Choose another TAJIR account.';
  end if;

  v_is_director := private.is_director();
  select exists (
    select 1 from public.customers c
    where c.profile_id = v_uid and c.active = true
      and c.deleted_at is null and c.permanently_deleted_at is null
  ) into v_is_customer;
  select exists (
    select 1
    from public.user_role_assignments ura
    join public.app_roles ar on ar.id = ura.role_id
    join public.profiles p on p.id = ura.user_id
    where ura.user_id = p_recipient_user_id
      and ura.is_active = true and ar.code = 'director'
      and p.status::text = 'active'
  ) into v_recipient_is_director;
  select exists (
    select 1 from public.customers c
    join public.profiles p on p.id = c.profile_id
    where c.profile_id = p_recipient_user_id
      and c.active = true and c.deleted_at is null
      and c.permanently_deleted_at is null
      and p.status::text = 'active'
  ) into v_recipient_is_customer;

  if not (
    exists (
      select 1 from public.tajir_get_linked_contact_profiles() c
      where c.profile_id = p_recipient_user_id
    )
    or exists (
      select 1 from public.tajir_get_extra_linked_contacts() c
      where c.profile_id = p_recipient_user_id
    )
    or (v_is_customer and v_recipient_is_director)
    or (v_is_director and v_recipient_is_customer)
  ) then
    raise exception 'You can message only TAJIR contacts linked to your account or work.';
  end if;

  select n.id into v_notification_id
  from public.notifications n
  where n.notification_type = 'direct_chat'
    and (
      (n.sender_user_id = v_uid and n.recipient_user_id = p_recipient_user_id)
      or
      (n.sender_user_id = p_recipient_user_id and n.recipient_user_id = v_uid)
    )
  order by n.created_at desc
  limit 1;

  if v_notification_id is null then
    insert into public.notifications (
      recipient_user_id, sender_user_id, title, body,
      notification_type, entity_table, data
    ) values (
      p_recipient_user_id, v_uid,
      case when v_is_director or v_recipient_is_director
        then 'TAJIR support conversation' else 'TAJIR work conversation' end,
      v_message, 'direct_chat', 'notification_replies',
      jsonb_build_object('conversation_type',
        case when v_is_director or v_recipient_is_director
          then 'client_support' else 'linked_work' end)
    )
    returning id into v_notification_id;

    insert into public.notification_replies (
      notification_id, sender_user_id, recipient_user_id, message
    ) values (
      v_notification_id, v_uid, p_recipient_user_id, v_message
    );
  end if;

  return v_notification_id;
end;
$function$;

revoke all on function public.tajir_get_extra_linked_contacts() from public, anon;
revoke all on function public.tajir_get_support_contacts() from public, anon;
revoke all on function public.tajir_start_direct_conversation(uuid, text) from public, anon;
grant execute on function public.tajir_get_extra_linked_contacts() to authenticated;
grant execute on function public.tajir_get_support_contacts() to authenticated;
grant execute on function public.tajir_start_direct_conversation(uuid, text) to authenticated;

drop policy if exists notification_replies_participant_insert on public.notification_replies;
create policy notification_replies_participant_insert
on public.notification_replies
for insert to authenticated
with check (
  sender_user_id = (select auth.uid())
  and exists (
    select 1
    from public.notifications n
    where n.id = notification_replies.notification_id
      and (
        (n.sender_user_id = (select auth.uid())
          and n.recipient_user_id = notification_replies.recipient_user_id)
        or
        (n.recipient_user_id = (select auth.uid())
          and n.sender_user_id = notification_replies.recipient_user_id)
      )
  )
);

drop policy if exists notification_replies_participant_read on public.notification_replies;
create policy notification_replies_participant_read
on public.notification_replies
for select to authenticated
using (
  sender_user_id = (select auth.uid())
  or recipient_user_id = (select auth.uid())
  or private.is_director()
);

drop policy if exists notifications_read_direct_chat_sender on public.notifications;
create policy notifications_read_direct_chat_sender
on public.notifications
for select to authenticated
using (
  notification_type = 'direct_chat'
  and (
    sender_user_id = (select auth.uid())
    or private.is_director()
  )
);

drop policy if exists tajir_direct_chat_image_director_read on storage.objects;
create policy tajir_direct_chat_image_director_read
on storage.objects
for select to authenticated
using (
  bucket_id = 'tajir-direct-chat'
  and private.is_director()
);
