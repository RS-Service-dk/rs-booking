-- 0006: Pauser, mekaniker pr. opgave og "Dagens opgaver" for mekanikerne
-- * Pauser (standard 9:30-9:45 og 12:30-13:00): kan ikke bookes, og en opgave
--   der krydser en pause bliver længere med pausens længde.
-- * Hver opgave kan tildeles én medarbejder (Dannie vælger ved bekræftelse).
-- * Tid kan kun startes af den medarbejder, opgaven er tildelt (med egen pinkode).
-- * Værksted-login ser kun dagens opgaver og biler der står på værkstedet.

alter table public.settings add column breaks jsonb not null default '[["09:30","09:45"],["12:30","13:00"]]';
alter table public.jobs add column worker_id bigint references public.workers(id) on delete set null;
create index on public.jobs (worker_id);

-- ---------------------------------------------------------------------
-- Sluttid inkl. pauser
-- ---------------------------------------------------------------------
create or replace function public.job_end(p_start timestamptz, p_minutes int) returns timestamptz
language plpgsql stable security definer set search_path = public as $$
declare br jsonb; e timestamptz := p_start + make_interval(mins => p_minutes);
        d date := (p_start at time zone 'Europe/Copenhagen')::date; b jsonb; bs timestamptz; be timestamptz;
begin
  select breaks into br from public.settings where id = 1;
  for b in select x from jsonb_array_elements(coalesce(br, '[]')) x order by x->>0 loop
    bs := (d + (b->>0)::time) at time zone 'Europe/Copenhagen';
    be := (d + (b->>1)::time) at time zone 'Europe/Copenhagen';
    if bs >= p_start and bs < e then e := e + (be - bs); end if;
  end loop;
  return e;
end $$;

-- ---------------------------------------------------------------------
-- Ledige tider: ingen starttid i en pause, og pauser tæller med i optaget tid
-- ---------------------------------------------------------------------
create or replace function public.booking_slots(p_from date, p_to date)
returns table (day date, slot time, free boolean)
language plpgsql stable security definer set search_path = public as $$
declare s public.settings; d date; t time; t_end time; hrs jsonb; first_d date; booked int; ts timestamptz;
begin
  select * into s from public.settings where id = 1;
  first_d := public.first_bookable_date();
  p_from := greatest(p_from, first_d);
  p_to   := least(p_to, first_d + s.horizon_days);
  d := p_from;
  while d <= p_to loop
    hrs := s.open_hours -> extract(isodow from d)::text;
    if hrs is not null and jsonb_typeof(hrs) = 'array'
       and not exists (select 1 from public.closed_days c where d between c.from_date and c.to_date) then
      t := (hrs ->> 0)::time; t_end := (hrs ->> 1)::time;
      while t < t_end loop
        if not exists (select 1 from jsonb_array_elements(coalesce(s.breaks, '[]')) b
                        where t >= (b->>0)::time and t < (b->>1)::time) then
          ts := (d + t) at time zone 'Europe/Copenhagen';
          select count(*) into booked from public.jobs j
           where j.status not in ('annulleret','afsluttet')
             and j.starts_at < ts + make_interval(mins => s.slot_minutes)
             and greatest(public.job_end(j.starts_at, j.minutes), j.starts_at + make_interval(mins => s.slot_minutes)) > ts;
          day := d; slot := t; free := booked < s.capacity;
          return next;
        end if;
        t := t + make_interval(mins => s.slot_minutes);
      end loop;
    end if;
    d := d + 1;
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- Hvad mekanikerne (fælles login) må se: dagens opgaver + biler på værkstedet
-- ---------------------------------------------------------------------
create or replace function public.job_visible(p_status public.job_status, p_starts timestamptz) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_owner() or (
    public.is_staff() and p_status not in ('ny','annulleret')
    and (p_status in ('modtaget','i_gang','klar')
         or (p_starts at time zone 'Europe/Copenhagen')::date = (now() at time zone 'Europe/Copenhagen')::date))
$$;

drop policy "personale læser opgaver"     on public.jobs;
drop policy "personale opdaterer opgaver" on public.jobs;
create policy "personale læser opgaver"     on public.jobs for select using (public.job_visible(status, starts_at));
create policy "personale opdaterer opgaver" on public.jobs for update using (public.job_visible(status, starts_at)) with check (public.is_staff());

drop policy "personale læser kunder" on public.customers;
create policy "personale læser kunder" on public.customers for select using (
  public.is_owner() or exists (select 1 from public.jobs j where j.customer_id = customers.id and public.job_visible(j.status, j.starts_at)));

drop policy "personale læser biler"     on public.vehicles;
drop policy "personale opdaterer biler" on public.vehicles;
create policy "personale læser biler" on public.vehicles for select using (
  public.is_owner() or exists (select 1 from public.jobs j where j.vehicle_id = vehicles.id and public.job_visible(j.status, j.starts_at)));
create policy "personale opdaterer biler" on public.vehicles for update using (
  public.is_owner() or exists (select 1 from public.jobs j where j.vehicle_id = vehicles.id and public.job_visible(j.status, j.starts_at)))
  with check (public.is_staff());

drop policy "personale læser dele" on public.job_parts;
drop policy "personale tilføjer dele" on public.job_parts;
create policy "personale læser dele" on public.job_parts for select using (
  exists (select 1 from public.jobs j where j.id = job_parts.job_id and public.job_visible(j.status, j.starts_at)));
create policy "personale tilføjer dele" on public.job_parts for insert with check (
  exists (select 1 from public.jobs j where j.id = job_parts.job_id and public.job_visible(j.status, j.starts_at)));

drop policy "personale læser tid" on public.job_time;
create policy "personale læser tid" on public.job_time for select using (
  public.is_owner() or exists (select 1 from public.jobs j where j.id = job_time.job_id and public.job_visible(j.status, j.starts_at)));

-- Mekanikere må ikke flytte en opgave til en anden medarbejder
create or replace function public.jobs_mechanic_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if public.is_owner() or auth.uid() is null then
    return new;
  end if;
  if new.status is distinct from old.status
     and not (old.status in ('bekraeftet','modtaget','i_gang','klar')
              and new.status in ('modtaget','i_gang','klar')) then
    raise exception 'Kun ejeren kan sætte status til %', new.status;
  end if;
  if (new.starts_at, new.minutes, new.customer_id, new.vehicle_id, new.services,
      new.customer_message, new.new_tires, new.tire_size, new.loan_car, new.source, new.worker_id, new.is_test)
     is distinct from
     (old.starts_at, old.minutes, old.customer_id, old.vehicle_id, old.services,
      old.customer_message, old.new_tires, old.tire_size, old.loan_car, old.source, old.worker_id, old.is_test) then
    raise exception 'Kun ejeren kan ændre tid, kunde, bil, opgave eller mekaniker';
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------------
-- Stempling: kun på egne opgaver
-- ---------------------------------------------------------------------
create or replace function public.stamp_job_start(p_worker bigint, p_pin text, p_job bigint) returns text
language plpgsql volatile security definer set search_path = public as $$
declare err text; j public.jobs;
begin
  err := public.pin_ok(p_worker, p_pin);
  if err is not null then return err; end if;
  select * into j from public.jobs where id = p_job;
  if j.id is null or j.status in ('annulleret','afsluttet','ny') or not public.job_visible(j.status, j.starts_at) then
    return 'Opgaven findes ikke, er ikke bekræftet eller er afsluttet';
  end if;
  if j.worker_id is null then return 'Opgaven er ikke fordelt endnu – spørg Dannie'; end if;
  if j.worker_id <> p_worker then
    return 'Opgaven er tildelt ' || (select name from public.workers where id = j.worker_id);
  end if;
  update public.job_time set ended_at = now() where worker_id = p_worker and ended_at is null;
  if not exists (select 1 from public.shifts where worker_id = p_worker and ended_at is null) then
    insert into public.shifts (worker_id) values (p_worker);
  end if;
  insert into public.job_time (job_id, worker_id) values (p_job, p_worker);
  update public.jobs set status = 'i_gang' where id = p_job and status in ('bekraeftet','modtaget');
  return null;
end $$;

drop function public.job_visible(public.job_status);

-- ---------------------------------------------------------------------
-- Ejeren opretter en opgave – nu med mekaniker
-- ---------------------------------------------------------------------
drop function public.create_manual_job(text,text,text,text,text,text[],timestamptz,int,text);
create or replace function public.create_manual_job(
  p_name text, p_phone text, p_email text,
  p_plate text, p_make_model text,
  p_services text[], p_starts_at timestamptz, p_minutes int,
  p_message text default null, p_worker bigint default null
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
  if p_worker is not null and not exists (select 1 from public.workers where id = p_worker and active) then
    raise exception 'Ukendt eller inaktiv medarbejder';
  end if;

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

  insert into public.jobs (starts_at, minutes, status, source, customer_id, vehicle_id, services, customer_message, worker_id)
       values (p_starts_at, greatest(15, least(coalesce(p_minutes,60), 1440)), 'bekraeftet', 'manuel',
               v_cust, v_veh, p_services, nullif(trim(coalesce(p_message,'')),''), p_worker)
    returning id into v_job;
  return v_job;
end $$;
revoke all on function public.create_manual_job(text,text,text,text,text,text[],timestamptz,int,text,bigint) from public, anon;
grant execute on function public.create_manual_job(text,text,text,text,text,text[],timestamptz,int,text,bigint) to authenticated;
grant execute on function public.job_end(timestamptz,int) to anon, authenticated;
