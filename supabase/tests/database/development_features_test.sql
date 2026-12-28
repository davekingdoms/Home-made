-- RLS of public.development_features. Invented users: Anna (a) and Bruno
-- (b) in "Casa di prova", Carla (c) in another household.
begin;

create extension if not exists pgtap with schema extensions;

select plan(11);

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
select policies_are(
  'public', 'development_features',
  array[
    'development_features_select_household',
    'development_features_insert_household',
    'development_features_delete_household'
  ],
  'development_features has select, insert and delete policies, no update'
);

-- Anna turns a feature on
set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000a');

select is_empty(
  $$select feature from public.development_features$$,
  'every feature starts off'
);
select lives_ok(
  $$insert into public.development_features (feature) values ('pets')$$,
  'a member turns a feature on'
);
select lives_ok(
  $$insert into public.development_features (feature) values ('pets')
    on conflict (household_id, feature) do nothing$$,
  'turning it on twice is no error'
);
select throws_ok(
  $$insert into public.development_features (feature) values ('unknown')$$,
  '23514', null, 'an unknown feature is refused'
);
select throws_ok(
  $$insert into public.development_features (feature, household_id)
    values ('pets', '00000000-0000-4000-8000-0000000000f2')$$,
  '42501', null, 'the household is not chosen by the app'
);

-- Carla, another household
select pg_temp.login('00000000-0000-4000-8000-00000000000c');

select is_empty(
  $$select feature from public.development_features$$,
  'another household does not see it'
);
select is_empty(
  $$delete from public.development_features returning feature$$,
  'another household does not turn it off'
);

-- Bruno, same household
select pg_temp.login('00000000-0000-4000-8000-00000000000b');

select results_eq(
  $$select household_id, feature from public.development_features$$,
  $$values ('00000000-0000-4000-8000-0000000000f1'::uuid, 'pets')$$,
  'it is on for the other members too'
);
select results_eq(
  $$delete from public.development_features where feature = 'pets'
    returning feature$$,
  $$values ('pets')$$,
  'another member turns it off'
);
select is_empty(
  $$select feature from public.development_features$$,
  'then it is off for everyone'
);

select * from finish();
rollback;
