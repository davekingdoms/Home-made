-- The history of the prices of the investments (docs/spec/investimenti.md,
-- section 3): every change leaves a row, with what was there before.
-- Invented users: Anna (a) and Bruno (b) in "Casa di prova". Invented funds
-- and prices.
begin;

create extension if not exists pgtap with schema extensions;

select plan(21);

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

create function pg_temp.day(back int)
returns date
language sql
as $$ select current_date - back $$;

-- The status of saving the price of a day of the fund 1; null deletes it.
create function pg_temp.save(back int, price bigint)
returns text
language sql
as $$
  select public.save_investment_prices(jsonb_build_array(jsonb_build_object(
    'investment_id', pg_temp.id('f', 1), 'price_date', pg_temp.day(back), 'price', price
  ))) ->> 'status'
$$;

-- The changes of a day of the fund 1: "- > 10000000 manual".
create function pg_temp.changes(back int)
returns text[]
language sql
as $$
  select array_agg(
    concat_ws(' ', coalesce(c.old_price::text, '-'), c.old_source, '>',
              coalesce(c.new_price::text, '-'), c.new_source)
    order by c.id
  )
  from public.investment_price_changes c
  where c.investment_id = pg_temp.id('f', 1) and c.price_date = pg_temp.day(back)
$$;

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
insert into public.investments (id, household_id, owner_member_id, name) values
  (pg_temp.id('f', 1), pg_temp.id('e', 1), pg_temp.id('a', 1), 'Fondo Azionario Esempio'),
  (pg_temp.id('f', 2), pg_temp.id('e', 1), pg_temp.id('a', 1), 'Fondo senza prezzi');

-- Permissions

select ok(
  not has_table_privilege('authenticated', 'public.investment_price_changes', 'insert, update, delete, truncate'),
  'the app does not write the history'
);
select ok(
  not has_table_privilege('anon', 'public.investment_price_changes', 'select, insert, update, delete'),
  'nothing without an account'
);
select ok(
  not has_function_privilege('anon', 'public.investment_price_history(uuid)', 'execute'),
  'no history without an account'
);

-- By hand

select pg_temp.login(pg_temp.id('a', 0));
set local role authenticated;

select is(pg_temp.save(10, 10000000), 'ok', 'a price by hand');
select is(pg_temp.save(10, 10000000), 'unchanged', 'the same price again');
select is(pg_temp.changes(10), array['- > 10000000 manual'], 'one row, not two');
select is(pg_temp.save(10, 10500000), 'ok', 'a correction');
select is(
  pg_temp.changes(10),
  array['- > 10000000 manual', '10000000 manual > 10500000 manual'],
  'the price before the correction stays'
);
select is(pg_temp.save(10, null), 'ok', 'a deletion');
select is(pg_temp.save(10, 10000000), 'ok', 'and the price again');
select is(
  (pg_temp.changes(10))[3:4],
  array['10500000 manual > -', '- > 10000000 manual'],
  'the deleted price stays, and so does the one written again'
);

-- Automatic

reset role;
select public.save_auto_price(pg_temp.id('f', 1), pg_temp.day(5), 10200000, pg_temp.day(6));
select is(pg_temp.changes(5), array['- > 10200000 auto'], 'an automatic price leaves its row');
select public.save_auto_price(pg_temp.id('f', 1), pg_temp.day(4), 20000000, pg_temp.day(5));
select is(pg_temp.changes(4), null, 'one that waits is not in use yet');

select pg_temp.login(pg_temp.id('a', 0));
set local role authenticated;
select public.resolve_auto_price(pg_temp.id('f', 1), pg_temp.day(4), true);
select is(pg_temp.changes(4), array['- > 20000000 auto'], 'confirmed, it is');
do $$ begin perform pg_temp.save(5, 10200000); end $$;
select is(
  (pg_temp.changes(5))[2],
  '10200000 auto > 10200000 manual',
  'the same number by hand changes where it comes from'
);

-- What the app reads

do $$ begin perform pg_temp.save(4, null); perform pg_temp.save(3, 9000000); end $$;
select is(
  (
    select jsonb_agg(d - 'changes' order by n)
    from jsonb_array_elements(public.investment_price_history(pg_temp.id('f', 1))) with ordinality as h (d, n)
  ),
  jsonb_build_array(
    jsonb_build_object('price_date', pg_temp.day(3), 'price', 9000000, 'source', 'manual',
                       'change', -1200000, 'change_bp', -1176),
    jsonb_build_object('price_date', pg_temp.day(4), 'price', null, 'source', null,
                       'change', null, 'change_bp', null),
    jsonb_build_object('price_date', pg_temp.day(5), 'price', 10200000, 'source', 'manual',
                       'change', 200000, 'change_bp', 200),
    jsonb_build_object('price_date', pg_temp.day(10), 'price', 10000000, 'source', 'manual',
                       'change', null, 'change_bp', null)
  ),
  'every day with its change from the price in use before, skipping the deleted one'
);
select is(
  (
    select jsonb_agg(c - 'changed_at')
    from jsonb_array_elements(public.investment_price_history(pg_temp.id('f', 1)) -> 1 -> 'changes') as c
  ),
  jsonb_build_array(
    jsonb_build_object('old_price', null, 'old_source', null, 'new_price', 20000000, 'new_source', 'auto'),
    jsonb_build_object('old_price', 20000000, 'old_source', 'auto', 'new_price', null, 'new_source', null)
  ),
  'a deleted day keeps its changes'
);
select is(public.investment_price_history(pg_temp.id('f', 2)), '[]'::jsonb, 'no prices, no days');

-- Bruno

select pg_temp.login(pg_temp.id('b', 0));
select is(
  public.investment_price_history(pg_temp.id('f', 1)) || (
    select coalesce(jsonb_agg(c), '[]'::jsonb) from public.investment_price_changes c
  ),
  '[]'::jsonb,
  'Bruno sees nothing of Anna'
);

-- From the server

reset role;
select throws_ok(
  format('update public.investment_prices set price_date = %L where investment_id = %L and price_date = %L',
         pg_temp.day(2), pg_temp.id('f', 1), pg_temp.day(3)),
  'price_day_fixed',
  'a price never moves to another day without a trace'
);
delete from public.investments where id = pg_temp.id('f', 1);
select is(
  (select count(*)::int from public.investment_price_changes where investment_id = pg_temp.id('f', 1)),
  0,
  'the history goes with its investment'
);

select * from finish();
rollback;
