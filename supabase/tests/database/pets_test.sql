-- RLS and rules of public.pets. Invented users: Anna (a) and Bruno (b) in
-- "Casa di prova", Carla (c) in another household.
begin;

create extension if not exists pgtap with schema extensions;

select plan(26);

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

insert into auth.users (id, aud, role) values
  ('00000000-0000-4000-8000-00000000000a', 'authenticated', 'authenticated'),
  ('00000000-0000-4000-8000-00000000000b', 'authenticated', 'authenticated'),
  ('00000000-0000-4000-8000-00000000000c', 'authenticated', 'authenticated');
insert into public.profiles (id, display_name) values
  ('00000000-0000-4000-8000-00000000000a', 'Anna'),
  ('00000000-0000-4000-8000-00000000000b', 'Bruno'),
  ('00000000-0000-4000-8000-00000000000c', 'Carla');
insert into public.households (id, name, start_date) values
  ('00000000-0000-4000-8000-0000000000f1', 'Casa di prova', current_date - 30),
  ('00000000-0000-4000-8000-0000000000f2', 'Altra casa', current_date - 30);
insert into public.members (household_id, user_id, start_date) values
  ('00000000-0000-4000-8000-0000000000f1', '00000000-0000-4000-8000-00000000000a', current_date - 30),
  ('00000000-0000-4000-8000-0000000000f1', '00000000-0000-4000-8000-00000000000b', current_date - 30),
  ('00000000-0000-4000-8000-0000000000f2', '00000000-0000-4000-8000-00000000000c', current_date - 30);

-- Structure
select has_table('public', 'pets', 'pets exists');
select ok(
  (select relrowsecurity from pg_class where oid = 'public.pets'::regclass),
  'RLS is enabled on pets'
);
select policies_are(
  'public', 'pets',
  array['pets_select_household', 'pets_insert_household', 'pets_update_household'],
  'pets has select, insert and update policies, no delete'
);

-- Anna adds a yellow Labrador to her household
set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000a');

select lives_ok(
  $$insert into public.pets (name, species, breed, coat)
    values ('Fido', 'dog', 'labrador', 'yellow')$$,
  'a member adds a Labrador'
);
select results_eq(
  $$select household_id, created_by from public.pets
    where name = 'Fido'$$,
  $$values ('00000000-0000-4000-8000-0000000000f1'::uuid,
            '00000000-0000-4000-8000-00000000000a'::uuid)$$,
  'the household and the author come from the session'
);
select results_eq(
  $$select with_toy from public.pets where name = 'Fido'$$,
  $$values (false)$$,
  'without a choice there is no soft toy'
);
select throws_ok(
  $$update public.pets set with_toy = null where name = 'Fido'$$,
  '23502', null, 'the soft toy is there or not'
);
select lives_ok(
  $$insert into public.pets (name, species) values ('Micia', 'cat')$$,
  'a member adds a cat, with no breed'
);

-- Rules of species, breed and coat
select throws_ok(
  $$insert into public.pets (name, species) values ('  ', 'cat')$$,
  '23514', null, 'an empty name is refused'
);
select throws_ok(
  $$insert into public.pets (name, species, breed) values ('Tigre', 'cat', 'labrador')$$,
  '23514', null, 'a cat has no breed'
);
select throws_ok(
  $$insert into public.pets (name, species, coat) values ('Tigre', 'cat', 'yellow')$$,
  '23514', null, 'a cat has no coat'
);
select throws_ok(
  $$insert into public.pets (name, species, breed, coat) values ('Rex', 'dog', 'labrador', 'grey')$$,
  '23514', null, 'a Labrador has only its coats'
);
select throws_ok(
  $$insert into public.pets (name, species, breed) values ('Rex', 'dog', 'labrador')$$,
  '23514', null, 'a Labrador needs a coat'
);
select throws_ok(
  $$insert into public.pets (name, species, breed, coat) values ('Rex', 'dog', 'other', 'yellow')$$,
  '23514', null, 'a breed not drawn has no coat'
);
select throws_ok(
  $$insert into public.pets (name, species) values ('Rex', 'dog')$$,
  '23514', null, 'a dog needs a breed'
);
select throws_ok(
  $$insert into public.pets (name, species, breed) values ('Rex', 'dog', 'other')$$,
  '23505', null, 'one dog per household'
);
select throws_ok(
  $$insert into public.pets (name, species, household_id)
    values ('Intruso', 'cat', '00000000-0000-4000-8000-0000000000f2')$$,
  '42501', null, 'the household is not chosen by the app'
);

-- Bruno, same household, changes and deletes
select pg_temp.login('00000000-0000-4000-8000-00000000000b');

select results_eq(
  $$select count(*)::int from public.pets$$,
  $$values (2)$$,
  'another member reads the animals of the household'
);
select lives_ok(
  $$update public.pets set coat = 'chocolate'
    where name = 'Fido'$$,
  'another member changes the coat'
);
select results_eq(
  $$update public.pets set with_toy = true
    where name = 'Fido' returning with_toy$$,
  $$values (true)$$,
  'another member gives it the soft toy'
);
select lives_ok(
  $$update public.pets set deleted_at = now()
    where name = 'Fido'$$,
  'another member deletes it, logically'
);
select lives_ok(
  $$insert into public.pets (name, species, breed) values ('Rex', 'dog', 'other')$$,
  'with the dog deleted another one can be added'
);
select throws_ok(
  $$delete from public.pets where name = 'Micia'$$,
  '42501', null, 'no hard delete'
);
select throws_ok(
  $$update public.pets set household_id = '00000000-0000-4000-8000-0000000000f2'
    where name = 'Micia'$$,
  '42501', null, 'the household never changes'
);

-- Carla, another household
select pg_temp.login('00000000-0000-4000-8000-00000000000c');

select is_empty(
  $$select id from public.pets$$,
  'another household reads none'
);
select results_eq(
  $$with changed as (
      update public.pets set name = 'Preso'
      where name = 'Micia' returning id
    ) select count(*)::int from changed$$,
  $$values (0)$$,
  'another household changes none'
);

select * from finish();
rollback;
