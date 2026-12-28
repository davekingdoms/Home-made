-- The health of the animals, second part (docs/spec/animali.md 4,
-- docs/spec/schema.md 3): the conditions of an animal, and the reminders and
-- the things done that belong to one. Every active member of the household
-- reads and changes them all, as for pets.

create table public.pet_conditions (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null default public.current_household_id(),
  pet_id uuid not null,
  name text not null
    constraint pet_conditions_name_length
    check (char_length(btrim(name)) between 1 and 60),
  -- Since when, if it is known. As for the things done, up to tomorrow.
  start_date date
    constraint pet_conditions_start_date
    check (isfinite(start_date) and start_date <= current_date + 1),
  -- Null while it goes on.
  resolved_date date
    constraint pet_conditions_resolved_date
    check (
      isfinite(resolved_date)
      and resolved_date <= current_date + 1
      and (start_date is null or resolved_date >= start_date)
    ),
  note text
    constraint pet_conditions_note_length
    check (char_length(btrim(note)) between 1 and 500),
  -- Who added it: information only, no extra permission.
  created_by uuid default auth.uid()
    references public.profiles (id) on delete set null,
  deleted_at timestamptz,
  version int not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  -- For the foreign keys below: a reminder and its condition are of the
  -- same animal.
  constraint pet_conditions_id_pet_id_key unique (id, pet_id),
  -- Animals are deleted for real only with their household.
  constraint pet_conditions_pet_id_fkey
    foreign key (pet_id, household_id)
    references public.pets (id, household_id) on delete cascade
);

comment on table public.pet_conditions is
  'The conditions of an animal, going on until resolved_date; deleted_at for a '
  'logical delete.';

create index pet_conditions_pet_id on public.pet_conditions (pet_id);
create index pet_conditions_household_id on public.pet_conditions (household_id);

create trigger pet_conditions_touch_row
  before update on public.pet_conditions
  for each row execute function public.touch_row();

alter table public.pet_conditions enable row level security;

revoke all on table public.pet_conditions from anon, authenticated;

grant select on table public.pet_conditions to authenticated;
grant insert (id, pet_id, name, start_date, resolved_date, note)
  on table public.pet_conditions to authenticated;
grant update (name, start_date, resolved_date, note, deleted_at)
  on table public.pet_conditions to authenticated;

create policy pet_conditions_select_household on public.pet_conditions
  for select to authenticated
  using (household_id = (select public.current_household_id()));

-- Not for a deleted animal.
create policy pet_conditions_insert_household on public.pet_conditions
  for insert to authenticated
  with check (
    household_id = (select public.current_household_id())
    and exists (
      select 1 from public.pets p
      where p.id = pet_id and p.deleted_at is null
    )
  );

create policy pet_conditions_update_household on public.pet_conditions
  for update to authenticated
  using (household_id = (select public.current_household_id()))
  with check (household_id = (select public.current_household_id()));

-- The condition a reminder or a thing done belongs to, if any. With a
-- condition deleted (logically) they stay, and the app shows them without it.
alter table public.pet_reminders
  add column condition_id uuid,
  add constraint pet_reminders_condition_id_fkey
    foreign key (condition_id, pet_id)
    references public.pet_conditions (id, pet_id) on delete set null (condition_id);

-- A heat belongs to none.
alter table public.pet_events
  add column condition_id uuid
    constraint pet_events_heat_condition check (kind <> 'heat' or condition_id is null),
  add constraint pet_events_condition_id_fkey
    foreign key (condition_id, pet_id)
    references public.pet_conditions (id, pet_id) on delete set null (condition_id);

create index pet_reminders_condition_id on public.pet_reminders (condition_id);
create index pet_events_condition_id on public.pet_events (condition_id);

grant insert (condition_id) on table public.pet_reminders to authenticated;
grant update (condition_id) on table public.pet_reminders to authenticated;
grant insert (condition_id) on table public.pet_events to authenticated;
grant update (condition_id) on table public.pet_events to authenticated;

-- As in 20270101120000, and the thing done keeps the condition of its
-- reminder.
create or replace function public.complete_pet_reminder(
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
      previous_due_date, next_due_date, condition_id, created_at
    ) values (
      complete_pet_reminder.event_id,
      v_row.household_id, v_row.pet_id, v_row.kind, v_row.name, done_on,
      v_note, v_row.id, v_row.due_date, v_next, v_row.condition_id, clock_timestamp()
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
