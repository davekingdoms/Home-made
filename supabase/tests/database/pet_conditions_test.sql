-- The conditions of the animals, with their reminders and things done.
-- Invented data: Anna (a) in "Casa di prova", Dario (d) in another one.
begin;

create extension if not exists pgtap with schema extensions;

select plan(20);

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

-- Its own rows
select lives_ok(
  $$insert into public.pet_conditions (id, pet_id, name, start_date, note)
    values (pg_temp.id('c1'), pg_temp.id('1'), 'Dermatite', current_date - 20, 'Nota di prova')$$,
  'a condition going on'
);
select lives_ok(
  $$insert into public.pet_conditions (id, pet_id, name) values (pg_temp.id('c2'), pg_temp.id('2'), 'Otite')$$,
  'only the name is needed'
);
select results_eq(
  $$select household_id, created_by from public.pet_conditions where name = 'Dermatite'$$,
  $$values (pg_temp.id('f1'), pg_temp.id('a'))$$, 'household and author from the session'
);
select throws_ok(
  $$insert into public.pet_conditions (pet_id, name) values (pg_temp.id('1'), '  ')$$,
  '23514', null, 'with a name'
);
select throws_ok(
  $$insert into public.pet_conditions (pet_id, name, start_date)
    values (pg_temp.id('1'), 'Otite', current_date + 2)$$,
  '23514', null, 'not in the future'
);
select throws_ok(
  $$update public.pet_conditions set resolved_date = current_date - 21 where name = 'Dermatite'$$,
  '23514', null, 'not resolved before it starts'
);
select lives_ok(
  $$update public.pet_conditions set resolved_date = current_date where name = 'Dermatite'$$, 'resolved'
);
select lives_ok(
  $$update public.pet_conditions set resolved_date = null where name = 'Dermatite'$$, 'going on again'
);
select throws_ok(
  $$update public.pet_conditions set pet_id = pg_temp.id('2') where name = 'Dermatite'$$,
  '42501', null, 'always of the same animal'
);
select throws_ok(
  $$insert into public.pet_conditions (pet_id, name) values (pg_temp.id('3'), 'Otite')$$,
  '42501', null, 'not for an animal of another household'
);
select throws_ok(
  'delete from public.pet_conditions', '42501', null, 'only a logical delete'
);

-- Reminders and things done
select lives_ok(
  $$insert into public.pet_reminders (id, pet_id, kind, name, due_date, condition_id)
    values (pg_temp.id('b1'), pg_temp.id('1'), 'visit', 'Controllo', current_date, pg_temp.id('c1'))$$,
  'a reminder of a condition'
);
select throws_ok(
  $$update public.pet_reminders set condition_id = pg_temp.id('c2') where name = 'Controllo'$$,
  '23503', null, 'not the condition of another animal'
);
select public.complete_pet_reminder(pg_temp.id('b1'), 1, pg_temp.id('e1'), current_date);
select is(
  (select condition_id from public.pet_events where id = pg_temp.id('e1')),
  pg_temp.id('c1'), 'the thing done keeps it'
);
select lives_ok(
  $$insert into public.pet_events (id, pet_id, kind, name, event_date, condition_id)
    values (pg_temp.id('e2'), pg_temp.id('1'), 'surgery', 'Operazione', current_date, pg_temp.id('c1'))$$,
  'a thing done of a condition'
);
select throws_ok(
  $$update public.pet_events set kind = 'heat' where id = pg_temp.id('e2')$$,
  '23514', null, 'a heat belongs to none'
);
select lives_ok(
  $$update public.pet_events set condition_id = null where id = pg_temp.id('e2')$$, 'taken away'
);

-- Another household, and nobody
select pg_temp.login('d');
select is_empty('select * from public.pet_conditions', 'another household reads nothing');
select is_empty(
  $$update public.pet_conditions set name = 'Altro' returning id$$, 'and changes nothing'
);
reset role;
set local role anon;
select throws_ok('select * from public.pet_conditions', '42501', null, 'nor without an account');

select * from finish();
rollback;
