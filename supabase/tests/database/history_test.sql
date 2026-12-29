-- History of the trend charts (docs/spec/grafici.md): one balance kept for
-- each day, days before the first one estimated from the movements, lines
-- of the accounts, the investments, the net worth and the piggy banks,
-- permissions. Invented users: Anna (a1) and Bruno (b1) in "Casa di
-- prova", Carla (c1) in none of the piggy banks. Invented amounts; the
-- numbers are worked out by hand.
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

-- An invented id: pg_temp.id('f', 1).
create function pg_temp.id(prefix text, n int)
returns uuid
language sql
immutable
as $$ select format('00000000-0000-4000-8000-%s', lpad(prefix || lpad(n::text, 4, '0'), 12, '0'))::uuid $$;

-- Noon in Italy, `ago` days before today.
create function pg_temp.noon(ago int)
returns timestamptz
language sql
stable
as $$ select (current_date - ago + time '12:00') at time zone 'Europe/Rome' $$;

insert into auth.users (id, aud, role)
select pg_temp.id(u.letter, 0), 'authenticated', 'authenticated'
from (values ('a'), ('b'), ('c')) as u (letter);
insert into public.profiles (id, display_name) values
  (pg_temp.id('a', 0), 'Anna'), (pg_temp.id('b', 0), 'Bruno'), (pg_temp.id('c', 0), 'Carla');
insert into public.households (id, name, start_date) values
  (pg_temp.id('e', 1), 'Casa di prova', current_date - 10);
insert into public.members (id, household_id, user_id, start_date)
select pg_temp.id(m.letter, 1), pg_temp.id('e', 1), pg_temp.id(m.letter, 0), current_date - 10
from (values ('a'), ('b'), ('c')) as m (letter);
insert into public.bank_connections (id, member_id, aspsp_name, aspsp_country, uses_global_app, status) values
  (pg_temp.id('c', 9), pg_temp.id('a', 1), 'Banca di Prova', 'IT', false, 'active');

-- Anna: her cash, a bank account read on three days, one whose bank gave
-- the movements of the last three days only.
insert into public.accounts (
  id, household_id, owner_member_id, kind, connection_id, provider_account_id, currency, display_name
) values
  (pg_temp.id('d', 1), pg_temp.id('e', 1), pg_temp.id('a', 1), 'bank', pg_temp.id('c', 9), 'uid-1', 'EUR', 'Banca uno'),
  (pg_temp.id('d', 2), pg_temp.id('e', 1), pg_temp.id('a', 1), 'bank', pg_temp.id('c', 9), 'uid-2', 'EUR', 'Banca due'),
  (pg_temp.id('d', 3), pg_temp.id('e', 1), pg_temp.id('a', 1), 'bank', pg_temp.id('c', 9), 'uid-3', 'USD', 'Dollari');
update public.accounts set id = pg_temp.id('d', 4), opening_balance_cents = 5000
where owner_member_id = pg_temp.id('a', 1) and kind = 'cash';

insert into public.sync_runs (id, connection_id, account_id, run_id, trigger, status, history_incomplete, history_from)
values
  (pg_temp.id('c', 8), pg_temp.id('c', 9), null, null, 'link', 'ok', false, null),
  (pg_temp.id('c', 7), pg_temp.id('c', 9), pg_temp.id('d', 2), pg_temp.id('c', 8), 'link', 'ok', true, current_date - 3);

insert into public.account_balances (account_id, currency, balance_type, amount_cents, fetched_at) values
  (pg_temp.id('d', 1), 'EUR', 'ITAV', 99000, pg_temp.noon(4)),
  (pg_temp.id('d', 1), 'EUR', 'CLBD', 70000, pg_temp.noon(4)),
  (pg_temp.id('d', 2), 'EUR', 'ITAV', 1000, pg_temp.noon(0)),
  (pg_temp.id('d', 3), 'USD', 'ITAV', 8000, pg_temp.noon(0));
-- The syncs after the first: again on the same day, two days later, today.
update public.account_balances set amount_cents = 100000, fetched_at = pg_temp.noon(4) + interval '6 hours'
where account_id = pg_temp.id('d', 1) and balance_type = 'ITAV';
update public.account_balances set amount_cents = 90000, fetched_at = pg_temp.noon(2)
where account_id = pg_temp.id('d', 1) and balance_type = 'ITAV';
update public.account_balances set amount_cents = 95000, fetched_at = pg_temp.noon(0)
where account_id = pg_temp.id('d', 1) and balance_type = 'ITAV';

insert into public.transactions (
  household_id, account_id, source, paid_by_member_id, entered_by_member_id, movement_date,
  amount_cents, currency, deleted_at
)
select pg_temp.id('e', 1), pg_temp.id('d', v.account), v.source, pg_temp.id('a', 1),
       case when v.source = 'manual' then pg_temp.id('a', 1) end,
       current_date - v.ago, v.amount, v.currency, case when v.deleted then now() end
from (values
  (1, 'bank', 6, -2000, 'EUR', false),
  (1, 'bank', 4, -1000, 'EUR', false),
  (1, 'bank', 1, 5000, 'EUR', false),
  (1, 'bank', 7, -900, 'USD', false),
  -- By hand on a bank account: not in the balance of the bank.
  (1, 'manual', 5, -500, 'EUR', false),
  (2, 'bank', 3, -50, 'EUR', false),
  (2, 'bank', 1, -50, 'EUR', false),
  (4, 'manual', 3, -1000, 'EUR', false),
  (4, 'manual', 2, -700, 'EUR', true),
  -- Dated tomorrow: already in the balance shown.
  (4, 'manual', -1, -200, 'EUR', false)
) as v (account, source, ago, amount, currency, deleted);

-- The first sync says where the history starts, for good.

select is(
  (select history_from from public.accounts where id = pg_temp.id('d', 2)), current_date - 3,
  'the first sync leaves the first day of the bank on the account'
);
insert into public.sync_runs (id, connection_id, account_id, run_id, trigger, status, history_incomplete, history_from)
values
  (pg_temp.id('c', 6), pg_temp.id('c', 9), null, null, 'schedule', 'ok', false, null),
  (pg_temp.id('c', 5), pg_temp.id('c', 9), pg_temp.id('d', 2), pg_temp.id('c', 6), 'schedule', 'ok', true, current_date - 1);
delete from public.sync_runs where id = pg_temp.id('c', 8);
select is(
  (select history_from from public.accounts where id = pg_temp.id('d', 2)), current_date - 3,
  'a later sync does not move it, nor does the cleanup of the runs'
);

-- One balance for each day

select results_eq(
  format(
    $$select current_date - day, amount_cents from public.account_balance_days
      where account_id = %L and balance_type = 'ITAV' order by day$$,
    pg_temp.id('d', 1)
  ),
  $$values (4, 100000::bigint), (2, 90000), (0, 95000)$$,
  'each day keeps its last balance'
);
select is(
  (select amount_cents from public.account_balance_days
   where account_id = pg_temp.id('d', 1) and balance_type = 'CLBD'),
  70000::bigint, 'every type of balance is kept'
);

-- Permissions

select ok(
  has_table_privilege('authenticated', 'public.account_balance_days', 'select')
    and not has_table_privilege('authenticated', 'public.account_balance_days', 'insert, update, delete'),
  'the app only reads the balances of the days'
);
select set_eq(
  $$select p.proname::text from pg_proc p
    where p.pronamespace = 'public'::regnamespace
      and p.proname in ('chart_end', 'account_days', 'investment_days', 'my_account_history', 'my_investment_history',
                        'my_wealth_history', 'my_piggy_bank_history', 'save_balance_day')
      and has_function_privilege('authenticated', p.oid, 'execute')$$,
  array['my_account_history', 'my_investment_history', 'my_wealth_history', 'my_piggy_bank_history'],
  'the app calls only the four functions of the charts'
);

-- Investments of Anna. Alfa: 100 shares for 1.000 at 11,00; 10 more for
-- 111,00 with the fees; 12,00 from three days ago; 55 sold for 660,00; a
-- payment without shares. Beta: 10 shares for 50,00, first price two days
-- later, one price waiting for her, archived yesterday.
insert into public.investments (id, household_id, owner_member_id, name) values
  (pg_temp.id('f', 1), pg_temp.id('e', 1), pg_temp.id('a', 1), 'Fondo Alfa'),
  (pg_temp.id('f', 2), pg_temp.id('e', 1), pg_temp.id('a', 1), 'Fondo Beta'),
  (pg_temp.id('f', 3), pg_temp.id('e', 1), pg_temp.id('a', 1), 'Fondo senza operazioni');
insert into public.investment_operations (investment_id, kind, operation_date, quantity, amount_cents, fees_cents)
select pg_temp.id('f', v.investment), v.kind, current_date - v.ago, v.quantity, v.amount, v.fees
from (values
  (1, 'opening', 8, 100000000::bigint, 100000, 0),
  (1, 'buy', 5, 10000000, 11100, 100),
  (1, 'sell', 2, 55000000, 66000, 0),
  (1, 'buy', 1, null, 5000, 0),
  (1, 'income', 1, null, 777, 0),
  (2, 'opening', 4, 10000000, 5000, 0)
) as v (investment, kind, ago, quantity, amount, fees);
insert into public.investment_prices (investment_id, price_date, price, source, confirmed_at) values
  (pg_temp.id('f', 1), current_date - 8, 11000000, 'manual', now()),
  (pg_temp.id('f', 1), current_date - 3, 12000000, 'manual', now()),
  (pg_temp.id('f', 2), current_date - 2, 6000000, 'manual', now()),
  (pg_temp.id('f', 2), current_date - 1, 99000000, 'auto', null);
update public.investments set archived_at = pg_temp.noon(1) where id = pg_temp.id('f', 2);

-- A piggy bank of Anna and Bruno
insert into public.piggy_banks (id, household_id, name, created_by_member_id) values
  (pg_temp.id('b', 5), pg_temp.id('e', 1), 'Vacanze di prova', pg_temp.id('a', 1));
insert into public.piggy_bank_members (piggy_bank_id, member_id)
select pg_temp.id('b', 5), pg_temp.id(v.letter, 1) from (values ('a'), ('b')) as v (letter)
on conflict do nothing;
insert into public.piggy_bank_entries (piggy_bank_id, member_id, account_id, kind, amount_cents, entry_date, deleted_at)
select pg_temp.id('b', 5), pg_temp.id(v.letter, 1),
       (select a.id from public.accounts a where a.owner_member_id = pg_temp.id(v.letter, 1) and a.kind = 'cash'),
       'virtual', v.amount, current_date - v.ago, case when v.deleted then now() end
from (values ('a', 5, 5000, false), ('b', 2, 2000, false), ('a', 4, 900, true)) as v (letter, ago, amount, deleted);

set local role authenticated;
select pg_temp.login(pg_temp.id('a', 0));

-- An account

select results_eq(
  format('select * from public.my_account_history(%L, current_date)', pg_temp.id('d', 1)),
  $$values (current_date - 10,
            array[103000, 103000, 103000, 103000, 101000, 101000, 100000, 100000, 90000, 90000, 95000]::bigint[],
            current_date - 5)$$,
  'a bank account: estimated from the movements, then the balances kept, the last one until the next'
);
select results_eq(
  format('select * from public.my_account_history(%L, current_date)', pg_temp.id('d', 2)),
  $$values (current_date - 3, array[1050, 1050, 1000, 1000]::bigint[], current_date - 1)$$,
  'the line starts from the first day the bank gave'
);
select results_eq(
  format('select * from public.my_account_history(%L, current_date)', pg_temp.id('d', 4)),
  $$values (current_date - 10,
            array[5000, 5000, 5000, 5000, 5000, 5000, 5000, 4000, 4000, 4000, 3800]::bigint[], null::date)$$,
  'cash: opening balance and movements, nothing estimated'
);
select is_empty(
  format('select * from public.my_account_history(%L, current_date)', pg_temp.id('d', 3)),
  'no line without a balance in EUR'
);
select is(
  (select cents[array_upper(cents, 1)] from public.my_account_history(pg_temp.id('d', 1), current_date - 1)),
  95000::bigint, 'the last value is the balance shown, also on a device still on yesterday'
);
select is(
  (select array_length(cents, 1) from public.my_account_history(pg_temp.id('d', 1), '2999-01-01')),
  12, 'a day too far is tomorrow'
);
select is(
  (select array_length(cents, 1) from public.my_account_history(pg_temp.id('d', 1), '-infinity')),
  10, 'a day too far back is yesterday'
);
update public.accounts set preferred_balance_type = 'CLBD' where id = pg_temp.id('d', 1);
select is(
  (select cents from public.my_account_history(pg_temp.id('d', 1), current_date)),
  array[73000, 73000, 73000, 73000, 71000, 71000, 70000, 70000, 70000, 70000, 70000]::bigint[],
  'with another balance shown the whole line is of that type'
);
update public.accounts set preferred_balance_type = null where id = pg_temp.id('d', 1);

-- An investment

select results_eq(
  format('select * from public.my_investment_history(%L, current_date)', pg_temp.id('f', 1)),
  $$values (current_date - 8,
            array[110000, 110000, 110000, 121000, 121000, 132000, 66000, 71000, 71000]::bigint[],
            array[100000, 100000, 100000, 111100, 111100, 111100, 55550, 60550, 60550]::bigint[],
            array[0, 0, 0, -100, -100, 10900, 10900, 10900, 10900]::bigint[])$$,
  'an investment: value, cost and change without purchases and sales'
);
select results_eq(
  format('select * from public.my_investment_history(%L, current_date)', pg_temp.id('f', 2)),
  $$values (current_date - 4, array[6000, 6000, 6000, 6000, 6000]::bigint[],
            array[5000, 5000, 5000, 5000, 5000]::bigint[], array[0, 0, 0, 0, 0]::bigint[])$$,
  'the first price also before its day, the one waiting never; archived it keeps its own line'
);
select is_empty(
  format('select * from public.my_investment_history(%L, current_date)', pg_temp.id('f', 3)),
  'no line without operations'
);
select results_eq(
  format(
    $$select h.cents[array_upper(h.cents, 1)], h.cost_cents[array_upper(h.cost_cents, 1)]
      from public.my_investment_history(%L, current_date) h$$, pg_temp.id('f', 1)
  ),
  format('select value_cents, cost_cents from public.my_investments() where investment_id = %L', pg_temp.id('f', 1)),
  'the last values are those of my_investments()'
);

-- The totals

create temp view wealth as select * from public.my_wealth_history(current_date);
select results_eq(
  $$select first_day, cents, cost_cents, change_cents, estimated_until from wealth where kind = 'accounts'$$,
  $$values (current_date - 10,
            array[109050, 109050, 109050, 109050, 107050, 107050, 106050, 105050, 95050, 95000, 99800]::bigint[],
            null::bigint[], null::bigint[], current_date - 1)$$,
  'the accounts together: one that starts later had its first balance before'
);
select results_eq(
  $$select first_day, cents, cost_cents, change_cents, estimated_until from wealth where kind = 'investments'$$,
  $$values (current_date - 8,
            array[110000, 110000, 110000, 121000, 127000, 138000, 72000, 71000, 71000]::bigint[],
            array[100000, 100000, 100000, 111100, 116100, 116100, 60550, 60550, 60550]::bigint[],
            array[0, 0, 0, -100, -100, 10900, 10900, 10900, 10900]::bigint[], null::date)$$,
  'the investments together: an archived one leaves without a loss'
);
select results_eq(
  $$select first_day, cents, cost_cents, change_cents, estimated_until from wealth where kind = 'net_worth'$$,
  $$values (current_date - 8,
            array[219050, 219050, 217050, 228050, 233050, 243050, 167050, 166000, 170800]::bigint[],
            null::bigint[],
            array[109050, 109050, 107050, 118050, 117050, 127050, 51050, 56000, 60800]::bigint[],
            current_date - 1)$$,
  'the net worth: from the day there are both, the change without the opening positions'
);
select results_eq(
  $$select kind, cents[array_upper(cents, 1)] from wealth order by kind$$,
  $$select v.kind, v.cents
    from public.my_investments_total() t
    cross join lateral (values ('accounts', public.my_accounts_total()),
                               ('investments', t.value_cents), ('net_worth', t.net_worth_cents)) as v (kind, cents)
    order by v.kind$$,
  'the last values are the totals of H1'
);
update public.accounts set excluded_from_total = true where id = pg_temp.id('d', 1);
select is(
  (select cents from wealth where kind = 'accounts'),
  array[6050, 6050, 6050, 6050, 6050, 6050, 6050, 5050, 5050, 5000, 4800]::bigint[],
  'an account out of the total is never in the line'
);
reset role;
update public.accounts set excluded_from_total = false, archived_at = pg_temp.noon(1) where id = pg_temp.id('d', 1);
update public.accounts set archived_at = pg_temp.noon(5) where id = pg_temp.id('d', 2);
set local role authenticated;
select is(
  (select cents from wealth where kind = 'accounts'),
  array[109050, 109050, 109050, 109050, 107050, 106000, 105000, 104000, 94000, 4000, 3800]::bigint[],
  'an archived account counts until the day before'
);

reset role;
insert into public.accounts (
  id, household_id, owner_member_id, kind, currency, display_name, opening_balance_cents, archived_at, deleted_at
) values (
  pg_temp.id('d', 5), pg_temp.id('e', 1), pg_temp.id('a', 1), 'manual', 'EUR', 'Eliminato', 33300, now(), now()
);
set local role authenticated;
select is(
  (select cents[1] from wealth where kind = 'accounts'), 109050::bigint,
  'a manual account deleted is not in the past either'
);
select is_empty(
  format('select * from public.my_account_history(%L, current_date)', pg_temp.id('d', 5)),
  'and has no line'
);

-- Every account out of the total; before the start date.
reset role;
update public.accounts set excluded_from_total = true where owner_member_id = pg_temp.id('a', 1);
set local role authenticated;
select is_empty($$select 1 from wealth where kind = 'accounts'$$, 'with every account out of the total: no line');
select is(
  (select array[cents[1], cents[array_upper(cents, 1)]] from wealth where kind = 'net_worth'),
  array[110000, (select net_worth_cents from public.my_investments_total())]::bigint[],
  'and the net worth is the investments'
);
reset role;
update public.accounts set excluded_from_total = false where owner_member_id = pg_temp.id('a', 1);
update public.members set start_date = current_date + 5 where id = pg_temp.id('a', 1);
set local role authenticated;
select results_eq(
  format('select * from public.my_account_history(%L, current_date)', pg_temp.id('d', 4)),
  $$values (current_date, array[3800]::bigint[], null::date)$$,
  'before the start date the cash has only today'
);
select is(
  (select cents[array_upper(cents, 1)] from wealth where kind = 'accounts'), public.my_accounts_total(),
  'and the total is still the one of H1'
);
reset role;
update public.members set start_date = current_date - 10 where id = pg_temp.id('a', 1);
set local role authenticated;

-- A piggy bank

select results_eq(
  format('select * from public.my_piggy_bank_history(%L, current_date)', pg_temp.id('b', 5)),
  $$values (current_date - 5, array[5000, 5000, 5000, 7000, 7000, 7000]::bigint[])$$,
  'a piggy bank: the total of every member, one step for each entry'
);

-- The others

select pg_temp.login(pg_temp.id('b', 0));
select is_empty('select * from public.account_balance_days', 'Bruno reads no balance of Anna');
select is_empty(
  format('select * from public.my_account_history(%L, current_date)', pg_temp.id('d', 1)),
  'nor the line of her account'
);
select is_empty(
  format('select * from public.my_investment_history(%L, current_date)', pg_temp.id('f', 1)),
  'nor the one of her investment'
);
select results_eq(
  $$select kind, cents from wealth$$,
  $$values ('accounts', array[0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]::bigint[])$$,
  'his totals are only his cash, without a net worth'
);
select isnt_empty(
  format('select * from public.my_piggy_bank_history(%L, current_date)', pg_temp.id('b', 5)),
  'the piggy bank is also his'
);
select pg_temp.login(pg_temp.id('c', 0));
select is_empty(
  format('select * from public.my_piggy_bank_history(%L, current_date)', pg_temp.id('b', 5)),
  'Carla, who is not in it, has no line'
);

-- An account deleted takes its days with it.
reset role;
delete from public.account_balances where account_id = pg_temp.id('d', 3);
delete from public.accounts where id = pg_temp.id('d', 3);
select is_empty(
  format('select * from public.account_balance_days where account_id = %L', pg_temp.id('d', 3)),
  'an account deleted leaves no balances'
);

select * from finish();
rollback;
