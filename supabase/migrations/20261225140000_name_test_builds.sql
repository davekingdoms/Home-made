-- The test builds are announced too (docs/spec/notifiche.md): many of them
-- have the same version, so their name also says the build, "0.6.0 (66)".
alter table public.app_releases
  drop constraint app_releases_name,
  add constraint app_releases_name
    check (name ~ '^[0-9]+\.[0-9]+\.[0-9]+( \([0-9]+\))?$');
