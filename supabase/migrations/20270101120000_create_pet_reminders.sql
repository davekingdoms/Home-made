-- The Animals section (docs/spec/animali.md 4, docs/spec/schema.md 3): the
-- details of an animal, the reminders (things to do) and the history (things
-- done). Every active member of the household reads and changes them all, as
-- for pets. Still being built: only the dev build of the app shows it.

-- Details of the animal, all optional. The dates of things done go up to
-- tomorrow, a day of tolerance for the time zones.
alter table public.pets
  add column birth_date date
    constraint pets_birth_date
    check (birth_date between date '1950-01-01' and current_date + 1),
  -- ISO 11784: 15 digits.
  add column microchip text
    constraint pets_microchip
    check (microchip ~ '^[0-9]{15}$'),
  add column vet_name text
    constraint pets_vet_name_length
    check (char_length(btrim(vet_name)) between 1 and 80),
  add column vet_phone text
    constraint pets_vet_phone
    check (vet_phone ~ '^[+]?[0-9][0-9 ()./-]{2,29}$'),
  -- For the foreign keys below: a reminder is of the household of its animal.
  add constraint pets_id_household_id_key unique (id, household_id);

grant insert (birth_date, microchip, vet_name, vet_phone)
  on table public.pets to authenticated;
grant update (birth_date, microchip, vet_name, vet_phone)
  on table public.pets to authenticated;

-- Things to do. Without a repetition "Fatto" closes the reminder; with one it
-- moves due_date ahead, on the same row.
create table public.pet_reminders (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null default public.current_household_id(),
  pet_id uuid not null,
  kind text not null
    constraint pet_reminders_kind
    check (kind in ('vaccine', 'visit', 'parasite', 'other')),
  name text not null
    constraint pet_reminders_name_length
    check (char_length(btrim(name)) between 1 and 60),
  due_date date not null
    constraint pet_reminders_due_date check (isfinite(due_date)),
  due_time time,
  repeat_every int
    constraint pet_reminders_repeat_every
    check (repeat_every between 1 and 365),
  repeat_unit text
    constraint pet_reminders_repeat_unit
    check (repeat_unit in ('day', 'week', 'month', 'year')),
  -- Days before due_date of the first notice; 0 = only on the day, null =
  -- never.
  notify_days_before int default 3
    constraint pet_reminders_notify_days_before
    check (notify_days_before in (0, 1, 3, 7)),
  note text
    constraint pet_reminders_note_length
    check (char_length(btrim(note)) between 1 and 500),
  -- Done, and it does not repeat (any more). Only the functions write it.
  closed_at timestamptz,
  -- Who added it: information only, no extra permission.
  created_by uuid default auth.uid()
    references public.profiles (id) on delete set null,
  deleted_at timestamptz,
  version int not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint pet_reminders_repeat
    check ((repeat_every is null) = (repeat_unit is null)),
  constraint pet_reminders_id_pet_id_key unique (id, pet_id),
  -- Animals are deleted for real only with their household.
  constraint pet_reminders_pet_id_fkey
    foreign key (pet_id, household_id)
    references public.pets (id, household_id) on delete cascade
);

comment on table public.pet_reminders is
  'Things to do for an animal, with an optional repetition; closed_at when '
  'done for good, deleted_at for a logical delete.';

create index pet_reminders_pet_id on public.pet_reminders (pet_id);
create index pet_reminders_open on public.pet_reminders (household_id, due_date)
  where closed_at is null and deleted_at is null;

create trigger pet_reminders_touch_row
  before update on public.pet_reminders
  for each row execute function public.touch_row();

-- Things done, from a reminder or added by hand.
create table public.pet_events (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null default public.current_household_id(),
  pet_id uuid not null,
  kind text not null
    constraint pet_events_kind
    check (kind in ('vaccine', 'visit', 'parasite', 'other')),
  name text not null
    constraint pet_events_name_length
    check (char_length(btrim(name)) between 1 and 60),
  event_date date not null
    constraint pet_events_event_date
    check (isfinite(event_date) and event_date <= current_date + 1),
  note text
    constraint pet_events_note_length
    check (char_length(btrim(note)) between 1 and 500),
  -- The reminder it comes from, the date it had and the one it got (null if
  -- it was closed), to undo it. Only the functions write them.
  reminder_id uuid,
  previous_due_date date,
  next_due_date date,
  -- Who marked it.
  created_by uuid default auth.uid()
    references public.profiles (id) on delete set null,
  deleted_at timestamptz,
  -- Deleted by undo_pet_event(): it never comes back.
  undone_at timestamptz,
  version int not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint pet_events_reminder
    check (
      (reminder_id is null) = (previous_due_date is null)
      and (reminder_id is not null or (next_due_date is null and undone_at is null))
    ),
  constraint pet_events_undone
    check (undone_at is null or deleted_at is not null),
  constraint pet_events_pet_id_fkey
    foreign key (pet_id, household_id)
    references public.pets (id, household_id) on delete cascade,
  constraint pet_events_reminder_id_fkey
    foreign key (reminder_id, pet_id)
    references public.pet_reminders (id, pet_id) on delete cascade
);

comment on table public.pet_events is
  'Things done for an animal, from a reminder or added by hand; deleted_at '
  'for a logical delete.';

create index pet_events_pet_id on public.pet_events (pet_id, event_date desc);
create index pet_events_reminder_id on public.pet_events (reminder_id);

create trigger pet_events_touch_row
  before update on public.pet_events
  for each row execute function public.touch_row();

-- Permissions: as for pets, no hard delete. The household comes from the
-- session; the animal is chosen when adding and never changes.
alter table public.pet_reminders enable row level security;
alter table public.pet_events enable row level security;

revoke all on table public.pet_reminders from anon, authenticated;
revoke all on table public.pet_events from anon, authenticated;

grant select on table public.pet_reminders to authenticated;
grant insert (
  id, pet_id, kind, name, due_date, due_time, repeat_every, repeat_unit,
  notify_days_before, note
) on table public.pet_reminders to authenticated;
grant update (
  kind, name, due_date, due_time, repeat_every, repeat_unit,
  notify_days_before, note, deleted_at
) on table public.pet_reminders to authenticated;

grant select on table public.pet_events to authenticated;
grant insert (id, pet_id, kind, name, event_date, note)
  on table public.pet_events to authenticated;
grant update (kind, name, event_date, note, deleted_at)
  on table public.pet_events to authenticated;

create policy pet_reminders_select_household on public.pet_reminders
  for select to authenticated
  using (household_id = (select public.current_household_id()));

-- Not for a deleted animal.
create policy pet_reminders_insert_household on public.pet_reminders
  for insert to authenticated
  with check (
    household_id = (select public.current_household_id())
    and exists (
      select 1 from public.pets p
      where p.id = pet_id and p.deleted_at is null
    )
  );

create policy pet_reminders_update_household on public.pet_reminders
  for update to authenticated
  using (household_id = (select public.current_household_id()))
  with check (household_id = (select public.current_household_id()));

create policy pet_events_select_household on public.pet_events
  for select to authenticated
  using (household_id = (select public.current_household_id()));

create policy pet_events_insert_household on public.pet_events
  for insert to authenticated
  with check (
    household_id = (select public.current_household_id())
    and exists (
      select 1 from public.pets p
      where p.id = pet_id and p.deleted_at is null
    )
  );

create policy pet_events_update_household on public.pet_events
  for update to authenticated
  using (household_id = (select public.current_household_id()))
  with check (household_id = (select public.current_household_id()));

-- The date after a thing done on a day: counted from that day, not from the
-- date it was due. In a shorter month it is the last day. Null without a
-- repetition. The "Fatto" sheet shows it before saving.
create function public.pet_next_due_date(done_on date, repeat_every int, repeat_unit text)
returns date
language sql
immutable
security invoker
set search_path = ''
as $$
  select (done_on + case repeat_unit
    when 'day' then make_interval(days => repeat_every)
    when 'week' then make_interval(weeks => repeat_every)
    when 'month' then make_interval(months => repeat_every)
    when 'year' then make_interval(years => repeat_every)
  end)::date;
$$;

comment on function public.pet_next_due_date(date, int, text) is
  'The next date of a repeating reminder, counted from the day it was done.';

revoke all on function public.pet_next_due_date(date, int, text) from public, anon;
grant execute on function public.pet_next_due_date(date, int, text) to authenticated;

-- "Fatto": writes the event (event_id comes from the device) and moves the
-- reminder to its next date, or closes it. next_due_date replaces the
-- computed date; with stop a repeating reminder is closed. Answers {status,
-- error, version}, the version of the reminder: the same event_id again is
-- unchanged, another version is a conflict (done or changed by somebody
-- else). Errors: not_found, reminder_closed, done_in_future, invalid_note
-- (over 500 characters), next_date_not_valid (not after done_on, or for a
-- reminder that ends), invalid_event_id (null or of another event).
create function public.complete_pet_reminder(
  reminder_id uuid,
  version int,
  event_id uuid,
  done_on date,
  note text default null,
  next_due_date date default null,
  stop boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row public.pet_reminders%rowtype;
  v_status text := 'error';
  v_error text;
  v_repeats boolean;
  v_next date;
  v_note text := nullif(btrim(complete_pet_reminder.note), '');
begin
  <<op>>
  begin
    select r.* into v_row
    from public.pet_reminders r
    join public.pets p on p.id = r.pet_id and p.deleted_at is null
    where r.id = complete_pet_reminder.reminder_id
      and r.household_id = public.current_household_id()
      and r.deleted_at is null
    for update of r;
    if v_row.id is null then
      v_error := 'not_found';
      exit op;
    end if;
    if exists (
      select 1 from public.pet_events e
      where e.id = complete_pet_reminder.event_id
        and e.reminder_id = v_row.id
    ) then
      v_status := 'unchanged';
      exit op;
    end if;
    if v_row.version is distinct from complete_pet_reminder.version then
      v_status := 'conflict';
      exit op;
    end if;
    if v_row.closed_at is not null then
      v_error := 'reminder_closed';
      exit op;
    end if;
    if done_on is null or not isfinite(done_on) or done_on > current_date + 1 then
      v_error := 'done_in_future';
      exit op;
    end if;
    if char_length(v_note) > 500 then
      v_error := 'invalid_note';
      exit op;
    end if;

    v_repeats := v_row.repeat_unit is not null and not coalesce(stop, false);
    if v_repeats then
      v_next := coalesce(
        next_due_date,
        public.pet_next_due_date(done_on, v_row.repeat_every, v_row.repeat_unit)
      );
    end if;
    if (v_repeats and (v_next <= done_on or not isfinite(v_next)))
      or (not v_repeats and next_due_date is not null)
    then
      v_error := 'next_date_not_valid';
      exit op;
    end if;

    if complete_pet_reminder.event_id is null
      or exists (select 1 from public.pet_events e where e.id = complete_pet_reminder.event_id)
    then
      v_error := 'invalid_event_id';
      exit op;
    end if;

    -- clock_timestamp: the last event of a reminder is the one to undo.
    insert into public.pet_events (
      id, household_id, pet_id, kind, name, event_date, note, reminder_id,
      previous_due_date, next_due_date, created_at
    ) values (
      complete_pet_reminder.event_id,
      v_row.household_id, v_row.pet_id, v_row.kind, v_row.name, done_on,
      v_note, v_row.id, v_row.due_date, v_next, clock_timestamp()
    );

    update public.pet_reminders r
    set due_date = coalesce(v_next, r.due_date),
        closed_at = case when v_repeats then null else now() end
    where r.id = v_row.id
    returning r.* into v_row;
    v_status := 'ok';
  end;

  return jsonb_build_object('status', v_status, 'error', v_error, 'version', v_row.version);
end;
$$;

comment on function public.complete_pet_reminder(uuid, int, uuid, date, text, date, boolean) is
  'Marks a reminder as done: writes the event and moves or closes the reminder.';

revoke all on function public.complete_pet_reminder(uuid, int, uuid, date, text, date, boolean)
  from public, anon;
grant execute on function public.complete_pet_reminder(uuid, int, uuid, date, text, date, boolean)
  to authenticated;

-- "Annulla" after "Fatto", or "Rimetti tra i promemoria" in the history: the
-- event is deleted and the reminder is open again at the date it had. Only
-- for the last event of its reminder, and only while the reminder is as
-- "Fatto" left it: a date changed later is never overwritten. Answers
-- {status, error, version}, the version of the event; undone already:
-- unchanged. Errors: not_found (also an event added by hand), event_deleted,
-- reminder_deleted, not_last_event, reminder_changed.
create function public.undo_pet_event(event_id uuid, version int)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row public.pet_events%rowtype;
  v_reminder public.pet_reminders%rowtype;
  v_status text := 'error';
  v_error text;
begin
  <<op>>
  begin
    select e.* into v_row
    from public.pet_events e
    join public.pets p on p.id = e.pet_id and p.deleted_at is null
    where e.id = undo_pet_event.event_id
      and e.household_id = public.current_household_id()
      and e.reminder_id is not null;
    if v_row.id is null then
      v_error := 'not_found';
      exit op;
    end if;
    -- The reminder first, as complete_pet_reminder() locks it.
    select r.* into v_reminder
    from public.pet_reminders r
    where r.id = v_row.reminder_id
    for update;
    select e.* into v_row from public.pet_events e where e.id = v_row.id for update;
    if v_row.undone_at is not null then
      v_status := 'unchanged';
      exit op;
    end if;
    if v_row.deleted_at is not null then
      v_error := 'event_deleted';
      exit op;
    end if;
    if v_row.version is distinct from undo_pet_event.version then
      v_status := 'conflict';
      exit op;
    end if;
    if v_reminder.deleted_at is not null then
      v_error := 'reminder_deleted';
      exit op;
    end if;
    if exists (
      select 1 from public.pet_events e
      where e.reminder_id = v_row.reminder_id
        and e.deleted_at is null
        and e.created_at > v_row.created_at
    ) then
      v_error := 'not_last_event';
      exit op;
    end if;
    if (v_row.next_due_date is null and v_reminder.closed_at is null)
      or (v_row.next_due_date is not null and (
        v_reminder.closed_at is not null
        or v_reminder.due_date <> v_row.next_due_date
      ))
    then
      v_error := 'reminder_changed';
      exit op;
    end if;

    update public.pet_reminders r
    set due_date = v_row.previous_due_date, closed_at = null
    where r.id = v_row.reminder_id;
    update public.pet_events e
    set deleted_at = now(), undone_at = now()
    where e.id = v_row.id
    returning e.* into v_row;
    v_status := 'ok';
  end;

  return jsonb_build_object('status', v_status, 'error', v_error, 'version', v_row.version);
end;
$$;

comment on function public.undo_pet_event(uuid, int) is
  'Undoes a reminder marked as done: deletes the event and opens the reminder again.';

revoke all on function public.undo_pet_event(uuid, int) from public, anon;
grant execute on function public.undo_pet_event(uuid, int) to authenticated;

-- The numbers of the hub section: how many animals, how many reminders to do
-- (today and overdue), the next visit and the next reminder after today.
-- Always one row, also without a household; today is the day of the device.
create function public.my_pet_summary(today date)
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
         (select count(*)::int from open_reminder o where o.due_date <= today),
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

comment on function public.my_pet_summary(date) is
  'Hub: animals, reminders to do, next visit and next reminder of the household.';

revoke all on function public.my_pet_summary(date) from public, anon;
grant execute on function public.my_pet_summary(date) to authenticated;
