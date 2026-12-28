-- The reminders of the animals in the morning (docs/spec/notifiche.md).
-- Invented data: Anna (a) and Bruno (b) in "Casa di prova", Carla (c) in
-- "Casa Esempio".
begin;

create extension if not exists pgtap with schema extensions;

select plan(18);

create function pg_temp.id(short text)
returns uuid
language sql
immutable
as $$ select ('00000000-0000-4000-8000-' || lpad(short, 12, '0'))::uuid $$;

insert into auth.users (id, aud, role)
select pg_temp.id(s), 'authenticated', 'authenticated' from unnest(array['a', 'b', 'c']) as s;
insert into public.profiles (id, display_name)
values (pg_temp.id('a'), 'Anna'), (pg_temp.id('b'), 'Bruno'), (pg_temp.id('c'), 'Carla');
insert into public.households (id, name, start_date) values
  (pg_temp.id('f1'), 'Casa di prova', '2025-01-15'),
  (pg_temp.id('f2'), 'Casa Esempio', '2025-01-15');
insert into public.members (id, household_id, user_id, start_date) values
  (pg_temp.id('a1'), pg_temp.id('f1'), pg_temp.id('a'), '2025-01-15'),
  (pg_temp.id('b1'), pg_temp.id('f1'), pg_temp.id('b'), '2025-01-15'),
  (pg_temp.id('c1'), pg_temp.id('f2'), pg_temp.id('c'), '2025-01-15');
insert into public.pets (id, household_id, name, species, breed) values
  (pg_temp.id('e1'), pg_temp.id('f1'), 'Micia', 'cat', null),
  (pg_temp.id('e2'), pg_temp.id('f2'), 'Fido', 'dog', 'other');
insert into public.pet_reminders (
  id, household_id, pet_id, kind, name, due_date, due_time, notify_days_before, created_by
) values
  (pg_temp.id('d1'), pg_temp.id('f1'), pg_temp.id('e1'), 'vaccine', 'Vaccino finto', '2031-05-13', '10:30', 3, pg_temp.id('a')),
  (pg_temp.id('d2'), pg_temp.id('f2'), pg_temp.id('e2'), 'vaccine', 'Vaccino finto', '2031-05-13', null, 3, pg_temp.id('c'));

create function pg_temp.told()
returns table (who text, data jsonb)
language sql
as $$
  select p.display_name, n.data
  from public.notifications n join public.profiles p on p.id = n.user_id
  where n.kind = 'pet_reminders'
  order by p.display_name
$$;
-- The whole of a morning, as if it were the first.
create function pg_temp.morning(today date)
returns int
language plpgsql
as $$
begin
  delete from public.notifications;
  return public.notify_pet_reminders(morning.today);
end;
$$;

select ok(
  not has_function_privilege('authenticated', 'public.notify_pet_reminders(date)', 'execute')
    and not has_function_privilege('service_role', 'public.notify_pet_reminders(date)', 'execute'),
  'nobody else queues them'
);
select is(public.notification_group('pet_reminders'), 'pets', 'they have their switch');
select is(public.notification_group('month_closed'), 'month', 'the others stay as they were');
select is(
  (select schedule from cron.job where jobname = 'notify-pets'), '0 6,7 * * *', 'every morning'
);

select is(pg_temp.morning('2031-05-10'), 0, 'with the feature off nothing');
insert into public.development_features (household_id, feature) values (pg_temp.id('f1'), 'pets');

select is(pg_temp.morning('2031-05-10'), 2, 'three days before');
select results_eq(
  'select * from pg_temp.told()',
  $$select who, jsonb_build_object(
      'date', '2031-05-10', 'count', 1, 'pet', pg_temp.id('e1'), 'pet_name', 'Micia',
      'name', 'Vaccino finto', 'days', 3, 'time', '10:30'
    ) from unnest(array['Anna', 'Bruno']) as who$$,
  'to every member, also who added it, not to another household'
);
select is(public.notify_pet_reminders('2031-05-10'), 0, 'once');
select is(pg_temp.morning('2031-05-11'), 0, 'not in the days between');
select is(pg_temp.morning('2031-05-13'), 2, 'and on the day');
select is(pg_temp.morning('2031-05-14'), 0, 'not when it is overdue');

update public.pet_reminders set notify_days_before = 0 where id = pg_temp.id('d1');
select is(
  array[pg_temp.morning('2031-05-10'), pg_temp.morning('2031-05-13')], array[0, 2], 'only on the day'
);
update public.pet_reminders set notify_days_before = null where id = pg_temp.id('d1');
select is(pg_temp.morning('2031-05-13'), 0, 'never');

-- More than one: together.
update public.pet_reminders set notify_days_before = 3 where id = pg_temp.id('d1');
insert into public.pet_reminders (id, household_id, pet_id, kind, name, due_date, notify_days_before)
values (pg_temp.id('d3'), pg_temp.id('f1'), pg_temp.id('e1'), 'visit', 'Visita finta', '2031-05-20', 7);
select pg_temp.morning('2031-05-13');
select results_eq(
  'select * from pg_temp.told()',
  $$select who, '{"date": "2031-05-13", "count": 2, "today": 1}'::jsonb
    from unnest(array['Anna', 'Bruno']) as who$$,
  'one notification for all of them'
);

-- Done, or deleted.
update public.pet_reminders set closed_at = now() where id = pg_temp.id('d1');
update public.pet_reminders set deleted_at = now() where id = pg_temp.id('d3');
select is(pg_temp.morning('2031-05-13'), 0, 'neither what is done nor what is deleted');
update public.pet_reminders set closed_at = null where id = pg_temp.id('d1');

insert into public.user_settings (user_id, preferences)
values (pg_temp.id('a'), '{"notifications.pets": "off"}')
on conflict (user_id) do update set preferences = excluded.preferences;
select is(pg_temp.morning('2031-05-13'), 1, 'not who turned them off');
update public.members set left_at = now() where id = pg_temp.id('b1');
select is(pg_temp.morning('2031-05-13'), 0, 'nor who left');
update public.members set left_at = null where id = pg_temp.id('b1');
update public.pets set deleted_at = now() where id = pg_temp.id('e1');
select is(pg_temp.morning('2031-05-13'), 0, 'nor for a deleted animal');

select * from finish();
rollback;
