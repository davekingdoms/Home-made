-- The photo of the profile: the columns of profiles and the policies of the
-- bucket avatars. Invented users: Anna (a), Bruno (b) and Carla (c) in
-- "Casa di prova"; Dario (d) alone in his household.
begin;

create extension if not exists pgtap with schema extensions;

select plan(24);

-- Signs in as a user for the rest of the transaction.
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
  ('00000000-0000-4000-8000-00000000000c', 'authenticated', 'authenticated'),
  ('00000000-0000-4000-8000-00000000000d', 'authenticated', 'authenticated');
insert into public.profiles (id, display_name) values
  ('00000000-0000-4000-8000-00000000000a', 'Anna'),
  ('00000000-0000-4000-8000-00000000000b', 'Bruno'),
  ('00000000-0000-4000-8000-00000000000c', 'Carla'),
  ('00000000-0000-4000-8000-00000000000d', 'Dario');
insert into public.households (id, name, start_date, created_by) values
  ('00000000-0000-4000-8000-0000000000f1', 'Casa di prova', current_date - 30, '00000000-0000-4000-8000-00000000000a'),
  ('00000000-0000-4000-8000-0000000000f2', 'Casa di Dario', current_date - 30, '00000000-0000-4000-8000-00000000000d');
insert into public.members (household_id, user_id, start_date) values
  ('00000000-0000-4000-8000-0000000000f1', '00000000-0000-4000-8000-00000000000a', current_date - 30),
  ('00000000-0000-4000-8000-0000000000f1', '00000000-0000-4000-8000-00000000000b', current_date),
  ('00000000-0000-4000-8000-0000000000f1', '00000000-0000-4000-8000-00000000000c', current_date),
  ('00000000-0000-4000-8000-0000000000f2', '00000000-0000-4000-8000-00000000000d', current_date - 30);

-- The bucket
select results_eq(
  $$select public, file_size_limit, allowed_mime_types
    from storage.buckets where id = 'avatars'$$,
  $$values (false, 1048576::bigint, array['image/jpeg', 'image/webp'])$$,
  'the bucket is private, with at most 1 MB a photo'
);
select policies_are(
  'storage', 'objects',
  array['avatars_select_household', 'avatars_insert_own', 'avatars_delete_own'],
  'the files have no update policy'
);

-- Anna uploads her photo.
set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000a');

select is(
  (select avatar_source from public.profiles where id = '00000000-0000-4000-8000-00000000000a'),
  'google',
  'a profile starts with the photo of Google'
);
select lives_ok(
  $$insert into storage.objects (bucket_id, name) values
    ('avatars', '00000000-0000-4000-8000-00000000000a/10000000-0000-4000-8000-000000000001.jpg'),
    ('avatars', '00000000-0000-4000-8000-00000000000a/10000000-0000-4000-8000-000000000002.jpg')$$,
  'a user uploads into the own folder'
);
select throws_ok(
  $$insert into storage.objects (bucket_id, name) values
    ('avatars', '00000000-0000-4000-8000-00000000000b/10000000-0000-4000-8000-000000000003.jpg')$$,
  '42501', null,
  'a user cannot upload into the folder of another'
);
select throws_ok(
  $$insert into storage.objects (bucket_id, name) values
    ('avatars', '00000000-0000-4000-8000-00000000000a/photo.jpg')$$,
  '42501', null,
  'the name of a file is a uuid'
);
select throws_ok(
  $$insert into storage.objects (bucket_id, name) values
    ('avatars', '00000000-0000-4000-8000-00000000000a/x/10000000-0000-4000-8000-000000000003.jpg')$$,
  '42501', null,
  'a file has no folder inside the own one'
);
select lives_ok(
  $$update public.profiles set avatar_source = 'upload',
      avatar_path = '00000000-0000-4000-8000-00000000000a/10000000-0000-4000-8000-000000000002.jpg'
    where id = '00000000-0000-4000-8000-00000000000a'$$,
  'a user chooses the own photo'
);

-- The columns go together.
select throws_ok(
  $$update public.profiles set avatar_source = 'initial'
    where id = '00000000-0000-4000-8000-00000000000a'$$,
  '23514', null,
  'without the own photo there is no file'
);
select throws_ok(
  $$update public.profiles set avatar_path = null
    where id = '00000000-0000-4000-8000-00000000000a'$$,
  '23514', null,
  'the own photo has its file'
);
select throws_ok(
  $$update public.profiles set avatar_source = 'other', avatar_path = null
    where id = '00000000-0000-4000-8000-00000000000a'$$,
  '23514', null,
  'the source is one of the three'
);
select throws_ok(
  $$update public.profiles
    set avatar_path = '00000000-0000-4000-8000-00000000000b/10000000-0000-4000-8000-000000000002.jpg'
    where id = '00000000-0000-4000-8000-00000000000a'$$,
  '23514', null,
  'a profile cannot show the file of another account'
);

select is(
  (select count(*) from storage.objects where bucket_id = 'avatars'), 2::bigint,
  'the owner sees all the own files'
);

-- Bruno, in the same household
select pg_temp.login('00000000-0000-4000-8000-00000000000b');
select results_eq(
  $$select name from storage.objects where bucket_id = 'avatars'$$,
  $$values ('00000000-0000-4000-8000-00000000000a/10000000-0000-4000-8000-000000000002.jpg')$$,
  'a member sees only the photo shown by the profile'
);
select set_config('storage.allow_delete_query', 'true', true);
delete from storage.objects where bucket_id = 'avatars';
select is(
  (select count(*) from storage.objects where bucket_id = 'avatars'), 1::bigint,
  'a member cannot delete the photo of another'
);
update storage.objects set name = '00000000-0000-4000-8000-00000000000b/x.jpg'
  where bucket_id = 'avatars';
select is(
  (select count(*) from storage.objects
   where name like '00000000-0000-4000-8000-00000000000b/%'), 0::bigint,
  'a file never changes'
);

-- Dario, in another household
select pg_temp.login('00000000-0000-4000-8000-00000000000d');
select is_empty(
  $$select name from storage.objects where bucket_id = 'avatars'$$,
  'who is not in the household sees no photo'
);

-- Carla leaves: she sees no photo, and hers is hidden.
select pg_temp.login('00000000-0000-4000-8000-00000000000c');
insert into storage.objects (bucket_id, name) values
  ('avatars', '00000000-0000-4000-8000-00000000000c/10000000-0000-4000-8000-000000000004.jpg');
update public.profiles set avatar_source = 'upload',
    avatar_path = '00000000-0000-4000-8000-00000000000c/10000000-0000-4000-8000-000000000004.jpg'
  where id = '00000000-0000-4000-8000-00000000000c';
select is(
  (select count(*) from storage.objects where bucket_id = 'avatars'), 2::bigint,
  'Carla sees her photo and the one of Anna'
);
reset role;
update public.members set left_at = now()
  where user_id = '00000000-0000-4000-8000-00000000000c';
set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000c');
select results_eq(
  $$select name from storage.objects where bucket_id = 'avatars'$$,
  $$values ('00000000-0000-4000-8000-00000000000c/10000000-0000-4000-8000-000000000004.jpg')$$,
  'who left sees only the own photo'
);
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select is_empty(
  $$select name from storage.objects
    where name like '00000000-0000-4000-8000-00000000000c/%'$$,
  'the photo of who left is hidden'
);

-- Anna goes back to the initial and deletes her files.
select lives_ok(
  $$update public.profiles set avatar_source = 'initial', avatar_path = null
    where id = '00000000-0000-4000-8000-00000000000a'$$,
  'a user chooses the initial'
);
select lives_ok(
  $$delete from storage.objects where bucket_id = 'avatars'$$,
  'a user deletes the own files'
);
select is(
  (select count(*) from storage.objects where bucket_id = 'avatars'), 0::bigint,
  'no file is left'
);

-- Not signed in
reset role;
set local role anon;
select is_empty(
  $$select name from storage.objects where bucket_id = 'avatars'$$,
  'anon sees no photo'
);

select * from finish();
rollback;
