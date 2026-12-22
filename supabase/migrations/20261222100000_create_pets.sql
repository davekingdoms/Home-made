-- Animals of the household (docs/spec/animali.md, docs/spec/schema.md 3).
--
-- Every active member of the household reads, adds, changes and deletes
-- them; a delete is logical (deleted_at), there is no hard delete. The
-- breed decides the coats: each breed comes with its own drawing and only
-- the colours of that breed. For now only the Labrador is drawn; a dog of
-- another breed is 'other', with no coat. One dog per household.

create table public.pets (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null
    default public.current_household_id()
    references public.households (id),
  name text not null
    constraint pets_name_length
    check (char_length(btrim(name)) between 1 and 40),
  species text not null
    constraint pets_species
    check (species in ('dog', 'cat', 'other')),
  -- Only dogs have a breed for now: a drawn one or 'other'.
  breed text
    constraint pets_breed
    check (
      (species = 'dog' and breed is not null and breed in ('labrador', 'other'))
      or (species <> 'dog' and breed is null)
    ),
  -- The coats of the breed: for the Labrador yellow ("Miele"), black
  -- ("Nero") and chocolate ("Marrone"); none for a breed not drawn.
  coat text
    constraint pets_coat
    check (
      (breed is not distinct from 'labrador' and coat is not null
        and coat in ('yellow', 'black', 'chocolate'))
      or (breed is distinct from 'labrador' and coat is null)
    ),
  -- Who added it: information only, no extra permission.
  created_by uuid default auth.uid()
    references public.profiles (id) on delete set null,
  deleted_at timestamptz,
  version int not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table public.pets is
  'Animals of a household: name, species, breed and coat of the breed; '
  'deleted_at for a logical delete.';

create index pets_household_id on public.pets (household_id);

-- One dog per household, among the ones not deleted.
create unique index pets_one_dog_per_household
  on public.pets (household_id)
  where species = 'dog' and deleted_at is null;

create trigger pets_touch_row
  before update on public.pets
  for each row execute function public.touch_row();

alter table public.pets enable row level security;

revoke all on table public.pets from anon, authenticated;

-- Active members read, add and change the animals of their household,
-- deleted ones included (the app shows the others). No hard delete; the
-- household and the author never change.
grant select on table public.pets to authenticated;
grant insert (name, species, breed, coat) on table public.pets
  to authenticated;
grant update (name, species, breed, coat, deleted_at) on table public.pets
  to authenticated;

create policy pets_select_household on public.pets
  for select to authenticated
  using (household_id = (select public.current_household_id()));

create policy pets_insert_household on public.pets
  for insert to authenticated
  with check (household_id = (select public.current_household_id()));

create policy pets_update_household on public.pets
  for update to authenticated
  using (household_id = (select public.current_household_id()))
  with check (household_id = (select public.current_household_id()));
