-- The health of the animals: sex and neutering, surgeries and heats.
-- Invented data: Anna (a) in "Casa di prova", Dario (d) in another one.
begin;

create extension if not exists pgtap with schema extensions;

select plan(24);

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
select pg_temp.id(s), 'authenticated', 'authenticated' from unnest(array['a', 'd']) as s;
insert into public.profiles (id, display_name)
values (pg_temp.id('a'), 'Anna'), (pg_temp.id('d'), 'Dario');
insert into public.households (id, name, start_date) values
  (pg_temp.id('f1'), 'Casa di prova', current_date - 30),
  (pg_temp.id('f2'), 'Altra casa', current_date - 30);
insert into public.members (household_id, user_id, start_date) values
  (pg_temp.id('f1'), pg_temp.id('a'), current_date - 30),
  (pg_temp.id('f2'), pg_temp.id('d'), current_date - 30);
insert into public.pets (id, household_id, name, species, breed) values
  (pg_temp.id('1'), pg_temp.id('f1'), 'Fido', 'dog', 'other'),
  (pg_temp.id('2'), pg_temp.id('f1'), 'Micia', 'cat', null),
  (pg_temp.id('3'), pg_temp.id('f2'), 'Birba', 'cat', null);

select pg_temp.login('a');
set local role authenticated;

-- Sex and neutering
select lives_ok(
  $$update public.pets set sex = 'male', neutered = true where name = 'Fido'$$, 'a neutered male'
);
select lives_ok(
  $$update public.pets set neutered = false where name = 'Micia'$$, 'neutering without the sex'
);
select throws_ok(
  $$update public.pets set sex = 'altro' where name = 'Fido'$$, '23514', null, 'only female or male'
);
select is_empty(
  $$update public.pets set sex = 'male' where name = 'Birba' returning id$$, 'not in another household'
);

-- Surgeries
select lives_ok(
  $$insert into public.pet_reminders (id, pet_id, kind, name, due_date)
    values (pg_temp.id('11'), pg_temp.id('1'), 'surgery', 'Operazione finta', current_date)$$,
  'a surgery to do'
);
select is(
  public.complete_pet_reminder(pg_temp.id('11'), 1, pg_temp.id('21'), current_date) ->> 'status',
  'ok', 'and done'
);
select is(
  (select kind from public.pet_events where id = pg_temp.id('21')), 'surgery', 'in the history too'
);
select throws_ok(
  $$insert into public.pet_reminders (id, pet_id, kind, name, due_date)
    values (pg_temp.id('12'), pg_temp.id('2'), 'heat', 'Calore', current_date)$$,
  '23514', null, 'a heat is not something to do'
);

-- Heats
select throws_ok(
  $$insert into public.pet_events (id, pet_id, kind, name, event_date)
    values (pg_temp.id('31'), pg_temp.id('1'), 'heat', 'Calore', current_date)$$,
  '42501', null, 'not for a male'
);
select throws_ok(
  $$insert into public.pet_events (id, pet_id, kind, name, event_date)
    values (pg_temp.id('31'), pg_temp.id('2'), 'heat', 'Calore', current_date)$$,
  '42501', null, 'nor without the sex'
);
update public.pets set sex = 'female' where name = 'Micia';
select lives_ok(
  $$insert into public.pet_events (id, pet_id, kind, name, event_date)
    values (pg_temp.id('31'), pg_temp.id('2'), 'heat', 'Calore', current_date - 10)$$,
  'for a female, without an end'
);
select lives_ok(
  $$update public.pet_events set end_date = current_date - 3 where id = pg_temp.id('31')$$,
  'the end comes later'
);
select throws_ok(
  $$update public.pet_events set end_date = current_date - 11 where id = pg_temp.id('31')$$,
  '23514', null, 'not before the start'
);
select throws_ok(
  $$update public.pet_events set end_date = current_date + 2 where id = pg_temp.id('31')$$,
  '23514', null, 'nor in the future'
);
select throws_ok(
  $$insert into public.pet_events (id, pet_id, kind, name, event_date, end_date)
    values (pg_temp.id('32'), pg_temp.id('2'), 'visit', 'Visita', current_date - 3, current_date)$$,
  '23514', null, 'only a heat has an end'
);
update public.pets set sex = 'male' where name = 'Micia';
select lives_ok(
  $$update public.pet_events set deleted_at = now() where id = pg_temp.id('31')$$,
  'a heat already there can go when the sex is corrected'
);

-- About when the next one comes
update public.pets set sex = 'female' where name in ('Micia', 'Fido');
update public.pets set neutered = false where name = 'Fido';
create function pg_temp.heat(short text, day date)
returns void
language sql
as $$
  insert into public.pet_events (id, pet_id, kind, name, event_date)
  values (gen_random_uuid(), pg_temp.id(short), 'heat', 'Calore', day)
$$;
select ok(
  not has_function_privilege('anon', 'public.my_pet_next_heats()', 'execute'),
  'only with an account'
);
select is_empty('select * from public.my_pet_next_heats()', 'without heats nothing');
select pg_temp.heat('1', '2024-01-10'), pg_temp.heat('2', '2024-01-10');
select results_eq(
  'select * from public.my_pet_next_heats()',
  $$values (pg_temp.id('1'), date '2024-08-10')$$,
  'one heat: seven months for a dog, nothing for a cat'
);
-- 200 days, then 180: 190 on average.
select pg_temp.heat('1', '2024-07-28'), pg_temp.heat('1', '2025-01-24');
select is(
  (select expected_date from public.my_pet_next_heats() where pet_id = pg_temp.id('1')),
  date '2025-08-02', 'the average of the intervals'
);
select pg_temp.heat('1', '2025-01-26'), pg_temp.heat('1', '2024-07-31');
select is(
  (select expected_date from public.my_pet_next_heats() where pet_id = pg_temp.id('1')),
  date '2025-08-02', 'the same heat written twice counts once'
);
select pg_temp.heat('2', '2024-01-30');
select is(
  (select expected_date from public.my_pet_next_heats() where pet_id = pg_temp.id('2')),
  date '2024-02-19', 'two are enough for a cat'
);
update public.pets set neutered = true where name = 'Fido';
select results_eq(
  'select pet_id from public.my_pet_next_heats()', $$values (pg_temp.id('2'))$$,
  'nothing once neutered'
);
select pg_temp.login('d');
select is_empty('select * from public.my_pet_next_heats()', 'nor for another household');

select * from finish();
rollback;
