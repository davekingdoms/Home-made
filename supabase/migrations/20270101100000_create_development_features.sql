-- The features still being built that a household turned on
-- (docs/spec/impostazioni.md, I1 "In sviluppo"; docs/spec/schema.md 3).
--
-- One row per feature turned on, none when it is off. It holds for every
-- member of the household: any of them turns a feature on or off for all.
-- Only the dev build of the app reads it; the real app never does.

create table public.development_features (
  household_id uuid not null
    default public.current_household_id()
    references public.households (id) on delete cascade,
  feature text not null
    constraint development_features_feature
    check (feature in ('pets')),
  created_at timestamptz not null default now(),
  primary key (household_id, feature)
);

comment on table public.development_features is
  'Features still being built turned on by a household: a row is on, no row '
  'is off. Read only by the dev build of the app.';

alter table public.development_features enable row level security;

revoke all on table public.development_features from anon, authenticated;

-- The household comes from the session, never from the app.
grant select, delete on table public.development_features to authenticated;
grant insert (feature) on table public.development_features to authenticated;

create policy development_features_select_household
  on public.development_features
  for select to authenticated
  using (household_id = (select public.current_household_id()));

create policy development_features_insert_household
  on public.development_features
  for insert to authenticated
  with check (household_id = (select public.current_household_id()));

create policy development_features_delete_household
  on public.development_features
  for delete to authenticated
  using (household_id = (select public.current_household_id()));
