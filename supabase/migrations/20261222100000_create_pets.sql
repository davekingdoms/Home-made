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

-- The demo accounts (20261123100000_add_demo_accounts.sql) empty the
-- households left without members: their animals go too. Same function,
-- with the delete of pets before the invites.
create or replace function public.delete_my_demo_account()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_is_demo boolean;
  v_member record;
  v_household_id uuid;
begin
  if not public.demo_accounts_enabled() then
    raise exception 'demo_disabled';
  end if;

  -- A second call after a lost answer: the account is already gone.
  if v_user_id is not null
    and not exists (select 1 from auth.users u where u.id = v_user_id)
  then
    return;
  end if;

  select p.is_demo into v_is_demo
  from public.profiles p
  where p.id = v_user_id
  for update;

  if not coalesce(v_is_demo, false) then
    raise exception 'not_demo';
  end if;

  for v_member in
    select m.id, m.household_id
    from public.members m
    where m.user_id = v_user_id
      and m.left_at is null
  loop
    v_household_id := v_member.household_id;

    -- Locked as redeem_invite and create_invite lock it: nobody joins while
    -- the other members are counted.
    perform 1 from public.households h where h.id = v_household_id for update;

    if exists (
      select 1
      from public.members m
      where m.household_id = v_household_id
        and m.left_at is null
        and m.id <> v_member.id
    ) then
      update public.members m
      set left_at = now()
      where m.id = v_member.id;
      continue;
    end if;

    -- Movements and raw rows point to each other: the raw rows let go first.
    update public.bank_raw_transactions r
    set transaction_id = null
    where r.account_id in (
      select a.id from public.accounts a where a.household_id = v_household_id
    );

    delete from public.advance_repayments ar
    where ar.line_id in (
        select l.id from public.transaction_lines l where l.household_id = v_household_id
      )
      or ar.advance_id in (
        select ad.id
        from public.advances ad
        join public.contacts c on c.id = ad.contact_id
        where c.household_id = v_household_id
      );

    delete from public.advances ad
    where ad.line_id in (
        select l.id from public.transaction_lines l where l.household_id = v_household_id
      )
      or ad.contact_id in (
        select c.id from public.contacts c where c.household_id = v_household_id
      );

    delete from public.line_tags lt
    where lt.line_id in (
      select l.id from public.transaction_lines l where l.household_id = v_household_id
    );

    delete from public.line_shares s where s.household_id = v_household_id;
    delete from public.transaction_lines l where l.household_id = v_household_id;
    delete from public.transfers t where t.household_id = v_household_id;
    delete from public.settlements s where s.household_id = v_household_id;

    delete from public.piggy_bank_entries e
    where e.piggy_bank_id in (
      select pb.id from public.piggy_banks pb where pb.household_id = v_household_id
    );
    delete from public.piggy_bank_members pm
    where pm.piggy_bank_id in (
      select pb.id from public.piggy_banks pb where pb.household_id = v_household_id
    );
    delete from public.piggy_banks pb where pb.household_id = v_household_id;

    delete from public.transactions t where t.household_id = v_household_id;

    delete from public.installment_plan_shares ps
    where ps.plan_id in (
      select ip.id from public.installment_plans ip where ip.household_id = v_household_id
    );
    delete from public.installment_plans ip where ip.household_id = v_household_id;

    delete from public.bank_raw_transactions r
    where r.account_id in (
      select a.id from public.accounts a where a.household_id = v_household_id
    );
    delete from public.account_balances b
    where b.account_id in (
      select a.id from public.accounts a where a.household_id = v_household_id
    );
    -- The rows of the accounts in sync_runs go in cascade.
    delete from public.accounts a where a.household_id = v_household_id;

    -- The rows of the connections in sync_runs go in cascade.
    delete from public.bank_connections c
    where c.member_id in (
      select m.id from public.members m where m.household_id = v_household_id
    );
    delete from public.bank_link_requests r
    where r.member_id in (
      select m.id from public.members m where m.household_id = v_household_id
    );

    delete from public.contacts c where c.household_id = v_household_id;
    delete from public.initial_balances b where b.household_id = v_household_id;
    -- The weights go in cascade.
    delete from public.default_share_sets s where s.household_id = v_household_id;
    delete from public.tags t where t.household_id = v_household_id;
    delete from public.categories c where c.household_id = v_household_id;
    delete from public.pets p where p.household_id = v_household_id;
    delete from public.invites i where i.household_id = v_household_id;
    delete from public.members m where m.household_id = v_household_id;
    delete from public.households h where h.id = v_household_id;
  end loop;

  delete from auth.users u where u.id = v_user_id;
end;
$$;

comment on function public.delete_my_demo_account() is
  'Deletes the demo account of the caller and the households left without members, with all their data. Errors: demo_disabled, not_demo.';

revoke all on function public.delete_my_demo_account() from public, anon;
grant execute on function public.delete_my_demo_account() to authenticated;
