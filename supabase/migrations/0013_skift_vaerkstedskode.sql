-- 0013: Dannie kan selv skifte det fælles værkstedskodeord. Alle enheder med det gamle login lukkes ude med det samme.

-- Logins udstedt før dette tidspunkt gælder ikke længere (null = ingen grænse)
alter table public.staff add column login_fra timestamptz;

create or replace function public.login_gyldigt(p_fra timestamptz) returns boolean
language sql stable set search_path = public as $$
  select p_fra is null
      or to_timestamp(coalesce((nullif(current_setting('request.jwt.claims', true), '')::json->>'iat')::bigint, 0)) >= p_fra
$$;

create or replace function public.my_role() returns public.staff_role
language sql stable security definer set search_path = public as $$
  select role from public.staff where id = auth.uid() and active and public.login_gyldigt(login_fra)
$$;

create or replace function public.is_staff() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.staff where id = auth.uid() and active and public.login_gyldigt(login_fra))
$$;

create or replace function public.skift_vaerkstedskode(p_kode text) returns void
language plpgsql volatile security definer set search_path = public, extensions as $$
begin
  if not public.is_owner() then raise exception 'Kun ejeren kan skifte kodeordet'; end if;
  if length(coalesce(p_kode, '')) < 8 then raise exception 'Kodeordet skal være på mindst 8 tegn'; end if;
  if p_kode <> trim(p_kode) then raise exception 'Kodeordet må ikke starte eller slutte med mellemrum'; end if;
  if octet_length(p_kode) > 72 then raise exception 'Kodeordet er for langt'; end if;
  update auth.users set encrypted_password = extensions.crypt(p_kode, extensions.gen_salt('bf', 10)), updated_at = now()
   where id in (select id from public.staff where role = 'mechanic');
  if not found then raise exception 'Værkstedets login blev ikke fundet'; end if;
  delete from auth.sessions where user_id in (select id from public.staff where role = 'mechanic');
  update public.staff set login_fra = date_trunc('second', now()) where role = 'mechanic';
end $$;
revoke all on function public.skift_vaerkstedskode(text) from public, anon;
grant execute on function public.skift_vaerkstedskode(text) to authenticated;
