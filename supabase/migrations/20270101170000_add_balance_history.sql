-- History behind the trend charts (docs/spec/grafici.md): accounts and their
-- total, investments and their total, net worth, piggy banks. The bank only
-- gives the balance of the moment, so from here one is kept for each day.

create table public.account_balance_days (
  account_id uuid not null references public.accounts (id) on delete cascade,
  currency char(3) not null
    constraint account_balance_days_currency_format check (currency ~ '^[A-Z]{3}$'),
  balance_type text not null,
  -- Day in Italy of the reading.
  day date not null,
  amount_cents bigint not null,
  primary key (account_id, currency, balance_type, day)
);

comment on table public.account_balance_days is
  'Last balance read from the bank on each day, for each account, currency and type.';

alter table public.account_balance_days enable row level security;
revoke all on table public.account_balance_days from anon, authenticated;
grant select on table public.account_balance_days to authenticated;

create policy account_balance_days_select_own on public.account_balance_days
  for select to authenticated
  using (public.is_account_owner(account_id));

-- Every balance saved in account_balances, by the sync or by the link of a
-- bank, is also the balance of its day.
create function public.save_balance_day()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.account_balance_days as d (account_id, currency, balance_type, day, amount_cents)
  values (
    new.account_id, new.currency, new.balance_type,
    (new.fetched_at at time zone 'Europe/Rome')::date, new.amount_cents
  )
  on conflict (account_id, currency, balance_type, day)
  do update set amount_cents = excluded.amount_cents;
  return null;
end;
$$;

revoke all on function public.save_balance_day() from public, anon, authenticated;

create trigger account_balances_save_day
  after insert or update on public.account_balances
  for each row execute function public.save_balance_day();

-- The history starts with the balances of now.
insert into public.account_balance_days (account_id, currency, balance_type, day, amount_cents)
select b.account_id, b.currency, b.balance_type,
       (b.fetched_at at time zone 'Europe/Rome')::date, b.amount_cents
from public.account_balances b;

-- First day the bank gave at the first sync of the account. sync_runs has
-- it only for about 180 days (cleanup_bank_sync), the charts always need it.
alter table public.accounts add column history_from date;

comment on column public.accounts.history_from is
  'First day of the movements obtained by the first sync; null for cash and manual accounts.';

create function public.save_history_start()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.accounts a
  set history_from = new.history_from
  where a.id = new.account_id
    and a.history_from is null;
  return null;
end;
$$;

revoke all on function public.save_history_start() from public, anon, authenticated;

create trigger sync_runs_save_history_start
  after insert or update on public.sync_runs
  for each row
  when (new.account_id is not null and new.status = 'ok' and new.history_from is not null)
  execute function public.save_history_start();

update public.accounts a
set history_from = f.history_from
from (
  select distinct on (r.account_id) r.account_id, r.history_from
  from public.sync_runs r
  where r.account_id is not null and r.status = 'ok' and r.history_from is not null
  order by r.account_id, r.started_at
) f
where f.account_id = a.id;

-- Last day of a chart: the day of the device, one day around the one of the
-- server at most.
create function public.chart_end(today date)
returns date
language sql
stable
set search_path = ''
as $$
  select greatest(least(coalesce(chart_end.today, current_date), current_date + 1), current_date - 1)
$$;

revoke all on function public.chart_end(date) from public, anon, authenticated;

-- Balance in EUR of an own account at the end of each day, up to `until`,
-- whose value is always the one of my_accounts().
--   bank, card, PayPal  the balance kept that day, else the last before it.
--                       Before the first one kept it is estimated: that
--                       balance minus the movements in between, from the
--                       start date of the member or, if later, from the
--                       first day the bank gave.
--   cash, manual        opening balance + movements, from the start date.
-- The type of balance is the one shown now, for the whole line. Internal,
-- as investment_days(): security definer, because the policies checked on
-- every row of years of history take seconds; the owner is checked here.
create function public.account_days(account_id uuid, until date)
returns table (day date, cents bigint, estimated boolean)
language sql
stable
security definer
set search_path = ''
as $$
  with account as (
    select a.id, a.kind in ('bank', 'card', 'paypal') as from_bank,
           m.start_date, a.history_from, s.balance_type, s.balance_cents,
           coalesce(a.opening_balance_cents, 0) as opening
    from public.accounts a
    join public.members m on m.id = a.owner_member_id
    join public.my_accounts() s on s.account_id = a.id
    where a.id = account_days.account_id
      and a.owner_member_id = (select public.current_member_id())
      and a.deleted_at is null
  ),
  saved as (
    select d.day, d.amount_cents
    from public.account_balance_days d
    join account a on a.id = d.account_id and a.balance_type = d.balance_type
    where d.currency = 'EUR'
  ),
  first_saved as (
    select s.day, s.amount_cents from saved s order by s.day limit 1
  ),
  movement as (
    select t.movement_date, t.amount_cents
    from public.transactions t
    join account a on a.id = t.account_id
    where t.deleted_at is null
      and t.currency = 'EUR'
      -- One entered by hand on a bank account is not in its balance.
      and (t.source = 'bank' or not a.from_bank)
  ),
  bounds as (
    select case
             when a.from_bank then least(f.day, greatest(a.start_date, a.history_from))
             -- Before the start date only today, with the opening balance.
             else least(a.start_date, account_days.until)
           end as first_day,
           a.from_bank, a.opening, a.balance_cents,
           f.day as saved_from,
           f.amount_cents - (
             select coalesce(sum(m.amount_cents), 0)
             from movement m
             where m.movement_date <= f.day
           ) as before_movements
    from account a
    left join first_saved f on true
    where not a.from_bank or f.day is not null
  ),
  -- The movements before the first day are in its value.
  moved as (
    select greatest(m.movement_date, b.first_day) as day, sum(m.amount_cents) as amount_cents
    from movement m
    cross join bounds b
    group by 1
  ),
  days as (
    select g.day::date as day,
           sum(coalesce(m.amount_cents, 0)) over (order by g.day) as moved_cents,
           s.amount_cents as saved_cents,
           -- The days from a balance kept to the next one share a number.
           count(s.day) over (order by g.day) as run
    from bounds b
    cross join generate_series(b.first_day::timestamp, account_days.until::timestamp, interval '1 day')
      as g (day)
    left join moved m on m.day = g.day::date
    left join saved s on s.day = g.day::date
  )
  select d.day,
         case
           when d.day = account_days.until then b.balance_cents
           when not b.from_bank then b.opening + d.moved_cents
           when d.day < b.saved_from then b.before_movements + d.moved_cents
           else max(d.saved_cents) over (partition by d.run)
         end::bigint,
         b.from_bank and d.day < b.saved_from and d.day <> account_days.until
  from days d
  cross join bounds b
$$;

revoke all on function public.account_days(uuid, date) from public, anon, authenticated;

-- An own investment at the end of each day, up to `until`, from its first
-- operation. On the last day value and cost are those of my_investments().
--   value_cents  shares x last price confirmed until that day + payments
--                without shares. Before the first price, that price; without
--                any, the cost
--   cost_cents   cost of what is held, those payments included
--   paid_cents   put in minus taken out until that day: purchases, sales
--                and the opening position at its value of that day, so that
--                value - paid moves only with the gains
--   opened_cents the opening position alone, in the same way
create function public.investment_days(investment_id uuid, until date)
returns table (
  day date,
  value_cents bigint,
  cost_cents bigint,
  paid_cents bigint,
  opened_cents bigint
)
language sql
stable
security definer
set search_path = ''
as $$
  with operation as (
    select least(o.operation_date, investment_days.until) as day, o.kind, o.quantity, o.amount_cents
    from public.investment_operations o
    join public.investments i on i.id = o.investment_id
    where o.investment_id = investment_days.investment_id
      and i.owner_member_id = (select public.current_member_id())
      and o.deleted_at is null
      and o.kind <> 'income'
  ),
  -- The position changes only on the days of the operations.
  position as (
    select d.day, lead(d.day) over (order by d.day) as next_day,
           p.quantity, p.cost_cents, p.pending_cents
    from (select distinct o.day from operation o) d
    cross join lateral public.investment_position(
      investment_days.investment_id,
      case when d.day < investment_days.until then d.day end
    ) p
  ),
  -- The last price of each day; the operations and the prices of tomorrow
  -- count on the last day.
  price as (
    select distinct on (1) least(r.price_date, investment_days.until) as day, r.price
    from public.investment_prices r
    where r.investment_id = investment_days.investment_id
      and r.confirmed_at is not null
    order by 1, r.price_date desc
  ),
  days as (
    select g.day::date as day, p.quantity, p.cost_cents, p.pending_cents, r.price,
           count(r.day) over (order by g.day) as run
    from position p
    cross join lateral generate_series(
      p.day::timestamp,
      coalesce(p.next_day - 1, investment_days.until)::timestamp,
      interval '1 day'
    ) as g (day)
    left join price r on r.day = g.day::date
  ),
  numbers as (
    select d.day, d.quantity, d.cost_cents, d.pending_cents,
           coalesce(
             max(d.price) over (partition by d.run),
             -- Before the first price of the line: the last one known
             -- before the first operation, else the first one after.
             (select r.price from price r where r.day <= f.day order by r.day desc limit 1),
             (select r.price from price r order by r.day limit 1)
           ) as price
    from days d
    cross join (select min(p.day) as day from position p) f
  ),
  flow as (
    select n.day,
           sum(o.amount_cents) filter (where o.kind = 'buy') as bought,
           sum(o.amount_cents) filter (where o.kind = 'sell') as sold,
           sum(coalesce(round(o.quantity::numeric * n.price / 10000000000), o.amount_cents))
             filter (where o.kind = 'opening') as opened
    from numbers n
    join operation o on o.day = n.day
    group by n.day
  )
  select n.day,
         (n.pending_cents + case
           when n.quantity = 0 then 0
           when n.price is null then n.cost_cents
           else round(n.quantity::numeric * n.price / 10000000000)
         end)::bigint,
         (n.cost_cents + n.pending_cents)::bigint,
         (sum(coalesce(f.opened, 0) + coalesce(f.bought, 0) - coalesce(f.sold, 0))
           over (order by n.day))::bigint,
         (sum(coalesce(f.opened, 0)) over (order by n.day))::bigint
  from numbers n
  left join flow f on f.day = n.day
$$;

revoke all on function public.investment_days(uuid, date) from public, anon, authenticated;

-- What the app reads: a line for each chart, with one value for each day
-- from first_day to `today` (the API returns at most 1,000 rows, an array
-- has no such limit). Security definer, only for the member of the caller.
--   cents            the line
--   cost_cents       the second line of the investments
--   change_cents     the change in a period is its last value minus the
--                    first; without the payments for the investments and
--                    without the opening positions for the net worth. Null:
--                    cents itself
--   estimated_until  last day with a part computed from the movements

-- An own account (H2). No row without a balance in EUR.
create function public.my_account_history(account_id uuid, today date)
returns table (first_day date, cents bigint[], estimated_until date)
language sql
stable
security definer
set search_path = ''
as $$
  select min(d.day), array_agg(d.cents order by d.day), max(d.day) filter (where d.estimated)
  from public.account_days(
    my_account_history.account_id, public.chart_end(my_account_history.today)
  ) d
  having count(*) > 0
$$;

revoke all on function public.my_account_history(uuid, date) from public, anon;
grant execute on function public.my_account_history(uuid, date) to authenticated;

-- An own investment (H7), archived ones included. No row without operations.
create function public.my_investment_history(investment_id uuid, today date)
returns table (first_day date, cents bigint[], cost_cents bigint[], change_cents bigint[])
language sql
stable
security definer
set search_path = ''
as $$
  select min(d.day), array_agg(d.value_cents order by d.day),
         array_agg(d.cost_cents order by d.day),
         array_agg(d.value_cents - d.paid_cents order by d.day)
  from public.investment_days(
    my_investment_history.investment_id, public.chart_end(my_investment_history.today)
  ) d
  having count(*) > 0
$$;

revoke all on function public.my_investment_history(uuid, date) from public, anon;
grant execute on function public.my_investment_history(uuid, date) to authenticated;

-- The three totals of H1: `accounts` as my_accounts_total(), `investments`
-- and `net_worth` as my_investments_total(). An account excluded from the
-- total never counts; an archived account or investment counts until the day
-- before; a manual account deleted never, its movements are gone too. The
-- net worth starts when there are both, and has no row
-- without investments.
create function public.my_wealth_history(today date)
returns table (
  kind text,
  first_day date,
  cents bigint[],
  cost_cents bigint[],
  change_cents bigint[],
  estimated_until date
)
language sql
stable
security definer
set search_path = ''
as $$
  with last as materialized (
    select public.chart_end(my_wealth_history.today) as day
  ),
  account_day as materialized (
    select a.id, d.day, d.cents, d.estimated,
           (a.archived_at at time zone 'Europe/Rome')::date as archived_on,
           min(d.day) over (partition by a.id) as first_day,
           min(d.day) over () as start_day
    from public.accounts a
    cross join last l
    cross join lateral public.account_days(a.id, l.day) d
    where a.owner_member_id = (select public.current_member_id())
      and not a.excluded_from_total
      and a.deleted_at is null
  ),
  account_value as (
    select d.day, d.cents, d.estimated
    from account_day d
    where d.archived_on is null or d.day < d.archived_on
    union all
    -- An account whose history starts later had its first balance before.
    select g.day::date, d.cents, true
    from account_day d
    cross join lateral generate_series(
      d.start_day::timestamp, (d.first_day - 1)::timestamp, interval '1 day'
    ) as g (day)
    where d.day = d.first_day
      and (d.archived_on is null or g.day::date < d.archived_on)
  ),
  accounts as materialized (
    select g.day::date as day, coalesce(sum(v.cents), 0)::bigint as cents,
           coalesce(bool_or(v.estimated), false) as estimated
    from (select min(d.day) as day from account_day d) f
    cross join last l
    cross join lateral generate_series(f.day::timestamp, l.day::timestamp, interval '1 day') as g (day)
    left join account_value v on v.day = g.day::date
    group by g.day
  ),
  investment_day as materialized (
    select i.id, d.*,
           coalesce(d.day >= (i.archived_at at time zone 'Europe/Rome')::date, false) as archived
    from public.investments i
    cross join last l
    cross join lateral public.investment_days(i.id, l.day) d
    where i.owner_member_id = (select public.current_member_id())
  ),
  -- Archiving takes the value out as a sale at that value: not a loss.
  last_held as materialized (
    select distinct on (d.id) d.id, d.paid_cents, d.opened_cents, d.value_cents
    from investment_day d
    where not d.archived
    order by d.id, d.day desc
  ),
  investment_value as (
    select d.day,
           case when d.archived then 0 else d.value_cents end as value_cents,
           case when d.archived then 0 else d.cost_cents end as cost_cents,
           case when d.archived then k.paid_cents - k.value_cents else d.paid_cents end as paid_cents,
           case when d.archived then k.opened_cents - k.value_cents else d.opened_cents end
             as opened_cents
    from investment_day d
    left join last_held k on k.id = d.id
  ),
  investments as materialized (
    select v.day, sum(v.value_cents)::bigint as cents, sum(v.cost_cents)::bigint as cost_cents,
           coalesce(sum(v.paid_cents), 0)::bigint as paid_cents,
           coalesce(sum(v.opened_cents), 0)::bigint as opened_cents
    from investment_value v
    group by v.day
  )
  select 'accounts', min(a.day), array_agg(a.cents order by a.day), null::bigint[], null::bigint[],
         max(a.day) filter (where a.estimated)
  from accounts a
  having count(*) > 0
  union all
  select 'investments', min(i.day), array_agg(i.cents order by i.day),
         array_agg(i.cost_cents order by i.day),
         array_agg(i.cents - i.paid_cents order by i.day), null
  from investments i
  having count(*) > 0
  union all
  select 'net_worth', min(i.day), array_agg(coalesce(a.cents, 0) + i.cents order by i.day), null,
         array_agg(coalesce(a.cents, 0) + i.cents - i.opened_cents order by i.day),
         max(i.day) filter (where a.estimated)
  from investments i
  left join accounts a on a.day = i.day
  -- With every account out of the total, the investments alone.
  where i.day >= coalesce((select min(f.day) from accounts f), i.day)
  having count(*) > 0
$$;

revoke all on function public.my_wealth_history(date) from public, anon;
grant execute on function public.my_wealth_history(date) to authenticated;

-- A piggy bank of the caller (C4.1): the total at the end of each day, from
-- the first entry, only for its members. As my_piggy_banks(), without any
-- account.
create function public.my_piggy_bank_history(piggy_bank_id uuid, today date)
returns table (first_day date, cents bigint[])
language sql
stable
security definer
set search_path = ''
as $$
  with last as (
    select public.chart_end(my_piggy_bank_history.today) as day
  ),
  entry as (
    select least(e.entry_date, l.day) as day, sum(e.amount_cents) as cents
    from public.piggy_bank_entries e
    cross join last l
    where e.piggy_bank_id = my_piggy_bank_history.piggy_bank_id
      and e.deleted_at is null
      and exists (
        select 1
        from public.piggy_bank_members pm
        where pm.piggy_bank_id = e.piggy_bank_id
          and pm.member_id = (select public.current_member_id())
      )
    group by 1
  ),
  days as (
    select g.day::date as day,
           (sum(coalesce(e.cents, 0)) over (order by g.day))::bigint as cents
    from (select min(e.day) as day from entry e) f
    cross join last l
    cross join lateral generate_series(f.day::timestamp, l.day::timestamp, interval '1 day') as g (day)
    left join entry e on e.day = g.day::date
  )
  select min(d.day), array_agg(d.cents order by d.day)
  from days d
  having count(*) > 0
$$;

revoke all on function public.my_piggy_bank_history(uuid, date) from public, anon;
grant execute on function public.my_piggy_bank_history(uuid, date) to authenticated;
