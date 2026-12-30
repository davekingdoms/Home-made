-- The soft toy of the dog of the hub house (docs/spec/animali.md, sections
-- 1 and 3): with with_toy the drawn dog walks with a white soft toy in its
-- mouth, for the whole household, as its coat. The app reads it only for a
-- drawn breed and sends false for the others; there is no check, so an app
-- from before this column can still change the breed.

alter table public.pets
  add column with_toy boolean not null default false;

comment on column public.pets.with_toy is
  'Whether the drawn dog of the hub house carries a soft toy.';

grant insert (with_toy) on table public.pets to authenticated;
grant update (with_toy) on table public.pets to authenticated;
