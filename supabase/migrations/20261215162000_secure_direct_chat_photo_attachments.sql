-- Secure photo attachments for existing one-to-one TAJIR notification conversations.
alter table public.notification_replies
  add column if not exists image_path text;

alter table public.notification_replies
  drop constraint if exists notification_replies_message_check;

alter table public.notification_replies
  add constraint notification_replies_content_check
  check (
    (nullif(btrim(message), '') is not null and char_length(message) <= 3000)
    or image_path is not null
  );

insert into storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
values (
  'tajir-direct-chat',
  'tajir-direct-chat',
  false,
  5242880,
  array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do update
set public = false,
    file_size_limit = 5242880,
    allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp'];

drop policy if exists tajir_direct_chat_image_read on storage.objects;
create policy tajir_direct_chat_image_read
on storage.objects for select to authenticated
using (
  bucket_id = 'tajir-direct-chat'
  and exists (
    select 1
    from public.notifications n
    where n.id = (storage.foldername(name))[1]::uuid
      and (
        n.sender_user_id = (select auth.uid())
        or n.recipient_user_id = (select auth.uid())
      )
  )
);

drop policy if exists tajir_direct_chat_image_upload on storage.objects;
create policy tajir_direct_chat_image_upload
on storage.objects for insert to authenticated
with check (
  bucket_id = 'tajir-direct-chat'
  and exists (
    select 1
    from public.notifications n
    where n.id = (storage.foldername(name))[1]::uuid
      and (
        n.sender_user_id = (select auth.uid())
        or n.recipient_user_id = (select auth.uid())
      )
  )
);
