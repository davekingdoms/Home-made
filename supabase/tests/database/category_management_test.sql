-- Managing categories and tags (docs/spec/impostazioni.md, I6 and I7;
-- docs/spec/schema.md, 8): archiving with the subcategories, merging, the
-- system categories. Invented users: Anna (a1) and Bruno (b1) in "Casa di
-- prova", Dario without a household.
begin;

create extension if not exists pgtap with schema extensions;

select plan(33);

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

create function pg_temp.check_deferred()
returns void
language plpgsql
as $$
begin
  set constraints all immediate;
  set constraints all deferred;
end;
$$;

create function pg_temp.cash_of(member_id uuid)
returns uuid
language sql
security definer
as $$
  select a.id from public.accounts a where a.owner_member_id = cash_of.member_id and a.kind = 'cash'
$$;

create function pg_temp.first_line(transaction_id uuid)
returns uuid
language sql
security definer
as $$
  select l.id from public.transaction_lines l
  where l.transaction_id = first_line.transaction_id and l.position = 1
$$;

create function pg_temp.category(kind text, parent_name text, name text)
returns uuid
language sql
security definer
as $$
  select c.id
  from public.categories c
  left join public.categories p on p.id = c.parent_id
  where c.kind = category.kind
    and c.name = category.name
    and p.name is not distinct from category.parent_name
$$;

insert into auth.users (id, aud, role) values
  ('00000000-0000-4000-8000-00000000000a', 'authenticated', 'authenticated'),
  ('00000000-0000-4000-8000-00000000000b', 'authenticated', 'authenticated'),
  ('00000000-0000-4000-8000-00000000000d', 'authenticated', 'authenticated');
insert into public.profiles (id, display_name) values
  ('00000000-0000-4000-8000-00000000000a', 'Anna'),
  ('00000000-0000-4000-8000-00000000000b', 'Bruno'),
  ('00000000-0000-4000-8000-00000000000d', 'Dario');
insert into public.households (id, name, start_date) values
  ('00000000-0000-4000-8000-0000000000f1', 'Casa di prova', current_date - 60);
insert into public.members (id, household_id, user_id, start_date) values
  ('00000000-0000-4000-8000-0000000000a1', '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-00000000000a', current_date - 60),
  ('00000000-0000-4000-8000-0000000000b1', '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-00000000000b', current_date - 60);

-- One expense of Anna and one of Bruno, on their cash: neither sees the
-- other's.
insert into public.transactions (
  id, household_id, account_id, source, entered_by_member_id, paid_by_member_id, movement_date, amount_cents, currency, counterparty
) values
  ('00000000-0000-4000-8000-000000000101', '00000000-0000-4000-8000-0000000000f1',
   pg_temp.cash_of('00000000-0000-4000-8000-0000000000a1'), 'manual',
   '00000000-0000-4000-8000-0000000000a1', '00000000-0000-4000-8000-0000000000a1', current_date - 5, -1000, 'EUR', 'Negozio di prova'),
  ('00000000-0000-4000-8000-000000000102', '00000000-0000-4000-8000-0000000000f1',
   pg_temp.cash_of('00000000-0000-4000-8000-0000000000b1'), 'manual',
   '00000000-0000-4000-8000-0000000000b1', '00000000-0000-4000-8000-0000000000b1', current_date - 4, -2000, 'EUR', 'Mercato di prova');
select pg_temp.check_deferred();

-- Personal subcategories of Persona: p1 of Anna, p2 of Bruno.
insert into public.categories (id, household_id, parent_id, name, kind, scope, owner_member_id) values
  ('00000000-0000-4000-8000-0000000000c1', '00000000-0000-4000-8000-0000000000f1',
   pg_temp.category('expense', null, 'Persona'), 'Di Anna', 'expense', 'personal',
   '00000000-0000-4000-8000-0000000000a1'),
  ('00000000-0000-4000-8000-0000000000c2', '00000000-0000-4000-8000-0000000000f1',
   pg_temp.category('expense', null, 'Persona'), 'Di Bruno', 'expense', 'personal',
   '00000000-0000-4000-8000-0000000000b1');
-- Tags: two shared, one personal of each.
insert into public.tags (id, household_id, name, scope, owner_member_id) values
  ('00000000-0000-4000-8000-0000000000d1', '00000000-0000-4000-8000-0000000000f1', 'Vacanza', 'shared', null),
  ('00000000-0000-4000-8000-0000000000d2', '00000000-0000-4000-8000-0000000000f1', 'Vacanze', 'shared', null),
  ('00000000-0000-4000-8000-0000000000d3', '00000000-0000-4000-8000-0000000000f1', 'Anna', 'personal',
   '00000000-0000-4000-8000-0000000000a1'),
  ('00000000-0000-4000-8000-0000000000d4', '00000000-0000-4000-8000-0000000000f1', 'Bruno', 'personal',
   '00000000-0000-4000-8000-0000000000b1');
-- Anna's line has both the shared tags, Bruno's only the first.
insert into public.line_tags (line_id, tag_id) values
  (pg_temp.first_line('00000000-0000-4000-8000-000000000101'), '00000000-0000-4000-8000-0000000000d1'),
  (pg_temp.first_line('00000000-0000-4000-8000-000000000101'), '00000000-0000-4000-8000-0000000000d2'),
  (pg_temp.first_line('00000000-0000-4000-8000-000000000102'), '00000000-0000-4000-8000-0000000000d1');

-- How many categories under a macro of the expenses are not archived.
create function pg_temp.active_under(macro text)
returns int
language sql
security definer
as $$
  select count(*)::int from public.categories c
  where c.parent_id = pg_temp.category('expense', null, macro) and c.archived_at is null
$$;
create function pg_temp.archived(category_id uuid)
returns boolean
language sql
security definer
as $$
  select c.archived_at is not null from public.categories c where c.id = archived.category_id
$$;

-- Cosmetici was archived earlier, on its own.
update public.categories set archived_at = now() - interval '3 days'
where id = pg_temp.category('expense', 'Persona', 'Cosmetici');

set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000a');

-- Archiving
select throws_ok(
  $$update public.categories set archived_at = now()
    where id = pg_temp.category('expense', 'Cibo', 'Delivery')$$,
  '42501', null, 'a direct update does not archive'
);
select lives_ok(
  $$select public.archive_category(pg_temp.category('expense', 'Cibo', 'Delivery'), true)$$,
  'a member archives a shared subcategory'
);
select ok(pg_temp.archived(pg_temp.category('expense', 'Cibo', 'Delivery')), 'it is archived');
select ok(not pg_temp.archived(pg_temp.category('expense', null, 'Cibo')), 'its macro is not');
select lives_ok(
  $$select public.archive_category(pg_temp.category('expense', null, 'Persona'), true)$$,
  'a member archives a macro'
);
select is(pg_temp.active_under('Persona'), 0,
  'its subcategories go with it, also the personal ones of the other members');
select throws_ok(
  $$insert into public.categories (household_id, parent_id, name, kind, scope)
    values ('00000000-0000-4000-8000-0000000000f1', pg_temp.category('expense', null, 'Persona'),
            'Nuova', 'expense', 'shared')$$,
  '23514', null, 'no new subcategory under an archived macro'
);
select throws_ok(
  $$update public.categories set parent_id = pg_temp.category('expense', null, 'Persona')
    where id = pg_temp.category('expense', 'Cibo', 'Ristoranti')$$,
  '23514', null, 'no subcategory moves under an archived macro'
);
select lives_ok(
  $$select public.archive_category(pg_temp.category('expense', null, 'Persona'), false)$$,
  'the macro comes back'
);
select is(pg_temp.active_under('Persona'), 7, 'with the subcategories archived with it');
select ok(pg_temp.archived(pg_temp.category('expense', 'Persona', 'Cosmetici')),
  'not with the one archived before');
select public.archive_category(pg_temp.category('expense', null, 'Salute'), true);
select public.archive_category(pg_temp.category('expense', 'Salute', 'Farmaci'), false);
select ok(not pg_temp.archived(pg_temp.category('expense', null, 'Salute')),
  'a subcategory brought back brings back its macro');
select is(pg_temp.active_under('Salute'), 1, 'and not its sisters');
insert into public.categories (household_id, parent_id, name, kind, scope)
values ('00000000-0000-4000-8000-0000000000f1', pg_temp.category('expense', null, 'Cibo'),
        'Pasti a casa', 'expense', 'shared');
update public.categories set name = 'delivery' where id = pg_temp.category('expense', 'Cibo', 'Pasti a casa');
select throws_ok(
  $$select public.archive_category(pg_temp.category('expense', 'Cibo', 'Delivery'), false)$$,
  '23505', null, 'the name was taken meanwhile'
);
select throws_ok(
  $$select public.archive_category(pg_temp.category('expense', 'Varie', 'Differenza di cassa'), true)$$,
  'P0001', 'category_not_archivable', 'Differenza di cassa is not archived'
);
select throws_ok(
  $$select public.archive_category(pg_temp.category('expense', null, 'Varie'), true)$$,
  'P0001', 'category_not_archivable', 'nor the macro that holds it'
);
select throws_ok(
  $$select public.archive_category('00000000-0000-4000-8000-0000000000c2', true)$$,
  'P0001', 'category_not_archivable', 'nor a personal category of another member'
);
select throws_ok(
  $$update public.categories set name = 'Ammanchi'
    where id = pg_temp.category('expense', 'Varie', 'Differenza di cassa')$$,
  '23514', null, 'Differenza di cassa keeps its name'
);
select throws_ok(
  $$update public.categories set parent_id = pg_temp.category('expense', null, 'Finanza')
    where id = pg_temp.category('expense', 'Varie', 'Differenza di cassa')$$,
  '23514', null, 'and its macro'
);

-- Merging categories
select throws_ok(
  $$select public.merge_categories(pg_temp.category('expense', 'Persona', 'Estetista'),
                                   '00000000-0000-4000-8000-0000000000c1')$$,
  'P0001', 'category_not_mergeable', 'a shared category does not go into a personal one'
);
select throws_ok(
  $$select public.merge_categories(pg_temp.category('expense', 'Persona', 'Estetista'),
                                   pg_temp.category('expense', null, 'Casa'))$$,
  'P0001', 'category_not_mergeable', 'nor into a macro with subcategories'
);
select lives_ok(
  $$select public.merge_categories('00000000-0000-4000-8000-0000000000c1',
                                   pg_temp.category('expense', 'Persona', 'Estetista'))$$,
  'a personal one goes into a shared one'
);
select lives_ok(
  $$select public.archive_category('00000000-0000-4000-8000-0000000000c1', false)$$,
  'a merged category can come back'
);
select is(
  (select c.merged_into_id from public.categories c where c.id = '00000000-0000-4000-8000-0000000000c1'),
  null, 'and is no longer merged'
);

-- Merging tags
reset role;
create temp table versions as
  select l.id, l.version from public.transaction_lines l;
set local role authenticated;
select throws_ok(
  $$select public.merge_tags('00000000-0000-4000-8000-0000000000d1', '00000000-0000-4000-8000-0000000000d3')$$,
  'P0001', 'tag_not_mergeable', 'a shared tag does not go into a personal one'
);
select throws_ok(
  $$select public.merge_tags('00000000-0000-4000-8000-0000000000d4', '00000000-0000-4000-8000-0000000000d1')$$,
  'P0001', 'tag_not_mergeable', 'nor the personal tag of another member into a shared one'
);
select throws_ok(
  $$select public.merge_tags('00000000-0000-4000-8000-0000000000d1', '00000000-0000-4000-8000-0000000000d1')$$,
  'P0001', 'tag_not_mergeable', 'nor a tag into itself'
);
select lives_ok(
  $$select public.merge_tags('00000000-0000-4000-8000-0000000000d1', '00000000-0000-4000-8000-0000000000d2');
    select pg_temp.check_deferred()$$,
  'a member merges two shared tags'
);
reset role;
select set_eq(
  $$select l.transaction_id, lt.tag_id from public.line_tags lt
    join public.transaction_lines l on l.id = lt.line_id$$,
  $$values ('00000000-0000-4000-8000-000000000101'::uuid, '00000000-0000-4000-8000-0000000000d2'::uuid),
           ('00000000-0000-4000-8000-000000000102', '00000000-0000-4000-8000-0000000000d2')$$,
  'every line has the other tag once, also the one the caller does not see'
);
select is(
  (select count(*)::int from public.transaction_lines l join versions v on v.id = l.id
   where l.version = v.version + 1),
  2, 'the version of those lines goes up by one'
);
select ok(
  (select t.archived_at is not null from public.tags t where t.id = '00000000-0000-4000-8000-0000000000d1'),
  'the merged tag is archived'
);

-- Who is not a member
set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000d');
select throws_ok(
  $$select public.archive_category('00000000-0000-4000-8000-0000000000c1', true)$$,
  'P0001', 'not_member', 'archiving is for the members'
);
select throws_ok(
  $$select public.merge_tags('00000000-0000-4000-8000-0000000000d2', '00000000-0000-4000-8000-0000000000d1')$$,
  'P0001', 'not_member', 'merging tags too'
);

select * from finish();
rollback;
