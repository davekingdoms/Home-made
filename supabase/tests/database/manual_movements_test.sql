-- Manual movements (docs/spec/schema.md, 5 "Movimenti manuali", 9, 13):
-- save_manual_movement for expenses, incomes, expenses paid by another
-- member and transfers, idempotent; delete_manual_movement;
-- move_manual_to_cash; set_manual_transfer towards the cash;
-- apply_manual_matches (bank side of the waiting transfers, merges, cash
-- withdrawals) and separate_manual_movement; cancel_transfer deleting the
-- manual sides; what the app cannot change.
-- Invented users: Anna (a1) and Bruno (b1) in "Casa di prova", from 30
-- days ago; Dario (d1) alone in another household.
begin;

create extension if not exists pgtap with schema extensions;

select plan(80);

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

create function pg_temp.day(offset_days int)
returns date
language sql
stable
as $$ select current_date + day.offset_days $$;

create function pg_temp.cash_of(member_id uuid)
returns uuid
language sql
security definer
as $$
  select a.id from public.accounts a where a.owner_member_id = cash_of.member_id and a.kind = 'cash'
$$;

-- A transaction and its first line, as the server sees them.
create function pg_temp.tx(transaction_id uuid)
returns jsonb
language sql
security definer
as $$
  select to_jsonb(t) || jsonb_build_object(
    'line_kind', l.kind,
    'line_category', l.category_id,
    'line_transfer', l.transfer_id,
    'lines', (select count(*) from public.transaction_lines x
              where x.transaction_id = t.id and x.deleted_at is null),
    'shares', (select string_agg(right(s.member_id::text, 2) || ':' || s.amount_cents, ',' order by s.member_id)
               from public.line_shares s where s.line_id = l.id),
    'tags', (select count(*) from public.line_tags lt where lt.line_id = l.id)
  )
  from public.transactions t
  join lateral (
    select x.* from public.transaction_lines x
    where x.transaction_id = t.id and x.deleted_at is null
    order by x.position, x.id limit 1
  ) l on true
  where t.id = tx.transaction_id
$$;

create function pg_temp.transfer_of(transaction_id uuid)
returns jsonb
language sql
security definer
as $$
  select to_jsonb(tr) from public.transfers tr
  where transfer_of.transaction_id in (tr.out_transaction_id, tr.in_transaction_id)
  order by tr.deleted_at is null desc
  limit 1
$$;

-- A movement for save_manual_movement.
create function pg_temp.mv(
  n int, kind text, amount bigint, on_date date, account_id uuid,
  category_id uuid default null, shares jsonb default '{"mode": "payer_only"}',
  paid_by uuid default null
)
returns jsonb
language sql
immutable
as $$
  select jsonb_build_object(
    'id', pg_temp.id(mv.n), 'kind', mv.kind, 'amount_cents', mv.amount,
    'movement_date', mv.on_date, 'account_id', mv.account_id,
    'paid_by_member_id', mv.paid_by, 'category_id', mv.category_id,
    'shares', mv.shares, 'tag_ids', '[]'::jsonb, 'counterparty', 'Negozio di prova'
  )
$$;

create function pg_temp.tr(n int, amount bigint, on_date date, from_id uuid, to_id uuid, pair int)
returns jsonb
language sql
immutable
as $$
  select jsonb_build_object(
    'id', pg_temp.id(tr.n), 'kind', 'transfer', 'amount_cents', tr.amount,
    'movement_date', tr.on_date, 'account_id', tr.from_id, 'to_account_id', tr.to_id,
    'pair_id', pg_temp.id(tr.pair)
  )
$$;

-- Movements of the banks, as the sync creates them.
create function pg_temp.bank(n int, account_id uuid, on_date date, amount bigint, bank_code text default null)
returns void
language sql
as $$
  insert into public.transactions (
    id, household_id, account_id, source, paid_by_member_id, movement_date,
    amount_cents, currency, counterparty, bank_code
  )
  select pg_temp.id(bank.n), a.household_id, a.id, 'bank', a.owner_member_id,
         bank.on_date, bank.amount, 'EUR', 'Esercente di prova', bank.bank_code
  from public.accounts a
  where a.id = bank.account_id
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
  ('00000000-0000-4000-8000-0000000000f1', 'Casa di prova', current_date - 30),
  ('00000000-0000-4000-8000-0000000000f2', 'Altra casa di prova', current_date - 30);
insert into public.members (id, household_id, user_id, start_date, joined_at) values
  (pg_temp.m('a1'), '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-00000000000a', current_date - 30, now() - interval '2 days');
insert into public.members (id, household_id, user_id, start_date, joined_at) values
  (pg_temp.m('b1'), '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-00000000000b', current_date - 30, now() - interval '1 day');
insert into public.members (id, household_id, user_id, start_date) values
  (pg_temp.m('d1'), '00000000-0000-4000-8000-0000000000f2',
   '00000000-0000-4000-8000-00000000000d', current_date - 30);

insert into public.bank_connections (id, member_id, aspsp_name, aspsp_country, uses_global_app, status) values
  ('00000000-0000-4000-8000-0000000000e1', pg_temp.m('a1'), 'Banca di Prova', 'IT', true, 'active'),
  ('00000000-0000-4000-8000-0000000000e2', pg_temp.m('b1'), 'Banca di Prova', 'IT', true, 'active');

-- Anna: a current account (c1), a card (c2), a manual account (c3).
-- Bruno: a current account (c5).
insert into public.accounts (id, household_id, owner_member_id, kind, connection_id, currency, display_name) values
  (pg_temp.m('c1'), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('a1'), 'bank',
   '00000000-0000-4000-8000-0000000000e1', 'EUR', 'Conto di prova'),
  (pg_temp.m('c2'), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('a1'), 'card',
   '00000000-0000-4000-8000-0000000000e1', 'EUR', 'Carta di prova'),
  (pg_temp.m('c5'), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('b1'), 'bank',
   '00000000-0000-4000-8000-0000000000e2', 'EUR', 'Conto di Bruno');
insert into public.accounts (id, household_id, owner_member_id, kind, cash_account_type, currency, display_name) values
  (pg_temp.m('c3'), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('a1'), 'manual', 'CARD',
   'EUR', 'Carta manuale di prova');

insert into public.categories (id, household_id, parent_id, name, kind, scope, owner_member_id) values
  (pg_temp.id(301), '00000000-0000-4000-8000-0000000000f1', null, 'Macro di prova', 'expense', 'shared', null),
  (pg_temp.id(306), '00000000-0000-4000-8000-0000000000f1', null, 'Entrate di prova', 'income', 'shared', null);
insert into public.categories (id, household_id, parent_id, name, kind, scope, owner_member_id) values
  (pg_temp.id(302), '00000000-0000-4000-8000-0000000000f1', pg_temp.id(301), 'Spesa di prova', 'expense', 'shared', null),
  (pg_temp.id(305), '00000000-0000-4000-8000-0000000000f1', pg_temp.id(301), 'Mia di prova', 'expense', 'personal', pg_temp.m('a1')),
  (pg_temp.id(307), '00000000-0000-4000-8000-0000000000f1', pg_temp.id(306), 'Regalo di prova', 'income', 'shared', null);

create function pg_temp.both()
returns jsonb
language sql
immutable
as $$
  select jsonb_build_object('mode', 'custom', 'weights', jsonb_build_array(
    jsonb_build_object('member_id', pg_temp.m('a1'), 'weight', 1),
    jsonb_build_object('member_id', pg_temp.m('b1'), 'weight', 1)
  ))
$$;

-- Anna saves.
set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000a');

-- Expenses and incomes.
select is(
  public.save_manual_movement(pg_temp.mv(1, 'expense', 2400, pg_temp.day(-2), pg_temp.cash_of(pg_temp.m('a1')), pg_temp.id(302))),
  '{"status": "ok", "error": null, "version": 1}'::jsonb,
  'an expense in cash'
);
select is(
  (select jsonb_build_array(x ->> 'amount_cents', x ->> 'source', x ->> 'line_kind', x ->> 'counterparty', x ->> 'shares',
     x ->> 'entered_by_member_id' = pg_temp.m('a1')::text)
   from pg_temp.tx(pg_temp.id(1)) x),
  jsonb_build_array('-2400', 'manual', 'expense', 'Negozio di prova', 'a1:-2400', true),
  'negative, manual, classified, the description in the counterparty'
);
select is(
  public.save_manual_movement(pg_temp.mv(1, 'expense', 2400, pg_temp.day(-2), pg_temp.cash_of(pg_temp.m('a1')), pg_temp.id(302))) ->> 'status',
  'unchanged',
  'the same id again: unchanged'
);
select is(
  (select count(*) from public.transactions t where t.id = pg_temp.id(1)),
  1::bigint,
  'no copy'
);
select is(
  public.save_manual_movement(pg_temp.mv(2, 'income', 5000, pg_temp.day(0), pg_temp.m('c3'), pg_temp.id(307))) ->> 'status',
  'ok',
  'an income on a manual account'
);
select is(
  (select x ->> 'amount_cents' from pg_temp.tx(pg_temp.id(2)) x),
  '5000',
  'positive'
);
select is(
  public.save_manual_movement(pg_temp.mv(3, 'expense', 3000, pg_temp.day(-1), pg_temp.cash_of(pg_temp.m('a1')), pg_temp.id(302), pg_temp.both())) ->> 'status',
  'ok',
  'a shared expense in cash'
);
select is(
  (select x ->> 'shares' from pg_temp.tx(pg_temp.id(3)) x),
  'a1:-1500,b1:-1500',
  'half each'
);

-- Paid by Bruno, without account.
select is(
  public.save_manual_movement(pg_temp.mv(4, 'expense', 5890, pg_temp.day(-3), null, pg_temp.id(302), pg_temp.both(), pg_temp.m('b1'))),
  '{"status": "ok", "error": null, "version": 1}'::jsonb,
  'an expense paid by Bruno'
);
select is(
  (select jsonb_build_array(t.account_id, t.paid_by_member_id = pg_temp.m('b1'), t.entered_by_member_id = pg_temp.m('a1'))
   from public.transactions t where t.id = pg_temp.id(4)),
  jsonb_build_array(null, true, true),
  'no account, paid by Bruno, entered by Anna'
);

-- Errors.
select is(
  array[
    public.save_manual_movement(pg_temp.mv(10, 'income', 100, pg_temp.day(0), null, pg_temp.id(307), '{"mode": "payer_only"}', pg_temp.m('b1'))) ->> 'error',
    public.save_manual_movement(pg_temp.mv(10, 'expense', 100, pg_temp.day(0), pg_temp.cash_of(pg_temp.m('a1')), pg_temp.id(302), '{"mode": "payer_only"}', pg_temp.m('b1'))) ->> 'error',
    public.save_manual_movement(pg_temp.mv(10, 'expense', 100, pg_temp.day(0), null, pg_temp.id(302), '{"mode": "payer_only"}', pg_temp.m('d1'))) ->> 'error',
    public.save_manual_movement(pg_temp.mv(10, 'expense', 100, pg_temp.day(0), pg_temp.m('c1'), pg_temp.id(302))) ->> 'error',
    public.save_manual_movement(pg_temp.mv(10, 'expense', 100, pg_temp.day(0), pg_temp.cash_of(pg_temp.m('b1')), pg_temp.id(302))) ->> 'error',
    public.save_manual_movement(pg_temp.mv(10, 'expense', 100, pg_temp.day(0), null, pg_temp.id(302))) ->> 'error',
    public.save_manual_movement(pg_temp.mv(10, 'expense', 100, pg_temp.day(3), pg_temp.cash_of(pg_temp.m('a1')), pg_temp.id(302))) ->> 'error',
    public.save_manual_movement(pg_temp.mv(10, 'expense', 100, pg_temp.day(-40), pg_temp.cash_of(pg_temp.m('a1')), pg_temp.id(302))) ->> 'error',
    public.save_manual_movement(pg_temp.mv(10, 'expense', 100, pg_temp.day(0), pg_temp.cash_of(pg_temp.m('a1')))) ->> 'error',
    public.save_manual_movement(pg_temp.mv(10, 'expense', 100, pg_temp.day(0), pg_temp.cash_of(pg_temp.m('a1')), pg_temp.id(307))) ->> 'error',
    public.save_manual_movement(pg_temp.mv(10, 'expense', 100, pg_temp.day(0), pg_temp.cash_of(pg_temp.m('a1')), pg_temp.id(305), pg_temp.both())) ->> 'error'
  ],
  array[
    'payer_not_allowed', 'payer_not_allowed', 'member_not_eligible', 'account_not_allowed',
    'account_not_allowed', 'account_not_allowed', 'movement_in_future', 'movement_before_start_date',
    'category_required', 'category_kind_mismatch', 'shared_line_personal_category'
  ],
  'an income or an account with another payer, a member of another household, a bank account, the cash of Bruno, no account, the future, before the start, no category, an income category, a personal category shared'
);
select is(
  (select count(*) from public.transactions t where t.id = pg_temp.id(10)),
  0::bigint,
  'nothing saved after an error'
);
select throws_ok(
  $$select public.save_manual_movement('{"id": "x", "kind": "expense"}'::jsonb)$$,
  'P0001', 'invalid_movement', 'a wrong shape raises invalid_movement'
);
select throws_ok(
  $$select public.save_manual_movement(pg_temp.mv(11, 'saving', 100, current_date, null))$$,
  'P0001', 'invalid_movement', 'an unknown kind'
);
select throws_ok(
  $$select public.save_manual_movement(pg_temp.mv(11, 'expense', 0, current_date, null))$$,
  'P0001', 'invalid_movement', 'zero'
);

-- Transfers.
select is(
  public.save_manual_movement(pg_temp.tr(20, 10000, pg_temp.day(-1), pg_temp.cash_of(pg_temp.m('a1')), pg_temp.m('c3'), 21)) ->> 'status',
  'ok',
  'from the cash to a manual account'
);
select is(
  (select jsonb_build_array(
     (pg_temp.tx(pg_temp.id(20)) ->> 'amount_cents'), (pg_temp.tx(pg_temp.id(21)) ->> 'amount_cents'),
     (pg_temp.tx(pg_temp.id(20)) ->> 'line_kind'), (pg_temp.tx(pg_temp.id(21)) ->> 'line_kind'),
     tr ->> 'origin', tr ->> 'in_transaction_id' = pg_temp.id(21)::text,
     (pg_temp.tx(pg_temp.id(20)) ->> 'line_transfer') = tr ->> 'id')
   from pg_temp.transfer_of(pg_temp.id(20)) tr),
  jsonb_build_array('-10000', '10000', 'transfer', 'transfer', 'manual', true, true),
  'two manual sides of a manual transfer'
);
select is(
  public.save_manual_movement(pg_temp.tr(22, 5000, pg_temp.day(-6), pg_temp.m('c1'), pg_temp.cash_of(pg_temp.m('a1')), 23)) ->> 'status',
  'ok',
  'a withdrawal from the bank'
);
select is(
  (select jsonb_build_array(tr ->> 'out_transaction_id', tr ->> 'in_transaction_id' = pg_temp.id(22)::text,
     (select count(*) from public.transactions t where t.id = pg_temp.id(23)))
   from pg_temp.transfer_of(pg_temp.id(22)) tr),
  jsonb_build_array(null, true, 0),
  'only the cash side, the bank side waiting'
);
select is(
  array[
    public.save_manual_movement(pg_temp.tr(24, 100, pg_temp.day(0), pg_temp.m('c1'), pg_temp.m('c2'), 25)) ->> 'error',
    public.save_manual_movement(pg_temp.tr(24, 100, pg_temp.day(0), pg_temp.m('c3'), pg_temp.m('c3'), 25)) ->> 'error',
    public.save_manual_movement(pg_temp.tr(24, 100, pg_temp.day(0), pg_temp.m('c3'), pg_temp.m('c5'), 25)) ->> 'error'
  ],
  array['account_not_allowed', 'account_not_allowed', 'account_not_allowed'],
  'between two bank accounts, the same account, an account of Bruno'
);

-- What the app cannot change.
select throws_ok(
  $$update public.transactions set merged_into_id = pg_temp.id(2) where id = pg_temp.id(1)$$,
  '42501', null, 'the merge does not change from the app'
);
select throws_ok(
  $$insert into public.transactions (id, household_id, account_id, source, paid_by_member_id,
      entered_by_member_id, movement_date, amount_cents, currency, deleted_at)
    values (pg_temp.id(12), '00000000-0000-4000-8000-0000000000f1', pg_temp.cash_of(pg_temp.m('a1')),
      'manual', pg_temp.m('a1'), pg_temp.m('a1'), current_date, -100, 'EUR', now())$$,
  '42501', null, 'a manual movement is not inserted deleted'
);
select throws_ok(
  $$insert into public.transactions (id, household_id, account_id, source, paid_by_member_id,
      entered_by_member_id, movement_date, amount_cents, currency)
    values (pg_temp.id(13), '00000000-0000-4000-8000-0000000000f1', null,
      'manual', pg_temp.m('a1'), pg_temp.m('a1'), current_date, -100, 'EUR')$$,
  '42501', null, 'not inserted without account for oneself'
);
select throws_ok(
  $$insert into public.transactions (id, household_id, account_id, source, paid_by_member_id,
      entered_by_member_id, movement_date, amount_cents, currency)
    values (pg_temp.id(13), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('c1'),
      'manual', pg_temp.m('a1'), pg_temp.m('a1'), current_date, -100, 'EUR')$$,
  '42501', null, 'not inserted on a bank account'
);

-- Delete.
select is(
  public.delete_manual_movement(pg_temp.id(2), 0),
  '{"status": "conflict", "error": null, "version": 1}'::jsonb,
  'an old version: conflict'
);
select is(
  public.delete_manual_movement(pg_temp.id(2), (select t.version from public.transactions t where t.id = pg_temp.id(2))) ->> 'status',
  'ok',
  'the income deleted'
);
select isnt((select t.deleted_at from public.transactions t where t.id = pg_temp.id(2)), null, 'deleted_at set');
select is(public.delete_manual_movement(pg_temp.id(2), 1) ->> 'status', 'unchanged', 'deleted twice: unchanged');
select is(
  public.delete_manual_movement(pg_temp.id(21), (select t.version from public.transactions t where t.id = pg_temp.id(21))) ->> 'status',
  'ok',
  'a side of the transfer deleted'
);
select is(
  (select jsonb_build_array(tr ->> 'deleted_at' is not null,
     (select t.deleted_at is not null from public.transactions t where t.id = pg_temp.id(20)))
   from pg_temp.transfer_of(pg_temp.id(20)) tr),
  jsonb_build_array(true, true),
  'the transfer undone and its other manual side deleted'
);
select is(
  public.delete_manual_movement(pg_temp.id(99), 1) ->> 'error',
  'not_found',
  'an unknown movement'
);

-- Move onto the cash: only who paid.
select is(public.move_manual_to_cash(pg_temp.id(4), 1) ->> 'error', 'not_found', 'Anna only entered it');

select pg_temp.login('00000000-0000-4000-8000-00000000000b');
select is(
  (select count(*) from public.transactions t where t.id = pg_temp.id(4)),
  1::bigint,
  'Bruno sees the expense he paid'
);
select is(
  (select count(*) from public.transactions t where t.id = pg_temp.id(1)),
  0::bigint,
  'Bruno does not see the expenses of Anna'
);

-- Bruno: an expense entered by him without account, merged later.
select is(
  public.save_manual_movement(pg_temp.mv(30, 'expense', 1200, pg_temp.day(-4), pg_temp.cash_of(pg_temp.m('b1')), pg_temp.id(302))) ->> 'status',
  'ok',
  'Bruno in cash'
);

-- The server: matches after the sync.
reset role;
select pg_temp.bank(40, pg_temp.m('c1'), pg_temp.day(-5), -5000);
select pg_temp.bank(41, pg_temp.m('c5'), pg_temp.day(-1), -5890);
select pg_temp.bank(42, pg_temp.m('c1'), pg_temp.day(-2), -2000, 'PMNT/CWDL');
select pg_temp.bank(43, pg_temp.m('c2'), pg_temp.day(-2), -3000, 'CCRD/POSD');

set local role service_role;
select is(
  public.apply_manual_matches(pg_temp.m('a1'), current_date - 30),
  '{"linked": 1, "merged": 0, "withdrawals": 1}'::jsonb,
  'Anna: the withdrawal linked, one recognised by its code'
);
select is(
  public.apply_manual_matches(pg_temp.m('b1'), current_date - 30),
  '{"linked": 0, "merged": 1, "withdrawals": 0}'::jsonb,
  'Bruno: the expense entered by Anna merged'
);
select is(
  public.apply_manual_matches(pg_temp.m('a1'), current_date - 30),
  '{"linked": 0, "merged": 0, "withdrawals": 0}'::jsonb,
  'again: nothing'
);
reset role;

select is(
  (select jsonb_build_array(tr ->> 'out_transaction_id' = pg_temp.id(40)::text,
     pg_temp.tx(pg_temp.id(40)) ->> 'line_kind', pg_temp.tx(pg_temp.id(40)) ->> 'line_transfer' = tr ->> 'id')
   from pg_temp.transfer_of(pg_temp.id(22)) tr),
  jsonb_build_array(true, 'transfer', true),
  'the bank side of the withdrawal'
);
select is(
  (select jsonb_build_array(tr ->> 'origin', c ->> 'amount_cents', c ->> 'account_id' = pg_temp.cash_of(pg_temp.m('a1'))::text,
     c ->> 'line_kind', pg_temp.tx(pg_temp.id(42)) ->> 'line_kind')
   from pg_temp.transfer_of(pg_temp.id(42)) tr
   cross join lateral pg_temp.tx((tr ->> 'in_transaction_id')::uuid) c),
  jsonb_build_array('auto', '2000', true, 'transfer', 'transfer'),
  'the withdrawal by code: an automatic transfer with the cash side'
);
select is(pg_temp.tx(pg_temp.id(43)) ->> 'line_kind', null, 'another code: nothing');
set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select is(
  public.save_manual_movement(pg_temp.tr(44, 2000, pg_temp.day(-1), pg_temp.m('c1'), pg_temp.cash_of(pg_temp.m('a1')), 45)) ->> 'error',
  'transfer_already_recorded',
  'the withdrawal already recognised from the bank: not entered again'
);
reset role;
select is(
  (select jsonb_build_array(b ->> 'line_kind', b ->> 'line_category' = pg_temp.id(302)::text, b ->> 'shares',
     x.deleted_at is not null, x.merged_into_id = pg_temp.id(41), b ->> 'movement_date' = pg_temp.day(-1)::text)
   from pg_temp.tx(pg_temp.id(41)) b, public.transactions x
   where x.id = pg_temp.id(4)),
  jsonb_build_array('expense', true, 'a1:-2945,b1:-2945', true, true, true),
  'merged: the imported takes kind, category and shares, the date of the bank; the manual deleted'
);

-- Separate.
set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select is(public.separate_manual_movement(pg_temp.id(41), 1) ->> 'error', 'not_found', 'only the owner of the imported');
select pg_temp.login('00000000-0000-4000-8000-00000000000b');
select is(
  public.separate_manual_movement(pg_temp.id(41), (select t.version from public.transactions t where t.id = pg_temp.id(41))) ->> 'status',
  'ok',
  'Bruno separates them'
);
select is(
  (select jsonb_build_array(pg_temp.tx(pg_temp.id(41)) ->> 'line_kind', pg_temp.tx(pg_temp.id(41)) ->> 'shares',
     t.deleted_at, t.merged_into_id = pg_temp.id(41))
   from public.transactions t where t.id = pg_temp.id(4)),
  jsonb_build_array(null, 'b1:-5890', null, true),
  'the imported to classify, the manual back'
);
select is(public.separate_manual_movement(pg_temp.id(41), 1) ->> 'status', 'unchanged', 'separated twice: unchanged');
reset role;
set local role service_role;
select is(
  public.apply_manual_matches(pg_temp.m('b1'), current_date - 30) ->> 'merged',
  '0',
  'separated: not merged again'
);
reset role;

-- Bruno moves the expense onto his cash.
set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000b');
select is(
  public.move_manual_to_cash(pg_temp.id(4), (select t.version from public.transactions t where t.id = pg_temp.id(4))) ->> 'status',
  'ok',
  'onto the cash of Bruno'
);
select is(
  (select t.account_id = pg_temp.cash_of(pg_temp.m('b1')) from public.transactions t where t.id = pg_temp.id(4)),
  true,
  'the account is the cash'
);
select is(public.move_manual_to_cash(pg_temp.id(4), 1) ->> 'status', 'unchanged', 'moved twice: unchanged');
select is(
  public.delete_manual_movement(pg_temp.id(4), (select t.version from public.transactions t where t.id = pg_temp.id(4))) ->> 'status',
  'ok',
  'the separated expense deleted'
);
select is(
  (select t.merged_into_id from public.transactions t where t.id = pg_temp.id(4)),
  null,
  'deleted: no longer marked as merged'
);
select is(
  public.separate_manual_movement(pg_temp.id(41), (select t.version from public.transactions t where t.id = pg_temp.id(41))) ->> 'error',
  'not_found',
  'separating again does not bring it back'
);

-- Undo the withdrawal by code: the cash side is deleted.
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select is(
  public.cancel_transfer((pg_temp.transfer_of(pg_temp.id(42)) ->> 'id')::uuid, 1) ->> 'status',
  'ok',
  'the withdrawal by code undone'
);
select is(
  (select jsonb_build_array(pg_temp.tx(pg_temp.id(42)) ->> 'line_kind',
     (select t.deleted_at is not null from public.transactions t
      where t.id = ((pg_temp.transfer_of(pg_temp.id(42)) ->> 'in_transaction_id')::uuid)))),
  jsonb_build_array(null, true),
  'the bank movement to classify, the cash side deleted'
);
reset role;
set local role service_role;
select is(
  public.apply_manual_matches(pg_temp.m('a1'), current_date - 30) ->> 'withdrawals',
  '0',
  'undone: not made again'
);
reset role;

-- Ambiguity: two movements of the bank for one waiting withdrawal.
set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select is(
  public.save_manual_movement(pg_temp.tr(50, 7000, pg_temp.day(-3), pg_temp.m('c1'), pg_temp.cash_of(pg_temp.m('a1')), 51)) ->> 'status',
  'ok',
  'another withdrawal'
);
reset role;
select pg_temp.bank(52, pg_temp.m('c1'), pg_temp.day(-3), -7000);
select pg_temp.bank(53, pg_temp.m('c1'), pg_temp.day(-2), -7000);
select pg_temp.bank(54, pg_temp.m('c1'), pg_temp.day(-7), -7000);
set local role service_role;
select is(
  public.apply_manual_matches(pg_temp.m('a1'), current_date - 30) ->> 'linked',
  '0',
  'two candidates: nothing linked'
);
reset role;
select is(
  (select jsonb_build_array(pg_temp.tx(pg_temp.id(52)) ->> 'line_kind', pg_temp.tx(pg_temp.id(54)) ->> 'line_kind')),
  jsonb_build_array(null, null),
  'both to classify; a day before the withdrawal is out of the window'
);

-- E5.3: from a bank movement, the waiting withdrawal or a new cash side.
set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select is(
  public.set_manual_transfer(
    (select l.id from public.transaction_lines l where l.transaction_id = pg_temp.id(52)), 1,
    pg_temp.cash_of(pg_temp.m('a1')), pg_temp.id(50)
  ) ->> 'status',
  'ok',
  'the bank movement linked to the waiting withdrawal'
);
select is(
  (select jsonb_build_array(tr ->> 'out_transaction_id' = pg_temp.id(52)::text, tr ->> 'in_transaction_id' = pg_temp.id(50)::text,
     pg_temp.tx(pg_temp.id(52)) ->> 'line_kind')
   from pg_temp.transfer_of(pg_temp.id(50)) tr),
  jsonb_build_array(true, true, 'transfer'),
  'the waiting transfer completed'
);
select is(
  public.set_manual_transfer(
    (select l.id from public.transaction_lines l where l.transaction_id = pg_temp.id(53)), 1,
    pg_temp.cash_of(pg_temp.m('a1')), pg_temp.id(50)
  ) ->> 'error',
  'transfer_side_not_valid',
  'the withdrawal already complete'
);
select is(
  public.set_manual_transfer(
    (select l.id from public.transaction_lines l where l.transaction_id = pg_temp.id(53)), 1,
    pg_temp.cash_of(pg_temp.m('a1'))
  ) ->> 'status',
  'ok',
  'towards the cash without a side: the cash side made'
);
select is(
  (select jsonb_build_array(c ->> 'amount_cents', c ->> 'source', c ->> 'line_kind', c ->> 'movement_date' = pg_temp.day(-2)::text)
   from pg_temp.transfer_of(pg_temp.id(53)) tr
   cross join lateral pg_temp.tx((tr ->> 'in_transaction_id')::uuid) c),
  jsonb_build_array('7000', 'manual', 'transfer', true),
  'the cash side: opposite, manual, same date'
);
select is(
  public.set_manual_transfer(
    (select l.id from public.transaction_lines l where l.transaction_id = pg_temp.id(53)),
    (select l.version from public.transaction_lines l where l.transaction_id = pg_temp.id(53)),
    pg_temp.cash_of(pg_temp.m('a1'))
  ) ->> 'status',
  'unchanged',
  'the same again: unchanged'
);
select is(
  public.set_manual_transfer(
    (select l.id from public.transaction_lines l where l.transaction_id = pg_temp.id(54)), 1,
    pg_temp.m('c3'), null, pg_temp.id(53)
  ) ->> 'error',
  'transfer_side_not_valid',
  'no funded payment towards a manual account'
);
select is(
  public.cancel_transfer(
    (pg_temp.transfer_of(pg_temp.id(53)) ->> 'id')::uuid,
    (pg_temp.transfer_of(pg_temp.id(53)) ->> 'version')::int
  ) ->> 'status',
  'ok',
  'undone'
);
select is(
  (select jsonb_build_array(pg_temp.tx(pg_temp.id(53)) ->> 'line_kind',
     (select count(*) from public.transactions t
      where t.account_id = pg_temp.cash_of(pg_temp.m('a1')) and t.amount_cents = 7000 and t.deleted_at is null))),
  jsonb_build_array(null, 1),
  'the bank movement to classify, its cash side deleted, the other withdrawal kept'
);

-- A withdrawal entered today, the bank movement with the code the day
-- before: not linked (before the withdrawal), not made again by the code.
select is(
  public.save_manual_movement(pg_temp.tr(70, 3000, pg_temp.day(0), pg_temp.m('c2'), pg_temp.cash_of(pg_temp.m('a1')), 71)) ->> 'status',
  'ok',
  'a withdrawal with the card'
);
reset role;
select pg_temp.bank(72, pg_temp.m('c2'), pg_temp.day(-1), -3000, 'PMNT/CWDL');
set local role service_role;
select is(
  public.apply_manual_matches(pg_temp.m('a1'), current_date - 30),
  '{"linked": 0, "merged": 0, "withdrawals": 0}'::jsonb,
  'the code does not count a withdrawal already entered'
);
reset role;
set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select is(
  public.set_manual_transfer(
    (select l.id from public.transaction_lines l where l.transaction_id = pg_temp.id(72)), 1,
    pg_temp.cash_of(pg_temp.m('a1'))
  ) ->> 'status',
  'ok',
  'E5 towards the cash'
);
select is(
  (select jsonb_build_array(tr ->> 'out_transaction_id' = pg_temp.id(72)::text, tr ->> 'in_transaction_id' = pg_temp.id(70)::text,
     (select count(*) from public.transactions t
      where t.account_id = pg_temp.cash_of(pg_temp.m('a1')) and t.amount_cents = 3000 and t.deleted_at is null))
   from pg_temp.transfer_of(pg_temp.id(72)) tr),
  jsonb_build_array(true, true, 1),
  'the only waiting withdrawal taken, no second cash side'
);

-- Dario sees and changes nothing of Casa di prova.
select pg_temp.login('00000000-0000-4000-8000-00000000000d');
select is(
  array[
    public.delete_manual_movement(pg_temp.id(1), 1) ->> 'error',
    public.move_manual_to_cash(pg_temp.id(4), 1) ->> 'error',
    public.separate_manual_movement(pg_temp.id(41), 1) ->> 'error'
  ],
  array['not_found', 'not_found', 'not_found'],
  'another household: not_found'
);
select is(
  public.save_manual_movement(pg_temp.mv(60, 'expense', 100, pg_temp.day(0), pg_temp.cash_of(pg_temp.m('a1')), pg_temp.id(302))) ->> 'error',
  'account_not_allowed',
  'the cash of Anna'
);
reset role;

-- Only the server matches.
set local role authenticated;
select throws_ok(
  $$select public.apply_manual_matches(pg_temp.m('a1'), current_date)$$,
  '42501', null, 'the app does not call apply_manual_matches'
);
reset role;
set local role anon;
select throws_ok(
  $$select public.save_manual_movement('{}'::jsonb)$$,
  '42501', null, 'anon does not save'
);
reset role;

select is(
  (select count(*) from public.transactions t
   where t.source = 'manual' and t.deleted_at is null
     and not exists (select 1 from public.transaction_lines l where l.transaction_id = t.id and l.kind is not null)),
  0::bigint,
  'every manual movement not deleted is classified'
);
select is(
  (select count(*) from public.transactions t where t.merged_into_id is not null),
  0::bigint,
  'no merge left'
);
select is(
  (select count(*) from public.transfers tr where tr.deleted_at is null and tr.origin = 'manual'
     and (tr.out_transaction_id is null or tr.in_transaction_id is null)),
  0::bigint,
  'no manual transfer still waiting'
);

select * from finish();
rollback;
