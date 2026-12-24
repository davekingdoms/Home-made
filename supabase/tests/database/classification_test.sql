-- Functions of the classification (docs/spec/schema.md, 5 "Funzioni della
-- classificazione", and 13): classify_lines with one, two and three members
-- and the three choices of shares, a mixed group atomic for each line,
-- repetitions, versions, who is only involved; set_line_amount and
-- delete_line; cancel_transfer and cancel_settlement without the server
-- making them again; classify_plan; set_manual_transfer; the count to
-- classify; permissions.
-- Invented users: Anna (a1), Bruno (b1) and Carla (c1, from 2031-04-01) in
-- "Casa di prova" (from 2031-03-01); Dario (d1) alone in another household.
begin;

create extension if not exists pgtap with schema extensions;

select plan(146);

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

create function pg_temp.id(n int)
returns uuid
language sql
immutable
as $$
  select ('00000000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;

-- Members by letter: a1, b1, c1, d1.
create function pg_temp.m(code text)
returns uuid
language sql
immutable
as $$
  select ('00000000-0000-4000-8000-0000000000' || code)::uuid
$$;

-- Accounts: ...0000000000c1 to ...c7 by code.
create function pg_temp.acc(code text)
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

-- The first line of the movement number n.
create function pg_temp.line(n int)
returns uuid
language sql
security definer
as $$
  select l.id from public.transaction_lines l
  where l.transaction_id = pg_temp.id(line.n) and l.position = 1
$$;

-- A line as a JSON object, with its tags and its shares ("a1:-7500,b1:-2500").
create function pg_temp.info(line_id uuid)
returns jsonb
language sql
security definer
as $$
  select to_jsonb(l)
    || jsonb_build_object(
      'tags', (select coalesce(string_agg(right(lt.tag_id::text, 3), ',' order by lt.tag_id), '')
               from public.line_tags lt where lt.line_id = l.id),
      'shares', (select string_agg(right(s.member_id::text, 2) || ':' || s.amount_cents, ',' order by s.member_id)
                 from public.line_shares s where s.line_id = l.id),
      'weights', (select string_agg(right(s.member_id::text, 2) || ':' || s.weight::float8, ',' order by s.member_id)
                  from public.line_shares s where s.line_id = l.id)
    )
  from public.transaction_lines l
  where l.id = info.line_id
$$;

create function pg_temp.payer_only()
returns jsonb
language sql
immutable
as $$ select '{"mode": "payer_only"}'::jsonb $$;

create function pg_temp.household()
returns jsonb
language sql
immutable
as $$ select '{"mode": "household_default"}'::jsonb $$;

-- Custom weights of Anna, Bruno, Carla and Dario (null: no share).
create function pg_temp.custom(anna numeric, bruno numeric, carla numeric default null, dario numeric default null)
returns jsonb
language sql
immutable
as $$
  select jsonb_build_object('mode', 'custom', 'weights', jsonb_agg(jsonb_build_object('member_id', m, 'weight', w)))
  from (values
    (pg_temp.m('a1'), anna), (pg_temp.m('b1'), bruno), (pg_temp.m('c1'), carla), (pg_temp.m('d1'), dario)
  ) as t (m, w)
  where w is not null
$$;

-- An item of classify_lines for the first line of the movement n, with the
-- version read now unless given.
create function pg_temp.op(
  n int, kind text, category_id uuid, shares jsonb,
  tag_ids uuid[] default '{}', deductible_730 boolean default null, version int default null
)
returns jsonb
language sql
security definer
as $$
  select jsonb_build_object(
    'line_id', l.id,
    'version', coalesce(op.version, l.version),
    'kind', op.kind,
    'category_id', op.category_id,
    'shares', op.shares,
    'tag_ids', to_jsonb(op.tag_ids),
    'deductible_730', op.deductible_730,
    'excluded_from_budget', false
  )
  from public.transaction_lines l
  where l.id = pg_temp.line(op.n)
$$;

create function pg_temp.statuses(result jsonb)
returns jsonb
language sql
immutable
as $$ select jsonb_path_query_array(result, '$[*].status') $$;

create function pg_temp.errors(result jsonb)
returns jsonb
language sql
immutable
as $$ select jsonb_path_query_array(result, '$[*].error') $$;

-- Versions of the other rows.
create function pg_temp.row_version(tbl text, row_id uuid)
returns int
language plpgsql
security definer
as $$
declare
  v int;
begin
  execute format('select version from public.%I where id = $1', tbl) into v using row_id;
  return v;
end;
$$;

create function pg_temp.transfer_of(n int)
returns uuid
language sql
security definer
as $$
  select tr.id from public.transfers tr
  where pg_temp.id(transfer_of.n) in (tr.out_transaction_id, tr.in_transaction_id)
  order by tr.deleted_at is null desc, tr.origin = 'manual' desc
  limit 1
$$;

-- The count to classify of the caller, kept to compare it later.
create function pg_temp.mark()
returns void
language sql
as $$ select set_config('test.unclassified', public.unclassified_count()::text, true) $$;

create function pg_temp.delta()
returns int
language sql
as $$ select public.unclassified_count() - current_setting('test.unclassified')::int $$;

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
  ('00000000-0000-4000-8000-0000000000f1', 'Casa di prova', '2031-03-01'),
  ('00000000-0000-4000-8000-0000000000f2', 'Altra casa di prova', '2031-03-01');
insert into public.members (id, household_id, user_id, start_date, joined_at) values
  (pg_temp.m('a1'), '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-00000000000a', '2031-03-01', now() - interval '3 days');
insert into public.members (id, household_id, user_id, start_date, joined_at) values
  (pg_temp.m('b1'), '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-00000000000b', '2031-03-01', now() - interval '2 days');
insert into public.members (id, household_id, user_id, start_date, joined_at) values
  (pg_temp.m('c1'), '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-00000000000c', '2031-04-01', now() - interval '1 day');
insert into public.members (id, household_id, user_id, start_date) values
  (pg_temp.m('d1'), '00000000-0000-4000-8000-0000000000f2',
   '00000000-0000-4000-8000-00000000000d', '2031-03-01');

insert into public.bank_connections (id, member_id, aspsp_name, aspsp_country, uses_global_app, status) values
  ('00000000-0000-4000-8000-0000000000e1', pg_temp.m('a1'), 'Banca di Prova', 'IT', true, 'active'),
  ('00000000-0000-4000-8000-0000000000e2', pg_temp.m('a1'), 'Altra Banca di Prova', 'IT', true, 'active'),
  ('00000000-0000-4000-8000-0000000000e3', pg_temp.m('a1'), 'PayPal', 'IT', true, 'active'),
  ('00000000-0000-4000-8000-0000000000e4', pg_temp.m('b1'), 'Banca di Prova', 'IT', true, 'active'),
  ('00000000-0000-4000-8000-0000000000e5', pg_temp.m('b1'), 'PayPal', 'IT', true, 'active'),
  ('00000000-0000-4000-8000-0000000000e6', pg_temp.m('d1'), 'Banca di Prova', 'IT', true, 'active');

-- Anna: a card and a current account of the first bank, a current account
-- of the second, PayPal. Bruno: a current account and PayPal. Dario: a
-- current account.
insert into public.accounts (id, household_id, owner_member_id, kind, connection_id, currency, display_name) values
  (pg_temp.acc('c1'), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('a1'), 'card',
   '00000000-0000-4000-8000-0000000000e1', 'EUR', 'Carta di prova'),
  (pg_temp.acc('c2'), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('a1'), 'bank',
   '00000000-0000-4000-8000-0000000000e1', 'EUR', 'Conto di prova'),
  (pg_temp.acc('c3'), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('a1'), 'bank',
   '00000000-0000-4000-8000-0000000000e2', 'EUR', 'Altro conto di prova'),
  (pg_temp.acc('c4'), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('a1'), 'paypal',
   '00000000-0000-4000-8000-0000000000e3', 'XXX', 'anna.prova@example.com'),
  (pg_temp.acc('c5'), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('b1'), 'bank',
   '00000000-0000-4000-8000-0000000000e4', 'EUR', 'Conto di Bruno'),
  (pg_temp.acc('c6'), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('b1'), 'paypal',
   '00000000-0000-4000-8000-0000000000e5', 'XXX', 'bruno.prova@example.com'),
  (pg_temp.acc('c7'), '00000000-0000-4000-8000-0000000000f2', pg_temp.m('d1'), 'bank',
   '00000000-0000-4000-8000-0000000000e6', 'EUR', 'Conto di Dario');

insert into public.paypal_emails (user_id, email, source) values
  ('00000000-0000-4000-8000-00000000000a', 'anna.prova@example.com', 'linked_account'),
  ('00000000-0000-4000-8000-00000000000b', 'bruno.prova@example.com', 'linked_account');

-- Categories (...301 and following) and tags (...401, ...402).
insert into public.categories (id, household_id, parent_id, name, kind, scope, owner_member_id, deductible_730_default, archived_at) values
  (pg_temp.id(301), '00000000-0000-4000-8000-0000000000f1', null, 'Macro di prova', 'expense', 'shared', null, false, null),
  (pg_temp.id(306), '00000000-0000-4000-8000-0000000000f1', null, 'Entrate di prova', 'income', 'shared', null, false, null),
  (pg_temp.id(308), '00000000-0000-4000-8000-0000000000f2', null, 'Macro di Dario', 'expense', 'shared', null, false, null);
insert into public.categories (id, household_id, parent_id, name, kind, scope, owner_member_id, deductible_730_default, archived_at) values
  (pg_temp.id(302), '00000000-0000-4000-8000-0000000000f1', pg_temp.id(301), 'Spesa di prova', 'expense', 'shared', null, false, null),
  (pg_temp.id(303), '00000000-0000-4000-8000-0000000000f1', pg_temp.id(301), 'Farmacia di prova', 'expense', 'shared', null, true, null),
  (pg_temp.id(304), '00000000-0000-4000-8000-0000000000f1', pg_temp.id(301), 'Vecchia di prova', 'expense', 'shared', null, false, '2031-03-02 10:00+00'),
  (pg_temp.id(305), '00000000-0000-4000-8000-0000000000f1', pg_temp.id(301), 'Mia di prova', 'expense', 'personal', pg_temp.m('a1'), false, null),
  (pg_temp.id(307), '00000000-0000-4000-8000-0000000000f1', pg_temp.id(306), 'Rimborso di prova', 'income', 'shared', null, false, null),
  (pg_temp.id(309), '00000000-0000-4000-8000-0000000000f2', pg_temp.id(308), 'Spesa di Dario', 'expense', 'shared', null, false, null);
insert into public.tags (id, household_id, name, scope, owner_member_id) values
  (pg_temp.id(401), '00000000-0000-4000-8000-0000000000f1', 'Viaggio di prova', 'shared', null),
  (pg_temp.id(402), '00000000-0000-4000-8000-0000000000f1', 'Etichetta di Anna', 'personal', pg_temp.m('a1'));

-- An installment plan of Anna on PayPal, without category, and a deleted one.
insert into public.installment_plans (
  id, household_id, account_id, merchant, total_cents, installments_count, purchase_date, deleted_at
) values
  (pg_temp.id(501), '00000000-0000-4000-8000-0000000000f1', pg_temp.acc('c4'),
   'Negozio di prova', 30000, 3, '2031-03-20', null),
  (pg_temp.id(502), '00000000-0000-4000-8000-0000000000f1', pg_temp.acc('c4'),
   'Altro negozio di prova', 20000, 2, '2031-03-20', '2031-03-21 10:00+00');

-- Movements by number, as the bank sync creates them.
create function pg_temp.movement(
  n int, account_code text, movement_date date, amount_cents bigint,
  counterparty_email text default null, plan_id uuid default null
)
returns void
language sql
as $$
  insert into public.transactions (
    id, household_id, account_id, source, paid_by_member_id, movement_date,
    amount_cents, currency, counterparty, counterparty_email, installment_plan_id
  )
  select pg_temp.id(movement.n), a.household_id, a.id, 'bank', a.owner_member_id,
         movement.movement_date, movement.amount_cents, 'EUR', 'Esercente di prova',
         movement.counterparty_email, movement.plan_id
  from public.accounts a
  where a.id = pg_temp.acc(movement.account_code)
$$;

select pg_temp.movement(101, 'c2', '2031-03-10', -10000);
select pg_temp.movement(102, 'c2', '2031-04-10', -10000);
select pg_temp.movement(103, 'c2', '2031-04-12', -3000);
select pg_temp.movement(104, 'c2', '2031-04-15', 5000);
select pg_temp.movement(105, 'c2', '2031-04-16', 1500);
select pg_temp.movement(106, 'c2', '2031-04-17', -2000);
select pg_temp.movement(107, 'c2', '2031-04-18', -1000);
select pg_temp.movement(108, 'c2', '2031-04-18', -1000);
select pg_temp.movement(109, 'c2', '2031-04-18', -1000);
select pg_temp.movement(110, 'c2', '2031-04-18', -1000);
select pg_temp.movement(111, 'c2', '2031-04-18', -1000);
select pg_temp.movement(112, 'c2', '2031-04-20', -9000);
select pg_temp.movement(120, 'c2', '2031-04-05', -20000);
select pg_temp.movement(121, 'c3', '2031-04-05', 20000);
select pg_temp.movement(122, 'c2', '2031-04-22', -5000);
select pg_temp.movement(123, 'c2', '2031-04-23', -2599);
select pg_temp.movement(124, 'c4', '2031-04-23', -2599);
select pg_temp.movement(125, 'c2', '2031-04-22', -4000);
select pg_temp.movement(126, 'c3', '2031-04-30', 4000);
select pg_temp.movement(127, 'c3', '2031-04-29', 4000);
select pg_temp.movement(132, 'c2', '2031-04-24', -1800);
select pg_temp.movement(133, 'c4', '2031-04-24', -1800);
select pg_temp.movement(134, 'c2', '2031-04-24', -700);
select pg_temp.movement(135, 'c4', '2031-04-24', -600);
select pg_temp.movement(136, 'c2', '2031-04-26', -2599);
select pg_temp.movement(130, 'c4', '2031-04-25', -1500, 'bruno.prova@example.com');
select pg_temp.movement(131, 'c6', '2031-04-25', 1500, 'anna.prova@example.com');
select pg_temp.movement(140, 'c4', '2031-03-25', -10000, null, pg_temp.id(501));
select pg_temp.movement(141, 'c4', '2031-04-25', -10000, null, pg_temp.id(501));
select pg_temp.movement(142, 'c4', '2031-05-25', -10000, null, pg_temp.id(501));
select pg_temp.movement(150, 'c7', '2031-04-10', -4200);
select pg_temp.check_deferred();

-- Two versions of the default shares: Anna and Bruno 3:1 from the start;
-- with Carla 1:1:2 from her start date.
set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select public.set_default_shares('2031-03-01', pg_temp.custom(3, 1) -> 'weights');
select public.set_default_shares('2031-04-01', pg_temp.custom(1, 1, 2) -> 'weights');
select pg_temp.check_deferred();
reset role;

-- Permissions

select is(
  (select bool_or(has_function_privilege('anon', p.oid, 'execute'))
   from pg_proc p
   where p.pronamespace = 'public'::regnamespace
     and p.proname in ('classify_lines', 'set_line_amount', 'delete_line', 'cancel_transfer',
                       'cancel_settlement', 'classify_plan', 'cancel_plan', 'restore_plan',
                       'classify_plan_lines', 'set_manual_transfer', 'is_line_linked',
                       'classification_weights', 'weights_equivalent')),
  false,
  'anon executes none of the new functions'
);
select is(
  (select bool_and(has_function_privilege('authenticated', p.oid, 'execute'))
   from pg_proc p
   where p.pronamespace = 'public'::regnamespace
     and p.proname in ('classify_lines', 'set_line_amount', 'delete_line', 'cancel_transfer',
                       'cancel_settlement', 'classify_plan', 'cancel_plan', 'restore_plan',
                       'set_manual_transfer')),
  true,
  'authenticated executes the functions of the app'
);
select results_eq(
  $$select p.proname::text collate "default", p.prosecdef
    from pg_proc p
    where p.pronamespace = 'public'::regnamespace
      and p.proname in ('classify_lines', 'set_line_amount', 'delete_line', 'cancel_transfer',
                        'cancel_settlement', 'classify_plan', 'set_manual_transfer')
    order by p.proname$$,
  $$values ('cancel_settlement', true), ('cancel_transfer', false), ('classify_lines', false),
           ('classify_plan', true), ('delete_line', false), ('set_line_amount', false),
           ('set_manual_transfer', true)$$,
  'security invoker where the policies are enough, definer for the other three'
);

set local role anon;
select throws_ok($$select public.classify_lines('[]')$$, '42501', null, 'anon cannot call classify_lines');
select throws_ok($$select public.set_line_amount(null, 1, 1)$$, '42501', null, 'anon cannot call set_line_amount');
select throws_ok($$select public.delete_line(null, 1)$$, '42501', null, 'anon cannot call delete_line');
select throws_ok($$select public.cancel_transfer(null, 1)$$, '42501', null, 'anon cannot call cancel_transfer');
select throws_ok($$select public.cancel_settlement(null, 1)$$, '42501', null, 'anon cannot call cancel_settlement');
select throws_ok($$select public.classify_plan(null, 1, null, null)$$, '42501', null, 'anon cannot call classify_plan');
select throws_ok($$select public.set_manual_transfer(null, 1, null)$$, '42501', null, 'anon cannot call set_manual_transfer');
reset role;

-- classify_lines: the shape

set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select pg_temp.mark();

select throws_ok($$select public.classify_lines('[]')$$, 'P0001', 'invalid_ops', 'no item: invalid_ops');
select throws_ok(
  $$select public.classify_lines(
      (select jsonb_agg(pg_temp.op(101, 'expense', pg_temp.id(302), pg_temp.payer_only()))
       from generate_series(1, 501)))$$,
  'P0001', 'invalid_ops', '501 items: invalid_ops'
);
select throws_ok(
  $$select public.classify_lines(jsonb_build_array(
      pg_temp.op(101, 'expense', pg_temp.id(302), '{"mode": "everybody"}')))$$,
  'P0001', 'invalid_ops', 'an unknown mode of the shares: invalid_ops'
);
select throws_ok(
  $$select public.classify_lines(jsonb_build_array(
      pg_temp.op(101, 'expense', pg_temp.id(302), pg_temp.payer_only()) || '{"line_id": "not-a-uuid"}'))$$,
  'P0001', 'invalid_ops', 'a line id that is not a uuid: invalid_ops'
);
select throws_ok(
  $$select public.classify_lines(jsonb_build_array(
      pg_temp.op(101, 'expense', pg_temp.id(302), pg_temp.custom(1, 0))))$$,
  'P0001', 'invalid_ops', 'a weight at zero: invalid_ops'
);
select is(pg_temp.info(pg_temp.line(101)) ->> 'kind', null, 'nothing is written by a call with a wrong shape');

-- One, two and three members

select is(
  pg_temp.statuses(public.classify_lines(jsonb_build_array(
    pg_temp.op(101, 'expense', pg_temp.id(302), pg_temp.household()),
    pg_temp.op(102, 'expense', pg_temp.id(302), pg_temp.household())
  ))),
  '["ok", "ok"]'::jsonb,
  'two lines of different dates with the default shares'
);
select is(pg_temp.info(pg_temp.line(101)) ->> 'shares', 'a1:-7500,b1:-2500',
  'the line of March takes the version of March (Anna and Bruno 3:1)');
select is(pg_temp.info(pg_temp.line(102)) ->> 'shares', 'a1:-2500,b1:-2500,c1:-5000',
  'the line of April takes the version with Carla (1:1:2)');
select results_eq(
  $$select l.kind, l.category_id, l.deductible_730, l.version from public.transaction_lines l where l.id = pg_temp.line(101)$$,
  $$values ('expense'::text, pg_temp.id(302), false, 2)$$,
  'kind, category, flag of the category and a new version'
);
select is(
  public.classify_lines(jsonb_build_array(
    pg_temp.op(103, 'expense', pg_temp.id(302), pg_temp.custom(1, 1, 1))
  )) -> 0,
  jsonb_build_object('line_id', pg_temp.line(103), 'status', 'ok', 'error', null, 'version', 2),
  'the result of a line: id, status, error and version'
);
select is(pg_temp.info(pg_temp.line(103)) ->> 'shares', 'a1:-1000,b1:-1000,c1:-1000',
  'custom weights among three members');
select is(pg_temp.delta(), -3, 'three movements less to classify');

select is(
  pg_temp.errors(public.classify_lines(jsonb_build_array(
    pg_temp.op(112, 'expense', pg_temp.id(302), pg_temp.custom(1, null, null, 1)),
    pg_temp.op(101, 'expense', pg_temp.id(302), pg_temp.custom(1, null, 1))
  ))),
  '["member_not_eligible", "member_not_eligible"]'::jsonb,
  'a member of another household and a member not yet started: member_not_eligible'
);

select pg_temp.login('00000000-0000-4000-8000-00000000000d');
select is(
  pg_temp.statuses(public.classify_lines(jsonb_build_array(
    pg_temp.op(150, 'expense', pg_temp.id(309), pg_temp.household())
  ))),
  '["ok"]'::jsonb,
  'Dario alone classifies with the default shares'
);
select is(pg_temp.info(pg_temp.line(150)) ->> 'shares', 'd1:-4200', 'one member: the whole line to Dario');
select is(
  pg_temp.errors(public.classify_lines(jsonb_build_array(
    pg_temp.op(101, 'expense', pg_temp.id(309), pg_temp.payer_only())
  ))),
  '["not_found"]'::jsonb,
  'Dario does not find a line of Anna'
);

-- Repetitions

select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select is(
  public.classify_lines(jsonb_build_array(
    pg_temp.op(101, 'expense', pg_temp.id(302), pg_temp.household(), version => 1),
    pg_temp.op(102, 'expense', pg_temp.id(302), pg_temp.household(), version => 1)
  )),
  jsonb_build_array(
    jsonb_build_object('line_id', pg_temp.line(101), 'status', 'unchanged', 'error', null, 'version', 2),
    jsonb_build_object('line_id', pg_temp.line(102), 'status', 'unchanged', 'error', null, 'version', 2)
  ),
  'the same call again: unchanged, with the current versions'
);
select is(
  pg_temp.statuses(public.classify_lines(jsonb_build_array(
    pg_temp.op(101, 'expense', pg_temp.id(302), pg_temp.custom(6, 2)),
    pg_temp.op(102, 'expense', pg_temp.id(302), pg_temp.custom(0.5, 0.5, 1))
  ))),
  '["unchanged", "unchanged"]'::jsonb,
  'custom weights equivalent to the default ones: unchanged'
);
select is(
  (select array_agg(pg_temp.info(pg_temp.line(n)) ->> 'version' order by n) from unnest(array[101, 102]) as n),
  array['2', '2'],
  'the versions do not change'
);

-- The version goes up also with only tags or only shares

select is(
  pg_temp.statuses(public.classify_lines(jsonb_build_array(
    pg_temp.op(103, 'expense', pg_temp.id(302), pg_temp.custom(1, 1, 1), array[pg_temp.id(401)])
  ))),
  '["ok"]'::jsonb,
  'a tag added'
);
select is((pg_temp.info(pg_temp.line(103)) ->> 'version')::int, 3, 'only a tag: the version goes up');
select is(pg_temp.info(pg_temp.line(103)) ->> 'tags', '401', 'the tag is on the line');
select is(
  pg_temp.statuses(public.classify_lines(jsonb_build_array(
    pg_temp.op(103, 'expense', pg_temp.id(302), pg_temp.custom(2, 1, 1), array[pg_temp.id(401)])
  ))),
  '["ok"]'::jsonb,
  'other weights'
);
select is((pg_temp.info(pg_temp.line(103)) ->> 'version')::int, 4, 'only the shares: the version goes up');
select is(pg_temp.info(pg_temp.line(103)) ->> 'shares', 'a1:-1500,b1:-750,c1:-750', 'the cents with the new weights');

-- Kinds and categories

select is(
  pg_temp.statuses(public.classify_lines(jsonb_build_array(
    pg_temp.op(104, 'income', pg_temp.id(307), pg_temp.payer_only()),
    pg_temp.op(105, 'expense', pg_temp.id(302), pg_temp.payer_only())
  ))),
  '["ok", "ok"]'::jsonb,
  'an income and a positive expense (a refund of the shop)'
);
select is(pg_temp.info(pg_temp.line(105)) ->> 'shares', 'a1:1500', 'the refund keeps its sign');
select is(
  pg_temp.errors(public.classify_lines(jsonb_build_array(
    pg_temp.op(106, 'income', pg_temp.id(307), pg_temp.payer_only()),
    pg_temp.op(106, 'transfer', null, pg_temp.payer_only()),
    pg_temp.op(106, 'saving', null, pg_temp.household()),
    pg_temp.op(106, 'saving', pg_temp.id(302), pg_temp.payer_only()),
    pg_temp.op(106, 'saving', null, pg_temp.payer_only(), array[pg_temp.id(401)]),
    pg_temp.op(106, 'expense', null, pg_temp.payer_only()),
    pg_temp.op(106, 'expense', pg_temp.id(307), pg_temp.payer_only()),
    pg_temp.op(106, 'expense', pg_temp.id(309), pg_temp.payer_only()),
    pg_temp.op(106, 'expense', pg_temp.id(302), pg_temp.payer_only(), array[pg_temp.id(401), pg_temp.id(499)])
  ))),
  '["kind_not_allowed", "kind_not_allowed", "saving_not_personal", "saving_not_personal", "saving_not_personal",
    "category_required", "category_kind_mismatch", "personal_category_not_owned", "personal_tag_not_owned"]'::jsonb,
  'income on an outflow, another kind, shared saving, saving with category or tag, no category, wrong kind, a category or a tag not seen'
);
select is(pg_temp.info(pg_temp.line(106)) ->> 'version', '1', 'the refused items write nothing');
select is(
  pg_temp.statuses(public.classify_lines(jsonb_build_array(
    pg_temp.op(106, 'saving', null, pg_temp.custom(5, null))
  ))),
  '["ok"]'::jsonb,
  'a saving of the payer alone'
);
select results_eq(
  $$select l.kind, l.category_id, l.deductible_730 from public.transaction_lines l where l.id = pg_temp.line(106)$$,
  $$values ('saving'::text, null::uuid, false)$$,
  'a saving without category'
);

-- The 730 flag: from the category, or the one asked also when the new
-- category has another default.
select is(
  pg_temp.statuses(public.classify_lines(jsonb_build_array(
    pg_temp.op(108, 'expense', pg_temp.id(303), pg_temp.payer_only())
  ))),
  '["ok"]'::jsonb,
  'a category with the 730 flag'
);
select is(pg_temp.info(pg_temp.line(108)) ->> 'deductible_730', 'true', 'the flag of the category');
select is(
  pg_temp.statuses(public.classify_lines(jsonb_build_array(
    pg_temp.op(108, 'expense', pg_temp.id(302), pg_temp.payer_only(), deductible_730 => true)
  ))),
  '["ok"]'::jsonb,
  'another category, keeping the flag'
);
select is(pg_temp.info(pg_temp.line(108)) ->> 'deductible_730', 'true', 'the flag asked stays');

-- A mixed group: a version passed with another state, an archived
-- category, a personal category on a shared line (a deferred check), two
-- lines saved.
select is(
  pg_temp.statuses(public.classify_lines(jsonb_build_array(
    pg_temp.op(107, 'expense', pg_temp.id(302), pg_temp.payer_only())
  ))),
  '["ok"]'::jsonb,
  'a line classified before the group'
);
select is(
  public.classify_lines(jsonb_build_array(
    pg_temp.op(107, 'expense', pg_temp.id(303), pg_temp.payer_only(), version => 1),
    pg_temp.op(108, 'expense', pg_temp.id(304), pg_temp.payer_only()),
    pg_temp.op(109, 'expense', pg_temp.id(305), pg_temp.custom(1, 1)),
    pg_temp.op(110, 'expense', pg_temp.id(302), pg_temp.household()),
    pg_temp.op(111, 'expense', pg_temp.id(302), pg_temp.payer_only(), array[pg_temp.id(401)])
  )),
  jsonb_build_array(
    jsonb_build_object('line_id', pg_temp.line(107), 'status', 'conflict', 'error', null, 'version', 2),
    jsonb_build_object('line_id', pg_temp.line(108), 'status', 'error', 'error', 'category_archived', 'version', 4),
    jsonb_build_object('line_id', pg_temp.line(109), 'status', 'error', 'error', 'shared_line_personal_category', 'version', 1),
    jsonb_build_object('line_id', pg_temp.line(110), 'status', 'ok', 'error', null, 'version', 2),
    jsonb_build_object('line_id', pg_temp.line(111), 'status', 'ok', 'error', null, 'version', 2)
  ),
  'a mixed group: conflict, two errors (one from a deferred check), two saved'
);
select is(pg_temp.info(pg_temp.line(107)) ->> 'category_id', pg_temp.id(302)::text, 'the conflict writes nothing');
select is(pg_temp.info(pg_temp.line(108)) ->> 'category_id', pg_temp.id(302)::text, 'the archived category is not saved');
select results_eq(
  $$select l.kind, l.category_id from public.transaction_lines l where l.id = pg_temp.line(109)$$,
  $$values (null::text, null::uuid)$$,
  'the line refused by the deferred check is as before'
);
select is(pg_temp.info(pg_temp.line(109)) ->> 'shares', 'a1:-1000', 'its shares too');
select is(pg_temp.info(pg_temp.line(110)) ->> 'shares', 'a1:-250,b1:-250,c1:-500', 'the default shares of its date');
select is(pg_temp.info(pg_temp.line(111)) ->> 'tags', '401', 'the tag of the last line');
select lives_ok('select pg_temp.check_deferred()', 'the database transaction is still good');

-- Who is only involved

select pg_temp.login('00000000-0000-4000-8000-00000000000b');
select is(
  pg_temp.statuses(public.classify_lines(jsonb_build_array(
    pg_temp.op(101, 'expense', pg_temp.id(303), pg_temp.custom(1, 1))
  ))),
  '["ok"]'::jsonb,
  'Bruno, involved, changes category and shares of a line of Anna'
);
select is(pg_temp.info(pg_temp.line(101)) ->> 'shares', 'a1:-5000,b1:-5000', 'the shares of Bruno are saved');
select is(
  pg_temp.errors(public.classify_lines(jsonb_build_array(
    pg_temp.op(101, 'saving', null, pg_temp.payer_only()),
    pg_temp.op(104, 'income', pg_temp.id(307), pg_temp.payer_only()),
    pg_temp.op(106, 'expense', pg_temp.id(302), pg_temp.payer_only())
  ))),
  '["kind_not_allowed", "not_found", "not_found"]'::jsonb,
  'Bruno cannot save, nor change an income he only sees, nor a line he does not see'
);
select is(
  public.set_line_amount(pg_temp.line(101), 3, -1000) ->> 'error', 'not_found',
  'Bruno cannot change the amount'
);
select is(public.delete_line(pg_temp.line(101), 3) ->> 'error', 'not_found', 'Bruno cannot delete a line');
select is(
  public.set_manual_transfer(pg_temp.line(101), 3, pg_temp.acc('c3')) ->> 'error', 'not_found',
  'Bruno cannot make a transfer of a line of Anna'
);

-- set_line_amount and delete_line

select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select is(
  pg_temp.statuses(public.classify_lines(jsonb_build_array(
    pg_temp.op(112, 'expense', pg_temp.id(302), pg_temp.custom(1, 1))
  ))),
  '["ok"]'::jsonb,
  'a line shared 1:1'
);
select lives_ok(
  $$select public.split_line(pg_temp.line(112), jsonb_build_array(
      jsonb_build_object('id', pg_temp.id(601), 'amount_cents', -3000),
      jsonb_build_object('id', pg_temp.id(602), 'amount_cents', -1000)))$$,
  'split into three lines'
);
select is(
  public.set_line_amount(pg_temp.id(601), 1, -4000),
  jsonb_build_object('status', 'ok', 'error', null, 'version', 2),
  'the amount of the second line'
);
select results_eq(
  $$select l.id, l.amount_cents from public.transaction_lines l
    where l.transaction_id = pg_temp.id(112) and l.deleted_at is null order by l.position$$,
  $$values (pg_temp.line(112), -4000::bigint), (pg_temp.id(601), -4000::bigint), (pg_temp.id(602), -1000::bigint)$$,
  'the difference goes to the first line; the sum stays'
);
select is(
  array[pg_temp.info(pg_temp.line(112)) ->> 'shares', pg_temp.info(pg_temp.id(601)) ->> 'shares'],
  array['a1:-2000,b1:-2000', 'a1:-2000,b1:-2000'],
  'the shares of both computed again with the same weights'
);
select is(public.set_line_amount(pg_temp.id(601), 1, -4000) ->> 'status', 'unchanged', 'the same amount again: unchanged');
select is(public.set_line_amount(pg_temp.id(601), 1, -3500) ->> 'status', 'conflict', 'another amount with an old version: conflict');
select is(
  array[
    public.set_line_amount(pg_temp.line(112), pg_temp.row_version('transaction_lines', pg_temp.line(112)), -3000) ->> 'error',
    public.set_line_amount(pg_temp.id(601), 2, 0) ->> 'error',
    public.set_line_amount(pg_temp.id(601), 2, 500) ->> 'error',
    public.set_line_amount(pg_temp.id(601), 2, -8000) ->> 'error',
    public.set_line_amount(pg_temp.id(601), 2, -9000) ->> 'error'
  ],
  array['first_line', 'invalid_amount', 'invalid_amount', 'invalid_amount', 'invalid_amount'],
  'the first line, zero, the other sign, the first line at zero or with the other sign'
);
select is(
  public.delete_line(pg_temp.id(602), 1),
  jsonb_build_object('status', 'ok', 'error', null, 'version', 2),
  'the third line deleted'
);
select results_eq(
  $$select l.id, l.amount_cents from public.transaction_lines l
    where l.transaction_id = pg_temp.id(112) and l.deleted_at is null order by l.position$$,
  $$values (pg_temp.line(112), -5000::bigint), (pg_temp.id(601), -4000::bigint)$$,
  'its amount goes back to the first line'
);
select is(pg_temp.info(pg_temp.line(112)) ->> 'shares', 'a1:-2500,b1:-2500', 'the shares of the first line');
select is(public.delete_line(pg_temp.id(602), 1) ->> 'status', 'unchanged', 'deleted again: unchanged');
select is(
  public.delete_line(pg_temp.line(112), pg_temp.row_version('transaction_lines', pg_temp.line(112))) ->> 'error',
  'first_line',
  'the first line is not deleted'
);
select lives_ok('select pg_temp.check_deferred()', 'the sums hold');

-- cancel_transfer on an automatic transfer

reset role;
select is(
  public.apply_transfers(pg_temp.m('a1'), jsonb_build_array(jsonb_build_object(
    'from_account_id', pg_temp.acc('c2'), 'to_account_id', pg_temp.acc('c3'),
    'out_transaction_id', pg_temp.id(120), 'in_transaction_id', pg_temp.id(121)))),
  1,
  'the server recognises a transfer'
);
set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000b');
select is(public.cancel_transfer(pg_temp.transfer_of(120), 1) ->> 'error', 'not_found', 'Bruno cannot undo a transfer of Anna');

select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select pg_temp.mark();
select is(
  public.cancel_transfer(pg_temp.transfer_of(120), 1),
  jsonb_build_object('status', 'ok', 'error', null, 'version', 2),
  'Anna undoes the automatic transfer'
);
select results_eq(
  $$select l.kind, l.category_id, l.transfer_id, l.deductible_730, l.excluded_from_budget
    from public.transaction_lines l where l.transaction_id in (pg_temp.id(120), pg_temp.id(121))$$,
  $$values (null::text, null::uuid, null::uuid, false, false), (null, null, null, false, false)$$,
  'both lines as just arrived'
);
select is(
  array[pg_temp.info(pg_temp.line(120)) ->> 'weights', pg_temp.info(pg_temp.line(121)) ->> 'weights'],
  array['a1:1', 'a1:1'],
  'with the share of 100% of the payer'
);
select results_eq(
  $$select tr.deleted_at is not null, tr.out_transaction_id, tr.in_transaction_id
    from public.transfers tr where tr.id = pg_temp.transfer_of(120)$$,
  $$values (true, pg_temp.id(120), pg_temp.id(121))$$,
  'the transfer is deleted and keeps its movements'
);
select is(pg_temp.delta(), 2, 'two movements to classify again');
select is(public.cancel_transfer(pg_temp.transfer_of(120), 1) ->> 'status', 'unchanged', 'undone again: unchanged');

reset role;
select is(
  public.apply_transfers(pg_temp.m('a1'), jsonb_build_array(jsonb_build_object(
    'from_account_id', pg_temp.acc('c2'), 'to_account_id', pg_temp.acc('c3'),
    'out_transaction_id', pg_temp.id(120), 'in_transaction_id', pg_temp.id(121)))),
  0,
  'the server does not make the undone transfer again'
);
set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000a');

-- set_manual_transfer

select is(
  public.set_manual_transfer(pg_temp.line(120), 3, pg_temp.acc('c3'), pg_temp.id(121)),
  jsonb_build_object('status', 'ok', 'error', null, 'version', 4),
  'a transfer by hand between the two movements of the undone one'
);
select results_eq(
  $$select tr.origin, tr.from_account_id, tr.to_account_id, tr.out_transaction_id, tr.in_transaction_id
    from public.transfers tr where tr.id = pg_temp.transfer_of(120)$$,
  $$values ('manual'::text, pg_temp.acc('c2'), pg_temp.acc('c3'), pg_temp.id(120), pg_temp.id(121))$$,
  'a manual transfer from the account of the outflow'
);
select is(
  array[pg_temp.info(pg_temp.line(120)) ->> 'kind', pg_temp.info(pg_temp.line(121)) ->> 'kind'],
  array['transfer', 'transfer'],
  'both lines are of the transfer'
);
select is(pg_temp.delta(), 0, 'the count goes back');
select is(
  public.set_manual_transfer(pg_temp.line(120), 3, pg_temp.acc('c3'), pg_temp.id(121)) ->> 'status',
  'unchanged',
  'the same transfer again: unchanged'
);
select is(
  public.set_manual_transfer(pg_temp.line(120), 4, pg_temp.acc('c3')) ->> 'error',
  'line_linked',
  'a line already in a transfer: line_linked'
);
select is(
  public.cancel_transfer(pg_temp.transfer_of(120), 1) ->> 'status',
  'ok',
  'the manual transfer undone'
);
select is(pg_temp.info(pg_temp.line(121)) ->> 'kind', null, 'its lines as just arrived');

select is(
  public.set_manual_transfer(pg_temp.line(122), 1, pg_temp.acc('c1')) ->> 'status',
  'ok',
  'towards the card, without the other side'
);
select results_eq(
  $$select tr.to_account_id, tr.in_transaction_id from public.transfers tr where tr.id = pg_temp.transfer_of(122)$$,
  $$values (pg_temp.acc('c1'), null::uuid)$$,
  'only the outgoing side'
);
select is(
  public.set_manual_transfer(pg_temp.line(123), 1, pg_temp.acc('c4'), null, pg_temp.id(124)) ->> 'status',
  'ok',
  'towards PayPal, with the funded payment'
);
select results_eq(
  $$select tr.funded_transaction_id, (select l.kind from public.transaction_lines l where l.id = pg_temp.line(124))
    from public.transfers tr where tr.id = pg_temp.transfer_of(123)$$,
  $$values (pg_temp.id(124), null::text)$$,
  'the funded payment is linked and stays to classify'
);
select is(
  array[
    public.set_manual_transfer(pg_temp.line(125), 1, pg_temp.cash_of(pg_temp.m('a1')), null, pg_temp.id(124)) ->> 'error',
    public.set_manual_transfer(pg_temp.line(125), 1, pg_temp.acc('c5')) ->> 'error',
    public.set_manual_transfer(pg_temp.line(125), 1, pg_temp.acc('c2')) ->> 'error',
    public.set_manual_transfer(pg_temp.line(125), 1, pg_temp.acc('c3'), pg_temp.id(126)) ->> 'error',
    public.set_manual_transfer(pg_temp.line(125), 1, pg_temp.acc('c3'), pg_temp.id(121)) ->> 'error',
    public.set_manual_transfer(pg_temp.line(125), 1, pg_temp.acc('c3'), null, pg_temp.id(124)) ->> 'error'
  ],
  array['transfer_side_not_valid', 'account_not_allowed', 'account_not_allowed', 'transfer_side_not_valid',
        'transfer_side_not_valid', 'transfer_side_not_valid'],
  'towards Contanti with a funded payment, an account of Bruno, the same account, a side 8 days away, another amount, a funded payment not towards PayPal'
);
select is(
  public.set_manual_transfer(pg_temp.line(125), 1, pg_temp.acc('c3'), pg_temp.id(127)) ->> 'status',
  'ok',
  'a side 7 days away'
);
select is(pg_temp.info(pg_temp.line(127)) ->> 'kind', 'transfer', 'the other side is of the transfer');

-- The funded payment, as in apply_transfers: its classification does not
-- block it and stays; another amount or a payment already funded by an
-- active transfer do.
select public.classify_lines(jsonb_build_array(
  pg_temp.op(133, 'expense', pg_temp.id(302), pg_temp.payer_only())
));
select is(
  array[
    public.set_manual_transfer(pg_temp.line(132), 1, pg_temp.acc('c4'), null, pg_temp.id(133)) ->> 'status',
    pg_temp.info(pg_temp.line(133)) ->> 'kind',
    pg_temp.info(pg_temp.line(133)) ->> 'category_id'
  ],
  array['ok', 'expense', pg_temp.id(302)::text],
  'a funded payment already classified as an expense: the transfer is made and the expense stays'
);
select is(
  public.set_manual_transfer(pg_temp.line(134), 1, pg_temp.acc('c4'), null, pg_temp.id(135)) ->> 'error',
  'transfer_side_not_valid',
  'a funded payment of a smaller amount (a greater one is allowed)'
);
select is(
  public.set_manual_transfer(pg_temp.line(136), 1, pg_temp.acc('c4'), null, pg_temp.id(124)) ->> 'error',
  'transfer_side_not_valid',
  'a payment already funded by another active transfer'
);

-- cancel_settlement

reset role;
select is(
  public.apply_settlements(pg_temp.m('a1'), jsonb_build_array(jsonb_build_object(
    'transaction_id', pg_temp.id(130), 'counterpart_member_id', pg_temp.m('b1')))),
  1,
  'the server makes a settlement from the side of Anna'
);
select is(
  public.apply_settlements(pg_temp.m('b1'), jsonb_build_array(jsonb_build_object(
    'transaction_id', pg_temp.id(131), 'counterpart_member_id', pg_temp.m('a1'),
    'settlement_id', (select s.id from public.settlements s where s.payer_transaction_id = pg_temp.id(130))))),
  1,
  'and links the side of Bruno'
);
select set_config('test.settlement',
  (select s.id from public.settlements s where s.payer_transaction_id = pg_temp.id(130))::text, true);

set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000c');
select is(
  public.cancel_settlement(current_setting('test.settlement')::uuid, 2) ->> 'error',
  'not_found',
  'Carla, not in the settlement, does not find it'
);
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select is(public.cancel_settlement(current_setting('test.settlement')::uuid, 1) ->> 'status', 'conflict', 'an old version: conflict');
select is(
  public.cancel_settlement(current_setting('test.settlement')::uuid, 2),
  jsonb_build_object('status', 'ok', 'error', null, 'version', 3),
  'Anna undoes the settlement'
);
select results_eq(
  $$select (pg_temp.info(pg_temp.line(n)) ->> 'kind'), (pg_temp.info(pg_temp.line(n)) ->> 'settlement_id'),
           (pg_temp.info(pg_temp.line(n)) ->> 'weights')
    from unnest(array[130, 131]) as n order by n$$,
  $$values (null::text, null::text, 'a1:1'), (null, null, 'b1:1')$$,
  'the lines of both sides as just arrived, also the one of Bruno'
);
select pg_temp.login('00000000-0000-4000-8000-00000000000b');
select is(public.cancel_settlement(current_setting('test.settlement')::uuid, 2) ->> 'status', 'unchanged', 'Bruno undoes it again: unchanged');

reset role;
select is(
  public.apply_settlements(pg_temp.m('a1'), jsonb_build_array(jsonb_build_object(
    'transaction_id', pg_temp.id(130), 'counterpart_member_id', pg_temp.m('b1'))))
  + public.apply_settlements(pg_temp.m('b1'), jsonb_build_array(jsonb_build_object(
    'transaction_id', pg_temp.id(131), 'counterpart_member_id', pg_temp.m('a1')))),
  0,
  'the server does not make the undone settlement again'
);
select results_eq(
  $$select s.deleted_at is not null, s.payer_transaction_id, s.payee_transaction_id
    from public.settlements s where s.id = current_setting('test.settlement')::uuid$$,
  $$values (true, pg_temp.id(130), pg_temp.id(131))$$,
  'the settlement keeps its sides'
);

-- classify_plan

set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select is(
  pg_temp.statuses(public.classify_lines(jsonb_build_array(
    pg_temp.op(142, 'expense', pg_temp.id(303), pg_temp.payer_only())
  ))),
  '["ok"]'::jsonb,
  'an installment is classified on its own'
);
select is(pg_temp.info(pg_temp.line(142)) ->> 'installment_plan_id', pg_temp.id(501)::text, 'and stays in its plan');
select pg_temp.mark();

select is(
  public.classify_plan(pg_temp.id(501), 1, pg_temp.id(302), pg_temp.custom(1, null, 1)),
  jsonb_build_object('status', 'ok', 'error', null, 'version', 2, 'classified', 1, 'not_classified', 1, 'updated', 0, 'not_updated', 0),
  'Anna classifies the plan with Carla'
);
select results_eq(
  $$select l.kind, l.category_id from public.transaction_lines l
    where l.installment_plan_id = pg_temp.id(501) order by l.movement_date$$,
  $$values (null::text, null::uuid), ('expense', pg_temp.id(302)), ('expense', pg_temp.id(303))$$,
  'March stays to classify (Carla not yet started), April takes the plan, May is not touched'
);
select is(pg_temp.info(pg_temp.line(141)) ->> 'shares', 'a1:-5000,c1:-5000', 'the weights of the plan on April');
select results_eq(
  $$select p.category_id, (select string_agg(right(w.member_id::text, 2) || ':' || w.weight::float8, ',' order by w.member_id)
                           from public.installment_plan_shares w where w.plan_id = p.id)
    from public.installment_plans p where p.id = pg_temp.id(501)$$,
  $$values (pg_temp.id(302), 'a1:1,c1:1')$$,
  'category and weights of the plan'
);
select is(pg_temp.delta(), 0, 'the plan leaves the count, the installment of March enters it');
select is(
  public.classify_plan(pg_temp.id(501), 1, pg_temp.id(302), pg_temp.custom(2, null, 2)),
  jsonb_build_object('status', 'unchanged', 'error', null, 'version', 2, 'classified', 0, 'not_classified', 1, 'updated', 0, 'not_updated', 0),
  'the same plan again: unchanged'
);
select is(
  public.classify_plan(pg_temp.id(501), 1, pg_temp.id(303), pg_temp.payer_only()) ->> 'status',
  'conflict',
  'another category with an old version: conflict'
);
select is(
  array[
    public.classify_plan(pg_temp.id(501), 2, pg_temp.id(307), pg_temp.payer_only()) ->> 'error',
    public.classify_plan(pg_temp.id(501), 2, pg_temp.id(304), pg_temp.payer_only()) ->> 'error',
    public.classify_plan(pg_temp.id(501), 2, null, pg_temp.payer_only()) ->> 'error',
    public.classify_plan(pg_temp.id(501), 2, pg_temp.id(302), pg_temp.custom(1, null, null, 1)) ->> 'error',
    public.classify_plan(pg_temp.id(502), 1, pg_temp.id(302), pg_temp.payer_only()) ->> 'error'
  ],
  array['category_kind_mismatch', 'category_archived', 'category_required', 'member_not_eligible', 'plan_deleted'],
  'an income category, an archived one, none, a member of another household, a deleted plan'
);
select pg_temp.login('00000000-0000-4000-8000-00000000000b');
select is(
  public.classify_plan(pg_temp.id(501), 2, pg_temp.id(302), pg_temp.payer_only()) ->> 'error',
  'not_found',
  'Bruno does not classify a plan of Anna'
);

-- classify_plan with the installments already classified

select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select is(
  public.classify_plan(pg_temp.id(501), 2, pg_temp.id(302), pg_temp.custom(1, null, 1), true),
  jsonb_build_object('status', 'ok', 'error', null, 'version', 3, 'classified', 0, 'not_classified', 1, 'updated', 1, 'not_updated', 0),
  'the same plan also on the classified ones: May takes it, March still cannot'
);
select is(
  (pg_temp.info(pg_temp.line(142)) ->> 'category_id') || ' ' || (pg_temp.info(pg_temp.line(142)) ->> 'shares'),
  pg_temp.id(302) || ' a1:-5000,c1:-5000',
  'category and shares of the plan on May'
);
select is(
  public.classify_plan(pg_temp.id(501), 2, pg_temp.id(302), pg_temp.custom(1, null, 1), true) ->> 'status',
  'unchanged',
  'again with the old version: unchanged'
);
select is(
  pg_temp.statuses(public.classify_lines(jsonb_build_array(
    pg_temp.op(140, 'expense', pg_temp.id(302), pg_temp.payer_only()),
    pg_temp.op(141, 'expense', pg_temp.id(302), pg_temp.custom(1, null, 1), '{}', true)
  ))),
  '["ok", "ok"]'::jsonb,
  'March classified by hand, the 730 flag of April by hand'
);
select is(
  public.classify_plan(pg_temp.id(501), 2, pg_temp.id(302), pg_temp.custom(1, null, 3), true) ->> 'status',
  'conflict',
  'other shares with an old version: conflict'
);
select is(
  public.classify_plan(pg_temp.id(501), 3, pg_temp.id(302), pg_temp.custom(1, null, 3), true),
  jsonb_build_object('status', 'ok', 'error', null, 'version', 4, 'classified', 0, 'not_classified', 0, 'updated', 2, 'not_updated', 1),
  'new shares on April and May; March cannot take them and is counted'
);
select results_eq(
  $$select pg_temp.info(pg_temp.line(n)) ->> 'shares', (pg_temp.info(pg_temp.line(n)) ->> 'deductible_730')::boolean
    from unnest(array[140, 141, 142]) as n order by n$$,
  $$values ('a1:-10000', false), ('a1:-2500,c1:-7500', true), ('a1:-2500,c1:-7500', false)$$,
  'March as it was; the same category keeps the 730 flag'
);
select is(
  public.classify_plan(pg_temp.id(501), 4, pg_temp.id(302), pg_temp.custom(1, null, 1)) - 'version',
  jsonb_build_object('status', 'ok', 'error', null, 'classified', 0, 'not_classified', 0, 'updated', 0, 'not_updated', 0),
  'without the choice only the plan changes'
);
select is(pg_temp.info(pg_temp.line(141)) ->> 'shares', 'a1:-2500,c1:-7500', 'April keeps its shares');

-- cancel_plan and restore_plan

select pg_temp.login('00000000-0000-4000-8000-00000000000b');
select is(
  array[public.cancel_plan(pg_temp.id(501), 5) ->> 'error', public.restore_plan(pg_temp.id(502), 1) ->> 'error'],
  array['not_found', 'not_found'],
  'Bruno neither undoes nor brings back a plan of Anna'
);
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select is(
  array[public.cancel_plan(pg_temp.id(501), 4) ->> 'status', public.restore_plan(pg_temp.id(501), 1) ->> 'status'],
  array['conflict', 'unchanged'],
  'an old version: conflict; a plan not deleted is not brought back'
);
select pg_temp.mark();
select is(
  public.cancel_plan(pg_temp.id(501), 5),
  jsonb_build_object('status', 'ok', 'error', null, 'version', 6),
  'Anna undoes the plan'
);
select is(public.cancel_plan(pg_temp.id(501), 5) ->> 'status', 'unchanged', 'again: unchanged');
select results_eq(
  $$select l.kind, l.category_id, l.installment_plan_id from public.transaction_lines l
    where l.id in (pg_temp.line(140), pg_temp.line(141), pg_temp.line(142))$$,
  $$select 'expense', pg_temp.id(302), pg_temp.id(501) from generate_series(1, 3)$$,
  'the installments classified stay as they are, linked to the plan'
);
reset role;
select pg_temp.movement(143, 'c4', '2031-06-25', -10000, null, pg_temp.id(501));
set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select is(pg_temp.delta(), 1, 'a free installment of the deleted plan is to classify on its own');
select is(public.restore_plan(pg_temp.id(501), 5) ->> 'status', 'conflict', 'brought back with an old version: conflict');
select is(
  public.restore_plan(pg_temp.id(501), 6),
  jsonb_build_object('status', 'ok', 'error', null, 'version', 7, 'classified', 1, 'not_classified', 0),
  'Anna brings back the plan, the free installment takes it'
);
select is(pg_temp.info(pg_temp.line(143)) ->> 'shares', 'a1:-5000,c1:-5000', 'with the weights of the plan');
select is(pg_temp.delta(), 0, 'and leaves the count');
select is(
  public.restore_plan(pg_temp.id(502), 1) - 'version',
  jsonb_build_object('status', 'ok', 'error', null, 'classified', 0, 'not_classified', 0),
  'a deleted plan without category comes back to classify'
);
select is(pg_temp.delta(), 1, 'and counts one');
select is(public.cancel_plan(pg_temp.id(502), 2) ->> 'status', 'ok', 'and is undone again');

-- The count of Anna at the end: 109 (refused in the group), 120 and 121
-- (their manual transfer undone), the funded 124, 126 (not linked), 130
-- (settlement undone), 134, 135 and 136 (transfers refused).

select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select is(public.unclassified_count(), 9, 'the count to classify of Anna at the end');
select lives_ok('select pg_temp.check_deferred()', 'every check holds at the end');

select * from finish();
rollback;
