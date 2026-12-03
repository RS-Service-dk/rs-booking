-- 0004: Booking er lukket indtil Dannie åbner den (planlagt 1. januar).
-- Indtil da kan kun den, der har testlinket (hemmelig kode), lave bookinger,
-- og de markeres som test, så de let kan slettes før åbning.
-- Selve testkoden står IKKE her (repoet er offentligt). Den sættes direkte i Supabase:
--   update public.settings set test_code_hash = extensions.crypt('KODEN', extensions.gen_salt('bf')) where id = 1;
-- Åbn for kunderne:   update public.settings set booking_open = true where id = 1;
-- Slet testbookinger: delete from public.jobs where is_test;

alter table public.settings add column booking_open boolean not null default false;
alter table public.settings add column test_code_hash text;
alter table public.jobs add column is_test boolean not null default false;

-- Må siden vise booking? (åben, eller gyldig testkode)
create or replace function public.booking_access(p_test_code text default null) returns boolean
language sql stable security definer set search_path = public as $$
  select s.booking_open
      or (p_test_code is not null and s.test_code_hash is not null
          and extensions.crypt(p_test_code, s.test_code_hash) = s.test_code_hash)
    from public.settings s where s.id = 1
$$;
revoke all on function public.booking_access(text) from public;
grant execute on function public.booking_access(text) to anon, authenticated;

drop function public.create_booking(text,text,text,text,int,text[],date,time,text,boolean,text,boolean,boolean);

create or replace function public.create_booking(
  p_name text, p_phone text, p_email text,
  p_plate text, p_km int,
  p_services text[], p_day date, p_slot time,
  p_message text default null,
  p_new_tires boolean default false, p_tire_size text default null,
  p_loan_car boolean default false,
  p_consent boolean default false,
  p_test_code text default null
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

  insert into public.customers (name, phone, email, consent_at)
       values (trim(p_name), trim(p_phone), lower(trim(p_email)), now())
    returning id into v_cust;

  -- Kendt bil genbruges (oplysninger om den overskrives ikke)
  select id into v_veh from public.vehicles where plate = v_plate;
  if v_veh is null then
    insert into public.vehicles (plate, customer_id) values (v_plate, v_cust) returning id into v_veh;
  end if;

  insert into public.jobs (starts_at, minutes, status, source, customer_id, vehicle_id, services, km,
                           customer_message, new_tires, tire_size, loan_car, is_test)
       values (v_start, v_min, 'ny', 'app', v_cust, v_veh, p_services, p_km,
               nullif(trim(p_message),''), coalesce(p_new_tires,false),
               case when p_new_tires then nullif(trim(p_tire_size),'') end, coalesce(p_loan_car,false), v_test)
    returning id into v_job;
  return v_job;
end $$;

revoke all on function public.create_booking(text,text,text,text,int,text[],date,time,text,boolean,text,boolean,boolean,text) from public;
grant execute on function public.create_booking(text,text,text,text,int,text[],date,time,text,boolean,text,boolean,boolean,text) to anon, authenticated;
