-- Investments (docs/spec/investimenti.md): tables, permissions, history of
-- the operations, numbers of my_investments() and my_investments_total(),
-- saving and deleting. Invented users: Anna (a1), Bruno (b1) and Carla
-- (c1) in "Casa di prova", Dario (d1) alone in his household. Invented
-- names, ISINs, dates and amounts; the numbers are read "on 1 July 2024".
begin;

create extension if not exists pgtap with schema extensions;

select plan(82);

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

-- An invented investment or operation id: pg_temp.id('f', 1).
create function pg_temp.id(prefix text, n int)
returns uuid
language sql
immutable
as $$ select format('00000000-0000-4000-8000-%s', lpad(prefix || lpad(n::text, 4, '0'), 12, '0'))::uuid $$;

-- The operation with these fields, and the others as the app sends them.
create function pg_temp.operation(
  n int, investment int, kind text, day text, quantity bigint, amount bigint, extra jsonb default '{}'
)
returns jsonb
language sql
as $$
  select jsonb_build_object(
    'id', pg_temp.id('b', n), 'version', null, 'investment_id', pg_temp.id('f', investment),
    'kind', kind, 'operation_date', day, 'quantity', quantity, 'amount_cents', amount
  ) || extra
$$;

create function pg_temp.investment(n int, name text, extra jsonb default '{}')
returns jsonb
language sql
as $$
  select jsonb_build_object(
    'id', pg_temp.id('f', n), 'version', null, 'name', name, 'isin', null,
    'asset_class', 'equity', 'archived', false
  ) || extra
$$;

insert into auth.users (id, aud, role)
select pg_temp.id(u.letter, 0), 'authenticated', 'authenticated'
from (values ('a'), ('b'), ('c'), ('d')) as u (letter);
insert into public.profiles (id, display_name) values
  (pg_temp.id('a', 0), 'Anna'), (pg_temp.id('b', 0), 'Bruno'),
  (pg_temp.id('c', 0), 'Carla'), (pg_temp.id('d', 0), 'Dario');
insert into public.households (id, name, start_date) values
  (pg_temp.id('e', 1), 'Casa di prova', '2024-01-01'),
  (pg_temp.id('e', 2), 'Casa di Dario', '2024-01-01');
insert into public.members (id, household_id, user_id, start_date) values
  (pg_temp.id('a', 1), pg_temp.id('e', 1), pg_temp.id('a', 0), '2024-01-01'),
  (pg_temp.id('b', 1), pg_temp.id('e', 1), pg_temp.id('b', 0), '2024-01-01'),
  (pg_temp.id('c', 1), pg_temp.id('e', 1), pg_temp.id('c', 0), '2024-01-01'),
  (pg_temp.id('d', 1), pg_temp.id('e', 2), pg_temp.id('d', 0), '2024-01-01');
update public.accounts set opening_balance_cents = 100000
where owner_member_id = pg_temp.id('a', 1) and kind = 'cash';

-- ISIN: an invented one (country ZZ) with its check digit.

select ok(public.is_valid_isin('ZZ0000000016'), 'an ISIN with its check digit is valid');
select ok(not public.is_valid_isin('ZZ0000000017'), 'a wrong check digit is not');
select ok(not public.is_valid_isin('ZZ000000001'), 'a short one is not');
select ok(public.is_valid_isin('ZZ00000A0B12'), 'letters count as two digits');

-- Permissions

select ok(
  has_table_privilege('authenticated', format('public.%I', t.name), 'select')
    and not has_table_privilege('authenticated', format('public.%I', t.name), 'insert, update, delete')
    and not has_any_column_privilege('authenticated', format('public.%I', t.name), 'insert, update'),
  'the app only reads ' || t.name
)
from (values ('investments'), ('investment_operations'), ('investment_prices'),
             ('investment_plans'), ('investment_plan_skips')) as t (name);
select is_empty(
  $$select p.proname from pg_proc p
    where p.pronamespace = 'public'::regnamespace
      and p.proname in ('investment_position', 'my_investments', 'my_investments_total')
      and p.prosecdef$$,
  'the numbers are read with the permissions of the caller'
);

set local role authenticated;
select pg_temp.login(pg_temp.id('a', 0));

select results_eq(
  'select * from public.my_investments_total()',
  $$values (0::bigint, 0::bigint, 0::bigint, null::bigint, 100000::bigint)$$,
  'without investments: zeros, and the worth is the total of the accounts'
);

-- A new investment

create temp table new_fund as select pg_temp.investment(1, ' Fondo Alfa ', jsonb_build_object(
  'isin', 'zz0000000016',
  'opening', jsonb_build_object('id', pg_temp.id('b', 1), 'operation_date', '2023-05-10',
                                'quantity', 100000000, 'amount_cents', 100000),
  'prices', '[{"price_date": "2023-12-29", "price": 11000000}, {"price_date": "2024-06-28", "price": 12500000}]'::jsonb
)) as body;
select is(
  (select public.save_investment(body) from new_fund),
  '{"status": "ok", "error": null, "version": 1}'::jsonb,
  'a new investment with its opening position and two prices'
);
select results_eq(
  $$select name, isin, household_id, owner_member_id,
           (select count(*) from public.investment_operations),
           (select count(*) from public.investment_prices)
    from public.investments$$,
  $$values ('Fondo Alfa'::text, 'ZZ0000000016'::text, pg_temp.id('e', 1), pg_temp.id('a', 1), 1::bigint, 2::bigint)$$,
  'saved for the caller, with the name trimmed and the ISIN in capitals'
);
select is(
  (select public.save_investment(body) from new_fund) ->> 'status', 'unchanged',
  'sent twice: unchanged'
);
select is(
  public.save_investment(pg_temp.investment(9, 'Copia', '{"isin": "ZZ0000000016"}')) ->> 'error',
  'isin_taken', 'the same ISIN twice is refused'
);
select is(
  public.save_investment(pg_temp.investment(9, 'Errato', '{"isin": "ZZ0000000017"}')) ->> 'error',
  'isin_not_valid', 'a wrong ISIN is refused'
);
select is(
  public.save_investment(pg_temp.investment(9, 'Domani', jsonb_build_object(
    'prices', jsonb_build_array(jsonb_build_object('price_date', current_date + 2, 'price', 1))
  ))) ->> 'error',
  'price_in_future', 'a price in the future is refused'
);
select is(
  public.save_investment(pg_temp.investment(9, 'Domani', jsonb_build_object(
    'opening', jsonb_build_object('id', pg_temp.id('b', 90), 'operation_date', current_date + 2,
                                  'quantity', 1, 'amount_cents', 1)
  ))) ->> 'error',
  'operation_in_future', 'an opening position in the future is refused'
);
select is(
  public.save_investment(pg_temp.investment(9, 'Manca', '{"version": 1}')) ->> 'error',
  'not_found', 'a change to an investment that does not exist'
);
select throws_ok(
  format('select public.save_investment(%L::jsonb)', pg_temp.investment(9, 'X', c.extra)),
  'P0001', 'invalid_investment', c.label
)
from (values
  ('{"name": " "}'::jsonb, 'an empty name'),
  ('{"asset_class": "gold"}', 'an unknown class'),
  ('{"extra": 1}', 'an unknown field'),
  ('{"archived": true}', 'a new one already archived'),
  ('{"prices": [{"price_date": "2024-01-02", "price": 1.5}]}', 'a price that is not an integer'),
  ('{"prices": [{"price_date": "infinity", "price": 1}]}', 'a day that is not a day'),
  ('{"prices": [{"price_date": "2024-02-30", "price": 1}]}', 'a day that does not exist'),
  ('{"prices": [{"price_date": "2024-01-02", "price": 1}, {"price_date": "2024-01-02", "price": 2}]}',
   'two prices on the same day'),
  ('{"version": 1, "prices": [{"price_date": "2024-01-02", "price": 1}]}', 'prices with a change')
) as c (extra, label);

-- Operations: average cost, a sale, a payment without shares

select is(
  public.save_investment_operation(
    pg_temp.operation(2, 1, 'buy', '2024-02-10', 10000000, 12000, '{"fees_cents": 100}')
  ),
  '{"status": "ok", "error": null, "version": 1}'::jsonb,
  'a purchase'
);
select is(
  public.save_investment_operation(pg_temp.operation(3, 1, 'sell', '2024-03-10', 55000000, 70000)) ->> 'status',
  'ok', 'a sale of half of the shares'
);
select is(
  public.save_investment_operation(pg_temp.operation(3, 1, 'sell', '2024-03-10', 55000000, 70000)) ->> 'status',
  'unchanged', 'sent twice: unchanged'
);
select is(
  public.save_investment_operation(pg_temp.operation(4, 1, 'buy', '2024-04-10', null, 5000)) ->> 'status',
  'ok', 'a payment whose shares are still to be entered'
);
select is(
  public.save_investment_operation(pg_temp.operation(5, 1, 'income', '2024-05-10', null, 900)) ->> 'status',
  'ok', 'income'
);
select results_eq(
  $$select * from public.investment_position(pg_temp.id('f', 1))$$,
  $$values (55000000::bigint, 56000::bigint, 5000::bigint, 14000::bigint)$$,
  'half of the cost leaves with half of the shares; the payment is apart; income does not count'
);
select results_eq(
  $$select * from public.investment_position(pg_temp.id('f', 1), '2023-12-31')$$,
  $$values (100000000::bigint, 100000::bigint, 0::bigint, 0::bigint)$$,
  'the position on a day'
);
select results_eq(
  $$select quantity, average_price, cost_cents, pending_cents, price, price_date, price_source,
           value_cents, gain_cents, gain_bp, year_gain_cents, year_gain_bp, realized_cents
    from public.my_investments('2024-07-01')$$,
  $$values (55000000::bigint, 10181818::bigint, 61000::bigint, 5000::bigint, 12500000::bigint,
            '2024-06-28'::date, 'manual'::text, 73750::bigint, 12750::bigint, 2090::bigint,
            16750::bigint, 1319::bigint, 14000::bigint)$$,
  'value, cost, gain, gain since the start of the year, realized'
);

-- An opening position dated in the year: held on 31 December if there is a price

select is(
  public.save_investment(pg_temp.investment(2, 'Fondo Beta', jsonb_build_object(
    'opening', jsonb_build_object('id', pg_temp.id('b', 10), 'operation_date', '2024-03-01',
                                  'quantity', 20500000, 'amount_cents', 200000),
    'prices', '[{"price_date": "2024-06-28", "price": 98765432}]'::jsonb
  ))) ->> 'status',
  'ok', 'a second investment, without ISIN'
);
select results_eq(
  $$select value_cents, gain_cents, gain_bp, year_gain_cents, year_gain_bp
    from public.my_investments('2024-07-01') where investment_id = pg_temp.id('f', 2)$$,
  $$values (202469::bigint, 2469::bigint, 123::bigint, null::bigint, null::bigint)$$,
  'without a price up to 31 December there is no gain of the year'
);
select is(
  public.save_investment_prices(jsonb_build_array(jsonb_build_object(
    'investment_id', pg_temp.id('f', 2), 'price_date', '2023-12-31', 'price', 96000000
  ))),
  '{"status": "ok", "error": null, "version": null}'::jsonb,
  'the price of 31 December'
);
select results_eq(
  $$select year_gain_cents, year_gain_bp
    from public.my_investments('2024-07-01') where investment_id = pg_temp.id('f', 2)$$,
  $$values (5669::bigint, 288::bigint)$$,
  'with it the opening position counts as held on 31 December'
);
select results_eq(
  $$select weight_bp from public.my_investments('2024-07-01') order by weight_bp$$,
  $$values (1960::bigint), (5382)$$,
  'the weight is on accounts + investments'
);
select results_eq(
  'select * from public.my_investments_total()',
  $$values (276219::bigint, 261000::bigint, 15219::bigint, 583::bigint, 376219::bigint)$$,
  'the total of the investments and the worth'
);
select is(public.my_accounts_total(), 100000::bigint, 'the total of the accounts does not change');
select results_eq(
  $$select year_gain_cents from public.my_investments('2025-01-10') order by year_gain_cents$$,
  $$values (0::bigint), (0)$$,
  'the next year starts from the last price of the year before'
);

-- Bought in the year, without a price; every share sold leaves no cents

select is(public.save_investment(pg_temp.investment(3, 'Fondo Gamma')) ->> 'status', 'ok', 'an empty one');
select is(
  public.save_investment_operation(pg_temp.operation(20, 3, 'buy', '2024-05-01', 3000000, 1000)) ->> 'status',
  'ok', 'its first purchase, without an opening position'
);
select results_eq(
  $$select price, value_cents, gain_cents, year_gain_cents
    from public.my_investments('2024-07-01') where investment_id = pg_temp.id('f', 3)$$,
  $$values (null::bigint, 1000::bigint, 0::bigint, 0::bigint)$$,
  'without a price the value is the cost, and bought in the year it starts from zero'
);
select is(
  public.save_investment_operation(
    pg_temp.operation(21, 3, 'sell', '2024-05-02', 1000000, 400, '{"price": 4000000}')
  ) ->> 'status',
  'ok', 'a sale of a third, with the price of the day'
);
select results_eq(
  $$select cost_cents, value_cents, year_gain_cents, realized_cents
    from public.my_investments('2024-07-01') where investment_id = pg_temp.id('f', 3)$$,
  $$values (667::bigint, 800::bigint, 200::bigint, 67::bigint)$$,
  'the cost taken away is rounded; bought in the year, it starts from zero'
);
select is(
  public.save_investment_operation(pg_temp.operation(22, 3, 'sell', '2024-05-03', 2000000, 700)) ->> 'status',
  'ok', 'the sale of the rest'
);
select results_eq(
  $$select quantity, average_price, cost_cents, value_cents, gain_bp, realized_cents
    from public.my_investments('2024-07-01') where investment_id = pg_temp.id('f', 3)$$,
  $$values (0::bigint, null::bigint, 0::bigint, 0::bigint, null::bigint, 100::bigint)$$,
  'no cost is left, and what was realized is exact'
);

-- The history always holds

select is(
  public.save_investment_operation(pg_temp.operation(23, 3, 'sell', '2024-06-01', 1, 1)),
  '{"status": "error", "error": "not_enough_quantity", "version": null}'::jsonb,
  'a sale beyond the shares held'
);
select is(
  public.save_investment_operation(
    pg_temp.operation(20, 3, 'buy', '2024-05-01', 2000000, 1000, '{"version": 1}')
  ) ->> 'error',
  'not_enough_quantity', 'a past purchase cannot shrink under the later sales'
);
select is(
  public.save_investment_operation(
    pg_temp.operation(20, 3, 'buy', '2024-05-20', 3000000, 1000, '{"version": 1}')
  ) ->> 'error',
  'not_enough_quantity', 'nor move after them'
);
select is(
  public.delete_investment_operation(pg_temp.id('b', 20), 1) ->> 'error',
  'not_enough_quantity', 'nor be deleted'
);
select is(
  public.save_investment_operation(pg_temp.operation(24, 1, 'buy', '2023-05-09', 1000000, 1000)) ->> 'error',
  'operation_before_opening', 'nothing before the opening position'
);
select is(
  public.save_investment_operation(pg_temp.operation(24, 1, 'opening', '2023-05-11', 1000000, 1000)) ->> 'error',
  'opening_exists', 'one opening position'
);
select is(
  public.save_investment_operation(
    pg_temp.operation(24, 1, 'buy', (current_date + 2)::text, 1000000, 1000)
  ) ->> 'error',
  'operation_in_future', 'an operation in the future'
);
select throws_ok(
  format('select public.save_investment_operation(%L::jsonb)', c.body),
  'P0001', 'invalid_operation', c.label
)
from (values
  (pg_temp.operation(30, 1, 'sell', '2024-06-01', null, 100), 'a sale without shares'),
  (pg_temp.operation(30, 1, 'income', '2024-06-01', 1, 100), 'income with shares'),
  (pg_temp.operation(30, 1, 'buy', '2024-06-01', 1, 100, '{"fees_cents": 101}'), 'fees beyond the amount'),
  (pg_temp.operation(30, 1, 'buy', '2024-06-01', 1, 0), 'a purchase of zero')
) as c (body, label);

-- Changes and versions

select is(
  public.save_investment_operation(
    pg_temp.operation(4, 1, 'buy', '2024-04-10', 4000000, 5000, '{"version": 1, "price": 12250000}')
  ),
  '{"status": "ok", "error": null, "version": 2}'::jsonb,
  'the shares of the payment, entered later'
);
select is(
  public.save_investment_operation(
    pg_temp.operation(4, 1, 'buy', '2024-04-10', 5000000, 5000, '{"version": 1}')
  ),
  '{"status": "conflict", "error": null, "version": 2}'::jsonb,
  'an old version is a conflict'
);
select is(
  public.delete_investment_operation(pg_temp.id('b', 4), 2) ->> 'status', 'ok', 'an operation deleted'
);
select is(
  public.delete_investment_operation(pg_temp.id('b', 4), 2) ->> 'status', 'unchanged', 'deleted twice: unchanged'
);
select is(
  public.save_investment_prices(jsonb_build_array(
    jsonb_build_object('investment_id', pg_temp.id('f', 1), 'price_date', '2024-04-10', 'price', null),
    jsonb_build_object('investment_id', pg_temp.id('f', 1), 'price_date', '2024-06-28', 'price', 12500000)
  )) ->> 'status',
  'ok', 'a price deleted and one left as it was'
);
select results_eq(
  $$select price_date, version from public.investment_prices
    where investment_id = pg_temp.id('f', 1) order by price_date$$,
  $$values ('2023-12-29'::date, 1), ('2024-06-28', 1)$$,
  'only the first one changed'
);

-- An automatic price: by hand wins, one not confirmed does not count

reset role;
insert into public.investment_prices (investment_id, price_date, price, source, confirmed_at) values
  (pg_temp.id('f', 1), '2024-06-29', 13000000, 'auto', now()),
  (pg_temp.id('f', 1), '2024-06-30', 99000000, 'auto', null);
set local role authenticated;
select results_eq(
  $$select price, price_source from public.my_investments('2024-07-01')
    where investment_id = pg_temp.id('f', 1)$$,
  $$values (13000000::bigint, 'auto'::text)$$,
  'a price waiting for the owner is not used'
);
select public.save_investment_prices(jsonb_build_array(jsonb_build_object(
  'investment_id', pg_temp.id('f', 1), 'price_date', '2024-06-30', 'price', 13100000)));
select results_eq(
  $$select price, price_source from public.my_investments('2024-07-01')
    where investment_id = pg_temp.id('f', 1)$$,
  $$values (13100000::bigint, 'manual'::text)$$,
  'a price by hand replaces the automatic one'
);

reset role;
update public.investment_prices set source = 'auto', confirmed_at = null
where investment_id = pg_temp.id('f', 1) and price_date = '2024-06-30';
set local role authenticated;
select public.save_investment_operation(
  pg_temp.operation(6, 1, 'buy', '2024-06-30', 1000000, 1320, '{"price": 13200000}'));
select results_eq(
  $$select price, source, confirmed_at is not null from public.investment_prices
    where investment_id = pg_temp.id('f', 1) and price_date = '2024-06-30'$$,
  $$values (13200000::bigint, 'manual'::text, true)$$,
  'so does the price of an operation'
);

-- Archived: out of the total and of the weights

select is(
  public.save_investment(pg_temp.investment(1, 'Fondo Alfa', '{"version": 1, "isin": "ZZ0000000016", "archived": true}')),
  '{"status": "ok", "error": null, "version": 2}'::jsonb,
  'an investment archived'
);
select results_eq(
  $$select value_cents, net_worth_cents from public.my_investments_total()$$,
  $$values (202469::bigint, 302469::bigint)$$,
  'it leaves the total'
);

-- The other members, and a household of one

select pg_temp.login(pg_temp.id('b', 0));
select is_empty(
  $$select id from public.investments
    union all select id from public.investment_operations
    union all select investment_id from public.investment_prices
    union all select investment_id from public.my_investments('2024-07-01')$$,
  'Bruno sees nothing of Anna'
);
select results_eq(
  $$select public.save_investment(pg_temp.investment(2, 'Mio', '{"version": 1}')) ->> 'error'
    union all select public.save_investment(pg_temp.investment(2, 'Mio')) ->> 'error'
    union all select public.save_investment_operation(pg_temp.operation(40, 2, 'buy', '2024-06-01', 1, 1)) ->> 'error'
    union all select public.delete_investment_operation(pg_temp.id('b', 10), 1) ->> 'error'
    union all select public.save_investment_prices(jsonb_build_array(jsonb_build_object(
      'investment_id', pg_temp.id('f', 2), 'price_date', '2024-06-01', 'price', 1))) ->> 'error'$$,
  $$select 'not_found'::text from generate_series(1, 5)$$,
  'nor changes anything of hers'
);
select is(
  public.save_investment(pg_temp.investment(4, 'Fondo Alfa', '{"isin": "ZZ0000000016"}')) ->> 'status',
  'ok', 'the same ISIN for another member'
);
select throws_ok(
  $$select public.save_investment(pg_temp.investment(6, 'Doppio', jsonb_build_object(
    'opening', jsonb_build_object('id', pg_temp.id('b', 10), 'operation_date', '2024-01-02',
                                  'quantity', 1, 'amount_cents', 1))))$$,
  'P0001', 'invalid_investment', 'an opening position with an id already used'
);
select is(
  public.save_investment(pg_temp.investment(6, 'Assurdo', jsonb_build_object(
    'opening', jsonb_build_object('id', pg_temp.id('b', 60), 'operation_date', '2024-01-02',
                                  'quantity', 100000000000000, 'amount_cents', 1),
    'prices', '[{"price_date": "2024-01-02", "price": 10000000000000}]'::jsonb))) ->> 'status',
  'ok', 'absurd numbers are saved'
);
select lives_ok(
  $$select * from public.my_investments('2024-07-01'), public.my_investments_total()$$,
  'and never block the reading'
);
select pg_temp.login(pg_temp.id('c', 0));
select is_empty('select id from public.investments', 'Carla, the third member, sees nothing');
select pg_temp.login(pg_temp.id('d', 0));
select is(
  public.save_investment(pg_temp.investment(5, 'Fondo di Dario')) ->> 'status', 'ok',
  'a member alone in the household'
);
select results_eq('select name from public.investments', $$values ('Fondo di Dario'::text)$$, 'sees only his own');

select * from finish();
rollback;
