-- ============================================================================
-- ORUV REDESIGN: shields, sessions, urges, challenges, settings
-- Applies on top of 20261216000000_base_schema.sql. Safe to re-run.
--
-- Which apps a shield blocks is NOT stored here: Apple's FamilyActivitySelection
-- tokens only work on the device that made them, so they live in the app group
-- on the phone. The database keeps counts so the UI and analytics have them.
-- ============================================================================

-- 1. PROFILE: daily goal, onboarding answers and settings ---------------------
alter table public.profiles add column if not exists daily_goal_minutes integer not null default 150;
alter table public.profiles add column if not exists screen_time_range text;
alter table public.profiles add column if not exists main_focus text;
alter table public.profiles add column if not exists late_night_scrolling text;
alter table public.profiles add column if not exists onboarding_completed_at timestamptz;

alter table public.profiles add column if not exists default_strict boolean not null default true;
alter table public.profiles add column if not exists break_minutes integer not null default 5;
alter table public.profiles add column if not exists allow_one_minute boolean not null default true;
alter table public.profiles add column if not exists notify_before_start boolean not null default true;
alter table public.profiles add column if not exists notify_on_end boolean not null default true;
alter table public.profiles add column if not exists daily_summary boolean not null default false;
alter table public.profiles add column if not exists haptics boolean not null default true;
alter table public.profiles add column if not exists time_zone text;

do $$ begin
  alter table public.profiles add constraint profiles_daily_goal_range
    check (daily_goal_minutes between 30 and 480);
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.profiles add constraint profiles_break_minutes_valid
    check (break_minutes in (2, 5, 10, 15));
exception when duplicate_object then null; end $$;


-- 2. SHIELDS ------------------------------------------------------------------
-- kind = 'quick' (started by hand from home, one per user) or 'scheduled'.
-- Times are minutes from local midnight; end < start means it runs overnight.
-- days are ISO weekdays, 1 = Monday ... 7 = Sunday.
create table if not exists public.shields (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null default 'scheduled' check (kind in ('quick', 'scheduled')),
  name text not null check (char_length(name) between 1 and 40),
  color bigint not null, -- ARGB, e.g. 4279399403 = 0xFF1273EB
  pose text not null default 'idle',
  face text not null default 'happy',
  start_minute integer check (start_minute between 0 and 1439),
  end_minute integer check (end_minute between 0 and 1439),
  days smallint[] not null default '{1,2,3,4,5,6,7}',
  enabled boolean not null default true,
  strict boolean not null default true,
  app_count integer not null default 0,
  category_count integer not null default 0,
  web_domain_count integer not null default 0,
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint shields_schedule_complete check (
    kind = 'quick' or (start_minute is not null and end_minute is not null)
  )
);

create unique index if not exists shields_one_quick_per_user
  on public.shields(user_id) where kind = 'quick';
create unique index if not exists shields_unique_color_per_user
  on public.shields(user_id, color);
create index if not exists idx_shields_user on public.shields(user_id, sort_order);


-- 3. SHIELD SESSIONS: each stretch of blocked time -----------------------------
create table if not exists public.shield_sessions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  shield_id uuid references public.shields(id) on delete set null,
  source text not null default 'manual' check (source in ('manual', 'schedule', 'onboarding')),
  strict boolean not null default true,
  planned_minutes integer not null check (planned_minutes between 1 and 1440),
  started_at timestamptz not null default now(),
  ended_at timestamptz,
  protected_minutes integer not null default 0,
  break_count integer not null default 0,
  break_minutes integer not null default 0,
  status text not null default 'running' check (status in ('running', 'completed', 'ended_early')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_shield_sessions_user_started
  on public.shield_sessions(user_id, started_at desc);
create unique index if not exists shield_sessions_one_running_per_user
  on public.shield_sessions(user_id) where status = 'running';


-- 4. URGES: each time a blocked app was tried ---------------------------------
-- Recorded by the Shield extension on the phone and uploaded by the app.
create table if not exists public.urges (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  session_id uuid references public.shield_sessions(id) on delete set null,
  shield_id uuid references public.shields(id) on delete set null,
  occurred_at timestamptz not null default now(),
  outcome text not null default 'blocked' check (outcome in ('blocked', 'opened_one_minute')),
  app_label text,
  device_event_id text,
  created_at timestamptz not null default now()
);

create index if not exists idx_urges_user_time on public.urges(user_id, occurred_at desc);
alter table public.urges add column if not exists app_token text;

-- Lets the app re-upload a batch from the phone without double counting.
-- A plain (not partial) unique index, so the client can upsert on it;
-- rows without a device_event_id never collide because NULLs are distinct.
drop index if exists public.urges_device_event_unique;
create unique index if not exists urges_device_event_key
  on public.urges(user_id, device_event_id);


-- 5. CHALLENGES ---------------------------------------------------------------
-- challenge_id names a challenge defined in the app ('mornings', 'detox', ...).
create table if not exists public.challenge_runs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  challenge_id text not null,
  started_on date not null default current_date,
  status text not null default 'active' check (status in ('active', 'quit', 'finished')),
  ended_at timestamptz,
  created_at timestamptz not null default now()
);

create unique index if not exists challenge_runs_one_active
  on public.challenge_runs(user_id, challenge_id) where status = 'active';

create table if not exists public.challenge_days (
  run_id uuid not null references public.challenge_runs(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  day_number smallint not null check (day_number between 1 and 10),
  day_date date not null,
  done boolean not null,
  created_at timestamptz not null default now(),
  primary key (run_id, day_number)
);


-- 6. ROW LEVEL SECURITY: everyone sees and changes only their own rows --------
do $$
declare t text;
begin
  foreach t in array array['shields', 'shield_sessions', 'urges', 'challenge_runs', 'challenge_days'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists "Own rows: select" on public.%I', t);
    execute format('create policy "Own rows: select" on public.%I for select using (auth.uid() = user_id)', t);
    execute format('drop policy if exists "Own rows: insert" on public.%I', t);
    execute format('create policy "Own rows: insert" on public.%I for insert with check (auth.uid() = user_id)', t);
    execute format('drop policy if exists "Own rows: update" on public.%I', t);
    execute format('create policy "Own rows: update" on public.%I for update using (auth.uid() = user_id) with check (auth.uid() = user_id)', t);
    execute format('drop policy if exists "Own rows: delete" on public.%I', t);
    execute format('create policy "Own rows: delete" on public.%I for delete using (auth.uid() = user_id)', t);
  end loop;
end $$;


-- 7. updated_at bookkeeping ---------------------------------------------------
create or replace function public.touch_updated_at()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

do $$
declare t text;
begin
  foreach t in array array['profiles', 'shields', 'shield_sessions'] loop
    execute format('drop trigger if exists touch_updated_at on public.%I', t);
    execute format('create trigger touch_updated_at before update on public.%I
                    for each row execute function public.touch_updated_at()', t);
  end loop;
end $$;


-- 8. Every new account starts with a Quick shield -----------------------------
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
begin
  insert into public.profiles (id, full_name, email, avatar_url)
  values (
    new.id,
    coalesce(new.raw_user_meta_data->>'full_name', new.raw_user_meta_data->>'name', ''),
    new.email,
    new.raw_user_meta_data->>'avatar_url'
  )
  on conflict (id) do nothing;

  insert into public.shields (user_id, kind, name, color, sort_order)
  values (new.id, 'quick', 'Quick shield', 4279399403, 0)  -- 0xFF1273EB, the first palette blue
  on conflict do nothing;

  return new;
end;
$$;

revoke all on function public.handle_new_user() from public;

-- Back-fill a Quick shield for accounts made before this migration.
insert into public.shields (user_id, kind, name, color, sort_order)
select u.id, 'quick', 'Quick shield', 4279399403, 0
from auth.users u
where not exists (select 1 from public.shields s where s.user_id = u.id and s.kind = 'quick')
on conflict do nothing;


-- 9. STREAK: consecutive days (ending today or yesterday) that hit the goal ---
-- p_offset_minutes is the phone's UTC offset (e.g. -300 for UTC-5), so days
-- split at the user's local midnight.
drop function if exists public.current_streak(text);
create or replace function public.current_streak(p_offset_minutes integer default 0)
returns integer
language sql
stable
security invoker
set search_path = public, pg_temp
as $$
  with goal as (
    select daily_goal_minutes as g from public.profiles where id = auth.uid()
  ),
  days as (
    select ((started_at at time zone 'UTC') + make_interval(mins => p_offset_minutes))::date as d,
           sum(protected_minutes) as m
    from public.shield_sessions
    where user_id = auth.uid()
    group by 1
  ),
  hit as (
    select d from days, goal where m >= goal.g
  ),
  numbered as (
    select d, d - (row_number() over (order by d))::int as grp from hit
  ),
  runs as (
    select max(d) as last_day, count(*)::int as len from numbered group by grp
  )
  select coalesce((
    select len from runs
    where last_day >= ((now() at time zone 'UTC') + make_interval(mins => p_offset_minutes))::date - 1
    order by last_day desc limit 1
  ), 0);
$$;

grant execute on function public.current_streak(integer) to authenticated;
