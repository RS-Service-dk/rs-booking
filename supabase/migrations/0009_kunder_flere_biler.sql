-- 0009: Kunder med flere biler
-- * Firmanavn på kunden (valgfrit)
-- * Bookinger fra appen genbruger kunden med samme telefonnummer (før: ny kunde hver gang)
-- * Bilen flyttes til den kunde, der senest har booket den

alter table public.customers add column company text;
grant select (company) on public.customers to authenticated;

drop function public.create_booking(text,text,text,text,int,text[],date,time,text,boolean,text,boolean,boolean,text);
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
        v_min int; v_ok boolean; v_start timestamptz; v_test boolean := false;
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
revoke all on function public.create_booking(text,text,text,text,int,text[],date,time,text,boolean,text,boolean,boolean,text,text) from public;
grant execute on function public.create_booking(text,text,text,text,int,text[],date,time,text,boolean,text,boolean,boolean,text,text) to anon, authenticated;

drop function public.create_manual_job(text,text,text,text,text,text[],timestamptz,int,text,bigint);
create or replace function public.create_manual_job(
  p_name text, p_phone text, p_email text,
  p_plate text, p_make_model text,
  p_services text[], p_starts_at timestamptz, p_minutes int,
  p_message text default null, p_worker bigint default null, p_company text default null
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
    insert into public.customers (name, phone, email, company)
         values (trim(p_name), trim(p_phone), nullif(lower(trim(coalesce(p_email,''))),''), nullif(trim(coalesce(p_company,'')),''))
      returning id into v_cust;
  else
    update public.customers
       set email = coalesce(nullif(lower(trim(coalesce(p_email,''))),''), email),
           company = coalesce(nullif(trim(coalesce(p_company,'')),''), company)
     where id = v_cust;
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
revoke all on function public.create_manual_job(text,text,text,text,text,text[],timestamptz,int,text,bigint,text) from public, anon;
grant execute on function public.create_manual_job(text,text,text,text,text,text[],timestamptz,int,text,bigint,text) to authenticated;
