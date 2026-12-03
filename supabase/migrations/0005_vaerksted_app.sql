-- 0005: Stramninger og funktioner til værkstedsappen
-- * Mekanikere (fælles login) kan ikke se nye eller annullerede bookinger
-- * Mekanikere kan ikke se kundens e-mail (kun navn og telefon)
-- * Ejeren kan se om en medarbejder har fået pinkode
-- * Ejeren opretter opgaver (telefonbookinger) med én funktion

-- ---------------------------------------------------------------------
-- Opgaver: mekanikere ser kun bekræftede og videre
-- ---------------------------------------------------------------------
create or replace function public.job_visible(p_status public.job_status) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_owner() or (public.is_staff() and p_status not in ('ny','annulleret'))
$$;

drop policy "personale læser opgaver"     on public.jobs;
drop policy "personale opdaterer opgaver" on public.jobs;
create policy "personale læser opgaver"     on public.jobs for select using (public.job_visible(status));
create policy "personale opdaterer opgaver" on public.jobs for update using (public.job_visible(status)) with check (public.job_visible(status));

-- ---------------------------------------------------------------------
-- Kunder: mekanikere ser kun navn og telefon på kunder med en synlig opgave
-- ---------------------------------------------------------------------
drop policy "personale læser kunder" on public.customers;
create policy "personale læser kunder" on public.customers for select using (
  public.is_owner()
  or (public.is_staff() and exists (select 1 from public.jobs j
        where j.customer_id = customers.id and j.status not in ('ny','annulleret')))
);
revoke select on public.customers from authenticated;
grant select (id, name, phone, consent_at, created_at) on public.customers to authenticated;

-- Ejeren henter e-mail her (kolonnen kan ikke læses direkte)
create or replace function public.customer_email(p_customer bigint) returns text
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_owner() then raise exception 'Kun ejeren kan se kundens e-mail'; end if;
  return (select email from public.customers where id = p_customer);
end $$;
revoke all on function public.customer_email(bigint) from public, anon;
grant execute on function public.customer_email(bigint) to authenticated;

-- ---------------------------------------------------------------------
-- Pinkode sat? (selve pinkoden kan stadig ikke læses)
-- ---------------------------------------------------------------------
alter table public.workers add column has_pin boolean not null default false;
update public.workers set has_pin = (pin_hash is not null);
grant select (has_pin) on public.workers to authenticated;

create or replace function public.set_worker_pin(p_worker bigint, p_pin text) returns void
language plpgsql volatile security definer set search_path = public, extensions as $$
begin
  if not public.is_owner() then raise exception 'Kun ejeren kan sætte pinkoder'; end if;
  if p_pin !~ '^[0-9]{4}$' then raise exception 'Pinkoden skal være 4 cifre'; end if;
  update public.workers
     set pin_hash = extensions.crypt(p_pin, extensions.gen_salt('bf')),
         has_pin = true, failed_attempts = 0, locked_until = null
   where id = p_worker;
  if not found then raise exception 'Ukendt medarbejder'; end if;
end $$;

-- ---------------------------------------------------------------------
-- Stempling: kun på opgaver man må se
-- ---------------------------------------------------------------------
create or replace function public.stamp_job_start(p_worker bigint, p_pin text, p_job bigint) returns text
language plpgsql volatile security definer set search_path = public as $$
declare err text;
begin
  err := public.pin_ok(p_worker, p_pin);
  if err is not null then return err; end if;
  if not exists (select 1 from public.jobs where id = p_job
                   and status not in ('annulleret','afsluttet')
                   and public.job_visible(status)) then
    return 'Opgaven findes ikke, er ikke bekræftet eller er afsluttet';
  end if;
  update public.job_time set ended_at = now() where worker_id = p_worker and ended_at is null;
  if not exists (select 1 from public.shifts where worker_id = p_worker and ended_at is null) then
    insert into public.shifts (worker_id) values (p_worker);
  end if;
  insert into public.job_time (job_id, worker_id) values (p_job, p_worker);
  update public.jobs set status = 'i_gang' where id = p_job and status in ('bekraeftet','modtaget');
  return null;
end $$;

-- ---------------------------------------------------------------------
-- Ejeren opretter en opgave (fx når en kunde ringer)
-- ---------------------------------------------------------------------
create or replace function public.create_manual_job(
  p_name text, p_phone text, p_email text,
  p_plate text, p_make_model text,
  p_services text[], p_starts_at timestamptz, p_minutes int,
  p_message text default null
) returns bigint
language plpgsql volatile security definer set search_path = public as $$
declare v_plate text; v_cust bigint; v_veh bigint; v_job bigint;
begin
  if not public.is_owner() then raise exception 'Kun ejeren kan oprette opgaver'; end if;
  if length(trim(coalesce(p_name,''))) < 2 then raise exception 'Skriv kundens navn'; end if;
  if regexp_replace(coalesce(p_phone,''), '[^0-9+]', '', 'g') !~ '^\+?[0-9]{8,15}$' then raise exception 'Ugyldigt telefonnummer'; end if;
  v_plate := upper(regexp_replace(coalesce(p_plate,''), '\s', '', 'g'));
  if v_plate !~ '^[A-ZÆØÅ0-9]{2,8}$' then raise exception 'Ugyldig nummerplade'; end if;
  if p_services is null or cardinality(p_services) = 0 then raise exception 'Vælg mindst én ydelse'; end if;
  if p_starts_at is null then raise exception 'Vælg dato og tid'; end if;

  -- Samme telefonnummer = samme kunde
  select id into v_cust from public.customers
   where regexp_replace(phone, '[^0-9]', '', 'g') = regexp_replace(p_phone, '[^0-9]', '', 'g')
   order by id desc limit 1;
  if v_cust is null then
    insert into public.customers (name, phone, email)
         values (trim(p_name), trim(p_phone), nullif(lower(trim(coalesce(p_email,''))),''))
      returning id into v_cust;
  elsif nullif(trim(coalesce(p_email,'')),'') is not null then
    update public.customers set email = lower(trim(p_email)) where id = v_cust;
  end if;

  select id into v_veh from public.vehicles where plate = v_plate;
  if v_veh is null then
    insert into public.vehicles (plate, make_model, customer_id)
         values (v_plate, nullif(trim(coalesce(p_make_model,'')),''), v_cust)
      returning id into v_veh;
  else
    update public.vehicles set customer_id = v_cust,
           make_model = coalesce(nullif(trim(coalesce(p_make_model,'')),''), make_model)
     where id = v_veh;
  end if;

  insert into public.jobs (starts_at, minutes, status, source, customer_id, vehicle_id, services, customer_message)
       values (p_starts_at, greatest(15, least(coalesce(p_minutes,60), 1440)), 'bekraeftet', 'manuel',
               v_cust, v_veh, p_services, nullif(trim(coalesce(p_message,'')),''))
    returning id into v_job;
  return v_job;
end $$;
revoke all on function public.create_manual_job(text,text,text,text,text,text[],timestamptz,int,text) from public, anon;
grant execute on function public.create_manual_job(text,text,text,text,text,text[],timestamptz,int,text) to authenticated;
