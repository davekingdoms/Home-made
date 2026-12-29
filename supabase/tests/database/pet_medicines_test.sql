-- The medicines of the animals: when they are given, the doses, the hub and
-- the notice at their time.
-- Invented data: Anna (a) in "Casa di prova", Dario (d) in another one.
begin;

create extension if not exists pgtap with schema extensions;

select plan(65);

create function pg_temp.id(short text)
returns uuid
language sql
immutable
as $$ select ('00000000-0000-4000-8000-' || lpad(short, 12, '0'))::uuid $$;
create function pg_temp.login(name text)
returns void
language plpgsql
as $$
begin
  perform set_config('request.jwt.claim.sub', pg_temp.id(name)::text, true);
  perform set_config(
    'request.jwt.claims',
    json_build_object('sub', pg_temp.id(name), 'role', 'authenticated')::text, true
  );
end;
$$;

insert into auth.users (id, aud, role)
select pg_temp.id(s), 'authenticated', 'authenticated' from unnest(array['a', 'b', 'd']) as s;
insert into public.profiles (id, display_name)
values (pg_temp.id('a'), 'Anna'), (pg_temp.id('b'), 'Bruno'), (pg_temp.id('d'), 'Dario');
insert into public.households (id, name, start_date) values
  (pg_temp.id('f1'), 'Casa di prova', current_date - 30),
  (pg_temp.id('f2'), 'Altra casa', current_date - 30);
insert into public.members (household_id, user_id, start_date) values
  (pg_temp.id('f1'), pg_temp.id('a'), current_date - 30),
  (pg_temp.id('f1'), pg_temp.id('b'), current_date - 30),
  (pg_temp.id('f2'), pg_temp.id('d'), current_date - 30);
insert into public.pets (id, household_id, name, species, breed) values
  (pg_temp.id('1'), pg_temp.id('f1'), 'Fido', 'dog', 'other'),
  (pg_temp.id('2'), pg_temp.id('f1'), 'Micia', 'cat', null),
  (pg_temp.id('3'), pg_temp.id('f2'), 'Birba', 'cat', null);

insert into public.pet_conditions (id, household_id, pet_id, name)
values (pg_temp.id('e1'), pg_temp.id('f1'), pg_temp.id('2'), 'Dermatite');

select pg_temp.login('a');
set local role authenticated;

-- Its own rows
select lives_ok(
  $$insert into public.pet_medicines (id, pet_id, name, dose, times, start_date)
    values (pg_temp.id('c1'), pg_temp.id('1'), 'Sciroppo Finto', '5 ml', '{08:00,20:00}', '2031-05-01')$$,
  'twice a day'
);
select results_eq(
  $$select household_id, created_by, notify, suspended from public.pet_medicines$$,
  $$values (pg_temp.id('f1'), pg_temp.id('a'), true, false)$$, 'household and author from the session'
);
prepare wrong (time[], int, text, date, int, int) as
  insert into public.pet_medicines (pet_id, name, times, repeat_every, repeat_unit, start_date, end_date, from_month, to_month)
  values (pg_temp.id('1'), 'Altra', $1, $2, $3, '2031-05-01', $4, $5, $6);
select throws_ok($$execute wrong('{}', 1, 'day', null, null, null)$$, '23514', null, 'with a time');
select throws_ok($$execute wrong('{08:00,08:00}', 1, 'day', null, null, null)$$, '23514', null, 'each once');
select throws_ok($$execute wrong('{20:00,08:00}', 1, 'day', null, null, null)$$, '23514', null, 'in order');
select throws_ok(
  $$execute wrong('{01:00,02:00,03:00,04:00,05:00}', 1, 'day', null, null, null)$$, '23514', null, 'four at most'
);
select throws_ok(
  $$execute wrong('{08:00,20:00}', 1, 'month', null, null, null)$$, '23514', null, 'more times only every day'
);
select throws_ok($$execute wrong('{08:00}', 13, 'month', null, null, null)$$, '23514', null, 'a year at most');
select throws_ok(
  $$execute wrong('{08:00}', 1, 'day', '2031-04-30', null, null)$$, '23514', null, 'the end after the start'
);
select throws_ok($$execute wrong('{08:00}', 1, 'day', null, 4, null)$$, '23514', null, 'both the months');
select throws_ok(
  $$execute wrong('{08:00}', 1, 'day', '2031-06-01', 4, 10)$$, '23514', null, 'a period or some months'
);
select throws_ok(
  $$insert into public.pet_medicines (pet_id, name, times, start_date)
    values (pg_temp.id('3'), 'Altra', '{08:00}', '2031-05-01')$$,
  '42501', null, 'not for an animal of another household'
);
select throws_ok(
  $$insert into public.pet_medicines (pet_id, condition_id, name, times, start_date)
    values (pg_temp.id('1'), pg_temp.id('e1'), 'Altra', '{08:00}', '2031-05-01')$$,
  '23503', null, 'nor with a condition of another animal'
);
select throws_ok(
  $$insert into public.pet_medicines (pet_id, name, times, repeat_every, repeat_unit, start_date, from_month, to_month)
    values (pg_temp.id('1'), 'Altra', '{08:00}', 12, 'month', '2030-12-28', 4, 10)$$,
  'P0001', 'medicine_never_given', 'nor with months its repetition never meets'
);
select throws_ok('delete from public.pet_medicines', '42501', null, 'only a logical delete');
select throws_ok(
  $$update public.pet_medicines set expected_since = now()$$, '42501', null, 'the start of the doses is of the database'
);

-- On which days
create function pg_temp.days(every int, unit text, start_on date, until date, from_month int, to_month int, day_from date, day_to date)
returns text
language sql
as $$
  select string_agg(to_char(d, 'DD/MM'), ' ' order by d)
  from generate_series(day_from::timestamp, day_to::timestamp, interval '1 day') as d
  where public.pet_medicine_on(
    jsonb_populate_record(null::public.pet_medicines, jsonb_build_object(
      'repeat_every', every, 'repeat_unit', unit, 'start_date', start_on, 'end_date', until,
      'from_month', from_month, 'to_month', to_month
    )), d::date)
$$;
select is(
  pg_temp.days(1, 'day', '2031-05-03', '2031-05-05', null, null, '2031-05-01', '2031-05-10'),
  '03/05 04/05 05/05', 'every day of its period, the last one too'
);
select is(
  pg_temp.days(3, 'day', '2031-05-03', null, null, null, '2031-05-01', '2031-05-10'),
  '03/05 06/05 09/05', 'every three days'
);
select is(
  pg_temp.days(2, 'week', '2031-05-01', null, null, null, '2031-05-01', '2031-06-01'),
  '01/05 15/05 29/05', 'every two weeks'
);
select is(
  pg_temp.days(1, 'month', '2031-01-31', null, null, null, '2031-01-01', '2031-04-30'),
  '31/01 28/02 31/03 30/04', 'every month, in a shorter one the last day'
);
select is(
  pg_temp.days(1, 'month', '2031-01-05', null, 4, 6, '2031-01-01', '2032-05-31'),
  '05/04 05/05 05/06 05/04 05/05', 'only in some months, every year'
);
select is(
  pg_temp.days(1, 'month', '2031-01-05', null, 11, 2, '2031-01-01', '2031-12-31'),
  '05/01 05/02 05/11 05/12', 'also across the end of the year'
);

-- Doses, today being in the past of the medicines above: one from today
select lives_ok(
  $$insert into public.pet_medicines (id, pet_id, name, times, start_date)
    values (pg_temp.id('c2'), pg_temp.id('2'), 'Compressa Esempio', '{00:00,23:59:59}', current_date - 3)$$,
  'one that already started'
);
reset role;
-- As if it were written five days ago.
update public.pet_medicines set expected_since = now() - interval '5 days' where id = pg_temp.id('c2');
set local role authenticated;
select is(
  (select count(*)::int from public.my_pet_doses(current_date - 5, current_date)), 8, 'two for each of four days'
);
select is(
  public.give_pet_dose(pg_temp.id('d1'), pg_temp.id('c2'), current_date, '00:00') ->> 'status', 'ok', 'given'
);
select is(
  public.give_pet_dose(pg_temp.id('d1'), pg_temp.id('c2'), current_date, '00:00') ->> 'status', 'unchanged',
  'the same again'
);
select pg_temp.login('b');
select is(
  public.give_pet_dose(pg_temp.id('d2'), pg_temp.id('c2'), current_date, '00:00') ->> 'error', 'already_given',
  'never twice, by another member'
);
select results_eq(
  $$select dose_id, given_by from public.my_pet_doses(current_date, current_date) order by dose_time$$,
  $$values (pg_temp.id('d1'), 'Anna'), (null, null)$$, 'who gave it'
);
select is(
  public.give_pet_dose(pg_temp.id('d1'), pg_temp.id('c2'), current_date - 1, '00:00') ->> 'error', 'invalid_dose_id',
  'an id is of one dose'
);
select is(
  public.give_pet_dose(pg_temp.id('d3'), pg_temp.id('c2'), current_date, '12:00') ->> 'error', 'dose_not_expected',
  'only at its times'
);
select is(
  public.give_pet_dose(pg_temp.id('d3'), pg_temp.id('c2'), current_date + 2, '00:00') ->> 'error', 'dose_not_expected',
  'not in the future'
);
select throws_ok(
  $$insert into public.pet_doses (id, household_id, medicine_id, dose_date, dose_time)
    values (pg_temp.id('d3'), pg_temp.id('f1'), pg_temp.id('c2'), current_date, '12:00')$$,
  '42501', null, 'only with the function'
);
select lives_ok(
  $$update public.pet_doses set deleted_at = now() where id = pg_temp.id('d1')$$, 'undone, by anybody'
);
select is(
  public.give_pet_dose(pg_temp.id('d2'), pg_temp.id('c2'), current_date, '00:00') ->> 'status', 'ok', 'and given again'
);

-- The next one and the hub
select is(
  (select next_date from public.my_pet_next_doses(current_date) where medicine_id = pg_temp.id('c1')),
  greatest(current_date, date '2031-05-01'), 'from its first day'
);
select is((select to_do from public.my_pet_summary(current_date)), 0, 'without a time no doses');
select is((select to_do from public.my_pet_summary(current_date, '23:59:58')), 0, 'the one later does not count');
select is((select to_do from public.my_pet_summary(current_date, '23:59:59')), 1, 'the one passed does');
select is(
  (select next_date from public.my_pet_next_doses(current_date) where medicine_id = pg_temp.id('c2')),
  current_date, 'today, for the one left'
);
select results_eq(
  $$select dose_date, dose_time, given_by from public.my_pet_last_doses(pg_temp.id('c2'), current_date, '12:00') limit 2$$,
  $$values (current_date, time '00:00', 'Bruno'), (current_date - 1, time '23:59:59', null)$$,
  'the last ones, without the ones still to come'
);
select is(
  (select count(*)::int from public.my_pet_last_doses(pg_temp.id('c2'), current_date, '12:00')), 7,
  'back to the first day'
);
update public.pet_medicines set end_date = current_date + 1 where id = pg_temp.id('c2');
select is(
  (select count(*)::int from public.my_pet_doses(current_date - 5, current_date)), 8,
  'another last day changes nothing before'
);
select is(
  (select count(*)::int from public.my_pet_last_doses(pg_temp.id('c2'), current_date + 60, '12:00')), 10,
  'also when it has been over for long'
);
update public.pet_medicines set end_date = null, times = '{12:00}' where id = pg_temp.id('c2');
select is(
  (select count(*)::int from public.my_pet_doses(current_date - 5, current_date - 1)), 0,
  'after a change the days before are not forgotten doses'
);
select is(
  (select count(*)::int from public.my_pet_doses(current_date, current_date) where dose_id is not null), 1,
  'and the ones given stay'
);
update public.pet_medicines set suspended = true where id = pg_temp.id('c2');
select is_empty(
  $$select * from public.my_pet_next_doses(current_date) where medicine_id = pg_temp.id('c2')$$, 'none while suspended'
);
select is(
  public.give_pet_dose(pg_temp.id('d4'), pg_temp.id('c2'), current_date, '12:00') ->> 'error', 'dose_not_expected',
  'nor given'
);
select is(
  (select count(*)::int from public.my_pet_last_doses(pg_temp.id('c2'), current_date, '23:59')), 1,
  'the ones given still read'
);
reset role;
update public.pet_medicines set expected_since = now() - interval '5 days' where id = pg_temp.id('c2');
set local role authenticated;
update public.pet_medicines set suspended = false where id = pg_temp.id('c2');
select is(
  (select count(*)::int from public.my_pet_doses(current_date - 5, current_date - 1)), 0,
  'after a suspension it starts again'
);

-- Another household
select pg_temp.login('d');
select is_empty('select * from public.pet_medicines', 'another household reads nothing');
select is_empty('select * from public.pet_doses', 'nor the doses');
select is(
  public.give_pet_dose(pg_temp.id('d4'), pg_temp.id('c1'), current_date, '08:00') ->> 'error', 'not_found',
  'and gives none'
);

-- The notice, on invented days of 2031 (in May Italy is two hours ahead)
reset role;
update public.pet_medicines set expected_since = '2031-05-01' where id = pg_temp.id('c1');
create function pg_temp.told()
returns table (who text, data jsonb)
language sql
as $$
  select p.display_name, n.data
  from public.notifications n join public.profiles p on p.id = n.user_id
  where n.kind = 'pet_doses'
  order by p.display_name
$$;
select ok(
  not has_function_privilege('authenticated', 'public.notify_pet_doses(timestamptz)', 'execute'),
  'nobody else queues them'
);
select is(public.notify_pet_doses('2031-05-10 06:00Z'), 0, 'with the feature off nothing');
insert into public.development_features (household_id, feature) values (pg_temp.id('f1'), 'pets');
select is(public.notify_pet_doses('2031-05-10 05:59Z'), 0, 'not before its time');
select public.notify_pet_doses('2031-05-10 06:00Z');
select results_eq(
  'select * from pg_temp.told()',
  $$select who, jsonb_build_object(
      'slot', '2031-05-10 08:00:00', 'count', 1, 'pet', pg_temp.id('1'), 'pet_name', 'Fido',
      'name', 'Sciroppo Finto', 'dose', '5 ml', 'medicines', jsonb_build_array(pg_temp.id('c1'))
    ) from unnest(array['Anna', 'Bruno']) as who$$,
  'at its time, to every member'
);
select is(public.notify_pet_doses('2031-05-10 06:01Z'), 0, 'once');
insert into public.pet_doses (id, household_id, medicine_id, dose_date, dose_time)
values (pg_temp.id('d9'), pg_temp.id('f1'), pg_temp.id('c1'), '2031-05-10', '20:00');
select is(public.notify_pet_doses('2031-05-10 18:00Z'), 0, 'not when somebody gave it');
update public.pet_medicines set times = '{08:00}', expected_since = '2031-05-01', suspended = false
where id = pg_temp.id('c2');
update public.pet_medicines set expected_since = '2031-05-01' where household_id = pg_temp.id('f1');
select public.notify_pet_doses('2031-05-11 06:03Z');
select is(
  (select count(*)::int from pg_temp.told() where data - 'medicines' = '{"slot": "2031-05-11 08:00:00", "count": 2}'),
  2, 'one for all the ones of the same time'
);
update public.pet_medicines set suspended = true where id = pg_temp.id('c2');
select public.notify_pet_doses('2031-05-12 06:00Z');
select is(
  (select count(*)::int from pg_temp.told() where data ->> 'slot' = '2031-05-12 08:00:00' and data ->> 'name' = 'Sciroppo Finto'),
  2, 'not for one suspended'
);
-- The 30th of March 2031 at 02:00 it is already 03:00.
update public.pet_medicines set times = '{02:30}', start_date = '2031-03-01' where id = pg_temp.id('c1');
update public.pet_medicines set expected_since = '2031-03-01' where id = pg_temp.id('c1');
select is(public.notify_pet_doses('2031-03-30 01:30Z'), 2, 'also in the hour that the clocks skip');

-- Its sending: not late, nor when it was given meanwhile
create function pg_temp.claimed(a_slot text)
returns int
language sql
as $$ select count(*)::int from public.claim_notifications() c where c.data ->> 'slot' = a_slot $$;
select is(pg_temp.claimed('2031-05-12 08:00:00'), 2, 'sent at once');
update public.notifications set next_attempt_at = now() where kind = 'pet_doses' and status = 'pending';
insert into public.pet_doses (id, household_id, medicine_id, dose_date, dose_time)
values (pg_temp.id('da'), pg_temp.id('f1'), pg_temp.id('c1'), '2031-05-12', '08:00');
update public.notifications set created_at = now() - interval '31 minutes'
where kind = 'pet_doses' and data ->> 'slot' = '2031-03-30 02:30:00';
select is(pg_temp.claimed('2031-05-12 08:00:00'), 0, 'not again when it was given');
select is(
  (select count(*)::int from public.notifications where data ->> 'slot' = '2031-03-30 02:30:00' and status = 'failed'),
  2, 'nor half an hour late'
);

update public.pet_medicines set notify = false where household_id = pg_temp.id('f1');
select is(public.notify_pet_doses('2031-05-13 00:30Z'), 0, 'not when it is turned off');

select * from finish();
rollback;
