-- 0011: Fritekst pr. ydelse, når Dannie opretter en opgave.
-- Teksten ligger ved siden af jobs.services, så "maks. pr. dag" stadig tæller på ydelsens navn.
alter table public.jobs add column service_notes jsonb not null default '{}'::jsonb;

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
      new.customer_message, new.new_tires, new.tire_size, new.loan_car, new.source, new.worker_id, new.is_test, new.service_notes)
     is distinct from
     (old.starts_at, old.minutes, old.customer_id, old.vehicle_id, old.services,
      old.customer_message, old.new_tires, old.tire_size, old.loan_car, old.source, old.worker_id, old.is_test, old.service_notes) then
    raise exception 'Kun ejeren kan ændre tid, kunde, bil, opgave eller mekaniker';
  end if;
  return new;
end $$;

drop function public.create_manual_job(text,text,text,text,text,text[],timestamptz,int,text,bigint,text);
create or replace function public.create_manual_job(
  p_name text, p_phone text, p_email text,
  p_plate text, p_make_model text,
  p_services text[], p_starts_at timestamptz, p_minutes int,
  p_message text default null, p_worker bigint default null, p_company text default null,
  p_service_notes jsonb default null
) returns bigint
language plpgsql volatile security definer set search_path = public as $$
declare v_plate text; v_cust bigint; v_veh bigint; v_job bigint; v_notes jsonb;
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

  -- Kun tekst til de valgte ydelser gemmes
  if p_service_notes is not null and jsonb_typeof(p_service_notes) = 'object' then
    select jsonb_object_agg(key, left(trim(value), 500)) into v_notes
      from jsonb_each_text(p_service_notes)
     where key = any(p_services) and trim(coalesce(value,'')) <> '';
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

  insert into public.jobs (starts_at, minutes, status, source, customer_id, vehicle_id, services, customer_message, worker_id, service_notes)
       values (p_starts_at, greatest(15, least(coalesce(p_minutes,60), 1440)), 'bekraeftet', 'manuel',
               v_cust, v_veh, p_services, nullif(trim(coalesce(p_message,'')),''), p_worker, coalesce(v_notes, '{}'::jsonb))
    returning id into v_job;
  return v_job;
end $$;
revoke all on function public.create_manual_job(text,text,text,text,text,text[],timestamptz,int,text,bigint,text,jsonb) from public, anon;
grant execute on function public.create_manual_job(text,text,text,text,text,text[],timestamptz,int,text,bigint,text,jsonb) to authenticated;
