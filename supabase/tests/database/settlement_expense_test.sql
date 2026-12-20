-- The expense a settlement refers to (it6-8, docs/spec/schema.md, 10):
-- optional, only an expense of the two members of the settlement (paid by
-- one, with a share of the other), also once a side is linked, never
-- moving the balances.
-- Invented users: Anna (a1), Bruno (b1) and Carla (c1) in "Casa di prova";
-- Dario (d1) alone in another household.
begin;

create extension if not exists pgtap with schema extensions;

select plan(13);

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


-- The line n made an expense with these shares, as the classification
-- would leave it.
create function pg_temp.expense(n int, shares jsonb)
returns void
language plpgsql
security definer
as $$
declare
  v_line uuid := pg_temp.line(expense.n);
  v_share record;
begin
  update public.transaction_lines set kind = 'expense' where id = v_line;
  delete from public.line_shares where line_id = v_line;
  for v_share in select * from jsonb_each_text(expense.shares) loop
    insert into public.line_shares (line_id, member_id, household_id, weight, amount_cents)
    values (v_line, pg_temp.m(v_share.key), '00000000-0000-4000-8000-0000000000f1', 1,
            v_share.value::bigint);
  end loop;
end;
$$;

-- A settlement by hand of the signed-in member, with an expense.
create function pg_temp.mark(n int, payer text, payee text, expense uuid)
returns void
language sql
as $$
  insert into public.settlements (
    id, household_id, payer_member_id, payee_member_id, amount_cents, currency, settled_on,
    origin, created_by_member_id, expense_line_id
  ) values (
    pg_temp.id(mark.n), '00000000-0000-4000-8000-0000000000f1', pg_temp.m(mark.payer),
    pg_temp.m(mark.payee), 1500, 'EUR', current_date - 1, 'manual',
    public.current_member_id(), mark.expense
  )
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


insert into public.accounts (id, household_id, owner_member_id, kind, connection_id, currency, display_name) values
  (pg_temp.m('c2'), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('a1'), 'bank',
   '00000000-0000-4000-8000-0000000000e1', 'EUR', 'Conto di prova'),
  (pg_temp.m('c5'), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('b1'), 'bank',
   '00000000-0000-4000-8000-0000000000e2', 'EUR', 'Conto di Bruno');

-- Anna: 30,00 for Anna and Bruno (101), 10,00 only hers (102), 5,00 to
-- classify (103), 8,00 for Anna and Carla (104), 6,00 for Anna and Bruno
-- then deleted (105). Bruno: 20,00 for Bruno and Anna (201), 15,00 he
-- paid to Anna (202).
select pg_temp.movement(101, pg_temp.m('c2'), -3000);
select pg_temp.movement(102, pg_temp.m('c2'), -1000);
select pg_temp.movement(103, pg_temp.m('c2'), -500);
select pg_temp.movement(104, pg_temp.m('c2'), -800);
select pg_temp.movement(105, pg_temp.m('c2'), -600);
select pg_temp.movement(201, pg_temp.m('c5'), -2000);
select pg_temp.movement(202, pg_temp.m('c5'), -1500);
select pg_temp.expense(101, '{"a1": -1500, "b1": -1500}');
select pg_temp.expense(102, '{"a1": -1000}');
select pg_temp.expense(104, '{"a1": -400, "c1": -400}');
select pg_temp.expense(105, '{"a1": -300, "b1": -300}');
update public.transaction_lines set deleted_at = now() where id = pg_temp.line(105);
select pg_temp.expense(201, '{"a1": -1000, "b1": -1000}');

-- Bruno pays Anna back for the expense of Anna

select pg_temp.login('00000000-0000-4000-8000-00000000000b');
set local role authenticated;
select lives_ok(
  $$ select pg_temp.mark(501, 'b1', 'a1', pg_temp.line(101)) $$,
  'Bruno pays Anna back for an expense of Anna with his share'
);
select is(
  (select expense_line_id from public.settlements where id = pg_temp.id(501)),
  pg_temp.line(101),
  'Bruno reads the expense of his settlement'
);
reset role;

-- The balances do not change with the reference

select pg_temp.login('00000000-0000-4000-8000-00000000000a');
set local role authenticated;
create temporary table before_balances on commit drop as
  select member_id, net_cents from public.member_balances();
update public.settlements set expense_line_id = null where id = pg_temp.id(501);
select results_eq(
  $$ select member_id, net_cents from public.member_balances() order by member_id $$,
  $$ select member_id, net_cents from before_balances order by member_id $$,
  'without the expense the balances are the same'
);

-- Anna pays Bruno for the expense of Bruno, where she has a share

select lives_ok(
  $$ select pg_temp.mark(502, 'a1', 'b1', pg_temp.line(201)) $$,
  'Anna pays Bruno for an expense of Bruno with her share'
);

-- Refused: not an expense of the two of them

select throws_ok(
  $$ select pg_temp.mark(503, 'a1', 'b1', pg_temp.line(102)) $$,
  'P0001', 'expense_not_valid',
  'an expense of Anna alone is refused'
);
select throws_ok(
  $$ select pg_temp.mark(504, 'a1', 'b1', pg_temp.line(103)) $$,
  'P0001', 'expense_not_valid',
  'a movement still to classify is refused'
);
select throws_ok(
  $$ select pg_temp.mark(505, 'a1', 'b1', pg_temp.line(104)) $$,
  'P0001', 'expense_not_valid',
  'an expense of Anna and Carla is refused in a settlement with Bruno'
);
select throws_ok(
  $$ select pg_temp.mark(506, 'a1', 'b1', pg_temp.line(105)) $$,
  'P0001', 'expense_not_valid',
  'a deleted expense is refused'
);
select throws_ok(
  $$ select pg_temp.mark(507, 'a1', 'b1', pg_temp.id(999)) $$,
  'P0001', 'expense_not_valid',
  'a line that does not exist is refused'
);
select throws_ok(
  $$ update public.settlements set expense_line_id = pg_temp.line(104) where id = pg_temp.id(502) $$,
  'P0001', 'expense_not_valid',
  'a change to an expense of other members is refused'
);
reset role;

-- Once a side is linked the expense still changes, not the amount

update public.settlements set payer_transaction_id = pg_temp.id(202) where id = pg_temp.id(501);
select pg_temp.login('00000000-0000-4000-8000-00000000000b');
set local role authenticated;
select lives_ok(
  $$ update public.settlements set expense_line_id = pg_temp.line(101) where id = pg_temp.id(501) $$,
  'Bruno sets the expense of a settlement linked to a movement'
);
select throws_ok(
  $$ update public.settlements set amount_cents = 1600 where id = pg_temp.id(501) $$,
  'P0001', 'settlement_linked',
  'the amount stays locked'
);
reset role;

-- Carla does not see the settlements of Anna and Bruno, nor their expense

select pg_temp.login('00000000-0000-4000-8000-00000000000c');
set local role authenticated;
select is(
  (select count(*)::int from public.settlements where expense_line_id is not null),
  0,
  'Carla sees no settlement of the others'
);
reset role;

select * from finish();
rollback;
