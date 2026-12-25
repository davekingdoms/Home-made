-- The photo of the profile: the one of the Google account, one of its own
-- or the initial of the name (docs/spec/schema.md, 3;
-- docs/spec/impostazioni.md, I2).

alter table public.profiles
  add column avatar_source text not null default 'google'
    constraint profiles_avatar_source_valid
    check (avatar_source in ('google', 'upload', 'initial')),
  add column avatar_path text,
  -- The own photo is a file of the account, and only while it is chosen.
  add constraint profiles_avatar_path_chosen
    check ((avatar_source = 'upload') = (avatar_path is not null)),
  add constraint profiles_avatar_path_own
    check (avatar_path ~ ('^' || id::text || '/[0-9a-f-]{36}\.jpg$'));

comment on column public.profiles.avatar_source is
  'Photo shown: google (avatar_url, or the initial without it), upload (avatar_path), initial.';
comment on column public.profiles.avatar_path is
  'File of the own photo in the bucket avatars: {user_id}/{uuid}.jpg.';

-- The photos: private, at most 1 MB each. A new photo has a new name, so a
-- file never changes and has no update.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', false, 1048576, array['image/jpeg', 'image/webp']);

-- The own files, and the photo shown by a profile the caller sees: the
-- policy of profiles decides, so who leaves the household hides the photo.
create policy avatars_select_household on storage.objects
  for select to authenticated
  using (
    bucket_id = 'avatars'
    and (
      (storage.foldername(name))[1] = (select auth.uid())::text
      or exists (
        select 1 from public.profiles p where p.avatar_path = objects.name
      )
    )
  );

create policy avatars_insert_own on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'avatars'
    and name ~ ('^' || (select auth.uid())::text || '/[0-9a-f-]{36}\.jpg$')
  );

create policy avatars_delete_own on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );
