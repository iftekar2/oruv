-- ============================================================================
-- ORUV: turn the old app's focus schedules into the redesign's shields
-- Applies on top of 20261216000100_redesign_shields.sql. Safe to re-run.
--
-- Nothing is converted when this runs. The new app calls
-- import_legacy_schedules() the first time a user opens it, so each user's
-- schedules are converted as they were at that moment (they may keep editing
-- them in the old app until they update). It runs once per user: a profile
-- flag stops it from bringing back shields the user later deletes.
--
-- focus_schedules is left as it is, so the old app keeps working for anyone
-- who hasn't updated yet.
--
-- Which apps the old schedules blocked can't be copied here: the old app kept
-- one Screen Time selection on the phone for all of them (focus_schedules'
-- selected_app_ids are placeholder names, not real picks). The new app copies
-- that selection into the converted shields on the phone; until then the
-- counts come from the profile.
-- ============================================================================

-- 1. Where each converted shield came from, and who's been converted --------
alter table public.shields add column if not exists legacy_schedule_id text;
create unique index if not exists shields_one_per_legacy_schedule
  on public.shields(user_id, legacy_schedule_id) where legacy_schedule_id is not null;

alter table public.profiles add column if not exists legacy_imported_at timestamptz;

-- 2. "9:00 AM" -> 540. Null if it can't be read. ------------------------------
create or replace function public.legacy_minutes(t text)
returns integer
language plpgsql
immutable
as $$
declare
  m text[];
  h integer;
  mi integer;
begin
  -- Any kind of space (the old app's times may use a narrow no-break space).
  m := regexp_match(upper(coalesce(t, '')), '^\s*(\d{1,2}):(\d{2})[\s  ]*(AM|PM)?\s*$');
  if m is null then return null; end if;
  h := m[1]::integer;
  mi := m[2]::integer;
  if mi > 59 then return null; end if;
  if m[3] is null then
    if h > 23 then return null; end if;
  else
    if h < 1 or h > 12 then return null; end if;
    h := h % 12 + case when m[3] = 'PM' then 12 else 0 end;
  end if;
  return h * 60 + mi;
end;
$$;

-- 3. The conversion, for the signed-in user ----------------------------------
-- Returns how many shields it made (0 when already done or nothing to do).
create or replace function public.import_legacy_schedules()
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  uid uuid := auth.uid();
  -- shieldPalette in lib/redesign/state.dart, without the Quick shield's blue.
  palette bigint[] := array[
    4293675161, -- 0xFFEC4899 pink
    4279150057, -- 0xFF0EA5E9 sky
    4291463684, -- 0xFFCA8A04 gold
    4292943176, -- 0xFFE11D48 rose
    4278751666, -- 0xFF0891B2 cyan
    4290782931, -- 0xFFC026D3 fuchsia
    4284850957, -- 0xFF65A30D lime
    4288766471, -- 0xFFA16207 brown
    4282865001  -- 0xFF475569 slate
  ];
  p record;
  s record;
  used bigint[];
  c bigint;
  i integer;
  made integer := 0;
  next_sort integer;
  start_m integer;
  end_m integer;
  day_list smallint[];
begin
  if uid is null then return 0; end if;

  select legacy_imported_at, selected_apps_count, selected_categories_count, selected_domains_count
    into p from public.profiles where id = uid for update;
  if not found or p.legacy_imported_at is not null then return 0; end if;

  select coalesce(array_agg(color), '{}') into used from public.shields where user_id = uid;
  select coalesce(max(sort_order), 0) into next_sort from public.shields where user_id = uid;

  for s in
    select * from public.focus_schedules where user_id = uid order by created_at, id
  loop
    if exists (select 1 from public.shields where user_id = uid and legacy_schedule_id = s.id) then
      continue;
    end if;

    start_m := public.legacy_minutes(s.start_time);
    end_m := public.legacy_minutes(s.end_time);
    if start_m is null or end_m is null then
      raise notice 'skipped schedule % for %: unreadable time % - %', s.id, uid, s.start_time, s.end_time;
      continue;
    end if;

    -- Old day keys: M T W T2 F S S2 (Monday first) -> ISO 1..7.
    select coalesce(array_agg(distinct d order by d), '{}') into day_list
    from (
      select case k
        when 'M' then 1 when 'T' then 2 when 'W' then 3 when 'T2' then 4
        when 'F' then 5 when 'S' then 6 when 'S2' then 7
      end::smallint as d
      from unnest(s.active_days) as k
    ) x
    where d is not null;

    -- A colour this user doesn't have yet. Past the palette, nudge the
    -- lowest byte so each stays unique (it looks the same).
    c := null;
    for i in 1 .. array_length(palette, 1) loop
      if not palette[i] = any(used) then c := palette[i]; exit; end if;
    end loop;
    if c is null then
      i := 1;
      loop
        c := palette[(i - 1) % array_length(palette, 1) + 1] + ((i - 1) / array_length(palette, 1)) + 1;
        exit when not c = any(used);
        i := i + 1;
      end loop;
    end if;
    used := used || c;
    next_sort := next_sort + 1;

    insert into public.shields (
      user_id, kind, name, color, start_minute, end_minute, days, enabled, strict,
      app_count, category_count, web_domain_count, sort_order, legacy_schedule_id
    ) values (
      uid,
      'scheduled',
      left(coalesce(nullif(btrim(s.title), ''), 'Focus time'), 40),
      c,
      start_m,
      end_m,
      -- A schedule with no days never ran: keep it, but switched off.
      case when cardinality(day_list) = 0 then '{1,2,3,4,5,6,7}' else day_list end,
      s.is_active and cardinality(day_list) > 0,
      s.enforcement_mode ilike 'strict%',
      coalesce(p.selected_apps_count, 0),
      coalesce(p.selected_categories_count, 0),
      coalesce(p.selected_domains_count, 0),
      next_sort,
      s.id
    );
    made := made + 1;
  end loop;

  update public.profiles set legacy_imported_at = now() where id = uid;
  return made;
end;
$$;

revoke all on function public.import_legacy_schedules() from public;
grant execute on function public.import_legacy_schedules() to authenticated;
