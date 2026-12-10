-- 0025 - Finish run closes every run a driver has that day
--
-- 10 Dec 2026: Darren covered Kemu's Van run on top of his own. The app's
-- Finish run only closed the first run in his list (his own, already
-- finished), so the Van run would have stayed open. run.html now calls
-- driver_finish_run for each open run the driver holds. This makes that safe:
--
--   * the driver must hold the run (its driver, or assigned a stop on it);
--     before, any signed-in driver could close any run id.
--   * a run is only marked complete once NO tickable stop on it is pending,
--     whoever holds it. On a part cover (some stops moved to another driver)
--     the first driver to finish no longer closes the run under the other.
--     The call still succeeds and returns status 'open'.

create or replace function public.driver_finish_run(p_token text, p_run_day_id uuid)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $fn$
declare v_driver uuid; v_open int; v_others int;
begin
  v_driver := public.driver_from_token(p_token);

  if not exists (select 1 from public.run_days rd
                  where rd.id = p_run_day_id
                    and (rd.driver_id = v_driver
                         or exists (select 1 from public.run_stops s
                                     where s.run_day_id = rd.id
                                       and s.assigned_driver_id = v_driver))) then
    raise exception 'That run is not yours.' using errcode = 'P0001';
  end if;

  -- non-tickable markers are excluded: a direction can never block a finish
  select count(*) filter (where coalesce(s.assigned_driver_id, rd.driver_id) = v_driver),
         count(*) filter (where coalesce(s.assigned_driver_id, rd.driver_id) is distinct from v_driver)
    into v_open, v_others
    from public.run_stops s join public.run_days rd on rd.id = s.run_day_id
   where s.run_day_id = p_run_day_id
     and s.status = 'pending' and s.tickable;

  if v_open > 0 then
    raise exception 'Still % stop(s) to go.', v_open using errcode = 'P0001';
  end if;

  if v_others > 0 then
    return jsonb_build_object('run_day_id', p_run_day_id, 'status', 'open',
                              'others_pending', v_others);
  end if;

  update public.run_days set status = 'complete', completed_at = coalesce(completed_at, now())
   where id = p_run_day_id;

  return jsonb_build_object('run_day_id', p_run_day_id, 'status', 'complete');
end $fn$;

revoke execute on function public.driver_finish_run(text, uuid) from public;
grant execute on function public.driver_finish_run(text, uuid) to anon;
