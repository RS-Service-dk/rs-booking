-- 0015: Dannie kan fjerne en medarbejder.
-- Har medarbejderen timer eller opgaver, gemmes personen som "tidligere" (løn og arbejdskort skal stadig kunne slås op).
-- Er der intet på medarbejderen, slettes den helt.
create or replace function public.fjern_medarbejder(p_worker bigint) returns text
language plpgsql volatile security definer set search_path = public as $$
begin
  if not public.is_owner() then raise exception 'Kun ejeren kan fjerne medarbejdere'; end if;
  if not exists (select 1 from public.workers where id = p_worker) then raise exception 'Medarbejderen findes ikke'; end if;
  if exists (select 1 from public.job_time where worker_id = p_worker and ended_at is null)
     or exists (select 1 from public.shifts where worker_id = p_worker and ended_at is null) then
    raise exception 'Medarbejderen er mødt ind eller har tid i gang – stop den først';
  end if;
  if exists (select 1 from public.job_time where worker_id = p_worker)
     or exists (select 1 from public.shifts where worker_id = p_worker)
     or exists (select 1 from public.jobs where worker_id = p_worker) then
    update public.workers set active = false where id = p_worker;
    return 'tidligere';
  end if;
  delete from public.workers where id = p_worker;
  return 'slettet';
end $$;
revoke all on function public.fjern_medarbejder(bigint) from public, anon;
grant execute on function public.fjern_medarbejder(bigint) to authenticated;
