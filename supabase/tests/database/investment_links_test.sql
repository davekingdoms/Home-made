-- Investments and movements, savings plans (docs/spec/investimenti.md, 4
-- and 5): linking by hand and unlinking, what a linked line refuses, the
-- payments of a plan, match_investment_plans, changes to a plan. Invented
-- users: Anna (a1) and Bruno (b1) in "Casa di prova", Dario (d1) alone in
-- his household. Invented names and amounts; dates are days from today.
begin;

create extension if not exists pgtap with schema extensions;

select plan(110);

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

create function pg_temp.id(prefix text, n int)
returns uuid
language sql
immutable
as $$ select format('00000000-0000-4000-8000-%s', lpad(prefix || lpad(n::text, 4, '0'), 12, '0'))::uuid $$;

-- Today for the plans: the day in Italy.
create function pg_temp.day(offset_days int)
returns date
language sql
stable
as $$ select (now() at time zone 'Europe/Rome')::date + day.offset_days $$;

-- A movement on an account, with its line, as the sync creates it: the id
-- of the line is pg_temp.line(n).
create function pg_temp.movement(n int, account text, on_day int, amount bigint, source text default 'bank')
returns void
language sql
security definer
as $$
  insert into public.transactions (
    id, household_id, account_id, source, paid_by_member_id, entered_by_member_id,
    movement_date, amount_cents, currency
  )
  select pg_temp.id('1', movement.n), a.household_id, a.id, movement.source, a.owner_member_id,
         case when movement.source = 'manual' then a.owner_member_id end,
         pg_temp.day(movement.on_day), movement.amount, 'EUR'
  from public.accounts a
  where a.display_name = movement.account
$$;

create function pg_temp.line(n int)
returns uuid
language sql
stable
security definer
as $$
  select l.id from public.transaction_lines l
  where l.transaction_id = pg_temp.id('1', line.n)
  order by l.position limit 1
$$;

-- "kind / category / members in the shares" of a line.
create function pg_temp.state(n int)
returns text
language sql
stable
security definer
as $$
  select concat_ws(' / ', coalesce(l.kind, '-'), coalesce(c.name, '-'),
    (select count(*) from public.line_shares s where s.line_id = l.id))
  from public.transaction_lines l
  left join public.categories c on c.id = l.category_id
  where l.id = pg_temp.line(state.n)
$$;

create function pg_temp.operation(
  n int, investment int, kind text, on_day int, quantity bigint, amount bigint, extra jsonb default '{}'
)
returns jsonb
language sql
stable
as $$
  select jsonb_build_object(
    'id', pg_temp.id('b', n), 'version', null, 'investment_id', pg_temp.id('f', investment),
    'kind', kind, 'operation_date', pg_temp.day(on_day), 'quantity', quantity, 'amount_cents', amount
  ) || extra
$$;

create function pg_temp.account(name text)
returns uuid
language sql
stable
security definer
as $$ select a.id from public.accounts a where a.display_name = account.name $$;

-- A monthly plan of 50.00 from a day, 1.00 of fees.
create function pg_temp.plan_of(n int, investment int, from_day int, extra jsonb default '{}')
returns jsonb
language sql
stable
as $$
  select jsonb_build_object(
    'id', pg_temp.id('9', n), 'version', null, 'investment_id', pg_temp.id('f', investment),
    'account_id', pg_temp.account('Banca Uno'), 'amount_cents', 5000, 'fees_cents', 100,
    'every_months', 1, 'day_of_month', extract(day from pg_temp.day(from_day))::int,
    'start_date', pg_temp.day(from_day), 'end_date', null, 'auto_link', true, 'suspended', false
  ) || extra
$$;

-- One operation: "amount / quantity / line / origin / plan payment".
create function pg_temp.op(n int)
returns public.investment_operations
language sql
stable
security definer
as $$ select o.* from public.investment_operations o where o.id = pg_temp.id('b', op.n) $$;

create function pg_temp.sync(member text, days int default 45)
returns int
language sql
security definer
as $$ select public.match_investment_plans(pg_temp.id(sync.member, 1), pg_temp.day(-sync.days)) $$;

insert into auth.users (id, aud, role)
select pg_temp.id(u.letter, 0), 'authenticated', 'authenticated'
from (values ('a'), ('b'), ('d')) as u (letter);
insert into public.profiles (id, display_name) values
  (pg_temp.id('a', 0), 'Anna'), (pg_temp.id('b', 0), 'Bruno'), (pg_temp.id('d', 0), 'Dario');
insert into public.households (id, name, start_date) values
  (pg_temp.id('e', 1), 'Casa di prova', pg_temp.day(-400)),
  (pg_temp.id('e', 2), 'Casa di Dario', pg_temp.day(-400));
insert into public.members (id, household_id, user_id, start_date) values
  (pg_temp.id('a', 1), pg_temp.id('e', 1), pg_temp.id('a', 0), pg_temp.day(-400)),
  (pg_temp.id('b', 1), pg_temp.id('e', 1), pg_temp.id('b', 0), pg_temp.day(-400)),
  (pg_temp.id('d', 1), pg_temp.id('e', 2), pg_temp.id('d', 0), pg_temp.day(-400));

insert into public.bank_connections (id, member_id, aspsp_name, aspsp_country, uses_global_app, status)
values (pg_temp.id('c', 1), pg_temp.id('a', 1), 'Banca Uno', 'IT', true, 'active');
insert into public.accounts (household_id, owner_member_id, connection_id, display_name, kind, currency) values
  (pg_temp.id('e', 1), pg_temp.id('a', 1), pg_temp.id('c', 1), 'Banca Uno', 'bank', 'EUR'),
  (pg_temp.id('e', 1), pg_temp.id('a', 1), null, 'Conto a mano', 'manual', 'EUR'),
  (pg_temp.id('e', 1), pg_temp.id('b', 1), null, 'Conto di Bruno', 'manual', 'EUR');

set local role authenticated;
select pg_temp.login(pg_temp.id('a', 0));
select public.save_investment(jsonb_build_object(
  'id', pg_temp.id('f', n), 'version', null, 'name', name, 'isin', null,
  'asset_class', 'equity', 'archived', false
))
from (values (1, 'Fondo Alfa'), (2, 'Fondo Beta'), (3, 'Fondo Gamma')) as f (n, name);

-- Linking by hand

select pg_temp.movement(1, 'Banca Uno', -20, -12000);
select pg_temp.movement(2, 'Banca Uno', -14, -12000);
select pg_temp.movement(3, 'Banca Uno', -31, -12000);
select pg_temp.movement(4, 'Conto di Bruno', -20, -12000);
select results_eq(
  $$select transaction_id from public.investment_line_candidates('buy', 12000, pg_temp.day(-19))$$,
  $$select pg_temp.id('1', n) from (values (1), (2)) as v (n)$$,
  'the movements of the same amount, the nearest first; not 12 days before, not of Bruno'
);
select is(
  public.save_investment_operation(pg_temp.operation(
    1, 1, 'buy', -19, 10000000, 12000, jsonb_build_object('line_id', pg_temp.line(1), 'fees_cents', 100)
  )),
  '{"status": "ok", "error": null, "version": 2}'::jsonb,
  'a purchase with its movement'
);
select is(pg_temp.state(1), 'saving / - / 1', 'the movement is a saving, only of the payer');
select is((pg_temp.op(1)).link_origin, 'manual', 'linked by hand');
select results_eq(
  $$select transaction_id from public.investment_line_candidates('buy', 12000, pg_temp.day(-19))$$,
  $$select pg_temp.id('1', 2)$$,
  'a linked movement is no candidate anymore'
);
select is(
  public.save_investment_operation(pg_temp.operation(
    2, 2, 'buy', -19, 10000000, 12000, jsonb_build_object('line_id', pg_temp.line(1))
  )),
  '{"status": "error", "error": "line_not_linkable", "version": null}'::jsonb,
  'one movement, one operation: nothing is saved'
);
select is((pg_temp.op(2)).id, null, 'not even the operation');
select is(
  public.save_investment_operation(pg_temp.operation(
    2, 2, 'buy', -19, 10000000, 12000, jsonb_build_object('line_id', pg_temp.line(4))
  )) ->> 'error',
  'line_not_linkable', 'a movement of Bruno'
);
select is(
  public.save_investment_operation(pg_temp.operation(
    2, 2, 'buy', -14, 10000000, 11999, jsonb_build_object('line_id', pg_temp.line(2))
  )) ->> 'error',
  'line_not_linkable', 'another amount'
);
select is(
  public.save_investment_operation(pg_temp.operation(
    2, 2, 'sell', -14, 1, 12000, jsonb_build_object('line_id', pg_temp.line(2))
  )) ->> 'error',
  'not_enough_quantity', 'a sale of nothing'
);
select throws_ok(
  format('select public.save_investment_operation(%L::jsonb)', pg_temp.operation(2, 2, c.kind, -14, c.quantity, 12000, c.extra)),
  'P0001', 'invalid_operation', c.label
)
from (values
  ('opening', 1, jsonb_build_object('line_id', pg_temp.line(2)), 'an opening position has no movement'),
  ('buy', 1, jsonb_build_object('line_id', pg_temp.line(2), 'link_dismissed', true), 'a movement refused and linked'),
  ('buy', 1, jsonb_build_object('line_id', pg_temp.line(2), 'version', 1), 'a movement with a change'),
  ('buy', 1, jsonb_build_object('plan_id', pg_temp.id('9', 1)), 'a plan without the day')
) as c (kind, quantity, extra, label);

-- What a linked line and its operation refuse

select ok(public.is_line_linked(pg_temp.line(1)), 'the line is linked');
select is(
  public.classify_lines(jsonb_build_array(jsonb_build_object(
    'line_id', pg_temp.line(1), 'version', (select version from public.transaction_lines where id = pg_temp.line(1)),
    'kind', 'expense', 'category_id', (select id from public.categories where kind = 'expense' and archived_at is null limit 1),
    'shares', '{"mode": "payer_only"}'::jsonb, 'tag_ids', '[]'::jsonb,
    'deductible_730', null, 'excluded_from_budget', false
  ))) -> 0 ->> 'error',
  'line_linked', 'it is not classified again'
);
select throws_ok(
  $$update public.transaction_lines set kind = null where id = pg_temp.line(1);
    set constraints all immediate$$,
  'P0001', 'line_linked', 'nor with a direct change'
);
select is(
  public.save_investment_operation(pg_temp.operation(
    1, 1, 'buy', -19, 10000000, 13000, '{"version": 2}'
  )) ->> 'error',
  'operation_linked', 'the amount of a linked operation does not change'
);
select is(
  public.save_investment_operation(pg_temp.operation(
    1, 1, 'buy', -18, 11000000, 12000, '{"version": 2}'
  )) ->> 'status',
  'ok', 'its day and its shares do'
);

-- Unlinking by hand: both stay

select is(
  public.unlink_investment_operation(pg_temp.id('b', 1), 1) ->> 'status', 'conflict', 'an old version'
);
select is(
  public.unlink_investment_operation(pg_temp.id('b', 1), 3),
  '{"status": "ok", "error": null, "version": 4}'::jsonb, 'unlinked'
);
select is(
  public.unlink_investment_operation(pg_temp.id('b', 1), 3) ->> 'status', 'unchanged', 'twice: unchanged'
);
select is(pg_temp.state(1), 'saving / - / 1', 'the movement is still a saving');
select ok(
  (select o.line_id is null and o.deleted_at is null from pg_temp.op(1) o), 'the operation stays, without it'
);
select is_empty(
  $$select * from public.my_open_operations()$$, 'and no movement is proposed for it again'
);
select is(
  public.link_investment_operation(pg_temp.id('b', 1), 4, pg_temp.line(1)) ->> 'status', 'ok', 'linked again by hand'
);
select is(
  public.link_investment_operation(pg_temp.id('b', 1), 4, pg_temp.line(1)) ->> 'status', 'unchanged', 'twice: unchanged'
);
select is(
  public.link_investment_operation(pg_temp.id('b', 1), 5, pg_temp.line(2)) ->> 'error',
  'operation_linked', 'one operation, one movement'
);
select is(
  public.delete_investment_operation(pg_temp.id('b', 1), 5) ->> 'status', 'ok', 'an operation deleted'
);
select is(pg_temp.state(1), 'saving / - / 1', 'its movement keeps the classification');
select ok(not public.is_line_linked(pg_temp.line(1)), 'and is free');

-- Proposals: the movement arrives after the operation

select public.save_investment_operation(pg_temp.operation(3, 1, 'buy', -19, null, 12000, '{"fees_cents": 200}'));
select public.save_investment_prices(jsonb_build_array(
  jsonb_build_object('investment_id', pg_temp.id('f', 1), 'price_date', pg_temp.day(-30), 'price', 1000000),
  jsonb_build_object('investment_id', pg_temp.id('f', 1), 'price_date', pg_temp.day(-16), 'price', 11800000)
));
select results_eq(
  $$select operation_id, estimated_quantity,
           array(select (e ->> 'transaction_id')::uuid from jsonb_array_elements(candidates) e)
    from public.my_open_operations()$$,
  $$select pg_temp.id('b', 3), 10000000::bigint, array[pg_temp.id('1', 1), pg_temp.id('1', 2)]$$,
  'the movements proposed, and the shares estimated with a price at most 10 days away'
);
select is(
  public.unlink_investment_operation(pg_temp.id('b', 3), 1) ->> 'status', 'ok', 'the movements are refused'
);
select results_eq(
  $$select operation_id, candidates from public.my_open_operations()$$,
  $$select pg_temp.id('b', 3), '[]'::jsonb$$,
  'only the shares are left to enter'
);
select public.save_investment_operation(pg_temp.operation(3, 1, 'buy', -19, 10000000, 12000, '{"version": 2}'));

-- A sale, an income; an expense shared with others is no candidate

select pg_temp.movement(5, 'Banca Uno', -10, 6100);
select is(
  public.save_investment_operation(pg_temp.operation(
    4, 1, 'sell', -12, 5000000, 6100, jsonb_build_object('line_id', pg_temp.line(5))
  )) ->> 'status',
  'ok', 'a sale with its movement'
);
select is(pg_temp.state(5), 'saving / - / 1', 'money back from a saving');
select throws_ok(
  $$select public.set_line_shares(pg_temp.line(5), jsonb_build_array(
    jsonb_build_object('member_id', pg_temp.id('b', 1), 'weight', 1)))$$,
  'P0001', 'line_linked', 'the shares of a linked line do not change'
);
select pg_temp.movement(6, 'Banca Uno', -9, 900);
select is(
  public.save_investment_operation(pg_temp.operation(
    5, 1, 'income', -9, null, 900, jsonb_build_object('line_id', pg_temp.line(6))
  )) ->> 'status',
  'ok', 'an income with its movement'
);
select is(pg_temp.state(6), 'income / Rendimenti / 1', 'an income in Rendimenti');
select pg_temp.movement(7, 'Banca Uno', -8, -3300);
select public.classify_lines(jsonb_build_array(jsonb_build_object(
  'line_id', pg_temp.line(7), 'version', 1, 'kind', 'expense',
  'category_id', (select id from public.categories where kind = 'expense' and archived_at is null
                  and system_key is null and scope = 'shared' order by name limit 1),
  'shares', jsonb_build_object('mode', 'custom', 'weights', jsonb_build_array(
    jsonb_build_object('member_id', pg_temp.id('a', 1), 'weight', 1),
    jsonb_build_object('member_id', pg_temp.id('b', 1), 'weight', 1))),
  'tag_ids', '[]'::jsonb, 'deductible_730', null, 'excluded_from_budget', false
)));
select is(split_part(pg_temp.state(7), ' / ', 3), '2', 'an expense with Bruno');
select is_empty(
  $$select * from public.investment_line_candidates('buy', 3300, pg_temp.day(-8))$$,
  'linking never changes what the others owe'
);

-- A movement entered by hand and deleted

select pg_temp.movement(8, 'Conto a mano', -7, -4400, 'manual');
select public.save_investment_operation(pg_temp.operation(
  6, 1, 'buy', -7, 1000000, 4400, jsonb_build_object('line_id', pg_temp.line(8))));
select is(
  public.delete_manual_movement(
    pg_temp.id('1', 8), (select version from public.transactions where id = pg_temp.id('1', 8))
  ) ->> 'status',
  'ok', 'a linked movement by hand is deleted'
);
select ok(
  (select o.line_id is null and o.deleted_at is null from pg_temp.op(6) o), 'the operation stays, without it'
);

-- Days of a plan

reset role;
insert into public.investment_plans (id, investment_id, account_id, amount_cents, every_months, day_of_month, start_date, end_date, closed_at)
values
  (pg_temp.id('9', 90), pg_temp.id('f', 3), pg_temp.account('Banca Uno'), 100, 1, 31, '2031-01-31', '2031-05-30', null);
select results_eq(
  $$select * from public.plan_due_dates(pg_temp.id('9', 90), '2032-01-01')$$,
  $$values ('2031-01-31'::date), ('2031-02-28'), ('2031-03-31'), ('2031-04-30')$$,
  'day 31: the last day of a shorter month; nothing after the end'
);
update public.investment_plans set every_months = 3, end_date = null where id = pg_temp.id('9', 90);
select results_eq(
  $$select * from public.plan_due_dates(pg_temp.id('9', 90), '2032-01-31')$$,
  $$values ('2031-01-31'::date), ('2031-04-30'), ('2031-07-31'), ('2031-10-31'), ('2032-01-31')$$,
  'every three months, up to the day asked included'
);
select is_empty(
  $$select * from public.plan_due_dates(pg_temp.id('9', 90), '2031-01-30')$$, 'nothing before the first'
);
insert into public.investment_operations (id, investment_id, kind, operation_date, quantity, amount_cents)
values (pg_temp.id('b', 90), pg_temp.id('f', 3), 'opening', '2031-08-01', 1, 1);
select results_eq(
  $$select * from public.plan_due_dates(pg_temp.id('9', 90), '2031-12-31')$$,
  $$values ('2031-10-31'::date)$$, 'nothing before the opening position'
);
delete from public.investment_operations where id = pg_temp.id('b', 90);
update public.investment_plans set every_months = 1, start_date = '2010-01-31' where id = pg_temp.id('9', 90);
select ok(
  (select min(d) >= pg_temp.day(-400) and min(d) < pg_temp.day(-360)
   from public.plan_due_dates(pg_temp.id('9', 90), pg_temp.day(0)) as x (d)),
  'nor before the start of the member'
);
delete from public.investment_plans where id = pg_temp.id('9', 90);
set local role authenticated;

-- A plan: the server links one payment

select throws_ok(
  format('select public.save_investment_plan(%L::jsonb)', pg_temp.plan_of(1, 2, -5, c.extra)),
  'P0001', 'invalid_plan', c.label
)
from (values
  ('{"every_months": 5}'::jsonb, 'every five months'),
  ('{"fees_cents": 5000}', 'fees for the whole amount'),
  (jsonb_build_object('start_date', pg_temp.day(-4)), 'a first payment on another day'),
  ('{"suspended": true}', 'a new one already suspended')
) as c (extra, label);
select is(
  public.save_investment_plan(pg_temp.plan_of(1, 2, -5, jsonb_build_object(
    'account_id', pg_temp.account('Conto di Bruno')))) ->> 'error',
  'account_not_allowed', 'an account of Bruno'
);
select is(
  public.save_investment_plan(pg_temp.plan_of(1, 2, -5)),
  jsonb_build_object('status', 'ok', 'error', null, 'version', 1, 'plan_id', pg_temp.id('9', 1)),
  'a new plan'
);
select is(public.save_investment_plan(pg_temp.plan_of(1, 2, -5)) ->> 'status', 'unchanged', 'twice: unchanged');
select is(
  public.save_investment_plan(pg_temp.plan_of(2, 2, -5)) ->> 'error', 'plan_exists', 'one plan for an investment'
);
select is_empty('select * from public.my_plan_payments(pg_temp.day(0))', 'five days after: nothing to say yet');
select results_eq(
  'select status, candidates from public.my_plan_payments(pg_temp.day(6))',
  $$values ('missing'::text, '[]'::jsonb)$$, 'more than 10 days after: not found'
);

select pg_temp.movement(10, 'Banca Uno', -4, -5000);
select results_eq(
  $$select status, candidates -> 0 ->> 'transaction_id' from public.my_plan_payments(pg_temp.day(0))$$,
  $$select 'proposed'::text, pg_temp.id('1', 10)::text$$, 'its movement, before the next sync'
);
reset role;
select is(pg_temp.sync('a'), 1, 'the sync links it');
select is(pg_temp.sync('a'), 0, 'once');
set local role authenticated;
select results_eq(
  $$select kind, operation_date, quantity, amount_cents, fees_cents, line_id, link_origin, plan_due_date
    from public.investment_operations where plan_id = pg_temp.id('9', 1)$$,
  $$select 'buy'::text, pg_temp.day(-4), null::bigint, 5000::bigint, 100::bigint, pg_temp.line(10),
           'auto'::text, pg_temp.day(-5)$$,
  'a purchase with the shares to enter'
);
select is(pg_temp.state(10), 'saving / - / 1', 'and the movement is a saving');
select is_empty('select * from public.my_plan_payments(pg_temp.day(6))', 'the payment is done');
select is(
  (select next_due_date from public.my_investment_plans(pg_temp.day(0))),
  (select min(d) from (select (pg_temp.day(-5) + interval '1 month')::date) as x (d)),
  'the next one is a month later'
);

-- "Scollega" on an automatic one: undone, and never linked again

select is(
  (select public.unlink_investment_operation(o.id, o.version) ->> 'status'
   from public.investment_operations o where o.plan_id = pg_temp.id('9', 1)),
  'ok', 'unlinked'
);
select is(pg_temp.state(10), '- / - / 1', 'the movement is to be classified again');
select is_empty(
  $$select id from public.investment_operations where plan_id = pg_temp.id('9', 1) and deleted_at is null$$,
  'the purchase is gone'
);
reset role;
select is(pg_temp.sync('a'), 0, 'the sync does not link it again');
select ok(
  (select s.free and s.cancelled from public.transfer_movement_state(pg_temp.id('1', 10)) s),
  'nor does any other automatic match'
);
set local role authenticated;
select results_eq(
  'select status, candidates from public.my_plan_payments(pg_temp.day(6))',
  $$values ('missing'::text, '[]'::jsonb)$$, 'the payment waits for the right movement, without that one'
);
select pg_temp.movement(14, 'Banca Uno', -1, -5000);
reset role;
select is(pg_temp.sync('a'), 1, 'which is linked when it comes');
set local role authenticated;

-- Doubts: the server proposes, it does not choose

select public.save_investment_plan(pg_temp.plan_of(3, 3, -3, '{"amount_cents": 6000}'));
select pg_temp.movement(11, 'Banca Uno', -3, -6000);
select pg_temp.movement(12, 'Banca Uno', -2, -6000);
reset role;
select is(pg_temp.sync('a'), 0, 'two movements for one payment');
set local role authenticated;
select is(
  (select jsonb_array_length(candidates) from public.my_plan_payments(pg_temp.day(0))
   where plan_id = pg_temp.id('9', 3)),
  2, 'both are proposed'
);
select is(
  public.save_investment_operation(pg_temp.operation(
    11, 3, 'buy', -2, null, 6000, jsonb_build_object(
      'line_id', pg_temp.line(12), 'plan_id', pg_temp.id('9', 3), 'plan_due_date', pg_temp.day(-3))
  )) ->> 'status',
  'ok', 'the owner chooses one'
);
select is(
  public.save_investment_operation(pg_temp.operation(
    12, 3, 'buy', -2, null, 6000, jsonb_build_object(
      'plan_id', pg_temp.id('9', 3), 'plan_due_date', pg_temp.day(-3))
  )) ->> 'error',
  'payment_not_open', 'one purchase for a payment'
);
reset role;
select is(pg_temp.sync('a'), 0, 'the other movement stays to be classified');
set local role authenticated;

-- A purchase by hand is the payment of the plan; a waiting one is not doubled

select public.delete_investment_plan(pg_temp.id('9', 3), 1);
select public.save_investment_plan(pg_temp.plan_of(4, 3, -1, '{"amount_cents": 7100}'));
select public.save_investment_operation(pg_temp.operation(13, 3, 'buy', 0, null, 7100));
select is((pg_temp.op(13)).plan_due_date, pg_temp.day(-1), 'a purchase by hand of the same amount is the payment');
select public.save_investment_operation(pg_temp.operation(14, 1, 'buy', -1, null, 7200));
select public.save_investment_plan(pg_temp.plan_of(1, 2, -5, '{"version": 1, "auto_link": false}'));
select public.delete_investment_plan(pg_temp.id('9', 4), 1);
select public.save_investment_plan(pg_temp.plan_of(5, 3, -1, '{"amount_cents": 7200}'));
select pg_temp.movement(13, 'Banca Uno', -1, -7200);
reset role;
select is(pg_temp.sync('a'), 0, 'a movement that can be of a purchase by hand is left to the owner');
set local role authenticated;

-- Changing a plan with payments: closed, and a new one opened

select is(
  public.save_investment_plan(pg_temp.plan_of(1, 2, -5, jsonb_build_object(
    'version', 2, 'amount_cents', 8000, 'successor_id', pg_temp.id('9', 20)))) ->> 'error',
  'plan_start_not_valid', 'the new amount starts after the payments already handled'
);
create temp table changed as select pg_temp.plan_of(1, 2, 2, jsonb_build_object(
  'version', 2, 'amount_cents', 8000, 'successor_id', pg_temp.id('9', 20))) as body;
select is(
  (select public.save_investment_plan(body) from changed),
  jsonb_build_object('status', 'ok', 'error', null, 'version', 1, 'plan_id', pg_temp.id('9', 20)),
  'a new plan with the new amount'
);
select is((select public.save_investment_plan(body) ->> 'status' from changed), 'unchanged', 'twice: unchanged');
select results_eq(
  $$select amount_cents, end_date, closed_at is not null, replaced_by_id
    from public.investment_plans where id = pg_temp.id('9', 1)$$,
  $$select 5000::bigint, pg_temp.day(1), true, pg_temp.id('9', 20)$$,
  'the old one keeps its amount and ends the day before'
);

-- Skipping, suspending, removing

select is(
  public.skip_plan_payment(pg_temp.id('9', 5), pg_temp.day(-1)) ->> 'status', 'ok', 'a payment skipped'
);
select is_empty(
  $$select * from public.my_plan_payments(pg_temp.day(20)) where plan_id = pg_temp.id('9', 5) and due_date = pg_temp.day(-1)$$,
  'nothing is asked for it'
);
select is(
  public.skip_plan_payment(pg_temp.id('9', 5), pg_temp.day(-1), false) ->> 'status', 'ok', 'and undone'
);
select is(
  public.skip_plan_payment(pg_temp.id('9', 5), pg_temp.day(0)) ->> 'error',
  'payment_not_open', 'a day without a payment'
);
select public.save_investment_plan(pg_temp.plan_of(20, 2, 2, '{"version": 1, "amount_cents": 8000, "suspended": true}'));
select is(
  (select next_due_date from public.my_investment_plans(pg_temp.day(0)) where plan_id = pg_temp.id('9', 20)),
  null, 'a suspended plan has no next payment'
);
reset role;
update public.investment_plans set suspended_at = now() - interval '40 days', start_date = pg_temp.day(-35),
  day_of_month = extract(day from pg_temp.day(-35))
where id = pg_temp.id('9', 20);
set local role authenticated;
select is(
  public.save_investment_plan(pg_temp.plan_of(20, 2, -35, '{"version": 3, "amount_cents": 8000}')) ->> 'status',
  'ok', 'resumed after a while'
);
select ok(
  exists (select 1 from public.investment_plan_skips where plan_id = pg_temp.id('9', 20) and due_date = pg_temp.day(-35))
    and not exists (select 1 from public.my_plan_payments(pg_temp.day(0)) where plan_id = pg_temp.id('9', 20) and due_date < pg_temp.day(0)),
  'the payments of the meantime are skipped'
);
select is(
  public.delete_investment_plan(pg_temp.id('9', 20), 4) ->> 'status', 'ok', 'a plan removed'
);
select is_empty(
  $$select * from public.my_plan_payments(pg_temp.day(60)) where investment_id = pg_temp.id('f', 2)$$,
  'nothing is asked for it, nor for the one it replaced'
);

-- An account that is not synced

select public.save_investment_plan(pg_temp.plan_of(6, 2, -1, jsonb_build_object(
  'amount_cents', 9900, 'account_id', pg_temp.account('Conto a mano'))));
select results_eq(
  $$select due_date, status from public.my_plan_payments(pg_temp.day(0)) where plan_id = pg_temp.id('9', 6)$$,
  $$select pg_temp.day(-1), 'manual'::text$$, 'the payment is entered by hand'
);

-- A plan never counts a payment twice

select public.save_investment(jsonb_build_object(
  'id', pg_temp.id('f', n), 'version', null, 'name', 'Fondo ' || n, 'isin', null,
  'asset_class', 'equity', 'archived', false
))
from generate_series(4, 8) as f (n);
select public.save_investment_operation(pg_temp.operation(40, 4, 'buy', -9, null, 4100));
select public.save_investment_operation(pg_temp.operation(41, 4, 'buy', -10, null, 4200));
select public.save_investment_plan(pg_temp.plan_of(40, 4, -10, '{"amount_cents": 4100}'));
select is((pg_temp.op(40)).plan_due_date, pg_temp.day(-10), 'a purchase made before the plan is its payment');
select is((pg_temp.op(41)).plan_id, null, 'one of another amount is not');
select pg_temp.movement(40, 'Banca Uno', -9, -4100);
select public.unlink_investment_operation(pg_temp.id('b', 40), (pg_temp.op(40)).version);
reset role;
select is(pg_temp.sync('a'), 0, 'its movement makes no second purchase');
set local role authenticated;
select public.delete_investment_plan(pg_temp.id('9', 40), 1);
select public.save_investment_plan(pg_temp.plan_of(41, 4, -10, '{"amount_cents": 4100}'));
select is((pg_temp.op(40)).plan_id, pg_temp.id('9', 41), 'a plan removed and made again takes it back');
select is(
  public.save_investment_plan(pg_temp.plan_of(41, 4, 2, '{"version": 1, "amount_cents": 4300}')),
  jsonb_build_object('status', 'conflict', 'error', null, 'version', 1, 'plan_id', pg_temp.id('9', 41)),
  'with a payment made and no successor: a conflict'
);
select public.save_investment_plan(pg_temp.plan_of(41, 4, 2, jsonb_build_object(
  'version', 1, 'amount_cents', 4300, 'successor_id', pg_temp.id('9', 42))));
select is(
  public.save_investment_plan(pg_temp.plan_of(42, 4, -10, '{"version": 1, "amount_cents": 4300}')) ->> 'error',
  'plan_start_not_valid', 'the new plan does not go back over the payments of the old one'
);
select public.save_investment_plan(pg_temp.plan_of(42, 4, -2, '{"version": 1, "amount_cents": 4300}'));
select is(
  (select end_date from public.investment_plans where id = pg_temp.id('9', 41)), pg_temp.day(-3),
  'and the old one always ends before the new one'
);

-- Movements that are something else

select public.save_investment_plan(pg_temp.plan_of(50, 5, -4, '{"amount_cents": 2100}'));
select public.save_investment_plan(pg_temp.plan_of(60, 6, -4, '{"amount_cents": 2200}'));
select public.save_investment_plan(pg_temp.plan_of(70, 7, -4, '{"amount_cents": 2300}'));
select pg_temp.movement(50, 'Banca Uno', -4, -2100);
select pg_temp.movement(51, 'Banca Uno', -4, -2200);
select pg_temp.movement(52, 'Banca Uno', -4, -2300);
reset role;
update public.transactions set bank_code = 'PMNT/CCRD/CWDL' where id = pg_temp.id('1', 50);
update public.transactions set counterparty = 'PayPal Europe' where id = pg_temp.id('1', 51);
insert into public.transactions (
  household_id, source, paid_by_member_id, entered_by_member_id, movement_date, amount_cents, currency
)
values (pg_temp.id('e', 1), 'manual', pg_temp.id('a', 1), pg_temp.id('b', 1), pg_temp.day(-3), -2300, 'EUR');
select is(pg_temp.sync('a'), 0, 'not a withdrawal, a PayPal payment or an expense entered by Bruno');
set local role authenticated;
select is(
  (select count(*) from public.my_plan_payments(pg_temp.day(0))
   where status = 'proposed' and investment_id in (pg_temp.id('f', 5), pg_temp.id('f', 6), pg_temp.id('f', 7))),
  3::bigint, 'the owner decides'
);

-- An archived investment

select public.save_investment_plan(pg_temp.plan_of(80, 8, -1, '{"amount_cents": 2400}'));
select public.save_investment(jsonb_build_object(
  'id', pg_temp.id('f', 8), 'version', 1, 'name', 'Fondo 8', 'isin', null, 'asset_class', 'equity', 'archived', true));
select ok(
  (select suspended_at is not null from public.investment_plans where id = pg_temp.id('9', 80)),
  'archiving suspends the plan'
);
select is(
  public.save_investment_plan(pg_temp.plan_of(80, 8, -1, '{"version": 2, "amount_cents": 2400}')) ->> 'error',
  'investment_archived', 'it is not resumed before the investment is restored'
);
select is(
  (select public.skip_plan_payment(pg_temp.id('9', 50), min(d)) ->> 'error'
   from (select (pg_temp.day(-4) + interval '12 months')::date) as x (d)),
  'payment_not_open', 'a payment of next year is not skipped now'
);

-- The others

select pg_temp.login(pg_temp.id('b', 0));
select is_empty(
  $$select plan_id from public.my_investment_plans() union all select plan_id from public.my_plan_payments()
    union all select operation_id from public.my_open_operations()
    union all select line_id from public.investment_line_candidates('buy', 6000, pg_temp.day(-3))
    union all select id from public.investment_plans$$,
  'Bruno sees nothing of Anna'
);
select results_eq(
  $$select public.link_investment_operation(pg_temp.id('b', 3), 3, pg_temp.line(4)) ->> 'error'
    union all select public.unlink_investment_operation(pg_temp.id('b', 4), 2) ->> 'error'
    union all select public.save_investment_plan(pg_temp.plan_of(30, 1, 0)) ->> 'error'
    union all select public.delete_investment_plan(pg_temp.id('9', 6), 1) ->> 'error'
    union all select public.skip_plan_payment(pg_temp.id('9', 6), pg_temp.day(-1)) ->> 'error'$$,
  $$select 'not_found'::text from generate_series(1, 5)$$,
  'nor changes anything of hers'
);
select throws_ok(
  $$select public.match_investment_plans(pg_temp.id('a', 1), current_date)$$,
  '42501', null, 'the match is only for the server'
);
reset role;
select is(pg_temp.sync('d'), 0, 'a member without plans');
select throws_ok(
  $$select public.match_investment_plans(pg_temp.id('a', 9), current_date)$$,
  'P0001', 'member_not_eligible', 'an unknown member'
);
set constraints all immediate;

select * from finish();
rollback;
