-- Rs-Service — eksplicitte rettigheder til appens roller
-- Supabase giver ikke længere automatisk adgang til nye tabeller.
-- Rækkerne er stadig beskyttet af reglerne (RLS) fra 0001 og 0002;
-- her åbnes kun for, at reglerne overhovedet bliver spurgt.

-- Kunder uden login: kun ydelser og lukkedage (resten går via funktioner)
grant select on public.services, public.closed_days to anon;

-- Indloggede (Dannie og værkstedet)
grant select, insert, update, delete on
  public.services, public.closed_days, public.settings, public.staff,
  public.customers, public.vehicles, public.jobs, public.job_parts,
  public.job_time, public.shifts
to authenticated;

-- workers har kolonnevise rettigheder i 0002 (pinkoden kan ikke læses)

grant usage, select on all sequences in schema public to authenticated;
