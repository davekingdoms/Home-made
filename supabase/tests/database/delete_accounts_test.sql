-- Deletion of a manual account (docs/spec/conti.md, H2):
-- delete_manual_account with its movements, its transfers, the settlements
-- and the refunds linked, the errors, and what is left alone: the accounts
-- of the banks, the cash and the accounts of the others.
-- Invented users: Anna (a1), Bruno (b1) and Carla (c1) in "Casa di prova",
-- from 30 days ago; a former member (e9); Dario (d1) alone in another
-- household.
begin;

create extension if not exists pgtap with schema extensions;

select plan(46);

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

create function pg_temp.id(n int)
returns uuid
language sql
immutable
as $$
  select ('00000000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;

create function pg_temp.m(code text)
returns uuid
language sql
immutable
as $$
  select ('00000000-0000-4000-8000-0000000000' || code)::uuid
$$;

create function pg_temp.cash_of(member_id uuid)
returns uuid
language sql
security definer
as $$
  select a.id from public.accounts a where a.owner_member_id = cash_of.member_id and a.kind = 'cash'
$$;

-- A movement n on an account, as the server sees it.
create function pg_temp.movement(n int, account_id uuid, amount bigint, currency char(3) default 'EUR')
returns void
language sql
security definer
as $$
  insert into public.transactions (
    id, household_id, account_id, source, paid_by_member_id, entered_by_member_id,
    movement_date, amount_cents, currency, counterparty
  )
  select pg_temp.id(movement.n), a.household_id, a.id,
         case when a.kind in ('cash', 'manual') then 'manual' else 'bank' end,
         a.owner_member_id,
         case when a.kind in ('cash', 'manual') then a.owner_member_id end,
         current_date - 2, movement.amount, movement.currency,
         'Controparte di prova'
  from public.accounts a
  where a.id = movement.account_id
$$;

-- The first line of the movement n.
create function pg_temp.line(n int)
returns uuid
language sql
security definer
as $$
  select l.id from public.transaction_lines l
  where l.transaction_id = pg_temp.id(line.n) and l.position = 1
$$;

create function pg_temp.version(n int)
returns int
language sql
security definer
as $$
  select l.version from public.transaction_lines l
  where l.transaction_id = pg_temp.id(version.n) and l.position = 1
$$;

-- The line n as kind, settlement and shares ("a1:-2000").
create function pg_temp.info(n int)
returns text
language sql
security definer
as $$
  select coalesce(l.kind, '-') || ' ' || coalesce(l.category_id::text, '-') || ' '
    || (select count(*) from public.line_tags lt where lt.line_id = l.id) || ' '
    || (select string_agg(right(s.member_id::text, 2) || ':' || s.amount_cents, ',' order by s.member_id)
        from public.line_shares s where s.line_id = l.id)
  from public.transaction_lines l
  where l.id = pg_temp.line(info.n)
$$;

create function pg_temp.settlement_of(n int)
returns public.settlements
language sql
security definer
as $$
  select s.* from public.settlements s
  where s.deleted_at is null
    and pg_temp.id(settlement_of.n) in (s.payer_transaction_id, s.payee_transaction_id)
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
insert into public.households (id, name, start_date) values
  ('00000000-0000-4000-8000-0000000000f1', 'Casa di prova', current_date - 30),
  ('00000000-0000-4000-8000-0000000000f2', 'Altra casa di prova', current_date - 30);
insert into public.members (id, household_id, user_id, start_date, joined_at) values
  (pg_temp.m('a1'), '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-00000000000a', current_date - 30, now() - interval '3 days');
insert into public.members (id, household_id, user_id, start_date, joined_at) values
  (pg_temp.m('b1'), '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-00000000000b', current_date - 30, now() - interval '2 days');
insert into public.members (id, household_id, user_id, start_date, joined_at) values
  (pg_temp.m('c1'), '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-00000000000c', current_date - 30, now() - interval '1 day');
insert into public.members (id, household_id, user_id, start_date, left_at) values
  (pg_temp.m('e9'), '00000000-0000-4000-8000-0000000000f1', null, current_date - 30, now());
insert into public.members (id, household_id, user_id, start_date) values
  (pg_temp.m('d1'), '00000000-0000-4000-8000-0000000000f2',
   '00000000-0000-4000-8000-00000000000d', current_date - 30);

insert into public.bank_connections (id, member_id, aspsp_name, aspsp_country, uses_global_app, status) values
  ('00000000-0000-4000-8000-0000000000e1', pg_temp.m('a1'), 'Banca di Prova', 'IT', true, 'active');

-- Anna: a current account (c2) and four manual ones: c3 with movements, c4
-- with an advance, c6 empty and archived, c7 left alone. Bruno: a manual
-- account (c5).
insert into public.accounts (id, household_id, owner_member_id, kind, connection_id, currency, display_name) values
  (pg_temp.m('c2'), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('a1'), 'bank',
   '00000000-0000-4000-8000-0000000000e1', 'EUR', 'Conto di prova');
insert into public.accounts (
  id, household_id, owner_member_id, kind, currency, display_name, opening_balance_cents, archived_at
) values
  (pg_temp.m('c3'), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('a1'), 'manual', 'EUR',
   'Carta di prova', 10000, null),
  (pg_temp.m('c4'), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('a1'), 'manual', 'EUR',
   'Conto con anticipo', null, null),
  (pg_temp.m('c6'), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('a1'), 'manual', 'EUR',
   'Conto vuoto', null, now()),
  (pg_temp.m('c7'), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('a1'), 'manual', 'EUR',
   'Altro conto', 700, null),
  (pg_temp.m('c5'), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('b1'), 'manual', 'EUR',
   'Conto di Bruno', null, null);

create function pg_temp.account_version(code text)
returns int
language sql
security definer
as $$
  select a.version from public.accounts a where a.id = pg_temp.m(account_version.code)
$$;

create function pg_temp.remove(code text)
returns text
language sql
as $$
  select concat_ws(':', r ->> 'status', r ->> 'error')
  from public.delete_manual_account(pg_temp.m(remove.code), pg_temp.account_version(remove.code)) r
$$;

create function pg_temp.deleted(n int)
returns boolean
language sql
security definer
as $$
  select t.deleted_at is not null from public.transactions t where t.id = pg_temp.id(deleted.n)
$$;

-- On c3: a shared expense (301), a transfer from the bank (102, 302), one to
-- the cash (303), a settlement with Bruno (304) and a refund (305). On c4 an
-- advance (401). On c7 a movement that stays (701).
select pg_temp.movement(101, pg_temp.m('c2'), -8000);
select pg_temp.movement(102, pg_temp.m('c2'), -5000);
select pg_temp.movement(301, pg_temp.m('c3'), -2000);
select pg_temp.movement(304, pg_temp.m('c3'), -900);
select pg_temp.movement(305, pg_temp.m('c3'), 3000);
select pg_temp.movement(401, pg_temp.m('c4'), -4000);
select pg_temp.movement(701, pg_temp.m('c7'), -200);

insert into public.contacts (id, household_id, owner_member_id, name) values
  (pg_temp.id(801), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('a1'), 'Marta di prova');

select pg_temp.login('00000000-0000-4000-8000-00000000000a');
set local role authenticated;

select public.classify_lines(jsonb_build_array(jsonb_build_object(
  'line_id', pg_temp.line(301), 'version', pg_temp.version(301), 'kind', 'expense',
  'category_id', (select c.id from public.categories c
    where c.household_id = '00000000-0000-4000-8000-0000000000f1'
      and c.kind = 'expense' and c.parent_id is not null and c.scope = 'shared' order by c.name, c.id limit 1),
  'deductible_730', false, 'excluded_from_budget', false, 'tag_ids', '[]'::jsonb,
  'shares', jsonb_build_object('mode', 'custom', 'weights', jsonb_build_array(
    jsonb_build_object('member_id', pg_temp.m('a1'), 'weight', 1),
    jsonb_build_object('member_id', pg_temp.m('b1'), 'weight', 1)))
)));

select is(
  public.save_advance(jsonb_build_object(
    'line_id', pg_temp.line(n), 'version', pg_temp.version(n), 'contact_id', pg_temp.id(801),
    'expected_cents', cents, 'advance_line_id', null, 'category_id', null,
    'shares', '{"mode": "payer_only"}'::jsonb, 'tag_ids', '[]'::jsonb
  )) ->> 'status', 'ok', 'an advance on the movement ' || n
)
from (values (101, 8000), (401, 4000)) as x (n, cents);
select is(
  public.link_refund(pg_temp.line(305), pg_temp.version(305),
    (select d.id from public.advances d where d.line_id = pg_temp.line(101)), 3000) ->> 'status',
  'ok', 'repaid in part on the manual account'
);
select is(
  public.set_manual_transfer(pg_temp.line(102), pg_temp.version(102), pg_temp.m('c3')) ->> 'status',
  'ok', 'a transfer from the bank'
);
select is(
  public.save_manual_movement(jsonb_build_object(
    'id', pg_temp.id(303), 'kind', 'transfer', 'amount_cents', 1500, 'movement_date', current_date - 1,
    'account_id', pg_temp.m('c3'), 'to_account_id', pg_temp.cash_of(pg_temp.m('a1')), 'pair_id', pg_temp.id(313)
  )) ->> 'status',
  'ok', 'a transfer to the cash'
);
select is(
  public.set_manual_settlement(pg_temp.line(304), pg_temp.version(304), pg_temp.m('b1')) ->> 'status',
  'ok', 'a payment to Bruno'
);
create temporary table settled as
  select s.id, s.version from public.settlements s where s.payer_transaction_id = pg_temp.id(304);
select is(
  (select net_cents from public.member_balances() where member_id = pg_temp.m('a1')),
  1900::bigint, 'half of the expense and the payment'
);

-- A savings plan paid from the account (911), after one from another
-- account (913); one from another account (912), after one from this (914).
-- A purchase linked to a movement of the account (306).
reset role;
insert into public.investments (id, household_id, owner_member_id, name) values
  (pg_temp.id(901), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('a1'), 'Fondo di prova'),
  (pg_temp.id(902), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('a1'), 'Altro fondo');
insert into public.investment_plans (id, investment_id, account_id, amount_cents, every_months, day_of_month, start_date) values
  (pg_temp.id(911), pg_temp.id(901), pg_temp.m('c3'), 5000, 1, 10, current_date),
  (pg_temp.id(912), pg_temp.id(902), pg_temp.m('c2'), 5000, 1, 10, current_date);
insert into public.investment_plans (
  id, investment_id, account_id, amount_cents, every_months, day_of_month, start_date, end_date, closed_at,
  replaced_by_id
) values
  (pg_temp.id(913), pg_temp.id(901), pg_temp.m('c2'), 4000, 1, 10, current_date - 20, current_date - 1, now(),
   pg_temp.id(911)),
  (pg_temp.id(914), pg_temp.id(902), pg_temp.m('c3'), 4000, 1, 10, current_date - 20, current_date - 1, now(),
   pg_temp.id(912));
select pg_temp.movement(306, pg_temp.m('c3'), -4000);
update public.transaction_lines
set kind = 'saving',
    category_id = (select c.id from public.categories c
      where c.household_id = '00000000-0000-4000-8000-0000000000f1' and c.kind = 'saving' order by c.id limit 1)
where id = pg_temp.line(306);
insert into public.investment_operations (
  id, investment_id, kind, operation_date, quantity, amount_cents, line_id, link_origin
) values
  (pg_temp.id(921), pg_temp.id(902), 'buy', current_date - 2, 1, 4000, pg_temp.line(306), 'manual');

-- Who and what

set local role anon;
select throws_ok(
  $$select public.delete_manual_account(pg_temp.m('c3'), 1)$$, '42501', null, 'anon cannot delete an account'
);
reset role;
set local role authenticated;

select throws_ok(
  $$update public.accounts set deleted_at = now() where id = pg_temp.m('c6')$$,
  '42501', null, 'the app does not write deleted_at'
);
select is(pg_temp.remove('c2'), 'error:not_found', 'an account of a bank is not deleted');
select is(pg_temp.remove('c5'), 'error:not_found', 'nor the account of another member');
select is(
  public.delete_manual_account(pg_temp.cash_of(pg_temp.m('a1')), 1) ->> 'error', 'not_found', 'nor the cash'
);
select is(public.delete_manual_account(pg_temp.id(999), 1) ->> 'error', 'not_found', 'nor an unknown one');
select pg_temp.login('00000000-0000-4000-8000-00000000000b');
select is(pg_temp.remove('c3'), 'error:not_found', 'Bruno does not delete the account of Anna');
select pg_temp.login('00000000-0000-4000-8000-00000000000d');
select is(pg_temp.remove('c3'), 'error:not_found', 'nor does Dario, of another household');
select pg_temp.login('00000000-0000-4000-8000-00000000000a');

select is(
  public.delete_manual_account(pg_temp.m('c3'), pg_temp.account_version('c3') + 1) ->> 'status',
  'conflict', 'another version: conflict'
);
select is(pg_temp.remove('c4'), 'error:account_has_advances', 'not with an advance on one of its movements');
select ok(not pg_temp.deleted(401) and not pg_temp.deleted(301), 'nothing is deleted by a refusal');

-- The account with its movements

select is(pg_temp.remove('c3'), 'ok', 'Anna deletes the account');
select is_empty(
  $$select 1 from public.accounts where id = pg_temp.m('c3')$$, 'the app no longer reads it'
);
select is_empty(
  $$select 1 from public.my_accounts() where account_id = pg_temp.m('c3')$$, 'nor its balance'
);
select is(
  (select array_agg(pg_temp.deleted(n) order by n) from unnest(array[301, 303, 304, 305]) n),
  array[true, true, true, true], 'its movements are deleted'
);
select is(
  (select count(*) from public.transactions where account_id = pg_temp.m('c3') and deleted_at is null),
  0::bigint, 'also the side of the transfer from the bank'
);
select is(
  (select count(*) from public.transactions where id = pg_temp.id(301)),
  1::bigint, 'the owner still reads them deleted, for the caches'
);
select ok(not pg_temp.deleted(701) and not pg_temp.deleted(101), 'the movements of the other accounts stay');

select is(
  (select count(*) from public.transfers where pg_temp.m('c3') in (from_account_id, to_account_id) and deleted_at is null),
  0::bigint, 'its transfers are undone'
);
select ok(not pg_temp.deleted(102), 'the movement of the bank stays');
select is(pg_temp.info(102), '- - 0 a1:-5000', 'to classify');
select is(
  (select balance_cents from public.my_accounts() where account_id = pg_temp.cash_of(pg_temp.m('a1'))),
  0::bigint, 'the side on the cash is deleted'
);
select is(
  (select balance_cents from public.my_accounts() where account_id = pg_temp.m('c7')),
  500::bigint, 'the balance of the other accounts does not change'
);

select results_eq(
  $$select s.amount_cents, s.payer_transaction_id, s.deleted_at from public.settlements s join settled using (id)$$,
  $$values (900::bigint, null::uuid, null::timestamptz)$$,
  'the settlement stays, without the movement'
);
select is(
  (select net_cents from public.member_balances() where member_id = pg_temp.m('a1')),
  900::bigint, 'the expense no longer counts, the payment does'
);
select is(
  public.advance_residual((select d.id from public.advances d where d.line_id = pg_temp.line(101))),
  8000::bigint, 'the advance is open again for the whole amount'
);
reset role;
select results_eq(
  $$select id, closed_at is not null, replaced_by_id from public.investment_plans order by id$$,
  $$values (pg_temp.id(911), true, null::uuid), (pg_temp.id(912), false, null),
           (pg_temp.id(913), true, null), (pg_temp.id(914), true, null)$$,
  'the savings plan of the account is closed, the other stays, no replaced one waits for payments'
);
select results_eq(
  $$select line_id, link_origin, deleted_at is null from public.investment_operations$$,
  $$values (null::uuid, null::text, true)$$,
  'the purchase stays, without the movement'
);
set local role authenticated;

select is(pg_temp.remove('c3'), 'unchanged', 'deleted twice: unchanged');
update public.accounts set archived_at = null where id = pg_temp.m('c3');
select is(
  public.save_manual_movement(jsonb_build_object(
    'id', pg_temp.id(310), 'kind', 'income', 'amount_cents', 100, 'movement_date', current_date,
    'account_id', pg_temp.m('c3'), 'shares', '{"mode": "payer_only"}'::jsonb, 'tag_ids', '[]'::jsonb
  )) ->> 'error',
  'account_not_allowed', 'no new movement on a deleted account'
);

-- The settlement left can still be undone by the other member
select pg_temp.login('00000000-0000-4000-8000-00000000000b');
select is(
  public.cancel_settlement(s.id, s.version) ->> 'status', 'ok', 'Bruno undoes the settlement left'
)
from public.settlements s join settled using (id);
select pg_temp.login('00000000-0000-4000-8000-00000000000a');

-- Empty and archived; then with the advance removed
select is(pg_temp.remove('c6'), 'ok', 'an archived account is deleted too');
select is(
  public.clear_advance(pg_temp.line(401), pg_temp.version(401)) ->> 'status', 'ok', 'the advance removed'
);
select is(pg_temp.remove('c4'), 'ok', 'now its account is deleted');
select ok(pg_temp.deleted(401), 'with its movement');

reset role;
select ok(
  (select archived_at is not null and deleted_at is not null from public.accounts where id = pg_temp.m('c3')),
  'the app did not restore it'
);
select throws_ok(
  $$select pg_temp.movement(320, pg_temp.m('c3'), -100)$$,
  'P0001', 'account_not_allowed', 'nor does the server put a movement on it'
);
select throws_ok(
  $$update public.transactions set deleted_at = null where id = pg_temp.id(301)$$,
  'P0001', 'account_not_allowed', 'or take one back'
);
select throws_ok(
  $$update public.accounts set archived_at = now(), deleted_at = now() where id = pg_temp.m('c2')$$,
  '23514', null, 'not even the server deletes an account of a bank'
);

select * from finish();
rollback;
