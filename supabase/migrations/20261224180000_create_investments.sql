-- Investments (docs/spec/investimenti.md; docs/spec/schema.md, 11).
--
-- Entered by hand: funds, ETFs, shares, with a quantity and a price, only
-- in EUR. Each investment belongs to one member and only that member sees
-- it, as the balances of the accounts. The app reads the tables and writes
-- only with the functions below.
--
-- Integers only: amounts in cents, quantities in millionths of a share,
-- prices in millionths of a euro. The products are computed in numeric,
-- because in bigint they can overflow.
--
-- The foreign keys delete in cascade: these rows have no meaning without
-- the member, the household or the investment they belong to. So
-- delete_my_demo_account empties them with the household.
--
-- The tables of the savings plans (investment_plans, investment_plan_skips)
-- and the columns that link an operation to a movement have no function
-- yet: nothing writes them.

-- Support functions

-- An ISIN: two letters, nine letters or digits, a check digit (Luhn on the
-- digits, with A = 10 ... Z = 35).
create function public.is_valid_isin(isin text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select is_valid_isin.isin ~ '^[A-Z]{2}[A-Z0-9]{9}[0-9]$'
    and (
      select sum(
        case when n.position_from_right % 2 = 0
             then (n.digit * 2) / 10 + (n.digit * 2) % 10
             else n.digit end
      ) % 10 = 0
      from (
        select d.digit::int as digit,
               row_number() over (order by d.position desc) as position_from_right
        from (
          select string_agg(
            case when c.letter ~ '[0-9]' then c.letter else (ascii(c.letter) - 55)::text end,
            '' order by c.position
          ) as digits
          from string_to_table(is_valid_isin.isin, null) with ordinality as c (letter, position)
        ) e
        cross join lateral string_to_table(e.digits, null) with ordinality as d (digit, position)
      ) n
    )
$$;

revoke all on function public.is_valid_isin(text) from public, anon, authenticated;

-- A JSON integer between two limits; null for a missing or null value.
-- Anything else is a data exception, that the callers turn into their
-- invalid_… key.
create function public.jsonb_integer(value jsonb, minimum bigint, maximum bigint)
returns bigint
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_number numeric;
begin
  if coalesce(jsonb_typeof(value), 'null') = 'null' then
    return null;
  end if;
  if jsonb_typeof(value) <> 'number' then
    raise exception using errcode = 'invalid_parameter_value', message = 'not a number';
  end if;
  v_number := (value #>> '{}')::numeric;
  if v_number <> trunc(v_number) or v_number not between minimum and maximum then
    raise exception using errcode = 'invalid_parameter_value', message = 'number not valid';
  end if;
  return v_number::bigint;
end;
$$;

revoke all on function public.jsonb_integer(jsonb, bigint, bigint) from public, anon, authenticated;

-- A JSON day 'YYYY-MM-DD' (never 'infinity' or 'today'); null and errors
-- as jsonb_integer.
create function public.jsonb_day(value jsonb)
returns date
language plpgsql
immutable
set search_path = ''
as $$
begin
  if coalesce(jsonb_typeof(value), 'null') = 'null' then
    return null;
  end if;
  if jsonb_typeof(value) <> 'string' or (value #>> '{}') !~ '^(19|20)[0-9]{2}-[0-9]{2}-[0-9]{2}$' then
    raise exception using errcode = 'invalid_parameter_value', message = 'not a day';
  end if;
  return make_date(
    substr(value #>> '{}', 1, 4)::int,
    substr(value #>> '{}', 6, 2)::int,
    substr(value #>> '{}', 9, 2)::int
  );
end;
$$;

revoke all on function public.jsonb_day(jsonb) from public, anon, authenticated;

-- Tables

create table public.investments (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households (id) on delete cascade,
  owner_member_id uuid not null references public.members (id) on delete cascade,
  name text not null
    constraint investments_name_length
    check (char_length(btrim(name)) between 1 and 80),
  isin text
    constraint investments_isin_valid
    check (public.is_valid_isin(isin)),
  asset_class text not null default 'other'
    constraint investments_asset_class
    check (asset_class in ('equity', 'bond', 'balanced', 'money_market', 'other')),
  archived_at timestamptz,
  version int not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table public.investments is
  'Investments of a member, entered by hand; only the owner sees them.';

create index investments_household_id on public.investments (household_id);
create index investments_owner_member_id on public.investments (owner_member_id);

-- One investment per ISIN for each owner, archived ones included: an
-- archived one is restored, not entered again.
create unique index investments_owner_isin
  on public.investments (owner_member_id, isin)
  where isin is not null;

create table public.investment_plans (
  id uuid primary key default gen_random_uuid(),
  investment_id uuid not null references public.investments (id) on delete cascade,
  account_id uuid not null references public.accounts (id) on delete cascade,
  amount_cents bigint not null
    constraint investment_plans_amount check (amount_cents > 0),
  fees_cents bigint not null default 0,
  every_months smallint not null
    constraint investment_plans_every_months check (every_months in (1, 2, 3, 6, 12)),
  day_of_month smallint not null
    constraint investment_plans_day_of_month check (day_of_month between 1 and 31),
  start_date date not null,
  end_date date,
  auto_link boolean not null default true,
  suspended_at timestamptz,
  closed_at timestamptz,
  version int not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint investment_plans_fees check (fees_cents between 0 and amount_cents),
  constraint investment_plans_dates check (end_date >= start_date)
);

comment on table public.investment_plans is
  'Savings plans of an investment: the app recognises the payments, it never makes them.';
comment on column public.investment_plans.closed_at is
  'Set when the plan is removed or replaced: a new amount or period opens a new plan.';

create index investment_plans_account_id on public.investment_plans (account_id);
create unique index investment_plans_one_open
  on public.investment_plans (investment_id)
  where closed_at is null;
create index investment_plans_investment_id on public.investment_plans (investment_id);

create table public.investment_operations (
  id uuid primary key default gen_random_uuid(),
  investment_id uuid not null references public.investments (id) on delete cascade,
  kind text not null
    constraint investment_operations_kind
    check (kind in ('opening', 'buy', 'sell', 'income')),
  operation_date date not null,
  quantity bigint
    constraint investment_operations_quantity check (quantity > 0),
  amount_cents bigint not null
    constraint investment_operations_amount check (amount_cents >= 0),
  fees_cents bigint not null default 0,
  line_id uuid unique references public.transaction_lines (id) on delete set null,
  plan_id uuid references public.investment_plans (id) on delete set null,
  link_origin text
    constraint investment_operations_link_origin check (link_origin in ('manual', 'auto')),
  deleted_at timestamptz,
  version int not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint investment_operations_shape check (
    case kind
      when 'opening' then quantity is not null and fees_cents = 0
      -- Without quantity: a payment whose shares are still to be entered.
      when 'buy' then amount_cents > 0 and fees_cents between 0 and amount_cents
      when 'sell' then quantity is not null and fees_cents = 0
      else quantity is null and amount_cents > 0 and fees_cents = 0
    end
  )
);

comment on table public.investment_operations is
  'Opening position, purchases, sales and income of an investment; deleted_at for a logical delete.';
comment on column public.investment_operations.quantity is
  'Millionths of a share; null on a purchase = shares still to be entered.';
comment on column public.investment_operations.amount_cents is
  'Opening: total cost; purchase: total paid, fees included; sale and income: net received.';

create index investment_operations_investment_id
  on public.investment_operations (investment_id, operation_date);
create index investment_operations_plan_id on public.investment_operations (plan_id);
create unique index investment_operations_one_opening
  on public.investment_operations (investment_id)
  where kind = 'opening' and deleted_at is null;

create table public.investment_prices (
  investment_id uuid not null references public.investments (id) on delete cascade,
  price_date date not null,
  price bigint not null
    constraint investment_prices_price check (price > 0),
  source text not null default 'manual'
    constraint investment_prices_source check (source in ('manual', 'auto')),
  confirmed_at timestamptz default now(),
  version int not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (investment_id, price_date),
  constraint investment_prices_manual_confirmed
    check (source = 'auto' or confirmed_at is not null)
);

comment on table public.investment_prices is
  'Prices of an investment, one per day, in millionths of a euro.';
comment on column public.investment_prices.confirmed_at is
  'Null: an automatic price too far from the last one, waiting for the owner; not used.';

create table public.investment_plan_skips (
  plan_id uuid not null references public.investment_plans (id) on delete cascade,
  due_date date not null,
  line_id uuid references public.transaction_lines (id) on delete set null,
  created_at timestamptz not null default now(),
  primary key (plan_id, due_date)
);

comment on table public.investment_plan_skips is
  'Payments of a plan skipped by the owner, or unlinked: never linked again.';

create index investment_plan_skips_line_id on public.investment_plan_skips (line_id);

create trigger investments_touch_row
  before update on public.investments
  for each row execute function public.touch_row();
create trigger investment_plans_touch_row
  before update on public.investment_plans
  for each row execute function public.touch_row();
create trigger investment_operations_touch_row
  before update on public.investment_operations
  for each row execute function public.touch_row();
create trigger investment_prices_touch_row
  before update on public.investment_prices
  for each row execute function public.touch_row();

-- Access: the owner reads, nobody writes from the app.

create function public.is_investment_owner(investment_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.investments i
    where i.id = is_investment_owner.investment_id
      and i.owner_member_id = (select public.current_member_id())
  )
$$;

revoke all on function public.is_investment_owner(uuid) from public, anon;
grant execute on function public.is_investment_owner(uuid) to authenticated;

alter table public.investments enable row level security;
alter table public.investment_operations enable row level security;
alter table public.investment_prices enable row level security;
alter table public.investment_plans enable row level security;
alter table public.investment_plan_skips enable row level security;

revoke all on table public.investments, public.investment_operations, public.investment_prices,
  public.investment_plans, public.investment_plan_skips from anon, authenticated;
grant select on table public.investments, public.investment_operations, public.investment_prices,
  public.investment_plans, public.investment_plan_skips to authenticated;

create policy investments_select_owner on public.investments
  for select to authenticated
  using (owner_member_id = (select public.current_member_id()));

create policy investment_operations_select_owner on public.investment_operations
  for select to authenticated
  using (public.is_investment_owner(investment_id));

create policy investment_prices_select_owner on public.investment_prices
  for select to authenticated
  using (public.is_investment_owner(investment_id));

create policy investment_plans_select_owner on public.investment_plans
  for select to authenticated
  using (public.is_investment_owner(investment_id));

create policy investment_plan_skips_select_owner on public.investment_plan_skips
  for select to authenticated
  using (
    exists (
      select 1
      from public.investment_plans p
      where p.id = plan_id
        and public.is_investment_owner(p.investment_id)
    )
  );

-- Calculations

-- part / whole x scale, rounded; null if the whole is zero or the result is
-- too large for a bigint: an absurd entry (a cost of one cent) never blocks
-- the reading of the other investments.
create function public.scaled_ratio(part numeric, whole numeric, scale numeric)
returns bigint
language sql
immutable
set search_path = ''
as $$
  select case when abs(r.ratio) <= 9223372036854775807 then r.ratio::bigint end
  from (select round(part * scale / nullif(whole, 0)) as ratio) r
$$;

revoke all on function public.scaled_ratio(numeric, numeric, numeric) from public, anon;
grant execute on function public.scaled_ratio(numeric, numeric, numeric) to authenticated;

-- The position of an investment after its operations up to a day (null:
-- all of them), in order of date. Average cost: a sale takes away the cost
-- in proportion to the shares sold, and all of it with the last share.
--   quantity       shares held, in millionths
--   cost_cents     cost of the shares held, without the payments below
--   pending_cents  payments whose shares are still to be entered
--   realized_cents received from the sales minus the cost they took away
-- Raises not_enough_quantity if a sale exceeds the shares held that day.
-- Security invoker: another member gets zeros.
create function public.investment_position(investment_id uuid, until date default null)
returns table (
  quantity bigint,
  cost_cents bigint,
  pending_cents bigint,
  realized_cents bigint
)
language plpgsql
stable
set search_path = ''
as $$
#variable_conflict use_variable
declare
  v_operation record;
  v_cost bigint;
begin
  quantity := 0;
  cost_cents := 0;
  pending_cents := 0;
  realized_cents := 0;
  for v_operation in
    select o.kind, o.quantity, o.amount_cents
    from public.investment_operations o
    where o.investment_id = investment_position.investment_id
      and o.deleted_at is null
      and o.kind <> 'income'
      and (investment_position.until is null or o.operation_date <= investment_position.until)
    order by o.operation_date,
             array_position(array['opening', 'buy', 'sell'], o.kind),
             o.created_at, o.id
  loop
    if v_operation.kind = 'sell' then
      if v_operation.quantity > quantity then
        raise exception 'not_enough_quantity';
      end if;
      -- With every share sold the ratio is 1: no cents are left behind.
      v_cost := round(cost_cents::numeric * v_operation.quantity / quantity);
      quantity := quantity - v_operation.quantity;
      cost_cents := cost_cents - v_cost;
      realized_cents := realized_cents + v_operation.amount_cents - v_cost;
    elsif v_operation.quantity is null then
      pending_cents := pending_cents + v_operation.amount_cents;
    else
      quantity := quantity + v_operation.quantity;
      cost_cents := cost_cents + v_operation.amount_cents;
    end if;
  end loop;
  return next;
end;
$$;

revoke all on function public.investment_position(uuid, date) from public, anon;
grant execute on function public.investment_position(uuid, date) to authenticated;

-- After every change the whole history must still hold: no sale beyond the
-- shares held on its day, nothing before the opening position.
create function public.check_investment_history()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if exists (
    select 1
    from public.investment_operations f
    join public.investment_operations o on o.investment_id = f.investment_id
    where f.investment_id = new.investment_id
      and f.kind = 'opening'
      and f.deleted_at is null
      and o.deleted_at is null
      and o.operation_date < f.operation_date
  ) then
    raise exception 'operation_before_opening';
  end if;
  perform public.investment_position(new.investment_id);
  return null;
end;
$$;

revoke all on function public.check_investment_history() from public, anon, authenticated;

create trigger investment_operations_check_history
  after insert or update of kind, operation_date, quantity, amount_cents, deleted_at
  on public.investment_operations
  for each row execute function public.check_investment_history();

-- The caller's investments, archived ones included, with their numbers on
-- the day `today` (the day of the device: it decides the year).
--   cost_cents     cost of what is held, pending payments included
--   average_price  cost of one share, millionths of a euro, without them
--   value_cents    shares x last price + pending payments; the cost when
--                  there is no price
--   gain_cents     value - cost; gain_bp on the cost, in basis points
--   year_gain_cents  value - value on 31 December - purchases of the year
--                  + sales of the year; year_gain_bp on the value on 31
--                  December + the purchases. Null: no price up to 31
--                  December for the shares held then. An opening position
--                  dated in the year counts as held on 31 December.
--   weight_bp      share of accounts + investments; null if archived or if
--                  the whole is not positive
-- Income is not part of the gains. -- Security invoker.
create function public.my_investments(today date default current_date)
returns table (
  investment_id uuid,
  quantity bigint,
  average_price bigint,
  cost_cents bigint,
  pending_cents bigint,
  price bigint,
  price_date date,
  price_source text,
  value_cents bigint,
  gain_cents bigint,
  gain_bp bigint,
  year_gain_cents bigint,
  year_gain_bp bigint,
  realized_cents bigint,
  weight_bp bigint
)
language sql
stable
security invoker
set search_path = ''
as $$
  with numbers as (
    select i.id, i.archived_at, p.quantity, p.cost_cents as shares_cost, p.pending_cents,
           p.cost_cents + p.pending_cents as cost, p.realized_cents,
           l.price, l.price_date, l.source,
           p.pending_cents + case
             when p.quantity = 0 then 0
             when l.price is null then p.cost_cents
             else round(p.quantity::numeric * l.price / 10000000000)
           end as value,
           case
             when b.quantity = 0 then y.pending_cents
             else y.pending_cents + round(b.quantity::numeric * d.price / 10000000000)
           end as base,
           f.bought, f.sold
    from public.investments i
    cross join lateral (
      select make_date(extract(year from my_investments.today)::int, 1, 1) as first_day
    ) t
    cross join lateral public.investment_position(i.id) p
    cross join lateral public.investment_position(i.id, t.first_day - 1) y
    -- Purchases and sales of the year, opening position dated in the year.
    cross join lateral (
      select coalesce(sum(o.amount_cents) filter (where o.kind = 'buy'), 0) as bought,
             coalesce(sum(o.amount_cents) filter (where o.kind = 'sell'), 0) as sold,
             coalesce(sum(o.quantity) filter (where o.kind = 'opening'), 0) as opened
      from public.investment_operations o
      where o.investment_id = i.id
        and o.deleted_at is null
        and o.operation_date >= t.first_day
    ) f
    cross join lateral (select y.quantity + f.opened as quantity) b
    left join lateral (
      select r.price, r.price_date, r.source
      from public.investment_prices r
      where r.investment_id = i.id and r.confirmed_at is not null
      order by r.price_date desc
      limit 1
    ) l on true
    left join lateral (
      select r.price
      from public.investment_prices r
      where r.investment_id = i.id and r.confirmed_at is not null
        and r.price_date < t.first_day
      order by r.price_date desc
      limit 1
    ) d on true
    where i.owner_member_id = (select public.current_member_id())
  ),
  worth as (
    select public.my_accounts_total() + coalesce(sum(n.value), 0) as total
    from numbers n
    where n.archived_at is null
  )
  select n.id,
         n.quantity,
         public.scaled_ratio(n.shares_cost, n.quantity, 10000000000),
         n.cost,
         n.pending_cents,
         n.price,
         n.price_date,
         n.source,
         n.value::bigint,
         (n.value - n.cost)::bigint,
         public.scaled_ratio(n.value - n.cost, n.cost, 10000),
         (n.value - n.base - n.bought + n.sold)::bigint,
         public.scaled_ratio(n.value - n.base - n.bought + n.sold, n.base + n.bought, 10000),
         n.realized_cents,
         case when n.archived_at is null and w.total > 0
              then public.scaled_ratio(n.value, w.total, 10000) end
  from numbers n
  cross join worth w
$$;

revoke all on function public.my_investments(date) from public, anon;
grant execute on function public.my_investments(date) to authenticated;

-- One row: the caller's investments not archived, together, and with the
-- total of the accounts (my_accounts_total, that does not change).
create function public.my_investments_total()
returns table (
  value_cents bigint,
  cost_cents bigint,
  gain_cents bigint,
  gain_bp bigint,
  net_worth_cents bigint
)
language sql
stable
security invoker
set search_path = ''
as $$
  select s.value, s.cost, s.value - s.cost,
         public.scaled_ratio(s.value - s.cost, s.cost, 10000),
         public.my_accounts_total() + s.value
  from (
    select coalesce(sum(m.value_cents), 0)::bigint as value,
           coalesce(sum(m.cost_cents), 0)::bigint as cost
    from public.my_investments() m
    join public.investments i on i.id = m.investment_id
    where i.archived_at is null
  ) s
$$;

revoke all on function public.my_investments_total() from public, anon;
grant execute on function public.my_investments_total() to authenticated;

-- Writing. Security definer, because the app has no write permission: every
-- function checks the owner itself. All return {status, error, version}:
-- ok, unchanged, conflict (with the current version) or error with a key.
-- The investment is locked while its operations change.

-- H8 and "Modifica". investment = {
--   id: uuid generated on the device, version: null for a new one,
--   name, isin (null or text), asset_class, archived: boolean,
--   only for a new one: opening = {id, operation_date, quantity,
--     amount_cents} or null, prices = [{price_date, price}]
-- }. A new one saved twice: unchanged. Errors: not_found,
-- member_not_eligible, isin_not_valid, isin_taken, operation_in_future,
-- price_in_future. Raised: invalid_investment.
create function public.save_investment(investment jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
  v_version bigint;
  v_name text;
  v_isin text;
  v_class text;
  v_archived boolean;
  v_opening jsonb;
  v_opening_id uuid;
  v_opening_date date;
  v_opening_quantity bigint;
  v_opening_amount bigint;
  v_prices jsonb;
  v_member public.members%rowtype;
  v_row public.investments%rowtype;
  v_status text := 'error';
  v_error text;
begin
  begin
    if jsonb_typeof(investment) is distinct from 'object'
      or exists (
        select 1 from jsonb_object_keys(investment) as k (key)
        where k.key not in (
          'id', 'version', 'name', 'isin', 'asset_class', 'archived', 'opening', 'prices'
        )
      )
      or jsonb_typeof(investment -> 'id') is distinct from 'string'
      or jsonb_typeof(investment -> 'name') is distinct from 'string'
      or coalesce(jsonb_typeof(investment -> 'isin'), 'null') not in ('string', 'null')
      or jsonb_typeof(investment -> 'asset_class') is distinct from 'string'
      or jsonb_typeof(investment -> 'archived') is distinct from 'boolean'
      or coalesce(jsonb_typeof(investment -> 'opening'), 'null') not in ('object', 'null')
      or coalesce(jsonb_typeof(investment -> 'prices'), 'null') not in ('array', 'null')
    then
      raise exception 'invalid_investment';
    end if;

    v_id := (investment ->> 'id')::uuid;
    v_version := public.jsonb_integer(investment -> 'version', 1, 2147483647);
    v_name := btrim(investment ->> 'name');
    v_isin := nullif(upper(btrim(investment ->> 'isin')), '');
    v_class := investment ->> 'asset_class';
    v_archived := (investment ->> 'archived')::boolean;
    v_opening := nullif(investment -> 'opening', 'null'::jsonb);
    v_prices := coalesce(nullif(investment -> 'prices', 'null'::jsonb), '[]'::jsonb);

    if char_length(v_name) not between 1 and 80
      or v_class not in ('equity', 'bond', 'balanced', 'money_market', 'other')
      or (v_version is null and v_archived)
      or (v_version is not null and (v_opening is not null or v_prices <> '[]'::jsonb))
    then
      raise exception 'invalid_investment';
    end if;

    if v_opening is not null then
      if exists (
          select 1 from jsonb_object_keys(v_opening) as k (key)
          where k.key not in ('id', 'operation_date', 'quantity', 'amount_cents')
        )
        or jsonb_typeof(v_opening -> 'id') is distinct from 'string'
      then
        raise exception 'invalid_investment';
      end if;
      v_opening_id := (v_opening ->> 'id')::uuid;
      v_opening_date := public.jsonb_day(v_opening -> 'operation_date');
      v_opening_quantity := public.jsonb_integer(v_opening -> 'quantity', 1, 100000000000000);
      v_opening_amount := public.jsonb_integer(v_opening -> 'amount_cents', 0, 100000000000);
      if v_opening_date is null or v_opening_quantity is null or v_opening_amount is null then
        raise exception 'invalid_investment';
      end if;
    end if;

    if exists (
        select 1 from jsonb_array_elements(v_prices) as p (item)
        where case when jsonb_typeof(p.item) <> 'object' then true
              else p.item - array['price_date', 'price'] <> '{}'::jsonb
                or public.jsonb_day(p.item -> 'price_date') is null
                or public.jsonb_integer(p.item -> 'price', 1, 10000000000000) is null
              end
      )
      or (select count(*) <> count(distinct p.item ->> 'price_date')
          from jsonb_array_elements(v_prices) as p (item))
    then
      raise exception 'invalid_investment';
    end if;
  exception
    when data_exception or raise_exception then
      raise exception 'invalid_investment';
  end;

  <<op>>
  begin
    -- Locked: two new investments with the same ISIN come one at a time.
    select m.* into v_member
    from public.members m
    where m.id = (select public.current_member_id())
    for no key update;
    if v_member.id is null then
      v_error := 'member_not_eligible';
      exit op;
    end if;

    select i.* into v_row from public.investments i where i.id = v_id for update;
    if v_row.id is not null and v_row.owner_member_id <> v_member.id
      or v_row.id is null and v_version is not null
    then
      v_row := null;
      v_error := 'not_found';
      exit op;
    end if;
    if v_row.id is not null and v_version is null then
      v_status := 'unchanged';
      exit op;
    end if;
    if v_row.version <> v_version then
      v_status := 'conflict';
      exit op;
    end if;

    if not public.is_valid_isin(v_isin) then
      v_error := 'isin_not_valid';
      exit op;
    end if;
    if exists (
      select 1 from public.investments i
      where i.owner_member_id = v_member.id and i.isin = v_isin and i.id <> v_id
    ) then
      v_error := 'isin_taken';
      exit op;
    end if;

    if v_row.id is not null then
      if (v_row.name, v_row.asset_class, v_row.archived_at is not null) = (v_name, v_class, v_archived)
        and v_row.isin is not distinct from v_isin
      then
        v_status := 'unchanged';
        exit op;
      end if;
      update public.investments i
      set name = v_name,
          isin = v_isin,
          asset_class = v_class,
          archived_at = case when v_archived then coalesce(i.archived_at, now()) end
      where i.id = v_id
      returning i.* into v_row;
      v_status := 'ok';
      exit op;
    end if;

    if v_opening_date > current_date + 1 then
      v_error := 'operation_in_future';
      exit op;
    end if;
    if exists (
      select 1 from jsonb_array_elements(v_prices) as p (item)
      where public.jsonb_day(p.item -> 'price_date') > current_date + 1
    ) then
      v_error := 'price_in_future';
      exit op;
    end if;

    -- The id of the opening position is new too.
    if exists (select 1 from public.investment_operations o where o.id = v_opening_id) then
      raise exception 'invalid_investment';
    end if;

    insert into public.investments (id, household_id, owner_member_id, name, isin, asset_class)
    values (v_id, v_member.household_id, v_member.id, v_name, v_isin, v_class)
    returning * into v_row;
    if v_opening is not null then
      insert into public.investment_operations (
        id, investment_id, kind, operation_date, quantity, amount_cents
      )
      values (v_opening_id, v_id, 'opening', v_opening_date, v_opening_quantity, v_opening_amount);
    end if;
    insert into public.investment_prices (investment_id, price_date, price)
    select v_id, public.jsonb_day(p.item -> 'price_date'), (p.item ->> 'price')::numeric::bigint
    from jsonb_array_elements(v_prices) as p (item);
    v_status := 'ok';
  end;

  return jsonb_build_object('status', v_status, 'error', v_error, 'version', v_row.version);
end;
$$;

revoke all on function public.save_investment(jsonb) from public, anon;
grant execute on function public.save_investment(jsonb) to authenticated;

-- The sheets "Acquisto", "Vendita", "Cedola" and the opening position.
-- operation = {
--   id: uuid generated on the device, version: null for a new one,
--   investment_id, kind: opening | buy | sell | income (these two never
--     change), operation_date, amount_cents, fees_cents (only buy),
--   quantity: null for income, and for a buy with the shares to enter,
--   price: null or the price of that day; saved unless the day
--     already has one by hand
-- }. A new one saved twice: unchanged. Errors: not_found,
-- operation_in_future, opening_exists, operation_before_opening,
-- not_enough_quantity. Raised: invalid_operation.
create function public.save_investment_operation(operation jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
  v_version bigint;
  v_investment_id uuid;
  v_kind text;
  v_date date;
  v_quantity bigint;
  v_amount bigint;
  v_fees bigint;
  v_price bigint;
  v_row public.investment_operations%rowtype;
  v_status text := 'error';
  v_error text;
begin
  begin
    if jsonb_typeof(operation) is distinct from 'object'
      or exists (
        select 1 from jsonb_object_keys(operation) as k (key)
        where k.key not in (
          'id', 'version', 'investment_id', 'kind', 'operation_date', 'quantity',
          'amount_cents', 'fees_cents', 'price'
        )
      )
      or jsonb_typeof(operation -> 'id') is distinct from 'string'
      or jsonb_typeof(operation -> 'investment_id') is distinct from 'string'
      or jsonb_typeof(operation -> 'kind') is distinct from 'string'
    then
      raise exception 'invalid_operation';
    end if;

    v_id := (operation ->> 'id')::uuid;
    v_version := public.jsonb_integer(operation -> 'version', 1, 2147483647);
    v_investment_id := (operation ->> 'investment_id')::uuid;
    v_kind := operation ->> 'kind';
    v_date := public.jsonb_day(operation -> 'operation_date');
    v_quantity := public.jsonb_integer(operation -> 'quantity', 1, 100000000000000);
    v_amount := public.jsonb_integer(operation -> 'amount_cents', 0, 100000000000);
    v_fees := coalesce(public.jsonb_integer(operation -> 'fees_cents', 0, 100000000000), 0);
    v_price := public.jsonb_integer(operation -> 'price', 1, 10000000000000);

    if v_date is null
      or v_amount is null
      or v_kind not in ('opening', 'buy', 'sell', 'income')
      or (v_kind in ('opening', 'sell') and v_quantity is null)
      or (v_kind in ('buy', 'income') and v_amount = 0)
      or (v_kind = 'income' and (v_quantity is not null or v_price is not null))
      or (v_kind <> 'buy' and v_fees <> 0)
      or v_fees > v_amount
    then
      raise exception 'invalid_operation';
    end if;
  exception
    when data_exception or raise_exception then
      raise exception 'invalid_operation';
  end;

  <<op>>
  begin
    if not public.is_investment_owner(v_investment_id) then
      v_error := 'not_found';
      exit op;
    end if;
    perform 1 from public.investments i where i.id = v_investment_id for update;

    select o.* into v_row from public.investment_operations o where o.id = v_id;
    if v_row.id is null and v_version is not null
      or v_row.investment_id <> v_investment_id
      or v_row.kind <> v_kind
      or v_row.deleted_at is not null and v_version is not null
    then
      v_row := null;
      v_error := 'not_found';
      exit op;
    end if;
    if v_row.id is not null and v_version is null then
      v_status := 'unchanged';
      exit op;
    end if;
    if v_row.version <> v_version then
      v_status := 'conflict';
      exit op;
    end if;

    if v_date > current_date + 1 then
      v_error := 'operation_in_future';
      exit op;
    end if;
    if v_row.id is null and v_kind = 'opening' and exists (
      select 1 from public.investment_operations o
      where o.investment_id = v_investment_id and o.kind = 'opening' and o.deleted_at is null
    ) then
      v_error := 'opening_exists';
      exit op;
    end if;

    -- The trigger on the history raises its keys: nothing is written then.
    begin
      if v_row.id is null then
        insert into public.investment_operations (
          id, investment_id, kind, operation_date, quantity, amount_cents, fees_cents
        )
        values (v_id, v_investment_id, v_kind, v_date, v_quantity, v_amount, v_fees)
        returning * into v_row;
        v_status := 'ok';
      elsif (v_row.operation_date, v_row.amount_cents, v_row.fees_cents) = (v_date, v_amount, v_fees)
        and v_row.quantity is not distinct from v_quantity
      then
        v_status := 'unchanged';
      else
        update public.investment_operations o
        set operation_date = v_date,
            quantity = v_quantity,
            amount_cents = v_amount,
            fees_cents = v_fees
        where o.id = v_id
        returning o.* into v_row;
        v_status := 'ok';
      end if;
    exception
      when raise_exception then
        if sqlerrm not in ('not_enough_quantity', 'operation_before_opening') then
          raise;
        end if;
        v_error := sqlerrm;
        exit op;
    end;

    if v_price is not null then
      insert into public.investment_prices as r (investment_id, price_date, price)
      values (v_investment_id, v_date, v_price)
      on conflict (investment_id, price_date) do update
        set price = excluded.price, source = 'manual', confirmed_at = now()
        where r.source = 'auto';
      if found then
        v_status := 'ok';
      end if;
    end if;
  end;

  return jsonb_build_object('status', v_status, 'error', v_error, 'version', v_row.version);
end;
$$;

revoke all on function public.save_investment_operation(jsonb) from public, anon;
grant execute on function public.save_investment_operation(jsonb) to authenticated;

-- Deletes an operation (deleted_at). Already deleted: unchanged. Errors:
-- not_found, not_enough_quantity (a later sale needs those shares).
create function public.delete_investment_operation(operation_id uuid, version int)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row public.investment_operations%rowtype;
  v_status text := 'error';
  v_error text;
begin
  <<op>>
  begin
    select o.* into v_row
    from public.investment_operations o
    where o.id = delete_investment_operation.operation_id
      and public.is_investment_owner(o.investment_id);
    if v_row.id is null then
      v_error := 'not_found';
      exit op;
    end if;
    perform 1 from public.investments i where i.id = v_row.investment_id for update;
    -- Read again under the lock.
    select o.* into v_row from public.investment_operations o where o.id = v_row.id;
    if v_row.deleted_at is not null then
      v_status := 'unchanged';
      exit op;
    end if;
    if v_row.version is distinct from delete_investment_operation.version then
      v_status := 'conflict';
      exit op;
    end if;

    begin
      update public.investment_operations o
      set deleted_at = now()
      where o.id = v_row.id
      returning o.* into v_row;
      v_status := 'ok';
    exception
      when raise_exception then
        if sqlerrm <> 'not_enough_quantity' then
          raise;
        end if;
        v_error := sqlerrm;
    end;
  end;

  return jsonb_build_object('status', v_status, 'error', v_error, 'version', v_row.version);
end;
$$;

revoke all on function public.delete_investment_operation(uuid, int) from public, anon;
grant execute on function public.delete_investment_operation(uuid, int) to authenticated;

-- "Aggiorna i prezzi", "Storico dei prezzi" and the price of 31 December.
-- prices = [{investment_id, price_date, price}], from 1 to 200, one per
-- investment and day; price null deletes the price of that day. A price by
-- hand replaces the one of the same day, automatic too. All or nothing;
-- version is always null. Errors: not_found, price_in_future. Raised:
-- invalid_prices.
create function public.save_investment_prices(prices jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ids uuid[];
  v_dates date[];
  v_prices bigint[];
  v_changed int;
  v_deleted int;
  v_status text := 'error';
  v_error text;
begin
  begin
    if jsonb_typeof(prices) is distinct from 'array'
      or jsonb_array_length(prices) not between 1 and 200
      or exists (
        select 1 from jsonb_array_elements(prices) as p (item)
        where case when jsonb_typeof(p.item) <> 'object' then true
              else p.item - array['investment_id', 'price_date', 'price'] <> '{}'::jsonb
                or not p.item ? 'price'
                or jsonb_typeof(p.item -> 'investment_id') is distinct from 'string'
              end
      )
    then
      raise exception 'invalid_prices';
    end if;
    select array_agg((p.item ->> 'investment_id')::uuid order by p.position),
           array_agg(public.jsonb_day(p.item -> 'price_date') order by p.position),
           array_agg(public.jsonb_integer(p.item -> 'price', 1, 10000000000000) order by p.position)
    into v_ids, v_dates, v_prices
    from jsonb_array_elements(prices) with ordinality as p (item, position);
    if array_position(v_dates, null) is not null
      or (select count(*) <> count(distinct (u.id, u.day)) from unnest(v_ids, v_dates) as u (id, day))
    then
      raise exception 'invalid_prices';
    end if;
  exception
    when data_exception or raise_exception then
      raise exception 'invalid_prices';
  end;

  <<op>>
  begin
    if exists (select 1 from unnest(v_ids) as u (id) where not public.is_investment_owner(u.id)) then
      v_error := 'not_found';
      exit op;
    end if;
    if exists (select 1 from unnest(v_dates) as u (day) where u.day > current_date + 1) then
      v_error := 'price_in_future';
      exit op;
    end if;
    -- Always in the same order: two calls never wait for each other.
    perform 1 from public.investments i where i.id = any (v_ids) order by i.id for update;

    delete from public.investment_prices r
    using unnest(v_ids, v_dates, v_prices) as u (id, day, price)
    where r.investment_id = u.id and r.price_date = u.day and u.price is null;
    get diagnostics v_deleted = row_count;

    insert into public.investment_prices as r (investment_id, price_date, price)
    select u.id, u.day, u.price
    from unnest(v_ids, v_dates, v_prices) as u (id, day, price)
    where u.price is not null
    on conflict (investment_id, price_date) do update
      set price = excluded.price, source = 'manual', confirmed_at = now()
      where r.price <> excluded.price or r.source <> 'manual';
    get diagnostics v_changed = row_count;

    v_status := case when v_changed + v_deleted > 0 then 'ok' else 'unchanged' end;
  end;

  return jsonb_build_object('status', v_status, 'error', v_error, 'version', null);
end;
$$;

revoke all on function public.save_investment_prices(jsonb) from public, anon;
grant execute on function public.save_investment_prices(jsonb) to authenticated;
