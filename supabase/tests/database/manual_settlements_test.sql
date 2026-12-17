-- Settlements by hand from E5 (docs/spec/dettaglio.md, E5.3):
-- set_manual_settlement creating a settlement or linking a settlement
-- marked by hand, unchanged and conflict, the errors, the balances, and a
-- movement of a settlement undone linked again (sides unique only among the
-- settlements not deleted).
-- Invented users: Anna (a1), Bruno (b1) and Carla (c1) in "Casa di prova",
-- from 30 days ago; a former member (e9); Dario (d1) alone in another
-- household.
begin;

create extension if not exists pgtap with schema extensions;

select plan(38);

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
  ('00000000-0000-4000-8000-0000000000e1', pg_temp.m('a1'), 'Banca di Prova', 'IT', true, 'active'),
  ('00000000-0000-4000-8000-0000000000e2', pg_temp.m('b1'), 'Banca di Prova', 'IT', true, 'active');

-- Anna: a current account (c2), PayPal (c3). Bruno: a current account (c5).
insert into public.accounts (id, household_id, owner_member_id, kind, connection_id, currency, display_name) values
  (pg_temp.m('c2'), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('a1'), 'bank',
   '00000000-0000-4000-8000-0000000000e1', 'EUR', 'Conto di prova'),
  (pg_temp.m('c3'), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('a1'), 'paypal',
   '00000000-0000-4000-8000-0000000000e1', 'EUR', 'PayPal di prova'),
  (pg_temp.m('c5'), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('b1'), 'bank',
   '00000000-0000-4000-8000-0000000000e2', 'EUR', 'Conto di Bruno');

-- Anna pays Bruno 20,00 from the bank (101) and receives 15,00 from Carla
-- on PayPal (102); Bruno receives 20,00 (201). Others for the errors.
select pg_temp.movement(101, pg_temp.m('c2'), -2000);
select pg_temp.movement(102, pg_temp.m('c3'), 1500);
select pg_temp.movement(103, pg_temp.m('c2'), -900);
select pg_temp.movement(104, pg_temp.m('c2'), -700, 'USD');
select pg_temp.movement(105, pg_temp.m('c2'), -1200);
select pg_temp.movement(106, pg_temp.cash_of(pg_temp.m('a1')), -500);
select pg_temp.movement(201, pg_temp.m('c5'), 2000);
select pg_temp.movement(202, pg_temp.m('c5'), -3000);

-- A settlement marked by hand by Bruno: Bruno pays Anna 30,00.
select pg_temp.login('00000000-0000-4000-8000-00000000000b');
set local role authenticated;
insert into public.settlements (
  id, household_id, payer_member_id, payee_member_id, amount_cents, currency, settled_on,
  origin, created_by_member_id
) values (
  pg_temp.id(501), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('b1'), pg_temp.m('a1'),
  3000, 'EUR', current_date - 3, 'manual', pg_temp.m('b1')
);
reset role;

-- Permissions

select ok(
  not has_function_privilege('anon', 'public.set_manual_settlement(uuid, int, uuid, uuid)', 'execute'),
  'anon does not execute set_manual_settlement'
);
select ok(
  has_function_privilege('authenticated', 'public.set_manual_settlement(uuid, int, uuid, uuid)', 'execute'),
  'authenticated executes set_manual_settlement'
);

-- A new settlement from Anna's bank movement

select pg_temp.login('00000000-0000-4000-8000-00000000000a');
set local role authenticated;

select is(
  public.set_manual_settlement(pg_temp.line(101), pg_temp.version(101), pg_temp.m('b1')) ->> 'status',
  'ok',
  'Anna makes her payment of 20,00 a settlement with Bruno'
);
reset role;

select is(
  (select (s.payer_member_id, s.payee_member_id, s.amount_cents, s.origin, s.settled_on,
           s.payer_transaction_id, s.payee_transaction_id, s.created_by_member_id)::text
   from pg_temp.settlement_of(101) s),
  (pg_temp.m('a1'), pg_temp.m('b1'), 2000::bigint, 'bank_transfer', current_date - 2,
   pg_temp.id(101), null::uuid, pg_temp.m('a1'))::text,
  'the settlement: Anna pays Bruno, from the bank, dated as the movement, side of Anna'
);
select is(pg_temp.info(101), 'settlement - 0 a1:-2000', 'the line: settlement, no category, Anna alone');
select is(
  (select l.settlement_id from public.transaction_lines l where l.id = pg_temp.line(101)),
  (select s.id from pg_temp.settlement_of(101) s),
  'the line points to the settlement'
);

-- The same again: unchanged, also with the old version.
set local role authenticated;
select is(
  public.set_manual_settlement(pg_temp.line(101), 1, pg_temp.m('b1')) ->> 'status',
  'unchanged',
  'the same call again is unchanged'
);
select is(
  (select count(*)::int from public.settlements s where s.payer_transaction_id = pg_temp.id(101)),
  1,
  'no second settlement'
);

-- An inflow on PayPal: Carla pays Anna.
select is(
  public.set_manual_settlement(pg_temp.line(102), pg_temp.version(102), pg_temp.m('c1')) ->> 'status',
  'ok',
  'Anna makes the 15,00 received on PayPal a settlement from Carla'
);
reset role;
select is(
  (select (s.payer_member_id, s.payee_member_id, s.origin, s.payer_transaction_id, s.payee_transaction_id)::text
   from pg_temp.settlement_of(102) s),
  (pg_temp.m('c1'), pg_temp.m('a1'), 'paypal', null::uuid, pg_temp.id(102))::text,
  'Carla pays Anna, origin paypal, side of Anna as payee'
);

-- From the cash: origin manual.
set local role authenticated;
select is(
  public.set_manual_settlement(pg_temp.line(106), pg_temp.version(106), pg_temp.m('b1')) ->> 'status',
  'ok',
  'Anna makes a cash payment a settlement'
);
reset role;
select is((select s.origin from pg_temp.settlement_of(106) s), 'manual', 'from the cash: origin manual');

-- The balances: 20,00 + 5,00 paid to Bruno, 15,00 received from Carla,
-- 30,00 marked by Bruno as paid to her.
set local role authenticated;
select is(
  (select b.net_cents from public.member_balances() b where b.member_id = pg_temp.m('a1')),
  (2000 + 500 - 1500 - 3000)::bigint,
  'Anna: her settlements move only her net balance by what she paid and received'
);
reset role;

-- Linking a settlement marked by hand

-- Bruno's payment of 30,00 to Anna (202) and the settlement he marked by
-- hand (501).
select pg_temp.login('00000000-0000-4000-8000-00000000000b');
set local role authenticated;
select is(
  public.set_manual_settlement(pg_temp.line(202), pg_temp.version(202), pg_temp.m('a1'), pg_temp.id(501)) ->> 'status',
  'ok',
  'Bruno links his payment to the settlement he marked by hand'
);
reset role;
select is(
  (select (s.payer_transaction_id, s.payee_transaction_id, s.origin, s.settled_on)::text
   from public.settlements s where s.id = pg_temp.id(501)),
  (pg_temp.id(202), null::uuid, 'manual', current_date - 3)::text,
  'the settlement takes the side of Bruno and keeps origin and date'
);
select is(
  (select count(*)::int from public.settlements s where s.deleted_at is null and s.household_id = '00000000-0000-4000-8000-0000000000f1'),
  4,
  'no new settlement when linking'
);

-- Bruno's 20,00 received: the settlement of Anna, linked by hand.
set local role authenticated;
select is(
  public.set_manual_settlement(
    pg_temp.line(201), pg_temp.version(201), pg_temp.m('a1'), (select s.id from pg_temp.settlement_of(101) s)
  ) ->> 'status',
  'ok',
  'Bruno links his 20,00 received to the settlement of Anna'
);
reset role;
select is(
  (select s.payee_transaction_id from pg_temp.settlement_of(101) s),
  pg_temp.id(201),
  'the settlement of Anna has both sides'
);

-- Errors

set local role authenticated;
select is(
  public.set_manual_settlement(pg_temp.line(103), pg_temp.version(103), pg_temp.m('b1')) ->> 'error',
  'not_found',
  'Bruno cannot use a movement of Anna'
);
reset role;

select pg_temp.login('00000000-0000-4000-8000-00000000000a');
set local role authenticated;
-- 105 in two lines.
select public.split_line(pg_temp.line(105), '[{"id": "00000000-0000-4000-8000-000000000905", "amount_cents": -200}]'::jsonb);
select is(
  public.set_manual_settlement(pg_temp.line(103), pg_temp.version(103) + 1, pg_temp.m('b1')) ->> 'status',
  'conflict',
  'another version: conflict'
);
select is(
  public.set_manual_settlement(pg_temp.line(101), pg_temp.version(101), pg_temp.m('c1')) ->> 'error',
  'line_linked',
  'a line already in a settlement with someone else: line_linked'
);
select is(
  public.set_manual_settlement(pg_temp.line(104), pg_temp.version(104), pg_temp.m('b1')) ->> 'error',
  'currency_not_supported',
  'only EUR for now'
);
select is(
  public.set_manual_settlement(pg_temp.line(105), pg_temp.version(105), pg_temp.m('b1')) ->> 'error',
  'kind_not_allowed',
  'a movement in two lines is not a side'
);
select is(
  public.set_manual_settlement(pg_temp.line(103), pg_temp.version(103), pg_temp.m('a1')) ->> 'error',
  'member_not_eligible',
  'not with oneself'
);
select is(
  public.set_manual_settlement(pg_temp.line(103), pg_temp.version(103), pg_temp.m('e9')) ->> 'error',
  'member_not_eligible',
  'not with a former member'
);
select is(
  public.set_manual_settlement(pg_temp.line(103), pg_temp.version(103), pg_temp.m('d1')) ->> 'error',
  'member_not_eligible',
  'not with a member of another household'
);
select is(
  public.set_manual_settlement(pg_temp.line(103), pg_temp.version(103), pg_temp.m('b1'), pg_temp.id(501)) ->> 'error',
  'settlement_side_not_valid',
  'a settlement in the other direction or with a side taken: settlement_side_not_valid'
);
select is(
  public.set_manual_settlement(pg_temp.line(103), pg_temp.version(103), pg_temp.m('b1'), pg_temp.id(999)) ->> 'error',
  'settlement_side_not_valid',
  'a settlement that does not exist: settlement_side_not_valid'
);
select is(pg_temp.info(103), '- - 0 a1:-900', 'after the errors the line is as it arrived');
reset role;

-- A settlement marked by hand with another amount is not linked.
insert into public.settlements (
  id, household_id, payer_member_id, payee_member_id, amount_cents, currency, settled_on,
  origin, created_by_member_id
) values (
  pg_temp.id(502), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('a1'), pg_temp.m('b1'),
  1000, 'EUR', current_date - 3, 'manual', pg_temp.m('a1')
);
set local role authenticated;
select is(
  public.set_manual_settlement(pg_temp.line(103), pg_temp.version(103), pg_temp.m('b1'), pg_temp.id(502)) ->> 'error',
  'settlement_side_not_valid',
  'a settlement of another amount: settlement_side_not_valid'
);

-- Undone, then linked again by hand

select is(
  public.cancel_settlement(
    (select s.id from pg_temp.settlement_of(101) s),
    (select s.version from pg_temp.settlement_of(101) s)
  ) ->> 'status',
  'ok',
  'Anna undoes the settlement with Bruno ("Non è un conguaglio")'
);
reset role;
select is(pg_temp.info(101), '- - 0 a1:-2000', 'her line is as it arrived');
select is(
  (select count(*)::int from public.settlements s
   where s.payer_transaction_id = pg_temp.id(101) and s.deleted_at is not null),
  1,
  'the deleted settlement keeps the side'
);

set local role authenticated;
select is(
  public.set_manual_settlement(pg_temp.line(101), pg_temp.version(101), pg_temp.m('c1')) ->> 'status',
  'ok',
  'the movement undone becomes a settlement with Carla'
);
reset role;
select is(
  (select s.payee_member_id from pg_temp.settlement_of(101) s),
  pg_temp.m('c1'),
  'the new settlement is with Carla'
);
select is(
  (select count(*)::int from public.settlements s where s.payer_transaction_id = pg_temp.id(101)),
  2,
  'the deleted settlement and the new one share the side'
);

select throws_ok(
  format(
    $$update public.settlements set deleted_at = null where id = %L$$,
    (select s.id from public.settlements s
     where s.payer_transaction_id = pg_temp.id(101) and s.deleted_at is not null)
  ),
  '23505',
  null,
  'two settlements not deleted never share a side'
);

select ok(
  exists (
    select 1 from pg_indexes
    where schemaname = 'public' and indexname in (
      'settlements_payer_transaction_id_active', 'settlements_payee_transaction_id_active'
    )
    having count(*) = 2
  ),
  'the sides are unique among the settlements not deleted'
);

select * from finish();
rollback;
