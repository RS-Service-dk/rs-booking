-- 0014: Når en opgave er afsluttet, er arbejdskortet låst for værkstedets login.
-- Kun ejeren kan rette i det eller åbne opgaven igen. Løbende tid kan stadig stoppes.
create or replace function public.jobs_mechanic_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if public.is_owner() or auth.uid() is null then
    return new;
  end if;
  if old.status = 'afsluttet' then
    raise exception 'Opgaven er afsluttet – kun Dannie kan rette i arbejdskortet';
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

drop policy "personale tilføjer dele" on public.job_parts;
create policy "personale tilføjer dele" on public.job_parts for insert with check (
  public.is_owner() or exists (select 1 from public.jobs j where j.id = job_parts.job_id and j.status <> 'afsluttet' and public.job_visible(j.status, j.starts_at)));
drop policy "egne eller ejer sletter dele" on public.job_parts;
create policy "egne eller ejer sletter dele" on public.job_parts for delete using (
  public.is_owner() or (added_by = auth.uid() and exists (select 1 from public.jobs j where j.id = job_parts.job_id and j.status <> 'afsluttet')));

drop policy "personale opdaterer biler" on public.vehicles;
create policy "personale opdaterer biler" on public.vehicles for update using (
  public.is_owner() or exists (select 1 from public.jobs j where j.vehicle_id = vehicles.id and j.status <> 'afsluttet' and public.job_visible(j.status, j.starts_at)))
  with check (public.is_staff());
