-- ═══════════════════════════════════════════════════════════════════════════
-- 0022 — Cleaning and maintenance
--
-- Plant staff get a checklist of cleaning and maintenance jobs for the areas
-- they are rostered to, and tick them off on a phone or the plant tablet with
-- a name and a four-digit PIN, the same way drivers sign in. The office keeps
-- the areas, the task list, the equipment register and the roster.
--
-- Pieces:
--   crew, crew_sessions, crew_login_attempts   plant staff and their PIN logins.
--        Kept apart from drivers on purpose, so nothing here can touch the run
--        app. A driver who also cleans is added here too.
--   clean_areas      Kitchen and toilets, Press area, Dispatch ...
--   equipment        the register: make, model, serial, service provider.
--   clean_tasks      what has to be done, how often, and whether staff or a
--        service provider does it. A task can belong to a piece of equipment.
--   clean_roster     who has an area (or a single task) for a week or a month.
--        A week entry beats a month entry; a task entry beats the area entry.
--   clean_checks     one row per task per period: done or problem, who, when.
--
-- Periods are calendar periods: a weekly task is due once Mon-Sun, a monthly
-- task once per calendar month, quarterly once per calendar quarter, and so on.
-- That keeps "is it done?" a single lookup on (task, period start).
--
-- Staff reach data only through SECURITY DEFINER functions that check their
-- session token, the same model as drivers. Office users read and edit through
-- RLS like every other screen. The factory login is not let in.
-- ═══════════════════════════════════════════════════════════════════════════

/* ── tables ─────────────────────────────────────────────────────────────── */

create table public.crew (
  id           uuid primary key default gen_random_uuid(),
  business_id  uuid not null references public.businesses(id) on delete restrict,
  display_name text not null,
  phone        text,
  pin_hash     text,
  is_active    boolean not null default true,
  sort_order   int not null default 100,
  locked_until timestamptz,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);
create unique index crew_name_uq on public.crew (business_id, lower(display_name)) where is_active;

create table public.crew_sessions (
  id           uuid primary key default gen_random_uuid(),
  crew_id      uuid not null references public.crew(id) on delete cascade,
  token_hash   bytea not null unique,
  issued_at    timestamptz not null default now(),
  expires_at   timestamptz not null default (now() + interval '30 days'),
  last_seen_at timestamptz not null default now(),
  revoked_at   timestamptz,
  user_agent   text
);
create index crew_sessions_crew_idx on public.crew_sessions (crew_id);

create table public.crew_login_attempts (
  id           bigint generated always as identity primary key,
  crew_id      uuid not null references public.crew(id) on delete cascade,
  business_id  uuid not null references public.businesses(id) on delete cascade,
  succeeded    boolean not null,
  attempted_at timestamptz not null default now()
);
create index crew_login_attempts_idx on public.crew_login_attempts (crew_id, attempted_at);

create table public.clean_areas (
  id          uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete restrict,
  slug        text not null,
  name        text not null,
  note        text,
  seq         int not null default 100,
  is_active   boolean not null default true,
  created_at  timestamptz not null default now(),
  unique (business_id, slug)
);

create table public.equipment (
  id               uuid primary key default gen_random_uuid(),
  business_id      uuid not null references public.businesses(id) on delete restrict,
  area_id          uuid references public.clean_areas(id) on delete set null,
  slug             text not null,
  name             text not null,
  make             text,
  model            text,
  serial_no        text,
  location         text,
  installed_on     date,
  provider_name    text,
  provider_contact text,
  provider_phone   text,
  provider_email   text,
  notes            text,
  seq              int not null default 100,
  is_active        boolean not null default true,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  unique (business_id, slug)
);

create table public.clean_tasks (
  id           uuid primary key default gen_random_uuid(),
  business_id  uuid not null references public.businesses(id) on delete restrict,
  area_id      uuid not null references public.clean_areas(id) on delete restrict,
  equipment_id uuid references public.equipment(id) on delete set null,
  title        text not null,
  detail       text,
  frequency    text not null check (frequency in
                 ('daily','weekly','monthly','quarterly','half_yearly','yearly')),
  weekdays     smallint[] not null default '{1,2,3,4,5}',  -- daily: ISO days it is due
  due_weekday  smallint not null default 1 check (due_weekday between 1 and 7), -- weekly: shows from
  due_day      smallint not null default 1 check (due_day between 1 and 31),    -- monthly: shows from
  done_by      text not null default 'staff' check (done_by in ('staff','provider')),
  seq          int not null default 100,
  is_active    boolean not null default true,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);
create index clean_tasks_area_idx on public.clean_tasks (area_id) where is_active;

create table public.clean_roster (
  id           uuid primary key default gen_random_uuid(),
  business_id  uuid not null references public.businesses(id) on delete restrict,
  area_id      uuid not null references public.clean_areas(id) on delete cascade,
  task_id      uuid references public.clean_tasks(id) on delete cascade,
  period       text not null check (period in ('week','month')),
  period_start date not null,
  crew_id      uuid not null references public.crew(id) on delete cascade,
  updated_by   text,
  updated_at   timestamptz not null default now(),
  constraint clean_roster_slot_uq unique nulls not distinct
    (business_id, area_id, task_id, period, period_start)
);

create table public.clean_checks (
  id            uuid primary key default gen_random_uuid(),
  business_id   uuid not null references public.businesses(id) on delete restrict,
  task_id       uuid not null references public.clean_tasks(id) on delete cascade,
  period_key    date not null,
  done_on       date not null,
  status        text not null check (status in ('done','problem')),
  note          text,
  crew_id       uuid references public.crew(id) on delete set null,
  done_by_user  uuid,
  done_name     text,
  done_at       timestamptz not null default now(),
  resolved_at   timestamptz,
  resolved_name text,
  resolved_note text,
  unique (task_id, period_key)
);
create index clean_checks_done_on_idx on public.clean_checks (business_id, done_on);
create index clean_checks_open_problem_idx on public.clean_checks (business_id)
  where status = 'problem' and resolved_at is null;

create trigger crew_touch before update on public.crew
  for each row execute function public.touch_updated_at();
create trigger equipment_touch before update on public.equipment
  for each row execute function public.touch_updated_at();
create trigger clean_tasks_touch before update on public.clean_tasks
  for each row execute function public.touch_updated_at();

/* ── security ───────────────────────────────────────────────────────────── */

alter table public.crew                enable row level security;
alter table public.crew_sessions       enable row level security;
alter table public.crew_login_attempts enable row level security;
alter table public.clean_areas         enable row level security;
alter table public.equipment           enable row level security;
alter table public.clean_tasks         enable row level security;
alter table public.clean_roster        enable row level security;
alter table public.clean_checks        enable row level security;

revoke all on public.crew, public.crew_sessions, public.crew_login_attempts,
              public.clean_areas, public.equipment, public.clean_tasks,
              public.clean_roster, public.clean_checks from anon, public;
-- PINs and sessions are never read directly, even by the office.
revoke all on public.crew, public.crew_sessions, public.crew_login_attempts from authenticated;
revoke all on sequence public.crew_login_attempts_id_seq from anon, authenticated, public;

grant select, insert, update on public.clean_areas, public.equipment, public.clean_tasks to authenticated;
grant select on public.clean_roster, public.clean_checks to authenticated;

create policy clean_areas_read  on public.clean_areas for select using (public.is_staff(business_id));
create policy clean_areas_ins   on public.clean_areas for insert with check (public.is_staff(business_id));
create policy clean_areas_upd   on public.clean_areas for update using (public.is_staff(business_id)) with check (public.is_staff(business_id));
create policy equipment_read    on public.equipment for select using (public.is_staff(business_id));
create policy equipment_ins     on public.equipment for insert with check (public.is_staff(business_id));
create policy equipment_upd     on public.equipment for update using (public.is_staff(business_id)) with check (public.is_staff(business_id));
create policy clean_tasks_read  on public.clean_tasks for select using (public.is_staff(business_id));
create policy clean_tasks_ins   on public.clean_tasks for insert with check (public.is_staff(business_id));
create policy clean_tasks_upd   on public.clean_tasks for update using (public.is_staff(business_id)) with check (public.is_staff(business_id));
create policy clean_roster_read on public.clean_roster for select using (public.is_staff(business_id));
create policy clean_checks_read on public.clean_checks for select using (public.is_staff(business_id));

/* ── period helpers ─────────────────────────────────────────────────────── */

create or replace function public.clean_period_start(p_freq text, p_d date)
returns date language sql immutable set search_path = public, pg_temp as $$
  select case p_freq
    when 'daily'       then p_d
    when 'weekly'      then p_d - (extract(isodow from p_d)::int - 1)
    when 'monthly'     then date_trunc('month', p_d)::date
    when 'quarterly'   then date_trunc('quarter', p_d)::date
    when 'half_yearly' then make_date(extract(year from p_d)::int,
                              case when extract(month from p_d) <= 6 then 1 else 7 end, 1)
    when 'yearly'      then date_trunc('year', p_d)::date
  end;
$$;

create or replace function public.clean_period_next(p_freq text, p_start date)
returns date language sql immutable set search_path = public, pg_temp as $$
  select (p_start + case p_freq
    when 'daily'       then interval '1 day'
    when 'weekly'      then interval '7 days'
    when 'monthly'     then interval '1 month'
    when 'quarterly'   then interval '3 months'
    when 'half_yearly' then interval '6 months'
    when 'yearly'      then interval '1 year' end)::date;
$$;

-- Is this task on the list on this day? Daily tasks on their weekdays, weekly
-- from their weekday to Sunday, monthly from their day of the month (capped at
-- the last day), longer ones for the whole period.
create or replace function public.clean_task_showing(
  p_freq text, p_weekdays smallint[], p_due_weekday smallint, p_due_day smallint, p_d date
) returns boolean language sql immutable set search_path = public, pg_temp as $$
  select case p_freq
    when 'daily'   then extract(isodow from p_d)::smallint = any(p_weekdays)
    when 'weekly'  then extract(isodow from p_d)::int >= p_due_weekday
    when 'monthly' then extract(day from p_d)::int >= least(p_due_day,
                          extract(day from (date_trunc('month', p_d) + interval '1 month - 1 day'))::int)
    else true end;
$$;

-- Who has this task on this day. Task entry before area entry, week before month.
create or replace function public.clean_assignee(
  p_biz uuid, p_area uuid, p_task uuid, p_d date
) returns uuid language sql stable security definer set search_path = public, pg_temp as $$
  select r.crew_id from public.clean_roster r
   where r.business_id = p_biz and r.area_id = p_area
     and (r.task_id = p_task or r.task_id is null)
     and ((r.period = 'week'  and r.period_start = public.clean_period_start('weekly', p_d))
       or (r.period = 'month' and r.period_start = public.clean_period_start('monthly', p_d)))
   order by (r.task_id is null), (r.period = 'month')
   limit 1;
$$;

-- One day's staff checklist, grouped by area. p_crew limits it to one person.
create or replace function public._clean_day(p_biz uuid, p_d date, p_crew uuid default null)
returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  with t as (
    select t.*, a.name as area_name, a.seq as area_seq, e.name as equipment_name,
           public.clean_assignee(p_biz, t.area_id, t.id, p_d) as assignee,
           public.clean_period_start(t.frequency, p_d) as pkey
      from public.clean_tasks t
      join public.clean_areas a on a.id = t.area_id and a.is_active
      left join public.equipment e on e.id = t.equipment_id
     where t.business_id = p_biz and t.is_active and t.done_by = 'staff'
       and public.clean_task_showing(t.frequency, t.weekdays, t.due_weekday, t.due_day, p_d)
  ), j as (
    select t.*, c.display_name as assignee_name, k.id as check_id, k.status, k.note,
           k.done_at, k.done_name, k.crew_id as done_crew, k.done_on
      from t
      left join public.crew c on c.id = t.assignee
      left join public.clean_checks k on k.task_id = t.id and k.period_key = t.pkey
     where p_crew is null or t.assignee = p_crew
  )
  select coalesce(jsonb_agg(x.area order by x.area_seq, x.area_name), '[]'::jsonb) from (
    select j.area_id, j.area_name, j.area_seq,
      jsonb_build_object(
        'area_id', j.area_id, 'area', j.area_name,
        'assignees', (select coalesce(jsonb_agg(distinct j2.assignee_name), '[]'::jsonb)
                        from j j2 where j2.area_id = j.area_id and j2.assignee_name is not null),
        'tasks', jsonb_agg(jsonb_build_object(
          'id', j.id, 'title', j.title, 'detail', j.detail, 'frequency', j.frequency,
          'equipment', j.equipment_name, 'period_key', j.pkey,
          'assignee_id', j.assignee, 'assignee', j.assignee_name,
          'check_id', j.check_id, 'status', j.status, 'note', j.note,
          'done_at', j.done_at, 'done_on', j.done_on, 'done_name', j.done_name,
          'done_crew', j.done_crew)
          order by case j.frequency when 'daily' then 1 when 'weekly' then 2 when 'monthly' then 3 else 4 end,
                   j.seq, j.title)) as area
      from j group by j.area_id, j.area_name, j.area_seq
  ) x;
$$;
revoke execute on function public._clean_day(uuid, date, uuid),
  public.clean_assignee(uuid, uuid, uuid, date) from anon, authenticated, public;

/* ── staff: sign in and checklist ───────────────────────────────────────── */

create or replace function public.crew_from_token(p_token text)
returns uuid language plpgsql security definer
set search_path = public, extensions, pg_temp as $$
declare v uuid;
begin
  update public.crew_sessions s set last_seen_at = now()
   where s.token_hash = digest(p_token, 'sha256')
     and s.revoked_at is null and s.expires_at > now()
  returning s.crew_id into v;
  if v is null or not exists (select 1 from public.crew c where c.id = v and c.is_active) then
    raise exception 'Session expired. Sign in again.' using errcode = '28000';
  end if;
  return v;
end $$;
revoke execute on function public.crew_from_token(text) from anon, authenticated, public;

create or replace function public.crew_picker(p_business_slug text)
returns table(id uuid, display_name text, has_pin boolean)
language sql stable security definer set search_path = public, pg_temp as $$
  select c.id, c.display_name, c.pin_hash is not null
    from public.crew c join public.businesses b on b.id = c.business_id
   where b.slug = p_business_slug and b.is_active and c.is_active
   order by c.sort_order, c.display_name;
$$;

-- Wrong PINs come back as {ok:false} rather than an exception, so the failed
-- attempt and any lockout commit. Same rules as drivers: five wrong in fifteen
-- minutes locks the name for fifteen minutes.
create or replace function public.crew_login(
  p_business_slug text, p_crew_id uuid, p_pin text, p_user_agent text default null
) returns jsonb language plpgsql security definer
set search_path = public, extensions, pg_temp as $$
declare v_biz uuid; v_hash text; v_locked timestamptz; v_name text; v_found boolean;
        v_token text; v_fails int; v_mins int;
begin
  select b.id into v_biz from public.businesses b where b.slug = p_business_slug and b.is_active;
  if v_biz is null then raise exception 'Unknown business' using errcode = 'P0001'; end if;

  select true, c.pin_hash, c.locked_until, c.display_name into v_found, v_hash, v_locked, v_name
    from public.crew c where c.id = p_crew_id and c.business_id = v_biz and c.is_active;
  if not coalesce(v_found, false) then raise exception 'Unknown name' using errcode = 'P0001'; end if;
  if v_hash is null then
    return jsonb_build_object('ok', false, 'message', 'No PIN set for you yet. Ask the office.');
  end if;
  if v_locked is not null and v_locked > now() then
    v_mins := greatest(1, ceil(extract(epoch from v_locked - now()) / 60))::int;
    return jsonb_build_object('ok', false, 'locked', true,
      'message', format('Too many wrong PINs. Try again in %s minute%s.', v_mins,
                        case when v_mins = 1 then '' else 's' end));
  end if;

  if v_hash <> crypt(p_pin, v_hash) then
    insert into public.crew_login_attempts (crew_id, business_id, succeeded) values (p_crew_id, v_biz, false);
    select count(*) into v_fails from public.crew_login_attempts a
     where a.crew_id = p_crew_id and not a.succeeded
       and a.attempted_at > now() - interval '15 minutes'
       and a.attempted_at > coalesce((select max(s.attempted_at) from public.crew_login_attempts s
                                       where s.crew_id = p_crew_id and s.succeeded), '-infinity');
    if v_fails >= 5 then
      update public.crew set locked_until = now() + interval '15 minutes' where id = p_crew_id;
      return jsonb_build_object('ok', false, 'locked', true,
        'message', 'Too many wrong PINs. Try again in 15 minutes.');
    end if;
    return jsonb_build_object('ok', false,
      'message', format('That PIN is not right. %s tr%s left before it locks.', 5 - v_fails,
                        case when 5 - v_fails = 1 then 'y' else 'ies' end));
  end if;

  insert into public.crew_login_attempts (crew_id, business_id, succeeded) values (p_crew_id, v_biz, true);
  update public.crew set locked_until = null where id = p_crew_id;
  v_token := encode(extensions.gen_random_bytes(32), 'base64');
  v_token := replace(replace(replace(v_token, '+', '-'), '/', '_'), '=', '');
  insert into public.crew_sessions (crew_id, token_hash, user_agent)
  values (p_crew_id, extensions.digest(v_token, 'sha256'), left(p_user_agent, 200));
  return jsonb_build_object('ok', true, 'token', v_token,
    'crew', jsonb_build_object('id', p_crew_id, 'name', v_name));
end $$;

create or replace function public.crew_logout(p_token text)
returns void language sql security definer set search_path = public, extensions, pg_temp as $$
  update public.crew_sessions set revoked_at = now()
   where token_hash = digest(p_token, 'sha256') and revoked_at is null;
$$;

-- Today's list. p_all shows every area (to cover for somebody), not just mine.
create or replace function public.crew_today(p_token text, p_all boolean default false)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare v_crew uuid := public.crew_from_token(p_token); v_biz uuid; v_name text; v_d date;
begin
  select c.business_id, c.display_name into v_biz, v_name from public.crew c where c.id = v_crew;
  v_d := public.biz_today(v_biz);                    -- rule 4
  return jsonb_build_object('me', jsonb_build_object('id', v_crew, 'name', v_name),
    'date', v_d,
    'areas', public._clean_day(v_biz, v_d, case when p_all then null else v_crew end));
end $$;

create or replace function public.crew_check(
  p_token text, p_task_id uuid, p_status text default 'done', p_note text default null
) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare v_crew uuid := public.crew_from_token(p_token); v_biz uuid; v_name text; v_d date;
        t public.clean_tasks%rowtype;
begin
  select c.business_id, c.display_name into v_biz, v_name from public.crew c where c.id = v_crew;
  select * into t from public.clean_tasks where id = p_task_id and business_id = v_biz and is_active;
  if t.id is null then raise exception 'That job is not on the list any more.' using errcode = 'P0001'; end if;
  if p_status not in ('done','problem') then raise exception 'Unknown status' using errcode = 'P0001'; end if;
  if p_status = 'problem' and coalesce(btrim(p_note), '') = '' then
    raise exception 'Say what the problem is.' using errcode = 'P0001';
  end if;
  v_d := public.biz_today(v_biz);
  if not public.clean_task_showing(t.frequency, t.weekdays, t.due_weekday, t.due_day, v_d) then
    raise exception 'That job is not due today.' using errcode = 'P0001';
  end if;
  insert into public.clean_checks (business_id, task_id, period_key, done_on, status, note, crew_id, done_name)
  values (v_biz, t.id, public.clean_period_start(t.frequency, v_d), v_d, p_status,
          nullif(btrim(p_note), ''), v_crew, v_name)
  on conflict (task_id, period_key) do update
    set status = excluded.status, note = excluded.note, crew_id = excluded.crew_id,
        done_by_user = null, done_name = excluded.done_name, done_on = excluded.done_on,
        done_at = now(), resolved_at = null, resolved_name = null, resolved_note = null;
  return jsonb_build_object('ok', true);
end $$;

-- Undo. Only your own tick, and only while it is still the same day.
create or replace function public.crew_uncheck(p_token text, p_task_id uuid)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare v_crew uuid := public.crew_from_token(p_token); v_biz uuid; v_n int;
begin
  select business_id into v_biz from public.crew where id = v_crew;
  delete from public.clean_checks
   where task_id = p_task_id and business_id = v_biz and crew_id = v_crew
     and done_on = public.biz_today(v_biz);
  get diagnostics v_n = row_count;
  if v_n = 0 then raise exception 'Only the person who ticked it can undo it, on the same day.' using errcode = 'P0001'; end if;
  return jsonb_build_object('ok', true);
end $$;

/* ── office ─────────────────────────────────────────────────────────────── */

create or replace function public._office_name()
returns text language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(a.full_name, u.email) from public.admins a join auth.users u on u.id = a.user_id
   where a.user_id = auth.uid() limit 1;
$$;
revoke execute on function public._office_name() from anon, authenticated, public;

create or replace function public.clean_board(p_business_slug text, p_date date default null)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare v_biz uuid; v_d date;
begin
  select id into v_biz from public.businesses where slug = p_business_slug and is_active;
  if v_biz is null or not public.is_staff(v_biz) then raise exception 'Not allowed.' using errcode = '42501'; end if;
  v_d := coalesce(p_date, public.biz_today(v_biz));
  return jsonb_build_object('date', v_d, 'today', public.biz_today(v_biz),
    'areas', public._clean_day(v_biz, v_d, null),
    'problems', (select coalesce(jsonb_agg(jsonb_build_object(
        'id', k.id, 'task', t.title, 'area', a.name, 'equipment', e.name, 'note', k.note,
        'done_on', k.done_on, 'done_name', k.done_name) order by k.done_at desc), '[]'::jsonb)
       from public.clean_checks k join public.clean_tasks t on t.id = k.task_id
       join public.clean_areas a on a.id = t.area_id left join public.equipment e on e.id = t.equipment_id
      where k.business_id = v_biz and k.status = 'problem' and k.resolved_at is null));
end $$;

-- The office records a job done: a provider's service visit, or a staff job
-- somebody forgot to tick. p_done_on is the day it was actually done.
create or replace function public.clean_office_check(
  p_task_id uuid, p_done_on date, p_status text default 'done', p_note text default null
) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare t public.clean_tasks%rowtype;
begin
  select * into t from public.clean_tasks where id = p_task_id;
  if t.id is null or not public.is_staff(t.business_id) then raise exception 'Not allowed.' using errcode = '42501'; end if;
  if p_status not in ('done','problem') then raise exception 'Unknown status' using errcode = 'P0001'; end if;
  if p_done_on > public.biz_today(t.business_id) then raise exception 'That day has not happened yet.' using errcode = 'P0001'; end if;
  insert into public.clean_checks (business_id, task_id, period_key, done_on, status, note, done_by_user, done_name)
  values (t.business_id, t.id, public.clean_period_start(t.frequency, p_done_on), p_done_on, p_status,
          nullif(btrim(p_note), ''), auth.uid(), public._office_name())
  on conflict (task_id, period_key) do update
    set status = excluded.status, note = excluded.note, done_on = excluded.done_on,
        crew_id = null, done_by_user = excluded.done_by_user, done_name = excluded.done_name,
        done_at = now(), resolved_at = null, resolved_name = null, resolved_note = null;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.clean_office_uncheck(p_check_id uuid)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare v_biz uuid;
begin
  select business_id into v_biz from public.clean_checks where id = p_check_id;
  if v_biz is null or not public.is_staff(v_biz) then raise exception 'Not allowed.' using errcode = '42501'; end if;
  delete from public.clean_checks where id = p_check_id;
end $$;

create or replace function public.clean_resolve(p_check_id uuid, p_note text default null)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare v_biz uuid;
begin
  select business_id into v_biz from public.clean_checks where id = p_check_id;
  if v_biz is null or not public.is_staff(v_biz) then raise exception 'Not allowed.' using errcode = '42501'; end if;
  update public.clean_checks set resolved_at = now(), resolved_name = public._office_name(),
         resolved_note = nullif(btrim(p_note), '') where id = p_check_id;
end $$;

-- Set or clear one roster slot. p_crew_id null clears it.
create or replace function public.clean_roster_set(
  p_area_id uuid, p_task_id uuid, p_period text, p_period_start date, p_crew_id uuid
) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare v_biz uuid; v_start date;
begin
  select business_id into v_biz from public.clean_areas where id = p_area_id;
  if v_biz is null or not public.is_staff(v_biz) then raise exception 'Not allowed.' using errcode = '42501'; end if;
  if p_period not in ('week','month') then raise exception 'Unknown period' using errcode = 'P0001'; end if;
  v_start := public.clean_period_start(case p_period when 'week' then 'weekly' else 'monthly' end, p_period_start);
  delete from public.clean_roster
   where business_id = v_biz and area_id = p_area_id and task_id is not distinct from p_task_id
     and period = p_period and period_start = v_start;
  if p_crew_id is not null then
    if not exists (select 1 from public.crew where id = p_crew_id and business_id = v_biz and is_active) then
      raise exception 'Unknown person' using errcode = 'P0001';
    end if;
    insert into public.clean_roster (business_id, area_id, task_id, period, period_start, crew_id, updated_by)
    values (v_biz, p_area_id, p_task_id, p_period, v_start, p_crew_id, public._office_name());
  end if;
end $$;

-- Equipment and its maintenance jobs, with when each was last done and
-- whether this period's is done. Feeds the Equipment tab and the printout for
-- service providers.
create or replace function public.clean_maintenance(p_business_slug text)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare v_biz uuid; v_d date;
begin
  select id into v_biz from public.businesses where slug = p_business_slug and is_active;
  if v_biz is null or not public.is_staff(v_biz) then raise exception 'Not allowed.' using errcode = '42501'; end if;
  v_d := public.biz_today(v_biz);
  return (select coalesce(jsonb_agg(jsonb_build_object(
      'id', e.id, 'name', e.name, 'make', e.make, 'model', e.model, 'serial_no', e.serial_no,
      'location', e.location, 'installed_on', e.installed_on, 'area_id', e.area_id, 'area', a.name,
      'provider_name', e.provider_name, 'provider_contact', e.provider_contact,
      'provider_phone', e.provider_phone, 'provider_email', e.provider_email, 'notes', e.notes,
      'tasks', (select coalesce(jsonb_agg(jsonb_build_object(
          'id', t.id, 'title', t.title, 'detail', t.detail, 'frequency', t.frequency,
          'done_by', t.done_by,
          'period_start', public.clean_period_start(t.frequency, v_d),
          'this_period', (select jsonb_build_object('id', k.id, 'status', k.status, 'done_on', k.done_on,
                                   'done_name', k.done_name, 'note', k.note)
                            from public.clean_checks k
                           where k.task_id = t.id and k.period_key = public.clean_period_start(t.frequency, v_d)),
          'last', (select jsonb_build_object('done_on', k.done_on, 'done_name', k.done_name,
                             'status', k.status, 'note', k.note)
                     from public.clean_checks k where k.task_id = t.id order by k.done_on desc, k.done_at desc limit 1),
          'history', (select coalesce(jsonb_agg(h order by h.done_on desc), '[]'::jsonb) from (
                        select k.done_on, k.status, k.note, k.done_name from public.clean_checks k
                         where k.task_id = t.id order by k.done_on desc limit 8) h)
        ) order by t.done_by desc, case t.frequency when 'daily' then 1 when 'weekly' then 2
                    when 'monthly' then 3 when 'quarterly' then 4 when 'half_yearly' then 5 else 6 end, t.seq), '[]'::jsonb)
        from public.clean_tasks t where t.equipment_id = e.id and t.is_active)
    ) order by a.seq nulls last, e.seq, e.name), '[]'::jsonb)
    from public.equipment e left join public.clean_areas a on a.id = e.area_id
   where e.business_id = v_biz and e.is_active);
end $$;

/* ── office: plant staff and PINs ───────────────────────────────────────── */

create or replace function public.admin_crew_list(p_business_slug text)
returns table(id uuid, display_name text, phone text, is_active boolean, has_pin boolean,
              locked_until timestamptz, last_seen timestamptz, sort_order int)
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare v_biz uuid;
begin
  select b.id into v_biz from public.businesses b where b.slug = p_business_slug;
  if v_biz is null or not public.is_staff(v_biz) then raise exception 'Not allowed.' using errcode = '42501'; end if;
  return query
    select c.id, c.display_name, c.phone, c.is_active, c.pin_hash is not null, c.locked_until,
           (select max(s.last_seen_at) from public.crew_sessions s where s.crew_id = c.id), c.sort_order
      from public.crew c where c.business_id = v_biz
     order by c.is_active desc, c.sort_order, c.display_name;
end $$;

create or replace function public.admin_create_crew(
  p_business_slug text, p_display_name text, p_phone text default null, p_pin text default null
) returns uuid language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare v_biz uuid; v_id uuid; v_pin text := nullif(btrim(coalesce(p_pin, '')), '');
begin
  select id into v_biz from public.businesses where slug = p_business_slug;
  if v_biz is null or not public.is_admin(v_biz) then raise exception 'Only owners and admins can add staff.' using errcode = '42501'; end if;
  if coalesce(btrim(p_display_name), '') = '' then raise exception 'They need a name.' using errcode = 'P0001'; end if;
  if v_pin is not null and v_pin !~ '^[0-9]{4}$' then raise exception 'A PIN must be exactly four digits.' using errcode = 'P0001'; end if;
  insert into public.crew (business_id, display_name, phone, pin_hash, sort_order)
  values (v_biz, btrim(p_display_name), nullif(btrim(coalesce(p_phone, '')), ''),
          case when v_pin is null then null else crypt(v_pin, gen_salt('bf', 10)) end,
          coalesce((select max(sort_order) + 10 from public.crew where business_id = v_biz), 10))
  returning id into v_id;
  return v_id;
end $$;

create or replace function public.admin_set_crew_pin(p_crew_id uuid, p_pin text)
returns void language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare v_biz uuid;
begin
  select business_id into v_biz from public.crew where id = p_crew_id;
  if v_biz is null or not public.is_admin(v_biz) then raise exception 'Only owners and admins can set PINs.' using errcode = '42501'; end if;
  if p_pin !~ '^[0-9]{4}$' then raise exception 'A PIN must be exactly four digits.' using errcode = 'P0001'; end if;
  update public.crew set pin_hash = crypt(p_pin, gen_salt('bf', 10)), locked_until = null where id = p_crew_id;
  delete from public.crew_login_attempts where crew_id = p_crew_id and not succeeded;
  update public.crew_sessions set revoked_at = now() where crew_id = p_crew_id and revoked_at is null;
end $$;

create or replace function public.admin_update_crew(
  p_crew_id uuid, p_display_name text, p_phone text, p_is_active boolean
) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare v_biz uuid;
begin
  select business_id into v_biz from public.crew where id = p_crew_id;
  if v_biz is null or not public.is_admin(v_biz) then raise exception 'Only owners and admins can change staff.' using errcode = '42501'; end if;
  if coalesce(btrim(p_display_name), '') = '' then raise exception 'They need a name.' using errcode = 'P0001'; end if;
  update public.crew set display_name = btrim(p_display_name),
         phone = nullif(btrim(coalesce(p_phone, '')), ''), is_active = p_is_active,
         locked_until = case when p_is_active then locked_until else null end
   where id = p_crew_id;
  if not p_is_active then
    update public.crew_sessions set revoked_at = now() where crew_id = p_crew_id and revoked_at is null;
  end if;
end $$;

/* ── grants ─────────────────────────────────────────────────────────────── */

revoke execute on function
  public.crew_picker(text), public.crew_login(text, uuid, text, text), public.crew_logout(text),
  public.crew_today(text, boolean), public.crew_check(text, uuid, text, text),
  public.crew_uncheck(text, uuid),
  public.clean_board(text, date), public.clean_office_check(uuid, date, text, text),
  public.clean_office_uncheck(uuid), public.clean_resolve(uuid, text),
  public.clean_roster_set(uuid, uuid, text, date, uuid), public.clean_maintenance(text),
  public.admin_crew_list(text), public.admin_create_crew(text, text, text, text),
  public.admin_set_crew_pin(uuid, text), public.admin_update_crew(uuid, text, text, boolean)
  from anon, public;

grant execute on function
  public.crew_picker(text), public.crew_login(text, uuid, text, text), public.crew_logout(text),
  public.crew_today(text, boolean), public.crew_check(text, uuid, text, text),
  public.crew_uncheck(text, uuid)
  to anon, authenticated;

grant execute on function
  public.clean_board(text, date), public.clean_office_check(uuid, date, text, text),
  public.clean_office_uncheck(uuid), public.clean_resolve(uuid, text),
  public.clean_roster_set(uuid, uuid, text, date, uuid), public.clean_maintenance(text),
  public.admin_crew_list(text), public.admin_create_crew(text, text, text, text),
  public.admin_set_crew_pin(uuid, text), public.admin_update_crew(uuid, text, text, boolean)
  to authenticated;
