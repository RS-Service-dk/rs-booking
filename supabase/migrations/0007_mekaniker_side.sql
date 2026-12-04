-- 0007: Mekanikernes egen side kan vise de kommende dage
-- * Værksted-login ser nu også bekræftede opgaver de næste 14 dage
--   (før: kun i dag + biler på værkstedet). Nye bookinger og kundens e-mail er stadig skjult.
-- * Tid kan stadig kun startes på dagens opgaver og biler der står på værkstedet.

create or replace function public.job_visible(p_status public.job_status, p_starts timestamptz) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_owner() or (
    public.is_staff() and p_status not in ('ny','annulleret')
    and (p_status in ('modtaget','i_gang','klar')
         or (p_starts at time zone 'Europe/Copenhagen')::date
              between (now() at time zone 'Europe/Copenhagen')::date
                  and (now() at time zone 'Europe/Copenhagen')::date + 14))
$$;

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
  if j.status not in ('modtaget','i_gang','klar')
     and (j.starts_at at time zone 'Europe/Copenhagen')::date > (now() at time zone 'Europe/Copenhagen')::date then
    return 'Opgaven ligger på en senere dag – tid kan først startes på dagen';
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
