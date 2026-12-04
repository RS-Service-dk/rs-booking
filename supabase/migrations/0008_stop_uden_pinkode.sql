-- 0008: Stop tid uden pinkode (Dannies ønske). Start tid kræver stadig egen pinkode.
create or replace function public.stamp_job_stop_nopin(p_worker bigint) returns text
language plpgsql volatile security definer set search_path = public as $$
begin
  if not public.is_staff() then return 'Ikke logget ind'; end if;
  update public.job_time set ended_at = now() where worker_id = p_worker and ended_at is null;
  if not found then return 'Der kører ingen tid'; end if;
  return null;
end $$;
revoke all on function public.stamp_job_stop_nopin(bigint) from public, anon;
grant execute on function public.stamp_job_stop_nopin(bigint) to authenticated;
