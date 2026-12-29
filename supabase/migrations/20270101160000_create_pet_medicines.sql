-- The health of the animals, third part (docs/spec/animali.md 4,
-- docs/spec/schema.md 3): the medicines with their times, the doses given,
-- what the hub counts and the notice at the time of a dose. Every active
-- member of the household reads and changes them all, as for pets.

create table public.pet_medicines (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null default public.current_household_id(),
  pet_id uuid not null,
  condition_id uuid,
  name text not null
    constraint pet_medicines_name_length
    check (char_length(btrim(name)) between 1 and 60),
  -- Free text, as the vet wrote it: the app never computes a dose.
  dose text
    constraint pet_medicines_dose_length
    check (char_length(btrim(dose)) between 1 and 60),
  -- The times of a day with doses, in order.
  times time[] not null
    constraint pet_medicines_times
    check (
      array_ndims(times) = 1
      and cardinality(times) between 1 and 4
      and array_position(times, null) is null
      and (cardinality(times) < 2 or times[1] < times[2])
      and (cardinality(times) < 3 or times[2] < times[3])
      and (cardinality(times) < 4 or times[3] < times[4])
    ),
  repeat_every int not null default 1,
  repeat_unit text not null default 'day'
    constraint pet_medicines_repeat_unit
    check (repeat_unit in ('day', 'week', 'month')),
  -- The first day; the repetition counts from it.
  start_date date not null
    constraint pet_medicines_start_date
    check (start_date between date '1950-01-01' and date '2199-12-31'),
  -- The last day; null without one.
  end_date date
    constraint pet_medicines_end_date
    check (isfinite(end_date) and end_date >= start_date),
  -- Only in some months of every year, also across its end (11 to 2).
  from_month int
    constraint pet_medicines_from_month check (from_month between 1 and 12),
  to_month int
    constraint pet_medicines_to_month check (to_month between 1 and 12),
  suspended boolean not null default false,
  -- Whether the time of a dose is told to the members.
  notify boolean not null default true,
  note text
    constraint pet_medicines_note_length
    check (char_length(btrim(note)) between 1 and 500),
  -- Since when the doses are expected: a change of the times, the end of a
  -- suspension or a new period after the last day starts again, so the days before never look forgotten. Only
  -- the trigger below writes it.
  expected_since timestamptz not null default now(),
  created_by uuid default auth.uid()
    references public.profiles (id) on delete set null,
  deleted_at timestamptz,
  version int not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint pet_medicines_repeat
    check (repeat_every between 1 and case repeat_unit when 'day' then 365 when 'week' then 52 else 12 end),
  -- More times only every day.
  constraint pet_medicines_times_every_day
    check (cardinality(times) = 1 or (repeat_every = 1 and repeat_unit = 'day')),
  constraint pet_medicines_season
    check (
      (from_month is null) = (to_month is null)
      and (from_month is null or end_date is null)
    ),
  constraint pet_medicines_id_household_id_key unique (id, household_id),
  constraint pet_medicines_pet_id_fkey
    foreign key (pet_id, household_id)
    references public.pets (id, household_id) on delete cascade,
  constraint pet_medicines_condition_id_fkey
    foreign key (condition_id, pet_id)
    references public.pet_conditions (id, pet_id) on delete set null (condition_id)
);

comment on table public.pet_medicines is
  'The medicines of an animal: dose as text, times, repetition and period; '
  'deleted_at for a logical delete.';

create index pet_medicines_pet_id on public.pet_medicines (pet_id);
create index pet_medicines_condition_id on public.pet_medicines (condition_id);
create index pet_medicines_active on public.pet_medicines (household_id)
  where deleted_at is null and not suspended;

create trigger pet_medicines_touch_row
  before update on public.pet_medicines
  for each row execute function public.touch_row();

create function public.pet_medicine_expected_since()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if (new.times, new.repeat_every, new.repeat_unit, new.start_date,
      new.from_month, new.to_month)
    is distinct from
     (old.times, old.repeat_every, old.repeat_unit, old.start_date,
      old.from_month, old.to_month)
    or (old.suspended and not new.suspended)
    -- Another last day only when the old one has passed.
    or (old.end_date < current_date and new.end_date is distinct from old.end_date)
  then
    new.expected_since := now();
  end if;
  return new;
end;
$$;

revoke all on function public.pet_medicine_expected_since() from public, anon, authenticated;

create trigger pet_medicines_expected_since
  before update on public.pet_medicines
  for each row execute function public.pet_medicine_expected_since();

-- The doses given: one row for each, told apart by day and time. Undoing one
-- deletes it logically, and it can be given again.
create table public.pet_doses (
  id uuid primary key,
  household_id uuid not null,
  medicine_id uuid not null,
  dose_date date not null,
  dose_time time not null,
  given_at timestamptz not null default now(),
  -- Who gave it.
  created_by uuid default auth.uid()
    references public.profiles (id) on delete set null,
  deleted_at timestamptz,
  version int not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint pet_doses_medicine_id_fkey
    foreign key (medicine_id, household_id)
    references public.pet_medicines (id, household_id) on delete cascade
);

comment on table public.pet_doses is
  'The doses of the medicines given, with who gave them; deleted_at when undone.';

create unique index pet_doses_once
  on public.pet_doses (medicine_id, dose_date, dose_time)
  where deleted_at is null;
create index pet_doses_medicine_id on public.pet_doses (medicine_id, household_id);

create trigger pet_doses_touch_row
  before update on public.pet_doses
  for each row execute function public.touch_row();

-- Permissions: as for the reminders. A dose is written only by
-- give_pet_dose(); the app can only undo it.
alter table public.pet_medicines enable row level security;
alter table public.pet_doses enable row level security;

revoke all on table public.pet_medicines from anon, authenticated;
revoke all on table public.pet_doses from anon, authenticated;

grant select on table public.pet_medicines to authenticated;
grant insert (
  id, pet_id, condition_id, name, dose, times, repeat_every, repeat_unit,
  start_date, end_date, from_month, to_month, notify, note
) on table public.pet_medicines to authenticated;
grant update (
  condition_id, name, dose, times, repeat_every, repeat_unit, start_date,
  end_date, from_month, to_month, suspended, notify, note, deleted_at
) on table public.pet_medicines to authenticated;

grant select on table public.pet_doses to authenticated;
grant update (deleted_at) on table public.pet_doses to authenticated;

create policy pet_medicines_select_household on public.pet_medicines
  for select to authenticated
  using (household_id = (select public.current_household_id()));

-- Not for a deleted animal.
create policy pet_medicines_insert_household on public.pet_medicines
  for insert to authenticated
  with check (
    household_id = (select public.current_household_id())
    and exists (
      select 1 from public.pets p
      where p.id = pet_id and p.deleted_at is null
    )
  );

create policy pet_medicines_update_household on public.pet_medicines
  for update to authenticated
  using (household_id = (select public.current_household_id()))
  with check (household_id = (select public.current_household_id()));

create policy pet_doses_select_household on public.pet_doses
  for select to authenticated
  using (household_id = (select public.current_household_id()));

create policy pet_doses_update_household on public.pet_doses
  for update to authenticated
  using (household_id = (select public.current_household_id()))
  with check (household_id = (select public.current_household_id()));

-- Whether a medicine is given on a day, whatever its suspension: inside its
-- period, in its months, and at its repetition from the first day. Every
-- month: the same day of the first one, the last in a shorter month.
create function public.pet_medicine_on(medicine public.pet_medicines, day date)
returns boolean
language sql
immutable
security invoker
set search_path = ''
as $$
  select day >= medicine.start_date
    and (medicine.end_date is null or day <= medicine.end_date)
    and case
      when medicine.from_month is null then true
      when medicine.from_month <= medicine.to_month
        then extract(month from day) between medicine.from_month and medicine.to_month
      else extract(month from day) >= medicine.from_month
        or extract(month from day) <= medicine.to_month
    end
    and case medicine.repeat_unit
      when 'day' then (day - medicine.start_date) % medicine.repeat_every = 0
      when 'week' then (day - medicine.start_date) % (7 * medicine.repeat_every) = 0
      else m.months % medicine.repeat_every = 0
        and (medicine.start_date + make_interval(months => m.months))::date = day
    end
  from (
    select (extract(year from day)::int - extract(year from medicine.start_date)::int) * 12
      + extract(month from day)::int - extract(month from medicine.start_date)::int as months
  ) m;
$$;

comment on function public.pet_medicine_on(public.pet_medicines, date) is
  'Whether a medicine is given on a day: its period, its months and its repetition.';

revoke all on function public.pet_medicine_on(public.pet_medicines, date) from public, anon;
grant execute on function public.pet_medicine_on(public.pet_medicines, date) to authenticated;

-- A repetition may never fall in the months chosen, such as every year from
-- a day of December, only from April to October: refused, or it would look
-- like a medicine with nothing to give. Error: medicine_never_given.
create function public.pet_medicine_check_days()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.from_month is not null and not exists (
    select 1
    from generate_series(
      new.start_date::timestamp, new.start_date + interval '5 years', interval '1 day'
    ) as d (day)
    where public.pet_medicine_on(new, d.day::date)
  ) then
    raise exception 'medicine_never_given';
  end if;
  return new;
end;
$$;

revoke all on function public.pet_medicine_check_days() from public, anon, authenticated;

create trigger pet_medicines_check_days
  before insert or update of repeat_every, repeat_unit, start_date, from_month, to_month
  on public.pet_medicines
  for each row execute function public.pet_medicine_check_days();

-- The doses between two days (400 at most), of one medicine or of all: the
-- ones expected, given or not, and the ones given that no longer are. The
-- ones of a medicine just written count from an hour before.
create function public.my_pet_doses(from_date date, to_date date, medicine uuid default null)
returns table (
  medicine_id uuid,
  dose_date date,
  dose_time time,
  dose_id uuid,
  given_at timestamptz,
  given_by text
)
language sql
stable
security invoker
set search_path = ''
as $$
  with own as (
    select m.*
    from public.pet_medicines m
    join public.pets p on p.id = m.pet_id and p.deleted_at is null
    where m.household_id = (select public.current_household_id())
      and m.deleted_at is null
      and (my_pet_doses.medicine is null or m.id = my_pet_doses.medicine)
  ),
  expected as (
    select o.id, d.day::date as day, t.dose_time
    from own o
    cross join generate_series(
      my_pet_doses.from_date::timestamp,
      least(my_pet_doses.to_date, my_pet_doses.from_date + 400)::timestamp,
      interval '1 day'
    ) as d (day)
    cross join unnest(o.times) as t (dose_time)
    where not o.suspended
      and public.pet_medicine_on(o::public.pet_medicines, d.day::date)
      and (d.day::date + t.dose_time) at time zone 'Europe/Rome'
        >= o.expected_since - interval '1 hour'
  ),
  given as (
    select g.*
    from public.pet_doses g
    join own o on o.id = g.medicine_id
    where g.deleted_at is null
      and g.dose_date between my_pet_doses.from_date and my_pet_doses.to_date
  )
  select coalesce(e.id, g.medicine_id), coalesce(e.day, g.dose_date),
    coalesce(e.dose_time, g.dose_time), g.id, g.given_at, w.display_name
  from expected e
  full join given g
    on g.medicine_id = e.id and g.dose_date = e.day and g.dose_time = e.dose_time
  left join public.profiles w on w.id = g.created_by
  order by 2, 3, 1;
$$;

comment on function public.my_pet_doses(date, date, uuid) is
  'The doses of the medicines of the household between two days, with who gave them.';

revoke all on function public.my_pet_doses(date, date, uuid) from public, anon;
grant execute on function public.my_pet_doses(date, date, uuid) to authenticated;

-- The last 14 doses of a medicine, from the latest: the ones given and the
-- ones whose time has passed. They go back from its last day when it is over.
create function public.my_pet_last_doses(medicine uuid, today date, now_time time)
returns table (
  medicine_id uuid,
  dose_date date,
  dose_time time,
  dose_id uuid,
  given_at timestamptz,
  given_by text
)
language sql
stable
security invoker
set search_path = ''
as $$
  select d.*
  from (
    select m.id,
      case when m.end_date < my_pet_last_doses.today then greatest(m.end_date, (
        select max(g.dose_date) from public.pet_doses g
        where g.medicine_id = m.id and g.deleted_at is null
      )) else my_pet_last_doses.today end as until
    from public.pet_medicines m
    where m.id = my_pet_last_doses.medicine
  ) o
  cross join lateral public.my_pet_doses(o.until - 400, o.until, o.id) d
  where d.dose_id is not null
    or d.dose_date + d.dose_time <= my_pet_last_doses.today + my_pet_last_doses.now_time
  order by d.dose_date desc, d.dose_time desc
  limit 14;
$$;

comment on function public.my_pet_last_doses(uuid, date, time) is
  'The last 14 doses of a medicine, given or forgotten, from the latest.';

revoke all on function public.my_pet_last_doses(uuid, date, time) from public, anon;
grant execute on function public.my_pet_last_doses(uuid, date, time) to authenticated;

-- The next day with a dose not given yet, from today, for the medicines not
-- suspended; no row when there is none in the next two years.
create function public.my_pet_next_doses(today date)
returns table (medicine_id uuid, next_date date)
language sql
stable
security invoker
set search_path = ''
as $$
  select m.id, n.day
  from public.pet_medicines m
  join public.pets p on p.id = m.pet_id and p.deleted_at is null
  cross join lateral (
    select d.day::date as day
    from generate_series(
      greatest(my_pet_next_doses.today, m.start_date)::timestamp,
      (greatest(my_pet_next_doses.today, m.start_date) + 731)::timestamp,
      interval '1 day'
    ) as d (day)
    where public.pet_medicine_on(m, d.day::date)
      and exists (
        select 1 from unnest(m.times) as t (dose_time)
        where (d.day::date + t.dose_time) at time zone 'Europe/Rome'
            >= m.expected_since - interval '1 hour'
          and not exists (
            select 1 from public.pet_doses g
            where g.medicine_id = m.id and g.dose_date = d.day::date
              and g.dose_time = t.dose_time and g.deleted_at is null
          )
      )
    order by d.day
    limit 1
  ) n
  where m.household_id = (select public.current_household_id())
    and m.deleted_at is null
    and not m.suspended
  order by m.id;
$$;

comment on function public.my_pet_next_doses(date) is
  'The next day of each medicine of the household with a dose to give.';

revoke all on function public.my_pet_next_doses(date) from public, anon;
grant execute on function public.my_pet_next_doses(date) to authenticated;

-- "Fatto" of a dose: once for each day and time, whoever gives it. dose_id
-- comes from the device: the same one again is unchanged. Answers {status,
-- error}. Errors: not_found, already_given (by somebody else, or by another
-- call), dose_not_expected (the medicine changed, or the day is ahead),
-- invalid_dose_id (null or of another dose).
create function public.give_pet_dose(
  dose_id uuid,
  medicine_id uuid,
  dose_date date,
  dose_time time
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_medicine public.pet_medicines%rowtype;
  v_dose public.pet_doses%rowtype;
  v_status text := 'error';
  v_error text;
begin
  <<op>>
  begin
    -- Locked: two members at the same time go one after the other.
    select m.* into v_medicine
    from public.pet_medicines m
    join public.pets p on p.id = m.pet_id and p.deleted_at is null
    where m.id = give_pet_dose.medicine_id
      and m.household_id = public.current_household_id()
      and m.deleted_at is null
    for update of m;
    if v_medicine.id is null then
      v_error := 'not_found';
      exit op;
    end if;
    select d.* into v_dose from public.pet_doses d where d.id = give_pet_dose.dose_id;
    if v_dose.id is not null
      and v_dose.deleted_at is null
      and (v_dose.medicine_id, v_dose.dose_date, v_dose.dose_time)
        = (v_medicine.id, give_pet_dose.dose_date, give_pet_dose.dose_time)
    then
      v_status := 'unchanged';
      exit op;
    end if;
    if give_pet_dose.dose_id is null or v_dose.id is not null then
      v_error := 'invalid_dose_id';
      exit op;
    end if;
    if exists (
      select 1 from public.pet_doses d
      where d.medicine_id = v_medicine.id
        and d.dose_date = give_pet_dose.dose_date
        and d.dose_time = give_pet_dose.dose_time
        and d.deleted_at is null
    ) then
      v_error := 'already_given';
      exit op;
    end if;
    if v_medicine.suspended
      or give_pet_dose.dose_date is null
      or give_pet_dose.dose_time is null
      or give_pet_dose.dose_date > current_date + 1
      or not give_pet_dose.dose_time = any (v_medicine.times)
      or not public.pet_medicine_on(v_medicine, give_pet_dose.dose_date)
    then
      v_error := 'dose_not_expected';
      exit op;
    end if;

    insert into public.pet_doses (id, household_id, medicine_id, dose_date, dose_time)
    values (
      give_pet_dose.dose_id, v_medicine.household_id, v_medicine.id,
      give_pet_dose.dose_date, give_pet_dose.dose_time
    );
    v_status := 'ok';
  end;

  return jsonb_build_object('status', v_status, 'error', v_error);
end;
$$;

comment on function public.give_pet_dose(uuid, uuid, date, time) is
  'Marks a dose of a medicine as given, once for each day and time.';

revoke all on function public.give_pet_dose(uuid, uuid, date, time) from public, anon;
grant execute on function public.give_pet_dose(uuid, uuid, date, time) to authenticated;

-- The hub counts also the doses of today whose time has passed and nobody
-- gave. now_time is the time of the device: without it (an app before the
-- medicines) only the reminders.
drop function public.my_pet_summary(date);
create function public.my_pet_summary(today date, now_time time default null)
returns table (
  pets int,
  to_do int,
  next_visit_date date,
  next_visit_time time,
  next_reminder_date date,
  next_reminder_name text
)
language sql
stable
security invoker
set search_path = ''
as $$
  with animal as (
    select p.id
    from public.pets p
    where p.household_id = (select public.current_household_id())
      and p.deleted_at is null
  ),
  open_reminder as (
    select r.*
    from public.pet_reminders r
    join animal a on a.id = r.pet_id
    where r.closed_at is null and r.deleted_at is null
  )
  select (select count(*)::int from animal),
         (select count(*)::int from open_reminder o where o.due_date <= today)
           + (
             select count(*)::int from public.my_pet_doses(today, today) d
             where d.dose_id is null and d.dose_time <= now_time
           ),
         v.due_date, v.due_time, n.due_date, n.name
  from (values (1)) as one (row)
  left join lateral (
    select o.due_date, o.due_time
    from open_reminder o
    where o.kind = 'visit' and o.due_date >= today
    order by o.due_date, o.due_time nulls last, o.id
    limit 1
  ) v on true
  left join lateral (
    select o.due_date, o.name
    from open_reminder o
    where o.due_date > today
    order by o.due_date, o.due_time nulls last, o.id
    limit 1
  ) n on true;
$$;

comment on function public.my_pet_summary(date, time) is
  'Hub: animals, reminders and doses to do, next visit and next reminder of the household.';

revoke all on function public.my_pet_summary(date, time) from public, anon;
grant execute on function public.my_pet_summary(date, time) to authenticated;

-- The notice at the time of a dose (docs/spec/notifiche.md).
alter table public.notifications drop constraint notifications_kind;
alter table public.notifications add constraint notifications_kind check (kind in (
  'new_movements', 'app_release',
  'share_added', 'share_removed', 'share_changed', 'expense_entered',
  'settlement_paid', 'settlement_received', 'settlement_changed', 'settlement_deleted',
  'settlement_cancelled',
  'initial_balance_set', 'initial_balance_changed', 'initial_balance_none',
  'consent_expiring', 'consent_expired',
  'member_joined', 'member_left', 'default_shares_changed', 'household_renamed',
  'category_renamed', 'category_archived', 'category_merged', 'category_shared',
  'tag_renamed', 'tag_archived', 'tag_merged', 'tag_shared',
  'piggy_bank_added', 'month_closed', 'spending_above', 'pet_reminders', 'pet_doses'
));

create or replace function public.notification_group(kind text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when notification_group.kind = 'new_movements' then 'movements'
    when notification_group.kind = 'app_release' then 'updates'
    when notification_group.kind = 'month_closed' then 'month'
    when notification_group.kind = 'spending_above' then 'spending'
    when notification_group.kind in ('pet_reminders', 'pet_doses') then 'pets'
    when notification_group.kind like 'share\_%'
      or notification_group.kind in ('expense_entered', 'piggy_bank_added') then 'shared'
    when notification_group.kind like 'settlement\_%' or notification_group.kind like 'initial\_balance\_%'
      then 'settlements'
    when notification_group.kind like 'consent\_%' then 'banks'
    when notification_group.kind like 'category\_%' or notification_group.kind like 'tag\_%' then 'categories'
    when notification_group.kind in (
      'member_joined', 'member_left', 'default_shares_changed', 'household_renamed'
    ) then 'household'
  end
$$;

-- Every minute: the doses whose time came in the last ten, in Italy, not
-- given yet, to every active member. One notification for all the ones of
-- the same time, once. Returns how many notifications are queued.
create function public.notify_pet_doses(moment timestamptz)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_now timestamp := notify_pet_doses.moment at time zone 'Europe/Rome';
  v_one record;
  v_queued int := 0;
begin
  for v_one in
    with due as (
      select m.household_id, m.name, m.dose, m.id,
        p.id as pet_id, p.name as pet_name, d.day::date + t.dose_time as slot
      from public.pet_medicines m
      join public.pets p on p.id = m.pet_id and p.deleted_at is null
      join public.development_features f
        on f.household_id = m.household_id and f.feature = 'pets'
      -- After midnight also the day before.
      cross join generate_series(
        date_trunc('day', v_now - interval '10 minutes'), v_now, interval '1 day'
      ) as d (day)
      cross join unnest(m.times) as t (dose_time)
      where m.deleted_at is null
        and not m.suspended
        and m.notify
        -- As instants: also in the night when the clocks change.
        and (d.day::date + t.dose_time) at time zone 'Europe/Rome'
          > notify_pet_doses.moment - interval '10 minutes'
        and (d.day::date + t.dose_time) at time zone 'Europe/Rome' <= notify_pet_doses.moment
        and (d.day::date + t.dose_time) at time zone 'Europe/Rome' >= m.expected_since
        and public.pet_medicine_on(m, d.day::date)
        and not exists (
          select 1 from public.pet_doses g
          where g.medicine_id = m.id and g.dose_date = d.day::date
            and g.dose_time = t.dose_time and g.deleted_at is null
        )
    ),
    told as (
      select d.household_id, d.slot,
        case when count(*) = 1 then jsonb_strip_nulls((array_agg(jsonb_build_object(
          'pet', d.pet_id, 'pet_name', d.pet_name, 'name', d.name, 'dose', d.dose
        )))[1]) else '{}'::jsonb end
          || jsonb_build_object(
            'slot', to_char(d.slot, 'YYYY-MM-DD HH24:MI:SS'), 'count', count(*),
            'medicines', jsonb_agg(d.id order by d.id)
          ) as data
      from due d
      group by d.household_id, d.slot
    )
    select m.user_id, t.data
    from told t
    join public.members m on m.household_id = t.household_id
    where m.left_at is null
      and m.user_id is not null
      and not exists (
        select 1 from public.notifications n
        where n.user_id = m.user_id
          and n.kind = 'pet_doses'
          and n.data ->> 'slot' = t.data ->> 'slot'
      )
    order by m.user_id, t.slot
  loop
    if public.enqueue_notification(v_one.user_id, 'pet_doses', v_one.data) then
      v_queued := v_queued + 1;
    end if;
  end loop;

  if v_queued > 0 then
    perform public.request_notifications();
  end if;
  return v_queued;
end;
$$;

comment on function public.notify_pet_doses(timestamptz) is
  'Every minute: queues the doses of the medicines whose time has just come and nobody gave; returns how many notifications.';

revoke all on function public.notify_pet_doses(timestamptz) from public, anon, authenticated, service_role;

-- A dose told late, or already given meanwhile, could be given twice: its
-- notice is not tried again after half an hour, nor sent once every medicine
-- of that time was given. The rest as before.
create or replace function public.claim_notifications()
returns table (id uuid, kind text, data jsonb, devices jsonb)
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.notifications n
  set status = 'failed', finished_at = now()
  where n.status = 'pending'
    and n.next_attempt_at <= now()
    and (
      n.attempts >= 5
      or n.created_at < now() - interval '1 day'
      or (n.kind = 'pet_doses' and (
        n.created_at < now() - interval '30 minutes'
        or not exists (
          select 1
          from jsonb_array_elements_text(n.data -> 'medicines') as e (medicine_id)
          join public.pet_medicines m on m.id = e.medicine_id::uuid
          where m.deleted_at is null
            and not m.suspended
            and not exists (
              select 1 from public.pet_doses g
              where g.medicine_id = m.id
                and g.dose_date + g.dose_time = (n.data ->> 'slot')::timestamp
                and g.deleted_at is null
            )
        )
      ))
    );

  return query
  with claimed as (
    update public.notifications n
    set attempts = n.attempts + 1,
        next_attempt_at = now() + (
          array['5 minutes', '30 minutes', '2 hours', '6 hours', '10 hours']::interval[]
        )[n.attempts + 1]
    where n.id in (
      select p.id
      from public.notifications p
      where p.status = 'pending'
        and p.next_attempt_at <= now()
      order by p.created_at
      limit 100
      for update skip locked
    )
    returning n.id, n.kind, n.data, n.user_id, n.created_at
  )
  select c.id, c.kind, c.data,
    coalesce(
      (
        select jsonb_agg(jsonb_build_object('id', d.id, 'token', d.fcm_token) order by d.id)
        from public.devices d
        where d.user_id = c.user_id
          and d.fcm_token is not null
      ),
      '[]'::jsonb
    )
  from claimed c
  order by c.created_at, c.id;
end;
$$;

select cron.schedule(
  'notify-pet-doses',
  '* * * * *',
  $$select public.notify_pet_doses(now())$$
);
