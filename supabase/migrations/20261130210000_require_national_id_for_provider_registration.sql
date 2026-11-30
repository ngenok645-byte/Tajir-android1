-- Require secure National ID number and ID-printed full name for every self-registered service-provider account.
-- Customer registration already stores these values in the shared private identity vault.

create or replace function public.register_tajir_provider_identity(
  p_user_id uuid,
  p_national_id text,
  p_national_id_full_name text
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_id text := regexp_replace(coalesce(p_national_id, ''), '[^0-9]', '', 'g');
  v_id_name text := regexp_replace(btrim(coalesce(p_national_id_full_name, '')), '[[:space:]]+', ' ', 'g');
  v_secret bytea;
  v_hash bytea;
  v_existing_hash bytea;
  v_encryption_key text;
begin
  if coalesce(current_setting('request.jwt.claim.role', true), '') <> 'service_role' then
    raise exception 'Registration service authorization required.';
  end if;
  if p_user_id is null or not exists (select 1 from auth.users u where u.id = p_user_id) then
    raise exception 'Registration account was not created.';
  end if;
  if v_id !~ '^[0-9]{7,8}$' then
    raise exception 'Enter a valid Kenyan National ID number (7 or 8 digits).';
  end if;
  if length(v_id_name) < 2 or length(v_id_name) > 120 then
    raise exception 'Enter the full name exactly as printed on your National ID.';
  end if;

  select secret into v_secret
    from private.tajir_identity_secret
   where singleton = true;
  select decrypted_secret into v_encryption_key
    from vault.decrypted_secrets
   where name = 'tajir_national_id_encryption_key';
  if v_secret is null or v_encryption_key is null then
    raise exception 'Secure identity storage is unavailable. Please contact TAJIR support.';
  end if;

  v_hash := extensions.hmac(convert_to(v_id, 'UTF8'), v_secret, 'sha256');
  select national_id_hmac into v_existing_hash
    from private.tajir_customer_identity
   where profile_id = p_user_id
   for update;

  if v_existing_hash is not null and v_existing_hash <> v_hash then
    raise exception 'A different National ID is already linked to this account. Contact TAJIR support.';
  end if;

  if v_existing_hash is null then
    insert into private.tajir_customer_identity
      (profile_id, national_id_hmac, national_id_last4, national_id_ciphertext, national_id_name_ciphertext)
    values
      (p_user_id, v_hash, right(v_id, 4),
       extensions.pgp_sym_encrypt(v_id, v_encryption_key, 'cipher-algo=aes256,compress-algo=0'),
       extensions.pgp_sym_encrypt(v_id_name, v_encryption_key, 'cipher-algo=aes256,compress-algo=0'));
  else
    update private.tajir_customer_identity
       set national_id_ciphertext = coalesce(
             national_id_ciphertext,
             extensions.pgp_sym_encrypt(v_id, v_encryption_key, 'cipher-algo=aes256,compress-algo=0')
           ),
           national_id_name_ciphertext =
             extensions.pgp_sym_encrypt(v_id_name, v_encryption_key, 'cipher-algo=aes256,compress-algo=0')
     where profile_id = p_user_id;
  end if;
exception
  when unique_violation then
    raise exception 'This National ID is already registered with TAJIR. Use your existing account or contact TAJIR support.';
end;
$function$;

revoke all on function public.register_tajir_provider_identity(uuid, text, text) from public, anon, authenticated;
grant execute on function public.register_tajir_provider_identity(uuid, text, text) to service_role;
