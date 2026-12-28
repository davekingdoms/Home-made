-- The Animals section: details of pets, pet_reminders, pet_events and their
-- functions. Invented users: Anna (a), Bruno (b) and Carla (c) in "Casa di
-- prova", Dario (d) alone in another household.
begin;

create extension if not exists pgtap with schema extensions;

select plan(82);

create function pg_temp.login(user_id uuid)
returns void
language plpgsql
as $$
begin
  perform set_config('request.jwt.claim.sub', user_id::text, true);
  perform set_config(
    'request.jwt.claims',
    json_build_object('sub', user_id, 'role', 'authenticated')::text,
    true
  );
end;
$$;

-- Status and error of an outcome, "ok" or "error not_found".
create function pg_temp.outcome(result jsonb)
returns text
language sql
as $$
  select concat_ws(' ', result ->> 'status', result ->> 'error');
$$;

create function pg_temp.reminder(reminder_name text)
returns public.pet_reminders
language sql
as $$
  select r from public.pet_reminders r where r.name = reminder_name;
$$;

insert into auth.users (id, aud, role) values
  ('00000000-0000-4000-8000-00000000000a', 'authenticated', 'authenticated'),
  ('00000000-0000-4000-8000-00000000000b', 'authenticated', 'authenticated'),
  ('00000000-0000-4000-8000-00000000000c', 'authenticated', 'authenticated'),
  ('00000000-0000-4000-8000-00000000000d', 'authenticated', 'authenticated'),
  ('00000000-0000-4000-8000-00000000000e', 'authenticated', 'authenticated');
insert into public.profiles (id, display_name) values
  ('00000000-0000-4000-8000-00000000000a', 'Anna'),
  ('00000000-0000-4000-8000-00000000000b', 'Bruno'),
  ('00000000-0000-4000-8000-00000000000c', 'Carla'),
  ('00000000-0000-4000-8000-00000000000d', 'Dario'),
  ('00000000-0000-4000-8000-00000000000e', 'Elena');
insert into public.households (id, name, start_date) values
  ('00000000-0000-4000-8000-0000000000f1', 'Casa di prova', current_date - 30),
  ('00000000-0000-4000-8000-0000000000f2', 'Altra casa', current_date - 30);
insert into public.members (household_id, user_id, start_date) values
  ('00000000-0000-4000-8000-0000000000f1', '00000000-0000-4000-8000-00000000000a', current_date - 30),
  ('00000000-0000-4000-8000-0000000000f1', '00000000-0000-4000-8000-00000000000b', current_date - 30),
  ('00000000-0000-4000-8000-0000000000f1', '00000000-0000-4000-8000-00000000000c', current_date - 30),
  ('00000000-0000-4000-8000-0000000000f2', '00000000-0000-4000-8000-00000000000d', current_date - 30);
insert into public.pets (id, household_id, name, species, breed) values
  ('00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-0000000000f1', 'Fido', 'dog', 'other'),
  ('00000000-0000-4000-8000-000000000003', '00000000-0000-4000-8000-0000000000f2', 'Rex', 'dog', 'other');
insert into public.pets (id, household_id, name, species, deleted_at) values
  ('00000000-0000-4000-8000-000000000002', '00000000-0000-4000-8000-0000000000f1', 'Micia', 'cat', null),
  ('00000000-0000-4000-8000-000000000004', '00000000-0000-4000-8000-0000000000f1', 'Pippo', 'other', now());

-- Structure
select ok(
  (select bool_and(relrowsecurity) from pg_class
    where oid in ('public.pet_reminders'::regclass, 'public.pet_events'::regclass)),
  'RLS is enabled on both tables'
);
select policies_are(
  'public', 'pet_reminders',
  array['pet_reminders_select_household', 'pet_reminders_insert_household', 'pet_reminders_update_household'],
  'pet_reminders has no delete policy'
);
select policies_are(
  'public', 'pet_events',
  array['pet_events_select_household', 'pet_events_insert_household', 'pet_events_update_household'],
  'pet_events has no delete policy'
);

-- The next date
select is(public.pet_next_due_date('2027-01-31', 1, 'month'), '2027-02-28'::date, 'a shorter month: the last day');
select is(public.pet_next_due_date('2028-02-29', 1, 'year'), '2029-02-28'::date, '29 February, a year later');
select is(public.pet_next_due_date('2027-03-01', 2, 'week'), '2027-03-15'::date, 'every two weeks');
select is(public.pet_next_due_date('2027-03-01', 10, 'day'), '2027-03-11'::date, 'every ten days');
select is(public.pet_next_due_date('2027-03-01', null, null), null, 'no repetition, no date');

set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000a');

-- Details of the animal
select lives_ok(
  $$update public.pets
    set birth_date = current_date - 900, microchip = '000000000000000',
        vet_name = 'Ambulatorio Esempio', vet_phone = '+39 000 000000'
    where name = 'Fido'$$,
  'a member writes the details of an animal'
);
select throws_ok(
  $$update public.pets set birth_date = current_date + 2 where name = 'Fido'$$,
  '23514', null, 'not born in the future'
);
select throws_ok(
  $$update public.pets set microchip = '12345' where name = 'Fido'$$,
  '23514', null, 'a microchip has 15 digits'
);
select throws_ok(
  $$update public.pets set vet_phone = 'abc' where name = 'Fido'$$,
  '23514', null, 'a phone number is a number'
);
select throws_ok(
  $$update public.pets set vet_name = ' ' where name = 'Fido'$$,
  '23514', null, 'the name of the vet is not blank'
);

-- Adding reminders
select lives_ok(
  $$insert into public.pet_reminders (id, pet_id, kind, name, due_date, repeat_every, repeat_unit)
    values ('00000000-0000-4000-8000-000000000101', '00000000-0000-4000-8000-000000000001',
            'parasite', 'Antiparassitario', current_date - 2, 1, 'month')$$,
  'a member adds a repeating reminder'
);
select results_eq(
  $$select household_id, created_by, notify_days_before from public.pet_reminders$$,
  $$values ('00000000-0000-4000-8000-0000000000f1'::uuid,
            '00000000-0000-4000-8000-00000000000a'::uuid, 3)$$,
  'household and author come from the session; three days of notice'
);
select lives_ok(
  $$insert into public.pet_reminders (pet_id, kind, name, due_date, due_time, notify_days_before)
    values ('00000000-0000-4000-8000-000000000002', 'visit', 'Visita di controllo',
            current_date + 21, '10:30', null)$$,
  'a visit with a time, once, without notices'
);
select throws_ok(
  $$insert into public.pet_reminders (pet_id, kind, name, due_date, repeat_every)
    values ('00000000-0000-4000-8000-000000000001', 'other', 'Prova', current_date, 1)$$,
  '23514', null, 'a repetition needs its unit'
);
select throws_ok(
  $$insert into public.pet_reminders (pet_id, kind, name, due_date, repeat_every, repeat_unit)
    values ('00000000-0000-4000-8000-000000000001', 'other', 'Prova', current_date, 0, 'day')$$,
  '23514', null, 'every zero days is refused'
);
select throws_ok(
  $$insert into public.pet_reminders (pet_id, kind, name, due_date)
    values ('00000000-0000-4000-8000-000000000001', 'bath', 'Prova', current_date)$$,
  '23514', null, 'an unknown kind is refused'
);
select throws_ok(
  $$insert into public.pet_reminders (pet_id, kind, name, due_date)
    values ('00000000-0000-4000-8000-000000000001', 'other', ' ', current_date)$$,
  '23514', null, 'an empty name is refused'
);
select throws_ok(
  $$insert into public.pet_reminders (pet_id, kind, name, due_date)
    values ('00000000-0000-4000-8000-000000000004', 'other', 'Prova', current_date)$$,
  '42501', null, 'not for a deleted animal'
);
select throws_ok(
  $$insert into public.pet_reminders (pet_id, kind, name, due_date)
    values ('00000000-0000-4000-8000-000000000003', 'other', 'Prova', current_date)$$,
  '42501', null, 'not for the animal of another household'
);
select throws_ok(
  $$insert into public.pet_reminders (household_id, pet_id, kind, name, due_date)
    values ('00000000-0000-4000-8000-0000000000f2', '00000000-0000-4000-8000-000000000003',
            'other', 'Prova', current_date)$$,
  '42501', null, 'the household is not chosen by the app'
);
select throws_ok(
  $$update public.pet_reminders set closed_at = now()$$,
  '42501', null, 'the app does not close a reminder'
);
select throws_ok(
  $$update public.pet_reminders set pet_id = '00000000-0000-4000-8000-000000000002'$$,
  '42501', null, 'the animal of a reminder never changes'
);
select throws_ok(
  $$delete from public.pet_reminders$$,
  '42501', null, 'no hard delete of a reminder'
);

-- The hub
select results_eq(
  $$select * from public.my_pet_summary(current_date)$$,
  $$values (2, 1, current_date + 21, '10:30'::time, current_date + 21, 'Visita di controllo')$$,
  'the summary counts the overdue reminder and gives the next ones'
);
select results_eq(
  $$select to_do, next_visit_date, next_reminder_date from public.my_pet_summary(current_date + 21)$$,
  $$values (2, current_date + 21, null::date)$$,
  'a visit of today is to do and still the next visit'
);

-- Bruno marks it as done
select pg_temp.login('00000000-0000-4000-8000-00000000000b');

select is(
  pg_temp.outcome(public.complete_pet_reminder(
    '00000000-0000-4000-8000-000000000101', 1, gen_random_uuid(), current_date + 2)),
  'error done_in_future', 'not done after tomorrow'
);
select is(
  pg_temp.outcome(public.complete_pet_reminder(
    '00000000-0000-4000-8000-000000000101', 1, gen_random_uuid(), current_date,
    next_due_date => current_date)),
  'error next_date_not_valid', 'the next date is after the day it was done'
);
select is(
  pg_temp.outcome(public.complete_pet_reminder(
    '00000000-0000-4000-8000-000000000101', 1, gen_random_uuid(), current_date,
    next_due_date => current_date + 5, stop => true)),
  'error next_date_not_valid', 'no next date when it stops'
);
select is(
  pg_temp.outcome(public.complete_pet_reminder(
    '00000000-0000-4000-8000-000000000101', 1, gen_random_uuid(), current_date,
    next_due_date => 'infinity')),
  'error next_date_not_valid', 'the next date is a real day'
);
select is(
  pg_temp.outcome(public.complete_pet_reminder(
    '00000000-0000-4000-8000-000000000101', 1, gen_random_uuid(), current_date, repeat('a', 501))),
  'error invalid_note', 'a note has at most 500 characters'
);
select is(
  pg_temp.outcome(public.complete_pet_reminder(
    '00000000-0000-4000-8000-000000000101', 1, null, current_date)),
  'error invalid_event_id', 'the id of the event comes from the device'
);
select is(
  public.complete_pet_reminder(
    '00000000-0000-4000-8000-000000000101', 1, '00000000-0000-4000-8000-000000000201',
    current_date, '  '),
  '{"status": "ok", "error": null, "version": 2}'::jsonb,
  'another member marks it as done'
);
select results_eq(
  $$select due_date, closed_at from public.pet_reminders where name = 'Antiparassitario'$$,
  $$values ((current_date + interval '1 month')::date, null::timestamptz)$$,
  'the next date counts from the day it was done'
);
select results_eq(
  $$select pet_id, kind, name, event_date, note, reminder_id, previous_due_date, created_by
    from public.pet_events$$,
  $$values ('00000000-0000-4000-8000-000000000001'::uuid, 'parasite', 'Antiparassitario',
            current_date, null::text, '00000000-0000-4000-8000-000000000101'::uuid,
            current_date - 2, '00000000-0000-4000-8000-00000000000b'::uuid)$$,
  'the history has the event, with who marked it'
);
select is(
  pg_temp.outcome(public.complete_pet_reminder(
    '00000000-0000-4000-8000-000000000101', 1, '00000000-0000-4000-8000-000000000201', current_date)),
  'unchanged', 'the same call again changes nothing'
);

-- Carla had the old version open
select pg_temp.login('00000000-0000-4000-8000-00000000000c');

select is(
  pg_temp.outcome(public.complete_pet_reminder(
    '00000000-0000-4000-8000-000000000101', 1, gen_random_uuid(), current_date)),
  'conflict', 'not done twice by two members'
);
select is((select count(*)::int from public.pet_events), 1, 'one event only');
select is(
  pg_temp.outcome(public.complete_pet_reminder(
    '00000000-0000-4000-8000-000000000101', 2, '00000000-0000-4000-8000-000000000202',
    current_date, 'Nota di prova', current_date + 45)),
  'ok', 'done again, with a next date by hand'
);
select results_eq(
  $$select r.due_date, e.note from public.pet_reminders r
    join public.pet_events e on e.reminder_id = r.id
    where e.id = '00000000-0000-4000-8000-000000000202'$$,
  $$values (current_date + 45, 'Nota di prova')$$,
  'the date by hand and the note are kept'
);

-- Undo, by any member, from the last one
select pg_temp.login('00000000-0000-4000-8000-00000000000a');

select is(
  pg_temp.outcome(public.undo_pet_event('00000000-0000-4000-8000-000000000201', 1)),
  'error not_last_event', 'only the last event is undone'
);
select is(
  pg_temp.outcome(public.undo_pet_event('00000000-0000-4000-8000-000000000202', 7)),
  'conflict', 'another version of the event is a conflict'
);
update public.pet_reminders set due_date = current_date + 60 where name = 'Antiparassitario';
select is(
  pg_temp.outcome(public.undo_pet_event('00000000-0000-4000-8000-000000000202', 1)),
  'error reminder_changed', 'a date changed later is not overwritten'
);
update public.pet_reminders set due_date = current_date + 45 where name = 'Antiparassitario';
select is(
  pg_temp.outcome(public.undo_pet_event('00000000-0000-4000-8000-000000000202', 1)),
  'ok', 'the last event is undone'
);
select throws_ok(
  $$update public.pet_events set deleted_at = null
    where id = '00000000-0000-4000-8000-000000000202'$$,
  '23514', null, 'an undone event does not come back'
);
select is(
  pg_temp.outcome(public.undo_pet_event('00000000-0000-4000-8000-000000000202', 1)),
  'unchanged', 'undone once'
);
select is(
  (pg_temp.reminder('Antiparassitario')).due_date, (current_date + interval '1 month')::date,
  'the reminder has the date it had'
);
select is(
  pg_temp.outcome(public.undo_pet_event('00000000-0000-4000-8000-000000000201', 1)),
  'ok', 'then the one before'
);
select is(
  (pg_temp.reminder('Antiparassitario')).due_date, current_date - 2,
  'back to the first date'
);

-- A reminder that ends
select is(
  pg_temp.outcome(public.complete_pet_reminder(
    (pg_temp.reminder('Antiparassitario')).id, (pg_temp.reminder('Antiparassitario')).version,
    '00000000-0000-4000-8000-000000000203', current_date - 1, stop => true)),
  'ok', 'a repeating reminder stops'
);
select results_eq(
  $$select closed_at is not null, repeat_unit, due_date from public.pet_reminders
    where name = 'Antiparassitario'$$,
  $$values (true, 'month', current_date - 2)$$,
  'it is closed, and keeps its repetition for the undo'
);
select is(
  pg_temp.outcome(public.complete_pet_reminder(
    (pg_temp.reminder('Antiparassitario')).id, (pg_temp.reminder('Antiparassitario')).version,
    gen_random_uuid(), current_date)),
  'error reminder_closed', 'a closed reminder is not done again'
);
select is(
  (select to_do from public.my_pet_summary(current_date)), 0,
  'a closed reminder is not to do'
);
select is(
  pg_temp.outcome(public.undo_pet_event('00000000-0000-4000-8000-000000000203', 1)),
  'ok', 'the end is undone'
);
select is((pg_temp.reminder('Antiparassitario')).closed_at, null, 'the reminder is open again');
select is(
  pg_temp.outcome(public.complete_pet_reminder(
    (pg_temp.reminder('Visita di controllo')).id, 1,
    '00000000-0000-4000-8000-000000000204', current_date)),
  'ok', 'a reminder without repetition is done'
);
select isnt((pg_temp.reminder('Visita di controllo')).closed_at, null, 'and it is closed');
update public.pet_events set deleted_at = now() where id = '00000000-0000-4000-8000-000000000204';
select is(
  pg_temp.outcome(public.undo_pet_event('00000000-0000-4000-8000-000000000204', 2)),
  'error event_deleted', 'an event deleted from the history is not undone'
);
update public.pet_events set deleted_at = null where id = '00000000-0000-4000-8000-000000000204';

-- Events by hand
select lives_ok(
  $$insert into public.pet_events (id, pet_id, kind, name, event_date)
    values ('00000000-0000-4000-8000-000000000205', '00000000-0000-4000-8000-000000000002',
            'vaccine', 'Vaccino', current_date - 100)$$,
  'a member adds a thing done without a reminder'
);
select throws_ok(
  $$insert into public.pet_events (pet_id, kind, name, event_date)
    values ('00000000-0000-4000-8000-000000000002', 'vaccine', 'Vaccino', current_date + 2)$$,
  '23514', null, 'a thing done is not in the future'
);
select throws_ok(
  $$insert into public.pet_events (pet_id, kind, name, event_date)
    values ('00000000-0000-4000-8000-000000000004', 'vaccine', 'Vaccino', current_date)$$,
  '42501', null, 'no event for a deleted animal'
);
select throws_ok(
  $$update public.pet_events set previous_due_date = current_date$$,
  '42501', null, 'the app does not write the date to go back to'
);
select throws_ok($$delete from public.pet_events$$, '42501', null, 'no hard delete of an event');
select is(
  pg_temp.outcome(public.undo_pet_event('00000000-0000-4000-8000-000000000205', 1)),
  'error not_found', 'an event by hand has nothing to undo'
);

-- Deleted reminder and deleted animal
update public.pet_reminders set deleted_at = now() where name = 'Visita di controllo';
select is(
  pg_temp.outcome(public.undo_pet_event('00000000-0000-4000-8000-000000000204', 3)),
  'error reminder_deleted', 'a deleted reminder does not come back'
);
update public.pets set deleted_at = now() where name = 'Fido';
select results_eq(
  $$select pets, to_do from public.my_pet_summary(current_date)$$,
  $$values (1, 0)$$,
  'the reminders of a deleted animal do not count'
);
select is(
  pg_temp.outcome(public.complete_pet_reminder(
    (pg_temp.reminder('Antiparassitario')).id, (pg_temp.reminder('Antiparassitario')).version,
    gen_random_uuid(), current_date)),
  'error not_found', 'nor are they done'
);

-- Dario, alone in another household: the same rules, only their own data
select pg_temp.login('00000000-0000-4000-8000-00000000000d');

select is_empty(
  $$select id from public.pet_reminders union all select id from public.pet_events$$,
  'another household reads nothing'
);
select is(
  pg_temp.outcome(public.complete_pet_reminder(
    '00000000-0000-4000-8000-000000000101', 1, gen_random_uuid(), current_date)),
  'error not_found', 'nor marks a reminder'
);
select is(
  pg_temp.outcome(public.undo_pet_event('00000000-0000-4000-8000-000000000204', 1)),
  'error not_found', 'nor undoes an event'
);
select is_empty(
  $$update public.pet_reminders set name = 'Prova'
    where id = '00000000-0000-4000-8000-000000000101' returning id$$,
  'nor changes one'
);
select is(
  pg_temp.outcome(public.complete_pet_reminder(
    '00000000-0000-4000-8000-000000000101', 1, '00000000-0000-4000-8000-000000000205', current_date)),
  'error not_found', 'the check of the household comes first'
);
insert into public.pet_reminders (id, pet_id, kind, name, due_date)
values ('00000000-0000-4000-8000-000000000301', '00000000-0000-4000-8000-000000000003', 'visit', 'Visita', current_date);
select is(
  pg_temp.outcome(public.complete_pet_reminder(
    '00000000-0000-4000-8000-000000000301', 1, gen_random_uuid(), current_date)),
  'ok', 'a member alone uses their own'
);

-- Bruno leaves: two members remain, who left reads nothing
reset role;
insert into public.pet_reminders (id, household_id, pet_id, kind, name, due_date)
values ('00000000-0000-4000-8000-000000000302', '00000000-0000-4000-8000-0000000000f1',
        '00000000-0000-4000-8000-000000000002', 'other', 'Spazzola', current_date);
update public.members set left_at = now()
where user_id = '00000000-0000-4000-8000-00000000000b';
set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000b');
select is_empty('select id from public.pet_events', 'who left reads nothing');
select is(
  pg_temp.outcome(public.complete_pet_reminder(
    '00000000-0000-4000-8000-000000000302', 1, gen_random_uuid(), current_date)),
  'error not_found', 'nor marks a reminder'
);
select pg_temp.login('00000000-0000-4000-8000-00000000000c');
select isnt_empty('select id from public.pet_events', 'who stays still reads the history');
select is(
  pg_temp.outcome(public.complete_pet_reminder(
    '00000000-0000-4000-8000-000000000302', 1, '00000000-0000-4000-8000-000000000205', current_date)),
  'error invalid_event_id', 'the id of another event is refused'
);
select is(
  pg_temp.outcome(public.complete_pet_reminder(
    '00000000-0000-4000-8000-000000000302', 1, '00000000-0000-4000-8000-000000000206', current_date)),
  'ok', 'one of the two marks a reminder'
);
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select is(
  pg_temp.outcome(public.undo_pet_event('00000000-0000-4000-8000-000000000206', 1)),
  'ok', 'and the other undoes it'
);

-- Elena, without a household
select pg_temp.login('00000000-0000-4000-8000-00000000000e');
select results_eq(
  $$select * from public.my_pet_summary(current_date)$$,
  $$values (0, 0, null::date, null::time, null::date, null::text)$$,
  'without a household the summary is empty'
);

select * from finish();
rollback;
