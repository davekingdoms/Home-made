-- Automatic prices of the investments (docs/spec/investimenti.md, section
-- 6): who can turn them on, the readings, the 10% limit, the price that
-- waits and the job. Invented users: Anna (a), enabled, and Bruno (b) in
-- "Casa di prova". Invented funds, ISINs and prices.
begin;

create extension if not exists pgtap with schema extensions;

select plan(52);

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

create function pg_temp.day(back int)
returns date
language sql
as $$ select current_date - back $$;

insert into auth.users (id, aud, role) values
  (pg_temp.id('a', 0), 'authenticated', 'authenticated'),
  (pg_temp.id('b', 0), 'authenticated', 'authenticated');
insert into public.profiles (id, display_name) values
  (pg_temp.id('a', 0), 'Anna'), (pg_temp.id('b', 0), 'Bruno');
insert into public.households (id, name, start_date) values
  (pg_temp.id('e', 1), 'Casa di prova', '2024-01-01');
insert into public.members (id, household_id, user_id, start_date) values
  (pg_temp.id('a', 1), pg_temp.id('e', 1), pg_temp.id('a', 0), '2024-01-01'),
  (pg_temp.id('b', 1), pg_temp.id('e', 1), pg_temp.id('b', 0), '2024-01-01');
insert into public.investments (id, household_id, owner_member_id, name, isin) values
  (pg_temp.id('f', 1), pg_temp.id('e', 1), pg_temp.id('a', 1), 'Fondo Azionario Esempio', 'ZZ0000000016'),
  (pg_temp.id('f', 2), pg_temp.id('e', 1), pg_temp.id('a', 1), 'Fondo senza ISIN', null),
  (pg_temp.id('f', 3), pg_temp.id('e', 1), pg_temp.id('b', 1), 'Fondo di Bruno', 'ZZ0000000016');
insert into public.investment_prices (investment_id, price_date, price) values
  (pg_temp.id('f', 1), pg_temp.day(20), 10000000);
insert into public.auto_price_access (user_id) values (pg_temp.id('a', 0));

-- Permissions

select ok(
  not has_table_privilege('authenticated', 'public.auto_price_access', 'select, insert, update, delete'),
  'the app never touches the list of the enabled accounts'
);
select ok(
  not has_table_privilege('authenticated', 'public.investment_auto_prices', 'insert, update, delete'),
  'the app does not write the automatic prices'
);
select ok(
  not has_table_privilege('anon', 'public.investment_auto_prices', 'select, insert, update, delete'),
  'nothing without an account'
);
select is(
  (select count(*)::int from (values
    ('public.start_auto_price(uuid, text, text, text, date, bigint)'),
    ('public.record_auto_price(uuid, text, date, bigint, text)'),
    ('public.auto_prices_to_read()'), ('public.request_auto_prices()'),
    ('public.save_auto_price(uuid, date, bigint, date)'),
    ('public.is_auto_price_valid(date, bigint)')
  ) as f (name) where has_function_privilege('authenticated', f.name, 'execute')),
  0,
  'the functions of the server are not for the app'
);

-- Who can turn it on

set local role authenticated;
select pg_temp.login(pg_temp.id('a', 0));
select results_eq(
  'select investment_id, auto_available, auto_enabled, waiting_price from public.my_auto_prices() order by investment_id',
  $$values (pg_temp.id('f', 1), true, false, null::bigint), (pg_temp.id('f', 2), false, false, null)$$,
  'Anna: only with an ISIN, and off by default'
);
select is(
  public.auto_price_request(pg_temp.id('f', 1)),
  '{"name": "Fondo Azionario Esempio", "isin": "ZZ0000000016", "source_ref": null}'::jsonb,
  'Anna can ask for it'
);
select throws_ok(
  $$select public.auto_price_request(pg_temp.id('f', 2))$$, 'P0001', 'isin_required', 'not without an ISIN'
);
select throws_ok(
  $$select public.auto_price_request(pg_temp.id('f', 3))$$, 'P0001', 'not_found', 'not for the fund of another'
);
select pg_temp.login(pg_temp.id('b', 0));
select results_eq(
  'select investment_id, auto_available, auto_enabled from public.my_auto_prices()',
  $$values (pg_temp.id('f', 3), false, false)$$,
  'Bruno is not enabled'
);
select throws_ok(
  $$select public.auto_price_request(pg_temp.id('f', 3))$$, 'P0001', 'auto_price_not_allowed',
  'Bruno cannot ask for it'
);

-- Turning it on

reset role;
select throws_ok(
  $$select public.start_auto_price(pg_temp.id('f', 1), 'ZZ0000000024', 'euromobiliare', 'fondo-esempio-a', pg_temp.day(5), 10500000)$$,
  'P0001', 'isin_changed', 'not with another ISIN'
);
select throws_ok(
  $$select public.start_auto_price(pg_temp.id('f', 1), 'ZZ0000000016', 'euromobiliare', 'fondo-esempio-a', current_date + 9, 10500000)$$,
  'P0001', 'invalid_price', 'not with a day in the future'
);
select is(
  public.start_auto_price(pg_temp.id('f', 1), 'ZZ0000000016', 'euromobiliare', 'fondo-esempio-a', pg_temp.day(5), 11000000),
  'saved', 'on, with a price exactly 10% away'
);
select results_eq(
  $$select price_date, price, source, confirmed_at is not null from public.investment_prices
    where investment_id = pg_temp.id('f', 1) order by price_date$$,
  $$values (pg_temp.day(20), 10000000::bigint, 'manual', true), (pg_temp.day(5), 11000000, 'auto', true)$$,
  'the price is in use, as automatic'
);
select results_eq(
  'select * from public.auto_prices_to_read()',
  $$values (pg_temp.id('f', 1), 'euromobiliare', 'fondo-esempio-a')$$,
  'it is read every day'
);

-- The daily readings

select is(
  public.record_auto_price(pg_temp.id('f', 1), 'fondo-esempio-a', pg_temp.day(5), 11100000),
  'unchanged', 'the same day: nothing is saved'
);
select is(
  public.record_auto_price(pg_temp.id('f', 1), 'fondo-esempio-a', pg_temp.day(8), 11100000),
  'unchanged', 'an older day neither'
);
select is(
  public.record_auto_price(pg_temp.id('f', 1), 'un-altro-fondo', pg_temp.day(4), 11100000),
  'unchanged', 'nor the price of another fund'
);
select is(
  (select count(*)::int from public.investment_prices where investment_id = pg_temp.id('f', 1)),
  2, 'still two prices'
);
insert into public.investment_prices (investment_id, price_date, price) values
  (pg_temp.id('f', 1), pg_temp.day(4), 11200000);
select is(
  public.record_auto_price(pg_temp.id('f', 1), 'fondo-esempio-a', pg_temp.day(4), 11100000),
  'unchanged', 'the price typed for that day wins'
);
select results_eq(
  $$select price, source from public.investment_prices
    where investment_id = pg_temp.id('f', 1) and price_date = pg_temp.day(4)$$,
  $$values (11200000::bigint, 'manual')$$, 'and it stays'
);

-- Too far from the last one

select is(
  public.record_auto_price(pg_temp.id('f', 1), 'fondo-esempio-a', pg_temp.day(3), 5000000),
  'waiting', 'more than 10% away, it waits'
);
set local role authenticated;
select pg_temp.login(pg_temp.id('a', 0));
select results_eq(
  $$select auto_enabled, auto_error, waiting_price, waiting_date from public.my_auto_prices()
    where investment_id = pg_temp.id('f', 1)$$,
  $$values (true, null::text, 5000000::bigint, pg_temp.day(3))$$, 'Anna sees it'
);
select is(
  (select price from public.my_investments() where investment_id = pg_temp.id('f', 1)),
  11200000::bigint, 'it is not used meanwhile'
);
select pg_temp.login(pg_temp.id('b', 0));
select is(
  public.resolve_auto_price(pg_temp.id('f', 1), pg_temp.day(3), true) ->> 'error',
  'not_found', 'Bruno cannot confirm it'
);
select is(
  public.stop_auto_price(pg_temp.id('f', 1)) ->> 'error', 'not_found', 'nor turn it off'
);
select is_empty('select 1 from public.investment_auto_prices', 'nor read it');
select pg_temp.login(pg_temp.id('a', 0));
select is(
  public.resolve_auto_price(pg_temp.id('f', 1), pg_temp.day(3), false) ->> 'status', 'ok', 'refused'
);
reset role;
select is(
  public.record_auto_price(pg_temp.id('f', 1), 'fondo-esempio-a', pg_temp.day(3), 5000000),
  'unchanged', 'a refused price does not come back'
);
select is(
  public.record_auto_price(pg_temp.id('f', 1), 'fondo-esempio-a', pg_temp.day(2), 5100000),
  'waiting', 'the one of the day after waits too'
);
select is(
  public.record_auto_price(pg_temp.id('f', 1), 'fondo-esempio-a', pg_temp.day(1), 5200000),
  'waiting', 'and the next takes its place'
);
select is(
  (select count(*)::int from public.investment_prices where confirmed_at is null), 1, 'only one waits'
);
set local role authenticated;
select is(
  public.resolve_auto_price(pg_temp.id('f', 1), pg_temp.day(1), true) ->> 'status', 'ok', 'confirmed'
);
select is(
  public.resolve_auto_price(pg_temp.id('f', 1), pg_temp.day(1), true) ->> 'status', 'unchanged', 'once'
);
select is(
  (select price from public.my_investments() where investment_id = pg_temp.id('f', 1)),
  5200000::bigint, 'now it is used'
);

-- A reading that fails

reset role;
select is(
  public.record_auto_price(pg_temp.id('f', 1), 'fondo-esempio-a', null, null, 'unavailable'),
  'failed', 'the failure is kept'
);
set local role authenticated;
select is(
  (select auto_error from public.my_auto_prices() where investment_id = pg_temp.id('f', 1)),
  'unavailable', 'and Anna sees it'
);
reset role;
select is(
  public.record_auto_price(pg_temp.id('f', 1), 'fondo-esempio-a', pg_temp.day(1), 5200000),
  'unchanged', 'the next reading works'
);
set local role authenticated;
select is(
  (select auto_error from public.my_auto_prices() where investment_id = pg_temp.id('f', 1)),
  null, 'no failure any more'
);
reset role;
update public.investment_auto_prices set checked_at = now() - interval '3 days';
alter table public.investments disable trigger investments_touch_row;
update public.investments set updated_at = now() - interval '9 days';
alter table public.investments enable trigger investments_touch_row;
set local role authenticated;
select is(
  (select auto_error from public.my_auto_prices() where investment_id = pg_temp.id('f', 1)),
  'unavailable', 'days without a reading are a failure'
);

-- The job

reset role;
delete from vault.secrets where name in ('project_url', 'sync_cron_secret');
select ok(not public.request_auto_prices(), 'without the secrets no request, and no error');
select is(
  (select schedule from cron.job where jobname = 'fund-prices'), '20 19 * * *', 'once a day'
);

-- Restored after a long time: the next reading is still to come

set local role authenticated;
select is(
  public.auto_price_request(pg_temp.id('f', 1)) ->> 'source_ref', 'fondo-esempio-a',
  'already on, the fund is known'
);
reset role;
-- touch_row writes the time of the transaction.
update public.investments set archived_at = now() where id = pg_temp.id('f', 1);
update public.investments set archived_at = null where id = pg_temp.id('f', 1);
set local role authenticated;
select is(
  (select auto_error from public.my_auto_prices() where investment_id = pg_temp.id('f', 1)),
  null, 'an investment just restored is not a failure'
);

-- A price typed answers for the one that waits

reset role;
insert into public.investment_prices (investment_id, price_date, price, source, confirmed_at) values
  (pg_temp.id('f', 1), current_date, 9000000, 'auto', null);
insert into public.investment_prices (investment_id, price_date, price) values
  (pg_temp.id('f', 1), pg_temp.day(9), 5100000);
select is(
  (select count(*)::int from public.investment_prices where confirmed_at is null), 1,
  'not one of an older day'
);
insert into public.investment_prices (investment_id, price_date, price) values
  (pg_temp.id('f', 1), current_date + 1, 5300000);
select is(
  (select count(*)::int from public.investment_prices where confirmed_at is null), 0,
  'one of a later day does'
);
delete from public.investment_prices
where investment_id = pg_temp.id('f', 1) and price_date = current_date + 1;

-- Turning it off

delete from public.auto_price_access;
set local role authenticated;
select results_eq(
  $$select auto_available, auto_enabled, auto_error from public.my_auto_prices()
    where investment_id = pg_temp.id('f', 1)$$,
  $$values (false, false, null::text)$$, 'an account no longer enabled sees nothing'
);
reset role;
select is_empty('select * from public.auto_prices_to_read()', 'an account no longer enabled is not read');
insert into public.auto_price_access (user_id) values (pg_temp.id('a', 0));
insert into public.investment_prices (investment_id, price_date, price, source, confirmed_at) values
  (pg_temp.id('f', 1), current_date, 9000000, 'auto', null);
set local role authenticated;
select is(public.stop_auto_price(pg_temp.id('f', 1)) ->> 'status', 'ok', 'off');
select results_eq(
  $$select auto_enabled, waiting_price from public.my_auto_prices() where investment_id = pg_temp.id('f', 1)$$,
  $$values (false, null::bigint)$$, 'nothing waits any more'
);
select is(
  (select count(*)::int from public.investment_prices where source = 'auto'), 2, 'the prices in use stay'
);

reset role;
select public.start_auto_price(
  pg_temp.id('f', 1), 'ZZ0000000016', 'euromobiliare', 'fondo-esempio-a', current_date, 5200000
);
update public.investments set isin = null where id = pg_temp.id('f', 1);
select is_empty('select 1 from public.investment_auto_prices', 'another ISIN turns it off');

select * from finish();
rollback;
