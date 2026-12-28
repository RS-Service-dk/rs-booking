-- 0012: Natlig krypteret sikkerhedskopi + oprydning af kundedata efter 5 år (som lovet i privatlivsteksten)

-- Skjult skema: kan ikke nås gennem API'et
create schema if not exists privat;
revoke all on schema privat from public;
create table privat.backup (
  id          int primary key default 1 check (id = 1),
  token_hash  bytea,          -- sha256 af den nøgle, der kun ligger på Pi'en
  public_key  text,           -- offentlig PGP-nøgle. Kun den private nøgle (Dannie/Michael) kan åbne kopien
  last_saved  timestamptz,
  last_note   text
);
alter table privat.backup enable row level security;
insert into privat.backup (id) values (1);

-- Giver ALTID krypteret tekst. Selv hvis nøglen på Pi'en bliver stjålet, kan data ikke læses.
create or replace function public.backup_export(p_token text) returns text
language plpgsql stable security definer set search_path = public, extensions as $$
declare b privat.backup; t text; r jsonb; o jsonb := '{}';
begin
  select * into b from privat.backup where id = 1;
  if b.token_hash is null or b.public_key is null or p_token is null
     or extensions.digest(p_token, 'sha256') <> b.token_hash then raise exception 'Ingen adgang'; end if;
  foreach t in array array['settings','services','closed_days','workers','staff','customers','vehicles','jobs','job_parts','job_time','shifts'] loop
    execute format('select coalesce(jsonb_agg(to_jsonb(x)), ''[]'') from public.%I x', t) into r;
    o := o || jsonb_build_object(t, r);
  end loop;
  return extensions.armor(extensions.pgp_pub_encrypt(
    jsonb_build_object('lavet', now(), 'tabeller', o)::text, extensions.dearmor(b.public_key), 'cipher-algo=aes256, compress-algo=1'));
end $$;

create or replace function public.backup_saved(p_token text, p_note text) returns void
language plpgsql volatile security definer set search_path = public, extensions as $$
begin
  update privat.backup set last_saved = now(), last_note = left(p_note, 200)
   where id = 1 and token_hash = extensions.digest(p_token, 'sha256');
  if not found then raise exception 'Ingen adgang'; end if;
end $$;

create or replace function public.backup_status() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_owner() then raise exception 'Kun ejeren'; end if;
  return (select jsonb_build_object('sidst', last_saved, 'note', last_note, 'sat_op', token_hash is not null) from privat.backup where id = 1);
end $$;
revoke all on function public.backup_export(text), public.backup_saved(text, text), public.backup_status() from public, anon, authenticated;
grant execute on function public.backup_export(text), public.backup_saved(text, text) to anon;
grant execute on function public.backup_status() to authenticated;

-- Oprydning: kunder uden besøg de sidste 5 år slettes med biler og opgaver
create or replace function privat.slet_gamle_kunder() returns int
language plpgsql volatile security definer set search_path = public as $$
declare v int;
begin
  create temp table _gl on commit drop as
    select c.id from public.customers c
     where c.created_at < now() - interval '5 years'
       and not exists (select 1 from public.jobs j where j.customer_id = c.id and j.starts_at >= now() - interval '5 years');
  delete from public.jobs      where customer_id in (select id from _gl);
  delete from public.vehicles v where (v.customer_id in (select id from _gl) or v.customer_id is null)
     and v.created_at < now() - interval '5 years' and not exists (select 1 from public.jobs j where j.vehicle_id = v.id);
  delete from public.customers where id in (select id from _gl);
  get diagnostics v = row_count;
  drop table _gl;
  return v;
end $$;
revoke all on function privat.slet_gamle_kunder() from public;

-- Kører den 1. i hver måned (pg_cron findes på Supabase, men ikke i den lokale test)
do $$ begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron;
    perform cron.schedule('slet-gamle-kunder', '30 3 1 * *', 'select privat.slet_gamle_kunder()');
  end if;
end $$;
