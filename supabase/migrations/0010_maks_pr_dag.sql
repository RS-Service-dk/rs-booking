-- 0010: Maks. antal pr. dag for en ydelse (Dannie: højst 2 serviceeftersyn om dagen)
-- Alle opgaver tæller med (app-bookinger, også ubekræftede, og Dannies egne) undtagen annullerede.
-- Grænsen gælder kun kundernes online booking; Dannie kan selv lægge flere ind.

alter table public.services add column daily_limit int check (daily_limit is null or daily_limit > 0);
update public.services set daily_limit = 2 where name = 'Serviceeftersyn';

-- Dage hvor en ydelse er fuldt booket (bruges af booking-siden)
create or replace function public.service_full_days(p_from date, p_to date)
returns table (day date, service text)
language sql stable security definer set search_path = public as $$
  select g::date, s.name
    from public.services s
   cross join generate_series(p_from, least(p_to, p_from + 90), interval '1 day') g
   where s.active and s.daily_limit is not null
     and (select count(*) from public.jobs j
           where j.status <> 'annulleret' and s.name = any(j.services)
             and (j.starts_at at time zone 'Europe/Copenhagen')::date = g::date) >= s.daily_limit
$$;
revoke all on function public.service_full_days(date, date) from public;
grant execute on function public.service_full_days(date, date) to anon, authenticated;

create or replace function public.create_booking(
  p_name text, p_phone text, p_email text,
  p_plate text, p_km int,
  p_services text[], p_day date, p_slot time,
  p_message text default null,
  p_new_tires boolean default false, p_tire_size text default null,
  p_loan_car boolean default false,
  p_consent boolean default false,
  p_test_code text default null,
  p_company text default null
) returns bigint
language plpgsql volatile security definer set search_path = public as $$
declare s public.settings; v_plate text; v_cust bigint; v_veh bigint; v_job bigint;
        v_min int; v_ok boolean; v_start timestamptz; v_test boolean := false; v_full text;
begin
  select * into s from public.settings where id = 1;
  -- Er booking åben? Før åbning kun med testkode (bookingen markeres som test)
  if not s.booking_open then
    if p_test_code is null or s.test_code_hash is null
       or extensions.crypt(p_test_code, s.test_code_hash) <> s.test_code_hash then
      raise exception 'Online booking er ikke åben endnu';
    end if;
    v_test := true;
  end if;
  -- Validering
  if coalesce(p_consent, false) is not true then raise exception 'Samtykke mangler'; end if;
  if length(trim(coalesce(p_name,''))) < 2 or length(p_name) > 100 then raise exception 'Ugyldigt navn'; end if;
  if regexp_replace(coalesce(p_phone,''), '[^0-9+]', '', 'g') !~ '^\+?[0-9]{8,15}$' then raise exception 'Ugyldigt telefonnummer'; end if;
  if p_email is null or p_email !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(p_email) > 200 then raise exception 'Ugyldig e-mail'; end if;
  v_plate := upper(regexp_replace(coalesce(p_plate,''), '\s', '', 'g'));
  if v_plate !~ '^[A-ZÆØÅ0-9]{2,8}$' then raise exception 'Ugyldig nummerplade'; end if;
  if p_services is null or cardinality(p_services) = 0 or cardinality(p_services) > 10 then raise exception 'Vælg mindst én ydelse'; end if;
  if exists (select 1 from unnest(p_services) x where x not in (select name from public.services where active)) then
    raise exception 'Ukendt ydelse';
  end if;
  if length(coalesce(p_message,'')) > 1000 or length(coalesce(p_tire_size,'')) > 30 then raise exception 'Teksten er for lang'; end if;

  -- Er tiden stadig ledig? (lås så to kunder ikke får samme tid)
  perform pg_advisory_xact_lock(hashtext('rs-booking-slots'));
  select free into v_ok from public.booking_slots(p_day, p_day) b where b.slot = p_slot;
  if v_ok is not true then raise exception 'Tiden er desværre ikke ledig længere'; end if;
  -- Ydelser med et maks. antal pr. dag (fx 2 serviceeftersyn)
  select sv.name into v_full from public.services sv
   where sv.name = any(p_services) and sv.daily_limit is not null
     and (select count(*) from public.jobs j
           where j.status <> 'annulleret' and sv.name = any(j.services)
             and (j.starts_at at time zone 'Europe/Copenhagen')::date = p_day) >= sv.daily_limit
   limit 1;
  if v_full is not null then raise exception '% er fuldt booket den dag – vælg en anden dag', v_full; end if;

  select coalesce(sum(minutes), 60) into v_min from public.services where name = any(p_services);
  v_start := (p_day + p_slot) at time zone 'Europe/Copenhagen';

  if length(coalesce(p_company,'')) > 100 then raise exception 'Firmanavnet er for langt'; end if;
  -- Kendt kunde (samme telefonnummer) genbruges, så en kunde med flere biler samles ét sted
  select id into v_cust from public.customers
   where regexp_replace(phone, '[^0-9]', '', 'g') = regexp_replace(p_phone, '[^0-9]', '', 'g')
   order by id desc limit 1;
  if v_cust is null then
    insert into public.customers (name, phone, email, consent_at, company)
         values (trim(p_name), trim(p_phone), lower(trim(p_email)), now(), nullif(trim(coalesce(p_company,'')),''))
      returning id into v_cust;
  else
    update public.customers
       set email = lower(trim(p_email)), consent_at = now(),
           company = coalesce(nullif(trim(coalesce(p_company,'')),''), company)
     where id = v_cust;
  end if;

  -- Kendt bil genbruges (oplysninger om den overskrives ikke)
  select id into v_veh from public.vehicles where plate = v_plate;
  if v_veh is null then
    insert into public.vehicles (plate, customer_id) values (v_plate, v_cust) returning id into v_veh;
  else
    update public.vehicles set customer_id = v_cust where id = v_veh;  -- seneste booker er ejer
  end if;

  insert into public.jobs (starts_at, minutes, status, source, customer_id, vehicle_id, services, km,
                           customer_message, new_tires, tire_size, loan_car, is_test)
       values (v_start, v_min, 'ny', 'app', v_cust, v_veh, p_services, p_km,
               nullif(trim(p_message),''), coalesce(p_new_tires,false),
               case when p_new_tires then nullif(trim(p_tire_size),'') end, coalesce(p_loan_car,false), v_test)
    returning id into v_job;
  return v_job;
end $$;
