-- Rs-Service — fælles værkstedslogin + personlige pinkoder
-- Mekanikerne deler ét login. Tid på biler og mødetid stemples med
-- navn + personlig 4-cifret pinkode, så timerne stadig er pr. person.
-- Dannie beholder sit eget login som ejer.

create extension if not exists pgcrypto with schema extensions;

-- =====================================================================
-- Medarbejdere på værkstedet (personer – ikke logins)
-- =====================================================================
create table public.workers (
  id              bigint generated always as identity primary key,
  name            text not null,
  pin_hash        text,                       -- bcrypt; null = pinkode ikke sat endnu
  active          boolean not null default true,
  failed_attempts int not null default 0,
  locked_until    timestamptz,
  created_at      timestamptz not null default now()
);
alter table public.workers enable row level security;
create policy "personale ser medarbejdere" on public.workers for select using (public.is_staff());
create policy "ejer styrer medarbejdere (personer)" on public.workers for all using (public.is_owner()) with check (public.is_owner());
-- Pinkoden må aldrig kunne læses, heller ikke som hash
revoke select on public.workers from anon, authenticated;
grant select (id, name, active, locked_until) on public.workers to authenticated;
revoke insert, update on public.workers from authenticated;
grant insert (name, active) on public.workers to authenticated;
grant update (name, active, failed_attempts, locked_until) on public.workers to authenticated;

insert into public.workers (name) values ('Dannie'), ('Mikkel'), ('Marcus'), ('Jack');

-- =====================================================================
-- Tid og mødetid hænger nu på personen (tabellerne er tomme)
-- =====================================================================
drop index if exists public.job_time_one_open;
drop index if exists public.shifts_one_open;
drop policy if exists "egen eller ejer læser tid" on public.job_time;
drop policy if exists "stempler egen tid"         on public.job_time;
drop policy if exists "retter egen tid"           on public.job_time;
drop policy if exists "egen eller ejer læser mødetid" on public.shifts;
drop policy if exists "stempler egen mødetid"         on public.shifts;
drop policy if exists "retter egen mødetid"           on public.shifts;

alter table public.job_time drop column staff_id;
alter table public.job_time add column worker_id bigint not null references public.workers(id);
create unique index job_time_one_open on public.job_time (worker_id) where ended_at is null;

alter table public.shifts drop column staff_id;
alter table public.shifts add column worker_id bigint not null references public.workers(id);
create unique index shifts_one_open on public.shifts (worker_id) where ended_at is null;

-- Alle på værkstedet kan se tiderne (de vises på arbejdskortet og tavlen).
-- Kun ejeren kan rette direkte; alle andre stempler via pinkode-funktionerne.
create policy "personale læser tid"     on public.job_time for select using (public.is_staff());
create policy "ejer styrer tid"         on public.job_time for all    using (public.is_owner()) with check (public.is_owner());
create policy "personale læser mødetid" on public.shifts   for select using (public.is_staff());
create policy "ejer styrer mødetid"     on public.shifts   for all    using (public.is_owner()) with check (public.is_owner());

-- =====================================================================
-- Pinkode
-- =====================================================================
-- Ejeren sætter/skifter en medarbejders pinkode
create or replace function public.set_worker_pin(p_worker bigint, p_pin text) returns void
language plpgsql volatile security definer set search_path = public, extensions as $$
begin
  if not public.is_owner() then raise exception 'Kun ejeren kan sætte pinkoder'; end if;
  if p_pin !~ '^[0-9]{4}$' then raise exception 'Pinkoden skal være 4 cifre'; end if;
  update public.workers
     set pin_hash = extensions.crypt(p_pin, extensions.gen_salt('bf')),
         failed_attempts = 0, locked_until = null
   where id = p_worker;
  if not found then raise exception 'Ukendt medarbejder'; end if;
end $$;

-- Tjekker navn + pinkode. 5 forkerte forsøg låser i 15 minutter.
-- Returnerer null ved ok, ellers en fejltekst. (Der kastes ikke en fejl,
-- fordi det ville rulle optællingen af forkerte forsøg tilbage.)
create or replace function public.pin_ok(p_worker bigint, p_pin text) returns text
language plpgsql volatile security definer set search_path = public, extensions as $$
declare w public.workers;
begin
  if not public.is_staff() then return 'Ikke logget ind'; end if;
  select * into w from public.workers where id = p_worker for update;
  if w.id is null or not w.active then return 'Ukendt eller inaktiv medarbejder'; end if;
  if w.pin_hash is null then return 'Pinkode er ikke sat – spørg Dannie'; end if;
  if w.locked_until is not null and w.locked_until > now() then
    return 'For mange forkerte forsøg – prøv igen kl. ' || to_char(w.locked_until at time zone 'Europe/Copenhagen', 'HH24:MI');
  end if;
  if extensions.crypt(coalesce(p_pin,''), w.pin_hash) <> w.pin_hash then
    update public.workers
       set failed_attempts = failed_attempts + 1,
           locked_until = case when failed_attempts + 1 >= 5 then now() + interval '15 minutes' end
     where id = p_worker;
    return 'Forkert pinkode';
  end if;
  update public.workers set failed_attempts = 0, locked_until = null where id = p_worker;
  return null;  -- null = ok
end $$;

-- =====================================================================
-- Stempling. Alle returnerer null ved succes eller en fejltekst til skærmen.
-- (Fejl returneres som tekst, så forkerte pinkoder bliver talt med.)
-- =====================================================================
create or replace function public.stamp_job_start(p_worker bigint, p_pin text, p_job bigint) returns text
language plpgsql volatile security definer set search_path = public as $$
declare err text;
begin
  err := public.pin_ok(p_worker, p_pin);
  if err is not null then return err; end if;
  if not exists (select 1 from public.jobs where id = p_job and status not in ('annulleret','afsluttet')) then
    return 'Opgaven findes ikke eller er afsluttet';
  end if;
  -- stop evt. tid på en anden bil
  update public.job_time set ended_at = now() where worker_id = p_worker and ended_at is null;
  -- mød automatisk ind, hvis man ikke er det
  if not exists (select 1 from public.shifts where worker_id = p_worker and ended_at is null) then
    insert into public.shifts (worker_id) values (p_worker);
  end if;
  insert into public.job_time (job_id, worker_id) values (p_job, p_worker);
  update public.jobs set status = 'i_gang' where id = p_job and status in ('bekraeftet','modtaget');
  return null;
end $$;

create or replace function public.stamp_job_stop(p_worker bigint, p_pin text) returns text
language plpgsql volatile security definer set search_path = public as $$
declare err text;
begin
  err := public.pin_ok(p_worker, p_pin);
  if err is not null then return err; end if;
  update public.job_time set ended_at = now() where worker_id = p_worker and ended_at is null;
  if not found then return 'Der kører ingen tid'; end if;
  return null;
end $$;

create or replace function public.shift_in(p_worker bigint, p_pin text) returns text
language plpgsql volatile security definer set search_path = public as $$
declare err text;
begin
  err := public.pin_ok(p_worker, p_pin);
  if err is not null then return err; end if;
  if exists (select 1 from public.shifts where worker_id = p_worker and ended_at is null) then
    return 'Du er allerede mødt ind';
  end if;
  insert into public.shifts (worker_id) values (p_worker);
  return null;
end $$;

create or replace function public.shift_out(p_worker bigint, p_pin text) returns text
language plpgsql volatile security definer set search_path = public as $$
declare err text;
begin
  err := public.pin_ok(p_worker, p_pin);
  if err is not null then return err; end if;
  update public.job_time set ended_at = now() where worker_id = p_worker and ended_at is null;
  update public.shifts   set ended_at = now() where worker_id = p_worker and ended_at is null;
  if not found then return 'Du er ikke mødt ind'; end if;
  return null;
end $$;

-- Kun loggede ind (værkstedet og Dannie) må kalde dem
revoke all on function public.set_worker_pin(bigint,text)          from public, anon;
revoke all on function public.pin_ok(bigint,text)                  from public, anon, authenticated;
revoke all on function public.stamp_job_start(bigint,text,bigint)  from public, anon;
revoke all on function public.stamp_job_stop(bigint,text)          from public, anon;
revoke all on function public.shift_in(bigint,text)                from public, anon;
revoke all on function public.shift_out(bigint,text)               from public, anon;
grant execute on function public.set_worker_pin(bigint,text)         to authenticated;
grant execute on function public.stamp_job_start(bigint,text,bigint) to authenticated;
grant execute on function public.stamp_job_stop(bigint,text)         to authenticated;
grant execute on function public.shift_in(bigint,text)               to authenticated;
grant execute on function public.shift_out(bigint,text)              to authenticated;
