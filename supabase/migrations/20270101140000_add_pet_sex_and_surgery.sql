-- The health of the animals, first part (docs/spec/animali.md 4,
-- docs/spec/schema.md 3): sex and neutering, the surgeries among the
-- reminders and the things done, and the heats among the things done.

-- Both optional: null is not said, or not known.
alter table public.pets
  add column sex text
    constraint pets_sex check (sex in ('female', 'male')),
  add column neutered boolean;

grant insert (sex, neutered) on table public.pets to authenticated;
grant update (sex, neutered) on table public.pets to authenticated;

alter table public.pet_reminders
  drop constraint pet_reminders_kind,
  add constraint pet_reminders_kind
    check (kind in ('vaccine', 'visit', 'parasite', 'surgery', 'other'));

-- A heat goes from event_date to end_date, null while it lasts or when it
-- is not known.
alter table public.pet_events
  drop constraint pet_events_kind,
  add constraint pet_events_kind
    check (kind in ('vaccine', 'visit', 'parasite', 'surgery', 'heat', 'other')),
  add column end_date date
    constraint pet_events_end_date
    check (
      end_date is null
      or (kind = 'heat' and end_date >= event_date and end_date <= current_date + 1)
    );

grant insert (end_date) on table public.pet_events to authenticated;
grant update (end_date) on table public.pet_events to authenticated;

-- As before, and a heat only for a female. Only when adding it: the ones
-- already there stay as they are if the sex is corrected.
drop policy pet_events_insert_household on public.pet_events;
create policy pet_events_insert_household on public.pet_events
  for insert to authenticated
  with check (
    household_id = (select public.current_household_id())
    and exists (
      select 1 from public.pets p
      where p.id = pet_id
        and p.deleted_at is null
        and (kind <> 'heat' or p.sex = 'female')
    )
  );

-- More or less when the next heat of each female not neutered comes: the
-- last one plus the average of the last three intervals. With only one heat,
-- for a dog the usual seven months; for the others no row, as there is no
-- usual to count on. Two heats less than a week apart are the same one
-- written twice.
create function public.my_pet_next_heats()
returns table (pet_id uuid, expected_date date)
language sql
stable
security invoker
set search_path = ''
as $$
  with heat as (
    select e.pet_id, p.species, e.event_date,
      e.event_date - lag(e.event_date) over (partition by e.pet_id order by e.event_date)
        as days_before
    from public.pet_events e
    join public.pets p on p.id = e.pet_id
    where e.household_id = (select public.current_household_id())
      and e.kind = 'heat'
      and e.deleted_at is null
      and p.deleted_at is null
      and p.sex = 'female'
      and p.neutered is not true
  ),
  first_day as (
    select h.pet_id, h.species, h.event_date,
      h.event_date - lag(h.event_date) over (partition by h.pet_id order by h.event_date)
        as days,
      row_number() over (partition by h.pet_id order by h.event_date desc) as back
    from heat h
    where h.days_before is null or h.days_before >= 7
  )
  select f.pet_id,
    case
      when avg(f.days) is not null then max(f.event_date) + round(avg(f.days))::int
      else (max(f.event_date) + interval '7 months')::date
    end
  from first_day f
  where f.back <= 3
  group by f.pet_id, f.species
  having avg(f.days) is not null or f.species = 'dog'
  order by f.pet_id;
$$;

comment on function public.my_pet_next_heats() is
  'About when the next heat of the animals of the household comes, from the ones written.';

revoke all on function public.my_pet_next_heats() from public, anon;
grant execute on function public.my_pet_next_heats() to authenticated;
