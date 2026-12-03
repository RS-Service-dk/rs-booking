-- Rs-Service booking & værksted — første databaseopsætning
-- Kør i Supabase: SQL Editor → indsæt hele filen → Run.
-- Filen kan køres på en tom database. Den sletter intet.

-- =====================================================================
-- Typer
-- =====================================================================
create type public.staff_role as enum ('owner', 'mechanic');
create type public.job_status as enum ('ny', 'bekraeftet', 'modtaget', 'i_gang', 'klar', 'afsluttet', 'annulleret');
create type public.job_source as enum ('app', 'manuel');

-- =====================================================================
-- Medarbejdere (kobles til Supabase-login)
-- =====================================================================
create table public.staff (
  id         uuid primary key references auth.users(id) on delete cascade,
  name       text not null,
  role       public.staff_role not null default 'mechanic',
  active     boolean not null default true,
  created_at timestamptz not null default now()
);

create or replace function public.my_role() returns public.staff_role
language sql stable security definer set search_path = public as $$
  select role from public.staff where id = auth.uid() and active
$$;

create or replace function public.is_staff() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.staff where id = auth.uid() and active)
$$;

create or replace function public.is_owner() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public.my_role() = 'owner', false)
$$;

-- =====================================================================
-- Indstillinger, ydelser og lukkedage (offentligt læsbare)
-- =====================================================================
create table public.settings (
  id               int primary key default 1 check (id = 1),
  -- åbningstider pr. ugedag (1 = mandag … 7 = søndag); null = lukket
  open_hours       jsonb not null default '{"1":["08:00","16:00"],"2":["08:00","16:00"],"3":["08:00","16:00"],"4":["08:00","16:00"],"5":["08:00","16:00"]}',
  slot_minutes     int  not null default 30 check (slot_minutes between 10 and 120),
  capacity         int  not null default 2  check (capacity between 1 and 20),   -- biler der kan være i gang samtidig
  lead_workdays    int  not null default 2  check (lead_workdays between 0 and 30),
  horizon_days     int  not null default 60 check (horizon_days between 7 and 365),
  notify_email     text,                    -- hvor nye bookinger skal meldes
  updated_at       timestamptz not null default now()
);
insert into public.settings (id) values (1);

create table public.services (
  id           bigint generated always as identity primary key,
  name         text not null,
  description  text,
  minutes      int  not null default 60 check (minutes between 0 and 1440),
  price_text   text not null default 'Ring for pris',
  active       boolean not null default true,
  sort         int not null default 100
);
insert into public.services (name, description, minutes, sort) values
  ('Serviceeftersyn',            'Efter fabrikkens serviceplan',              120, 10),
  ('Olieskift',                  'Olie og filter',                              45, 20),
  ('Dækskift & afbalancering',   'Skift mellem sommer- og vinterdæk',           45, 30),
  ('AirCon-service',             'Tømning, kontrol og påfyldning',              60, 40),
  ('Bremser & undervogn',        'Klodser, skiver og undervogn',                90, 50),
  ('Diagnose & fejlfinding',     'Lyser der en lampe i instrumentbrættet?',     60, 60),
  ('Klargøring til syn',         'Vi kan også køre bilen til syn',              90, 70),
  ('Anden reparation',           'Beskriv fejlen i bemærkningen',               60, 80);

create table public.closed_days (
  id        bigint generated always as identity primary key,
  label     text not null,
  from_date date not null,
  to_date   date not null,
  check (to_date >= from_date)
);
insert into public.closed_days (label, from_date, to_date) values
  ('Jul og nytår',          '2026-12-24', '2027-01-01'),
  ('Påske',                 '2027-03-25', '2027-03-29'),
  ('Kristi himmelfartsdag', '2027-05-06', '2027-05-06'),
  ('2. pinsedag',           '2027-05-17', '2027-05-17'),
  ('Jul og nytår',          '2027-12-24', '2028-01-01');

-- =====================================================================
-- Kunder, biler og opgaver (kun for medarbejdere)
-- =====================================================================
create table public.customers (
  id         bigint generated always as identity primary key,
  name       text not null,
  phone      text not null,
  email      text,
  consent_at timestamptz,               -- hvornår kunden accepterede vilkårene
  created_at timestamptz not null default now()
);
create index on public.customers (phone);

create table public.vehicles (
  id          bigint generated always as identity primary key,
  plate       text not null unique,      -- gemmes uden mellemrum, store bogstaver
  make_model  text,
  year        int,
  fuel        text,
  vin         text,
  customer_id bigint references public.customers(id) on delete set null,
  created_at  timestamptz not null default now()
);

create table public.jobs (
  id               bigint generated always as identity primary key,
  starts_at        timestamptz not null,
  minutes          int not null default 60 check (minutes between 0 and 1440),
  status           public.job_status not null default 'ny',
  source           public.job_source not null default 'manuel',
  customer_id      bigint not null references public.customers(id) on delete restrict,
  vehicle_id       bigint references public.vehicles(id) on delete set null,
  services         text[] not null default '{}',
  km               int,
  customer_message text,
  new_tires        boolean not null default false,
  tire_size        text,
  loan_car         boolean not null default false,
  mechanic_notes   text,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now()
);
create index on public.jobs (starts_at);
create index on public.jobs (status);

create table public.job_parts (
  id         bigint generated always as identity primary key,
  job_id     bigint not null references public.jobs(id) on delete cascade,
  name       text not null,
  qty        numeric(10,2) not null check (qty > 0),
  unit_price numeric(10,2) not null check (unit_price >= 0),
  added_by   uuid default auth.uid() references public.staff(id),
  created_at timestamptz not null default now()
);

-- Tidsstempling på en bil
create table public.job_time (
  id         bigint generated always as identity primary key,
  job_id     bigint not null references public.jobs(id) on delete cascade,
  staff_id   uuid not null default auth.uid() references public.staff(id),
  started_at timestamptz not null default now(),
  ended_at   timestamptz,
  check (ended_at is null or ended_at >= started_at)
);
-- Højst ét åbent tidsstempel pr. medarbejder
create unique index job_time_one_open on public.job_time (staff_id) where ended_at is null;

-- Mødetid (stemple ind/ud for dagen)
create table public.shifts (
  id         bigint generated always as identity primary key,
  staff_id   uuid not null default auth.uid() references public.staff(id),
  started_at timestamptz not null default now(),
  ended_at   timestamptz,
  check (ended_at is null or ended_at >= started_at)
);
create unique index shifts_one_open on public.shifts (staff_id) where ended_at is null;

-- =====================================================================
-- Regler i databasen
-- =====================================================================
create or replace function public.touch_updated_at() returns trigger
language plpgsql as $$ begin new.updated_at := now(); return new; end $$;
create trigger jobs_touch before update on public.jobs
  for each row execute function public.touch_updated_at();

-- Mekanikere må kun ændre status mellem modtaget / i gang / klar,
-- og kun noter, km og status — resten er ejerens.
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
      new.customer_message, new.new_tires, new.tire_size, new.loan_car, new.source)
     is distinct from
     (old.starts_at, old.minutes, old.customer_id, old.vehicle_id, old.services,
      old.customer_message, old.new_tires, old.tire_size, old.loan_car, old.source) then
    raise exception 'Kun ejeren kan ændre tid, kunde, bil eller opgave';
  end if;
  return new;
end $$;
create trigger jobs_mechanic_guard before update on public.jobs
  for each row execute function public.jobs_mechanic_guard();

-- =====================================================================
-- Adgangsregler (Row Level Security)
-- =====================================================================
alter table public.staff       enable row level security;
alter table public.settings    enable row level security;
alter table public.services    enable row level security;
alter table public.closed_days enable row level security;
alter table public.customers   enable row level security;
alter table public.vehicles    enable row level security;
alter table public.jobs        enable row level security;
alter table public.job_parts   enable row level security;
alter table public.job_time    enable row level security;
alter table public.shifts      enable row level security;

-- Offentligt: kun ydelser, lukkedage og de ikke-følsomme indstillinger (via funktion nedenfor)
create policy "alle læser aktive ydelser" on public.services for select using (active or public.is_staff());
create policy "ejer styrer ydelser"       on public.services for all    using (public.is_owner()) with check (public.is_owner());
create policy "alle læser lukkedage"      on public.closed_days for select using (true);
create policy "ejer styrer lukkedage"     on public.closed_days for all    using (public.is_owner()) with check (public.is_owner());
create policy "personale læser indstillinger" on public.settings for select using (public.is_staff());
create policy "ejer ændrer indstillinger"     on public.settings for update using (public.is_owner()) with check (public.is_owner());

-- Medarbejdere
create policy "personale ser kolleger"  on public.staff for select using (public.is_staff());
create policy "ejer styrer medarbejdere" on public.staff for all using (public.is_owner()) with check (public.is_owner());

-- Kunder og biler: alle medarbejdere læser; ejeren opretter/ændrer/sletter
create policy "personale læser kunder" on public.customers for select using (public.is_staff());
create policy "ejer styrer kunder"     on public.customers for all    using (public.is_owner()) with check (public.is_owner());
create policy "personale læser biler"  on public.vehicles  for select using (public.is_staff());
create policy "personale opdaterer biler" on public.vehicles for update using (public.is_staff()) with check (public.is_staff());
create policy "ejer styrer biler"      on public.vehicles  for all    using (public.is_owner()) with check (public.is_owner());

-- Opgaver: alle medarbejdere læser og opdaterer (triggeren begrænser mekanikere); ejeren opretter/sletter
create policy "personale læser opgaver"    on public.jobs for select using (public.is_staff());
create policy "personale opdaterer opgaver" on public.jobs for update using (public.is_staff()) with check (public.is_staff());
create policy "ejer opretter opgaver"      on public.jobs for insert with check (public.is_owner());
create policy "ejer sletter opgaver"       on public.jobs for delete using (public.is_owner());

-- Dele
create policy "personale læser dele"   on public.job_parts for select using (public.is_staff());
create policy "personale tilføjer dele" on public.job_parts for insert with check (public.is_staff());
create policy "egne eller ejer sletter dele" on public.job_parts for delete using (public.is_owner() or added_by = auth.uid());

-- Tid og mødetid: man ser og retter sit eget; ejeren ser og retter alt
create policy "egen eller ejer læser tid" on public.job_time for select using (staff_id = auth.uid() or public.is_owner());
create policy "stempler egen tid"         on public.job_time for insert with check (staff_id = auth.uid() and public.is_staff());
create policy "retter egen tid"           on public.job_time for update using (staff_id = auth.uid() or public.is_owner()) with check (staff_id = auth.uid() or public.is_owner());
create policy "ejer sletter tid"          on public.job_time for delete using (public.is_owner());

create policy "egen eller ejer læser mødetid" on public.shifts for select using (staff_id = auth.uid() or public.is_owner());
create policy "stempler egen mødetid"         on public.shifts for insert with check (staff_id = auth.uid() and public.is_staff());
create policy "retter egen mødetid"           on public.shifts for update using (staff_id = auth.uid() or public.is_owner()) with check (staff_id = auth.uid() or public.is_owner());
create policy "ejer sletter mødetid"          on public.shifts for delete using (public.is_owner());

-- =====================================================================
-- Offentlige funktioner til booking-appen
-- (kunden kan hverken se kunder, biler eller andres bookinger)
-- =====================================================================

-- Første dato der kan bookes: N hverdage efter i dag (dansk tid), uden lukkedage
create or replace function public.first_bookable_date() returns date
language plpgsql stable security definer set search_path = public as $$
declare d date := (now() at time zone 'Europe/Copenhagen')::date; n int := 0; s public.settings;
begin
  select * into s from public.settings where id = 1;
  while n < s.lead_workdays loop
    d := d + 1;
    if extract(isodow from d) <= 5 then n := n + 1; end if;
  end loop;
  if s.lead_workdays = 0 then d := d + 1; end if;
  return d;
end $$;

-- Ledige tider: én række pr. tidspunkt med true/false. Ingen persondata.
create or replace function public.booking_slots(p_from date, p_to date)
returns table (day date, slot time, free boolean)
language plpgsql stable security definer set search_path = public as $$
declare s public.settings; d date; t time; t_end time; hrs jsonb; first_d date; booked int;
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
        select count(*) into booked from public.jobs j
         where j.status not in ('annulleret','afsluttet')
           and j.starts_at < ((d + t) at time zone 'Europe/Copenhagen') + make_interval(mins => s.slot_minutes)
           and j.starts_at + make_interval(mins => greatest(j.minutes, s.slot_minutes)) > ((d + t) at time zone 'Europe/Copenhagen');
        day := d; slot := t; free := booked < s.capacity;
        return next;
        t := t + make_interval(mins => s.slot_minutes);
      end loop;
    end if;
    d := d + 1;
  end loop;
end $$;

-- Opret booking fra appen. Returnerer bookingnummer.
create or replace function public.create_booking(
  p_name text, p_phone text, p_email text,
  p_plate text, p_km int,
  p_services text[], p_day date, p_slot time,
  p_message text default null,
  p_new_tires boolean default false, p_tire_size text default null,
  p_loan_car boolean default false,
  p_consent boolean default false
) returns bigint
language plpgsql volatile security definer set search_path = public as $$
declare s public.settings; v_plate text; v_cust bigint; v_veh bigint; v_job bigint;
        v_min int; v_ok boolean; v_start timestamptz;
begin
  select * into s from public.settings where id = 1;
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
                           customer_message, new_tires, tire_size, loan_car)
       values (v_start, v_min, 'ny', 'app', v_cust, v_veh, p_services, p_km,
               nullif(trim(p_message),''), coalesce(p_new_tires,false),
               case when p_new_tires then nullif(trim(p_tire_size),'') end, coalesce(p_loan_car,false))
    returning id into v_job;
  return v_job;
end $$;

-- Hvem må kalde hvad
revoke all on function public.create_booking(text,text,text,text,int,text[],date,time,text,boolean,text,boolean,boolean) from public;
grant execute on function public.create_booking(text,text,text,text,int,text[],date,time,text,boolean,text,boolean,boolean) to anon, authenticated;
grant execute on function public.booking_slots(date,date) to anon, authenticated;
grant execute on function public.first_bookable_date() to anon, authenticated;
