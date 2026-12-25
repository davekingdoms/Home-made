-- Investments and movements, savings plans (docs/spec/investimenti.md, 4
-- and 5; docs/spec/schema.md, 11).
--
-- A purchase, a sale or an income can be linked to the line of a movement
-- of the same owner: same amount, EUR. The line of a purchase or a sale is
-- a saving, the one of an income is an income. The app proposes the link
-- and the owner makes it; only the payments of a savings plan are linked
-- by the server, after a sync, and can always be unlinked.
--
-- Locks: first the one of the automatic matches of the member, then the
-- investment, then the line.

-- Columns

alter table public.investment_operations
  add column plan_due_date date,
  add column link_dismissed_at timestamptz,
  add column refused_line_id uuid references public.transaction_lines (id) on delete set null,
  add constraint investment_operations_plan_due_date
    check (plan_id is null or (kind = 'buy' and plan_due_date is not null));

comment on column public.investment_operations.plan_due_date is
  'The payment of the plan this purchase is; the day it was due, not the day it was made.';
comment on column public.investment_operations.link_dismissed_at is
  'The owner unlinked the movement or refused it: the app proposes no other.';

comment on column public.investment_operations.refused_line_id is
  'On a purchase linked by the server and undone: the movement no automatic match takes again.';

create index investment_operations_refused_line_id on public.investment_operations (refused_line_id);

-- A skipped payment has no movement: the refused ones are above.
alter table public.investment_plan_skips drop column line_id;
comment on table public.investment_plan_skips is
  'Payments of a plan skipped by the owner: nothing is asked for them.';

-- One purchase for each payment of a plan.
create unique index investment_operations_plan_payment
  on public.investment_operations (plan_id, plan_due_date)
  where plan_id is not null and deleted_at is null;

alter table public.investment_plans
  add column replaced_by_id uuid references public.investment_plans (id) on delete set null;

comment on column public.investment_plans.replaced_by_id is
  'The plan opened by a new amount or period: this one keeps its payments up to end_date. Null with closed_at: removed.';

create index investment_plans_replaced_by_id on public.investment_plans (replaced_by_id);

-- Lines

-- In a transfer, a settlement, an open advance, a refund, or an operation
-- of an investment: to change it, first the link is undone.
create or replace function public.is_line_linked(line_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select l.transfer_id is not null
      or l.settlement_id is not null
      or exists (
        select 1 from public.advances a where a.line_id = l.id and a.written_off_at is null
      )
      or exists (select 1 from public.advance_repayments r where r.line_id = l.id)
      or exists (
        select 1 from public.investment_operations o
        where o.line_id = l.id and o.deleted_at is null
      )
    from public.transaction_lines l
    where l.id = is_line_linked.line_id
      and public.can_edit_line(l.id)
  ), false)
$$;

-- As before, and not on the line of an investment.
create or replace function public.set_line_shares(line_id uuid, shares jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_line public.transaction_lines%rowtype;
begin
  select l.* into v_line
  from public.transaction_lines l
  where l.id = set_line_shares.line_id
  for update;

  if v_line.id is null or not public.can_edit_line(v_line.id) then
    raise exception 'the line cannot be changed' using errcode = 'insufficient_privilege';
  end if;

  -- A refund has the shares of its advance: with refunds neither changes.
  -- Nor does the line of an investment.
  if exists (
    select 1
    from public.advance_repayments r
    join public.advances a on a.id = r.advance_id
    where v_line.id in (r.line_id, a.line_id)
  ) or exists (
    select 1 from public.investment_operations o
    where o.line_id = v_line.id and o.deleted_at is null
  ) then
    raise exception 'line_linked';
  end if;

  if set_line_shares.shares is null
    or jsonb_typeof(set_line_shares.shares) <> 'array'
    or jsonb_array_length(set_line_shares.shares) = 0
  then
    raise exception 'no_members';
  end if;

  -- Left the household, or starting after the date of the line.
  if exists (
    select 1
    from jsonb_array_elements(set_line_shares.shares) as e
    left join public.members m on m.id = (e ->> 'member_id')::uuid
    where m.id is null
      or m.household_id <> v_line.household_id
      or m.left_at is not null
      or m.start_date > v_line.movement_date
  ) then
    raise exception 'member_not_eligible';
  end if;

  if exists (
    select 1
    from jsonb_array_elements(set_line_shares.shares) as e
    where coalesce((e ->> 'weight')::numeric, 0) <= 0
  ) then
    raise exception 'a weight is greater than zero' using errcode = 'check_violation';
  end if;

  delete from public.line_shares s where s.line_id = v_line.id;

  insert into public.line_shares (line_id, member_id, household_id, weight, amount_cents)
  select v_line.id, c.member_id, v_line.household_id, (e ->> 'weight')::numeric, c.amount_cents
  from jsonb_array_elements(set_line_shares.shares) as e
  join public.split_cents(v_line.amount_cents, set_line_shares.shares, v_line.paid_by_member_id) c
    on c.member_id = (e ->> 'member_id')::uuid;
end;
$$;

-- As before, and a movement unlinked from the payment of a plan is
-- cancelled too: no automatic match takes it again.
create or replace function public.transfer_movement_state(transaction_id uuid)
returns table (free boolean, in_transfer boolean, cancelled boolean)
language sql
stable
security definer
set search_path = ''
as $$
  select
    ln.lines = 1 and ln.unlinked and t.installment_plan_id is null
      and not coalesce(tf.in_transfer, false)
      and not coalesce(st.in_settlement, false),
    coalesce(tf.in_transfer, false),
    coalesce(tf.cancelled, false) or coalesce(st.cancelled, false) or pl.cancelled or iv.cancelled
  from public.transactions t
  cross join lateral (
    select count(*) as lines,
           coalesce(bool_and(
             l.kind is null
             and l.transfer_id is null
             and l.settlement_id is null
             and l.installment_plan_id is null
           ), false) as unlinked
    from public.transaction_lines l
    where l.transaction_id = t.id
      and l.deleted_at is null
  ) ln
  cross join lateral (
    select bool_or(tr.deleted_at is null) as in_transfer,
           bool_or(tr.deleted_at is not null) as cancelled
    from public.transfers tr
    where t.id in (tr.out_transaction_id, tr.in_transaction_id, tr.funded_transaction_id)
  ) tf
  cross join lateral (
    select bool_or(s.deleted_at is null) as in_settlement,
           bool_or(s.deleted_at is not null) as cancelled
    from public.settlements s
    where t.id in (s.payer_transaction_id, s.payee_transaction_id)
  ) st
  cross join lateral (
    select exists (
      select 1
      from public.installment_plans p
      where p.deleted_at is not null
        and (
          p.id = t.installment_plan_id
          or exists (
            select 1 from public.transaction_lines l
            where l.transaction_id = t.id
              and l.installment_plan_id = p.id
          )
        )
    ) as cancelled
  ) pl
  cross join lateral (
    select exists (
      select 1
      from public.transaction_lines l
      join public.investment_operations o on o.refused_line_id = l.id
      where l.transaction_id = t.id
    ) as cancelled
  ) iv
  where t.id = transfer_movement_state.transaction_id
$$;

-- The lines of a member that can be linked to an operation of that kind and
-- amount, with a date between two days: on an account of the member, in
-- EUR, in no other link and no installment. A purchase or a sale takes a
-- line not classified, a saving, or an expense (an income for a sale), if
-- only the payer shares it: linking never changes what the others owe. An
-- income takes a line not classified or an income. Internal.
create function public.linkable_lines(
  member_id uuid, kind text, amount_cents bigint, first_day date, last_day date
)
returns table (
  line_id uuid,
  transaction_id uuid,
  account_id uuid,
  movement_date date,
  line_kind text
)
language sql
stable
security definer
set search_path = ''
as $$
  select l.id, t.id, t.account_id, t.movement_date, l.kind
  from public.transactions t
  join public.accounts a on a.id = t.account_id
  join public.transaction_lines l on l.transaction_id = t.id
  where a.owner_member_id = linkable_lines.member_id
    and linkable_lines.kind in ('buy', 'sell', 'income')
    and t.deleted_at is null
    and t.currency = 'EUR'
    and t.movement_date between linkable_lines.first_day and linkable_lines.last_day
    and l.deleted_at is null
    and l.amount_cents = case when linkable_lines.kind = 'buy'
                              then -linkable_lines.amount_cents
                              else linkable_lines.amount_cents end
    and l.transfer_id is null
    and l.settlement_id is null
    and l.installment_plan_id is null
    and t.installment_plan_id is null
    and not exists (select 1 from public.advances d where d.line_id = l.id)
    and not exists (select 1 from public.advance_repayments r where r.line_id = l.id)
    and not exists (
      select 1 from public.investment_operations o
      where o.line_id = l.id and o.deleted_at is null
    )
    and case
      when linkable_lines.kind = 'income' then l.kind is null or l.kind = 'income'
      else (
          l.kind is null
          or l.kind = 'saving'
          or l.kind = case when linkable_lines.kind = 'buy' then 'expense' else 'income' end
        )
        and not exists (
          select 1 from public.line_shares s
          where s.line_id = l.id and s.member_id <> l.paid_by_member_id
        )
    end
$$;

revoke all on function public.linkable_lines(uuid, text, bigint, date, date)
  from public, anon, authenticated;

-- A line as a saving, or as just arrived (kind null): no category, no tag,
-- flags false, the payer alone. Internal.
create function public.reset_line(line_id uuid, kind text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.transaction_lines l
  set kind = reset_line.kind,
      category_id = null,
      deductible_730 = false,
      excluded_from_budget = false
  where l.id = reset_line.line_id;
  delete from public.line_tags lt where lt.line_id = reset_line.line_id;
  delete from public.line_shares s where s.line_id = reset_line.line_id;
  insert into public.line_shares (line_id, member_id, household_id, weight, amount_cents)
  select l.id, l.paid_by_member_id, l.household_id, 1, l.amount_cents
  from public.transaction_lines l
  where l.id = reset_line.line_id;
end;
$$;

revoke all on function public.reset_line(uuid, text) from public, anon, authenticated;

-- Links an operation to a line and classifies the line: a saving, or for an
-- income not classified yet an income in the category "Rendimenti".
-- Raises line_not_linkable (also a line of others), category_required.
-- Internal: the caller has locked the member and the investment.
create function public.link_operation_line(operation_id uuid, line_id uuid, origin text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_operation public.investment_operations%rowtype;
  v_member_id uuid;
  v_line public.transaction_lines%rowtype;
  v_category_id uuid;
begin
  select o.* into v_operation
  from public.investment_operations o
  where o.id = link_operation_line.operation_id;
  select i.owner_member_id into v_member_id
  from public.investments i
  where i.id = v_operation.investment_id;

  -- The movement first: it can be deleted meanwhile.
  perform 1
  from public.transactions t
  join public.transaction_lines l on l.transaction_id = t.id
  where l.id = link_operation_line.line_id
  for update of t;
  select l.* into v_line
  from public.transaction_lines l
  where l.id = link_operation_line.line_id
  for update;
  if v_line.id is null or not exists (
    select 1
    from public.linkable_lines(
      v_member_id, v_operation.kind, v_operation.amount_cents,
      v_line.movement_date, v_line.movement_date
    ) c
    where c.line_id = v_line.id
  ) then
    raise exception 'line_not_linkable';
  end if;

  if v_operation.kind <> 'income' then
    if v_line.kind is distinct from 'saving' then
      perform public.reset_line(v_line.id, 'saving');
    end if;
  elsif v_line.kind is null then
    select c.id into v_category_id
    from public.categories c
    where c.household_id = v_line.household_id
      and c.kind = 'income'
      and c.scope = 'shared'
      and c.archived_at is null
      and lower(c.name) = 'rendimenti'
    order by c.created_at, c.id
    limit 1;
    if v_category_id is null then
      raise exception 'category_required';
    end if;
    update public.transaction_lines l
    set kind = 'income', category_id = v_category_id
    where l.id = v_line.id;
  end if;

  update public.investment_operations o
  set line_id = v_line.id,
      link_origin = link_operation_line.origin,
      link_dismissed_at = null
  where o.id = v_operation.id;
end;
$$;

revoke all on function public.link_operation_line(uuid, uuid, text)
  from public, anon, authenticated;

-- At the end of the transaction a linked line still says what its operation
-- says: also when the app or another function changes it.
create function public.check_operation_line()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_line_id uuid;
begin
  if tg_table_name = 'transaction_lines' then
    v_line_id := new.id;
  else
    v_line_id := new.line_id;
  end if;
  if exists (
    select 1
    from public.investment_operations o
    join public.transaction_lines l on l.id = o.line_id
    join public.transactions t on t.id = l.transaction_id
    where l.id = v_line_id
      and o.deleted_at is null
      and (
        l.deleted_at is not null
        or t.deleted_at is not null
        or t.currency <> 'EUR'
        or l.kind is distinct from case when o.kind = 'income' then 'income' else 'saving' end
        or l.amount_cents <> case when o.kind = 'buy' then -o.amount_cents else o.amount_cents end
      )
  ) then
    raise exception 'line_linked';
  end if;
  return null;
end;
$$;

revoke all on function public.check_operation_line() from public, anon, authenticated;

create constraint trigger transaction_lines_check_operation
  after update of kind, amount_cents, deleted_at on public.transaction_lines
  deferrable initially deferred
  for each row execute function public.check_operation_line();

create constraint trigger investment_operations_check_line
  after insert or update of line_id, amount_cents, deleted_at on public.investment_operations
  deferrable initially deferred
  for each row
  when (new.line_id is not null and new.deleted_at is null)
  execute function public.check_operation_line();

-- A movement entered by hand and deleted: its operations stay, unlinked.
create function public.unlink_deleted_movement()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.investment_operations o
  set line_id = null, link_origin = null
  from public.transaction_lines l
  where l.transaction_id = new.id and o.line_id = l.id;
  return null;
end;
$$;

revoke all on function public.unlink_deleted_movement() from public, anon, authenticated;

create trigger transactions_unlink_operations
  after update of deleted_at on public.transactions
  for each row
  when (old.deleted_at is null and new.deleted_at is not null)
  execute function public.unlink_deleted_movement();

-- Payments of the plans

-- The days a plan is due, up to a day: every every_months from the first
-- payment, on day_of_month or on the last day of a shorter month. Nothing
-- before the opening position or the start of the member, from the day of
-- a suspension on, or for a plan removed. Internal.
create function public.plan_due_dates(plan_id uuid, until date)
returns setof date
language sql
stable
security definer
set search_path = ''
as $$
  select d.due_date
  from public.investment_plans p
  join public.investments i on i.id = p.investment_id
  join public.members m on m.id = i.owner_member_id
  cross join lateral generate_series(
    0,
    (extract(year from age(plan_due_dates.until + 31, p.start_date)) * 12
      + extract(month from age(plan_due_dates.until + 31, p.start_date)))::int,
    p.every_months
  ) as s (months)
  cross join lateral (
    select (date_trunc('month', p.start_date::timestamp) + make_interval(months => s.months))::date as first_day
  ) f
  cross join lateral (
    select least(
      f.first_day + (p.day_of_month - 1),
      (f.first_day + interval '1 month')::date - 1
    ) as due_date
  ) d
  where p.id = plan_due_dates.plan_id
    and (p.closed_at is null or p.replaced_by_id is not null)
    and d.due_date between p.start_date and least(p.end_date, plan_due_dates.until)
    and d.due_date >= m.start_date
    and (p.suspended_at is null or d.due_date < (p.suspended_at at time zone 'Europe/Rome')::date)
    and not exists (
      select 1 from public.investment_operations o
      where o.investment_id = i.id
        and o.kind = 'opening'
        and o.deleted_at is null
        and o.operation_date > d.due_date
    )
  order by d.due_date
$$;

revoke all on function public.plan_due_dates(uuid, date) from public, anon, authenticated;

-- The payments of the plans of a member due up to a day and still without a
-- purchase, not skipped. from_bank: the account is synced, so the movement
-- can arrive. Internal.
create function public.open_plan_payments(member_id uuid, until date)
returns table (
  plan_id uuid,
  investment_id uuid,
  account_id uuid,
  due_date date,
  amount_cents bigint,
  fees_cents bigint,
  auto_link boolean,
  from_bank boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  select p.id, p.investment_id, p.account_id, d.due_date, p.amount_cents, p.fees_cents,
         p.auto_link, a.connection_id is not null and a.archived_at is null
  from public.investments i
  join public.investment_plans p on p.investment_id = i.id
  join public.accounts a on a.id = p.account_id
  cross join lateral public.plan_due_dates(p.id, open_plan_payments.until) as d (due_date)
  where i.owner_member_id = open_plan_payments.member_id
    and i.archived_at is null
    and not exists (
      select 1 from public.investment_operations o
      where o.plan_id = p.id and o.plan_due_date = d.due_date and o.deleted_at is null
    )
    and not exists (
      select 1 from public.investment_plan_skips k
      where k.plan_id = p.id and k.due_date = d.due_date
    )
$$;

revoke all on function public.open_plan_payments(uuid, date) from public, anon, authenticated;

-- The movement was linked by the server to a payment of the investment and
-- the owner undid it. Internal.
create function public.is_line_refused(line_id uuid, investment_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.investment_operations o
    where o.refused_line_id = is_line_refused.line_id
      and o.investment_id = is_line_refused.investment_id
  )
$$;

revoke all on function public.is_line_refused(uuid, uuid) from public, anon, authenticated;

-- Purchases of an investment that no plan has yet become its open payments:
-- same amount, from 3 days before to 7 after, the nearest one. So a
-- purchase by hand and its movement never count twice, whichever comes
-- first: the plan or the purchase. Internal: the caller has the locks.
create function public.attach_plan_purchases(investment_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_payment record;
begin
  for v_payment in
    select o.plan_id, o.due_date, o.amount_cents
    from public.investments i
    cross join lateral public.open_plan_payments(i.owner_member_id, current_date + 4) o
    where i.id = attach_plan_purchases.investment_id
      and o.investment_id = i.id
    order by o.due_date, o.plan_id
  loop
    update public.investment_operations w
    set plan_id = v_payment.plan_id, plan_due_date = v_payment.due_date
    where w.id = (
      select x.id
      from public.investment_operations x
      left join public.investment_plans p on p.id = x.plan_id
      where x.investment_id = attach_plan_purchases.investment_id
        and x.kind = 'buy'
        and x.deleted_at is null
        and x.amount_cents = v_payment.amount_cents
        and x.operation_date between v_payment.due_date - 3 and v_payment.due_date + 7
        -- In no plan, or in one that was removed.
        and (p.id is null or (p.closed_at is not null and p.replaced_by_id is null))
      order by abs(x.operation_date - v_payment.due_date), x.operation_date, x.id
      limit 1
    );
  end loop;
end;
$$;

revoke all on function public.attach_plan_purchases(uuid) from public, anon, authenticated;

-- Reading. Security definer, because the functions above are internal: each
-- one starts from current_member_id().

-- The next payment of every open plan of the caller; null if none is left
-- or the plan is suspended.
create function public.my_investment_plans(today date default current_date)
returns table (plan_id uuid, next_due_date date)
language sql
stable
security definer
set search_path = ''
as $$
  select p.id, (
    select min(d.due_date)
    from public.plan_due_dates(
      p.id, greatest(my_investment_plans.today, p.start_date) + 800
    ) as d (due_date)
    where d.due_date >= my_investment_plans.today
      and not exists (
        select 1 from public.investment_operations o
        where o.plan_id = p.id and o.plan_due_date = d.due_date and o.deleted_at is null
      )
      and not exists (
        select 1 from public.investment_plan_skips k
        where k.plan_id = p.id and k.due_date = d.due_date
      )
  )
  from public.investment_plans p
  join public.investments i on i.id = p.investment_id
  where i.owner_member_id = (select public.current_member_id())
    and p.closed_at is null
$$;

revoke all on function public.my_investment_plans(date) from public, anon;
grant execute on function public.my_investment_plans(date) to authenticated;

-- The payments of the caller's plans that wait for an answer:
--   proposed  one or more movements could be it: candidates =
--             [{line_id, transaction_id, movement_date}]
--   manual    the account is not synced: from the day it is due
--   missing   no movement 10 days after the day it was due
create function public.my_plan_payments(today date default current_date)
returns table (
  plan_id uuid,
  investment_id uuid,
  due_date date,
  amount_cents bigint,
  fees_cents bigint,
  status text,
  candidates jsonb
)
language sql
stable
security definer
set search_path = ''
as $$
  select x.plan_id, x.investment_id, x.due_date, x.amount_cents, x.fees_cents, x.status, x.candidates
  from (
    select o.*, c.candidates,
           case
             when c.candidates <> '[]'::jsonb then 'proposed'
             when not o.from_bank and o.due_date <= my_plan_payments.today then 'manual'
             when o.from_bank and o.due_date + 10 < my_plan_payments.today then 'missing'
           end as status
    from public.open_plan_payments(
      (select public.current_member_id()), my_plan_payments.today + 3
    ) o
    cross join lateral (
      select coalesce(jsonb_agg(
        jsonb_build_object(
          'line_id', l.line_id, 'transaction_id', l.transaction_id, 'movement_date', l.movement_date
        ) order by abs(l.movement_date - o.due_date), l.movement_date, l.line_id
      ), '[]'::jsonb) as candidates
      from public.linkable_lines(
        (select public.current_member_id()), 'buy', o.amount_cents, o.due_date - 3, o.due_date + 7
      ) l
      where l.account_id = o.account_id
        and not public.is_line_refused(l.line_id, o.investment_id)
    ) c
  ) x
  where x.status is not null
  order by x.due_date, x.plan_id
$$;

revoke all on function public.my_plan_payments(date) from public, anon;
grant execute on function public.my_plan_payments(date) to authenticated;

-- The movements the caller can link to an operation of that kind, amount and
-- day: from 5 days before to 10 after, the nearest first.
create function public.investment_line_candidates(kind text, amount_cents bigint, operation_date date)
returns table (line_id uuid, transaction_id uuid, movement_date date)
language sql
stable
security definer
set search_path = ''
as $$
  select l.line_id, l.transaction_id, l.movement_date
  from public.linkable_lines(
    (select public.current_member_id()),
    investment_line_candidates.kind,
    investment_line_candidates.amount_cents,
    investment_line_candidates.operation_date - 5,
    investment_line_candidates.operation_date + 10
  ) l
  order by abs(l.movement_date - investment_line_candidates.operation_date), l.movement_date, l.line_id
$$;

revoke all on function public.investment_line_candidates(text, bigint, date) from public, anon;
grant execute on function public.investment_line_candidates(text, bigint, date) to authenticated;

-- The caller's operations with something to complete:
--   candidates         [{line_id, transaction_id, movement_date}] for an
--                      operation without a movement, not refused before
--   estimated_quantity shares of a purchase that has none yet: (paid -
--                      fees) / the price nearest to its day, at most 10
--                      days away; null without one
create function public.my_open_operations()
returns table (operation_id uuid, estimated_quantity bigint, candidates jsonb)
language sql
stable
security definer
set search_path = ''
as $$
  select o.id, e.quantity, c.candidates
  from public.investments i
  join public.investment_operations o on o.investment_id = i.id
  cross join lateral (
    select coalesce(jsonb_agg(
      jsonb_build_object(
        'line_id', l.line_id, 'transaction_id', l.transaction_id, 'movement_date', l.movement_date
      ) order by abs(l.movement_date - o.operation_date), l.movement_date, l.line_id
    ), '[]'::jsonb) as candidates
    from public.linkable_lines(
      i.owner_member_id, o.kind, o.amount_cents, o.operation_date - 5, o.operation_date + 10
    ) l
    where o.line_id is null and o.link_dismissed_at is null
  ) c
  left join lateral (
    select nullif(public.scaled_ratio(o.amount_cents - o.fees_cents, r.price, 10000000000), 0) as quantity
    from public.investment_prices r
    where o.kind = 'buy'
      and o.quantity is null
      and r.investment_id = i.id
      and r.confirmed_at is not null
      and r.price_date between o.operation_date - 10 and o.operation_date + 10
    order by abs(r.price_date - o.operation_date), r.price_date desc
    limit 1
  ) e on true
  where i.owner_member_id = (select public.current_member_id())
    and i.archived_at is null
    and o.deleted_at is null
    and o.kind <> 'opening'
    and (c.candidates <> '[]'::jsonb or (o.kind = 'buy' and o.quantity is null))
$$;

revoke all on function public.my_open_operations() from public, anon;
grant execute on function public.my_open_operations() to authenticated;

-- Writing

-- The locks of a change: the automatic matches of the caller, then the
-- investment. Internal.
create function public.lock_investment(investment_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform pg_advisory_xact_lock(hashtextextended('matches:' || i.owner_member_id::text, 0))
  from public.investments i
  where i.id = lock_investment.investment_id;
  perform 1 from public.investments i where i.id = lock_investment.investment_id for update;
end;
$$;

revoke all on function public.lock_investment(uuid) from public, anon, authenticated;

-- As before, with more for a new operation:
--   line_id          the movement to link at once
--   link_dismissed   true: the owner refused the movements proposed
--   plan_id, plan_due_date  the payment of the plan this purchase is; without
--     them a purchase with the amount of an open payment, from 3 days before
--     to 7 after, is that payment
-- The amount of a linked operation never changes (operation_linked). More
-- errors: payment_not_open, line_not_linkable, category_required.
create or replace function public.save_investment_operation(operation jsonb)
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
  v_line_id uuid;
  v_dismissed boolean;
  v_plan_id uuid;
  v_due_date date;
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
          'amount_cents', 'fees_cents', 'price', 'line_id', 'link_dismissed',
          'plan_id', 'plan_due_date'
        )
      )
      or jsonb_typeof(operation -> 'id') is distinct from 'string'
      or jsonb_typeof(operation -> 'investment_id') is distinct from 'string'
      or jsonb_typeof(operation -> 'kind') is distinct from 'string'
      or coalesce(jsonb_typeof(operation -> 'line_id'), 'null') not in ('string', 'null')
      or coalesce(jsonb_typeof(operation -> 'plan_id'), 'null') not in ('string', 'null')
      or coalesce(jsonb_typeof(operation -> 'link_dismissed'), 'null') not in ('boolean', 'null')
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
    v_line_id := (operation ->> 'line_id')::uuid;
    v_dismissed := coalesce((operation ->> 'link_dismissed')::boolean, false);
    v_plan_id := (operation ->> 'plan_id')::uuid;
    v_due_date := public.jsonb_day(operation -> 'plan_due_date');

    if v_date is null
      or v_amount is null
      or v_kind not in ('opening', 'buy', 'sell', 'income')
      or (v_kind in ('opening', 'sell') and v_quantity is null)
      or (v_kind in ('buy', 'income') and v_amount = 0)
      or (v_kind = 'income' and (v_quantity is not null or v_price is not null))
      or (v_kind <> 'buy' and v_fees <> 0)
      or v_fees > v_amount
      or (v_version is not null and (v_line_id is not null or v_dismissed or v_plan_id is not null))
      or (v_line_id is not null and (v_dismissed or v_kind = 'opening' or v_amount = 0))
      or ((v_plan_id is null) <> (v_due_date is null))
      or (v_plan_id is not null and v_kind <> 'buy')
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
    perform public.lock_investment(v_investment_id);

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
    if v_row.line_id is not null and v_row.amount_cents <> v_amount then
      v_error := 'operation_linked';
      exit op;
    end if;

    if v_row.id is null and v_plan_id is not null and not exists (
      select 1
      from public.open_plan_payments(
        (select public.current_member_id()), least(v_due_date, current_date + 31)
      ) p
      where p.plan_id = v_plan_id
        and p.investment_id = v_investment_id
        and p.due_date = v_due_date
    ) then
      v_error := 'payment_not_open';
      exit op;
    end if;

    -- The trigger on the history and the link raise their keys: nothing is
    -- written then.
    begin
      if v_row.id is null then
        insert into public.investment_operations (
          id, investment_id, kind, operation_date, quantity, amount_cents, fees_cents,
          plan_id, plan_due_date, link_dismissed_at
        )
        values (
          v_id, v_investment_id, v_kind, v_date, v_quantity, v_amount, v_fees,
          v_plan_id, v_due_date, case when v_dismissed then now() end
        );
        if v_line_id is not null then
          perform public.link_operation_line(v_id, v_line_id, 'manual');
          set constraints all immediate;
          set constraints all deferred;
        end if;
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
        where o.id = v_id;
        v_status := 'ok';
      end if;
      if v_status = 'ok' and v_kind = 'buy' then
        perform public.attach_plan_purchases(v_investment_id);
      end if;
      select o.* into v_row from public.investment_operations o where o.id = v_id;
    exception
      when raise_exception then
        if sqlerrm not in (
          'not_enough_quantity', 'operation_before_opening', 'line_not_linkable', 'category_required'
        ) then
          raise;
        end if;
        v_error := sqlerrm;
        -- As it was before: null for a new one.
        select o.* into v_row from public.investment_operations o where o.id = v_id;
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

-- Links a movement to an operation that has none. Already linked to that
-- line: unchanged. Errors: not_found, operation_linked, line_not_linkable,
-- category_required.
create function public.link_investment_operation(operation_id uuid, version int, line_id uuid)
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
    where o.id = link_investment_operation.operation_id
      and public.is_investment_owner(o.investment_id);
    if v_row.id is null then
      v_error := 'not_found';
      exit op;
    end if;
    perform public.lock_investment(v_row.investment_id);
    -- Read again under the lock.
    select o.* into v_row from public.investment_operations o where o.id = v_row.id;
    if v_row.deleted_at is not null or v_row.kind = 'opening' then
      v_row := null;
      v_error := 'not_found';
      exit op;
    end if;
    if v_row.line_id = link_investment_operation.line_id then
      v_status := 'unchanged';
      exit op;
    end if;
    if v_row.version is distinct from link_investment_operation.version then
      v_status := 'conflict';
      exit op;
    end if;
    if v_row.line_id is not null then
      v_error := 'operation_linked';
      exit op;
    end if;

    begin
      perform public.link_operation_line(v_row.id, link_investment_operation.line_id, 'manual');
      set constraints all immediate;
      set constraints all deferred;
      v_status := 'ok';
    exception
      when raise_exception then
        if sqlerrm not in ('line_not_linkable', 'category_required') then
          raise;
        end if;
        v_error := sqlerrm;
        exit op;
    end;
    select o.* into v_row from public.investment_operations o where o.id = v_row.id;
  end;

  return jsonb_build_object('status', v_status, 'error', v_error, 'version', v_row.version);
end;
$$;

revoke all on function public.link_investment_operation(uuid, int, uuid) from public, anon;
grant execute on function public.link_investment_operation(uuid, int, uuid) to authenticated;

-- Takes the movement away from an operation. Linked by hand: the operation
-- stays and the movement keeps its classification. Linked by the server for
-- a plan: the operation is deleted, the movement is to be classified again
-- and no automatic match takes it anymore; the payment is open again, for
-- the right movement. Internal: the
-- caller has locked the member and the investment. Raises
-- not_enough_quantity.
create function public.detach_operation(operation_id uuid, remove boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row public.investment_operations%rowtype;
begin
  select o.* into v_row
  from public.investment_operations o
  where o.id = detach_operation.operation_id;

  update public.investment_operations o
  set line_id = null,
      link_origin = null,
      link_dismissed_at = coalesce(o.link_dismissed_at, now()),
      refused_line_id = case when v_row.link_origin = 'auto' then v_row.line_id end,
      deleted_at = case when detach_operation.remove or v_row.link_origin = 'auto' then now() end
  where o.id = v_row.id;

  if v_row.link_origin = 'auto' and v_row.line_id is not null then
    perform public.reset_line(v_row.line_id, null);
  end if;
end;
$$;

revoke all on function public.detach_operation(uuid, boolean) from public, anon, authenticated;

-- "Scollega", and "No" to the movements proposed for an operation without
-- one. Nothing to do: unchanged. Errors: not_found, not_enough_quantity (a
-- later sale needs the shares of an automatic purchase).
create function public.unlink_investment_operation(operation_id uuid, version int)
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
    where o.id = unlink_investment_operation.operation_id
      and public.is_investment_owner(o.investment_id);
    if v_row.id is null then
      v_error := 'not_found';
      exit op;
    end if;
    perform public.lock_investment(v_row.investment_id);
    select o.* into v_row from public.investment_operations o where o.id = v_row.id;
    if v_row.line_id is null and (v_row.link_dismissed_at is not null or v_row.deleted_at is not null) then
      v_status := 'unchanged';
      exit op;
    end if;
    if v_row.version is distinct from unlink_investment_operation.version then
      v_status := 'conflict';
      exit op;
    end if;

    begin
      perform public.detach_operation(v_row.id, false);
      v_status := 'ok';
    exception
      when raise_exception then
        if sqlerrm <> 'not_enough_quantity' then
          raise;
        end if;
        v_error := sqlerrm;
        exit op;
    end;
    select o.* into v_row from public.investment_operations o where o.id = v_row.id;
  end;

  return jsonb_build_object('status', v_status, 'error', v_error, 'version', v_row.version);
end;
$$;

revoke all on function public.unlink_investment_operation(uuid, int) from public, anon;
grant execute on function public.unlink_investment_operation(uuid, int) to authenticated;

-- As before; the movement is unlinked first, as in "Scollega".
create or replace function public.delete_investment_operation(operation_id uuid, version int)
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
    perform public.lock_investment(v_row.investment_id);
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
      perform public.detach_operation(v_row.id, true);
      v_status := 'ok';
    exception
      when raise_exception then
        if sqlerrm <> 'not_enough_quantity' then
          raise;
        end if;
        v_error := sqlerrm;
        exit op;
    end;
    select o.* into v_row from public.investment_operations o where o.id = v_row.id;
  end;

  return jsonb_build_object('status', v_status, 'error', v_error, 'version', v_row.version);
end;
$$;

-- "Aggiungi un PAC", "Modifica", "Sospendi" and "Riprendi". plan = {
--   id: uuid generated on the device, version: null for a new one,
--   investment_id (never changes), account_id, amount_cents, fees_cents,
--   every_months: 1 | 2 | 3 | 6 | 12, day_of_month: 1-31, start_date: the
--     first payment, on day_of_month or on the last day of a shorter month,
--   end_date: null or the last day, auto_link, suspended: boolean,
--   successor_id: uuid for the plan to open if this one has to be closed
-- }.
-- A plan with payments made or skipped keeps its amount, fees, period, day,
-- account and first payment: when one changes the plan is closed the day
-- before the new start_date and the successor starts there, after the last
-- of those payments (plan_start_not_valid); without a successor_id it is a
-- conflict, because a payment came after the app read the plan. Without
-- payments it changes in place, but never back over the payments of the
-- plans it replaced. Resumed: the payments due while suspended are
-- skipped. The purchases already entered for its payments are taken.
-- Returns also plan_id, the open plan. Errors: not_found,
-- investment_archived, account_not_allowed, plan_exists,
-- plan_start_not_valid. Raised: invalid_plan.
create function public.save_investment_plan(plan jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
  v_version bigint;
  v_investment_id uuid;
  v_account_id uuid;
  v_amount bigint;
  v_fees bigint;
  v_every bigint;
  v_day bigint;
  v_start date;
  v_end date;
  v_auto boolean;
  v_suspended boolean;
  v_successor_id uuid;
  v_member_id uuid := (select public.current_member_id());
  v_today date := (now() at time zone 'Europe/Rome')::date;
  v_last date;
  v_last_replaced date;
  v_suspended_day date;
  v_row public.investment_plans%rowtype;
  v_status text := 'error';
  v_error text;
begin
  begin
    if jsonb_typeof(plan) is distinct from 'object'
      or exists (
        select 1 from jsonb_object_keys(plan) as k (key)
        where k.key not in (
          'id', 'version', 'investment_id', 'account_id', 'amount_cents', 'fees_cents',
          'every_months', 'day_of_month', 'start_date', 'end_date', 'auto_link', 'suspended',
          'successor_id'
        )
      )
      or jsonb_typeof(plan -> 'id') is distinct from 'string'
      or jsonb_typeof(plan -> 'investment_id') is distinct from 'string'
      or jsonb_typeof(plan -> 'account_id') is distinct from 'string'
      or jsonb_typeof(plan -> 'auto_link') is distinct from 'boolean'
      or jsonb_typeof(plan -> 'suspended') is distinct from 'boolean'
      or coalesce(jsonb_typeof(plan -> 'successor_id'), 'null') not in ('string', 'null')
    then
      raise exception 'invalid_plan';
    end if;

    v_id := (plan ->> 'id')::uuid;
    v_version := public.jsonb_integer(plan -> 'version', 1, 2147483647);
    v_investment_id := (plan ->> 'investment_id')::uuid;
    v_account_id := (plan ->> 'account_id')::uuid;
    v_amount := public.jsonb_integer(plan -> 'amount_cents', 1, 100000000000);
    v_fees := coalesce(public.jsonb_integer(plan -> 'fees_cents', 0, 100000000000), 0);
    v_every := public.jsonb_integer(plan -> 'every_months', 1, 12);
    v_day := public.jsonb_integer(plan -> 'day_of_month', 1, 31);
    v_start := public.jsonb_day(plan -> 'start_date');
    v_end := public.jsonb_day(plan -> 'end_date');
    v_auto := (plan ->> 'auto_link')::boolean;
    v_suspended := (plan ->> 'suspended')::boolean;
    v_successor_id := (plan ->> 'successor_id')::uuid;

    if v_amount is null
      or v_fees >= v_amount
      or v_every is null
      or v_every not in (1, 2, 3, 6, 12)
      or v_day is null
      or v_start is null
      or v_end < v_start
      or v_successor_id = v_id
      or (v_version is null and (v_suspended or v_successor_id is not null))
      or extract(day from v_start) <> least(
        v_day,
        extract(day from (date_trunc('month', v_start::timestamp) + interval '1 month' - interval '1 day'))
      )
    then
      raise exception 'invalid_plan';
    end if;
  exception
    when data_exception or raise_exception then
      raise exception 'invalid_plan';
  end;

  <<op>>
  begin
    if not public.is_investment_owner(v_investment_id) then
      v_error := 'not_found';
      exit op;
    end if;
    perform public.lock_investment(v_investment_id);

    select p.* into v_row from public.investment_plans p where p.id = v_id;
    if v_row.id is null and v_version is not null or v_row.investment_id <> v_investment_id then
      v_row := null;
      v_error := 'not_found';
      exit op;
    end if;
    if v_row.id is not null and v_version is null then
      v_status := 'unchanged';
      exit op;
    end if;
    if v_row.closed_at is not null then
      if v_row.replaced_by_id = v_successor_id then
        select p.* into v_row from public.investment_plans p where p.id = v_successor_id;
        v_status := 'unchanged';
      else
        v_row := null;
        v_error := 'not_found';
      end if;
      exit op;
    end if;
    if v_row.version <> v_version then
      v_status := 'conflict';
      exit op;
    end if;

    if v_row.account_id is distinct from v_account_id and not exists (
      select 1 from public.accounts a
      where a.id = v_account_id
        and a.owner_member_id = v_member_id
        and a.archived_at is null
        and a.currency = 'EUR'
    ) then
      v_error := 'account_not_allowed';
      exit op;
    end if;

    if v_row.id is null then
      if exists (
        select 1 from public.investments i where i.id = v_investment_id and i.archived_at is not null
      ) then
        v_error := 'investment_archived';
        exit op;
      end if;
      if exists (
        select 1 from public.investment_plans p
        where p.investment_id = v_investment_id and p.closed_at is null
      ) then
        v_error := 'plan_exists';
        exit op;
      end if;
      insert into public.investment_plans (
        id, investment_id, account_id, amount_cents, fees_cents, every_months, day_of_month,
        start_date, end_date, auto_link
      )
      values (
        v_id, v_investment_id, v_account_id, v_amount, v_fees, v_every, v_day,
        v_start, v_end, v_auto
      )
      returning * into v_row;
      perform public.attach_plan_purchases(v_investment_id);
      v_status := 'ok';
      exit op;
    end if;

    -- The last payment made or skipped, of this plan and of those it replaced.
    select max(h.due_date) filter (where p.id = v_id),
           max(h.due_date) filter (where p.id <> v_id)
    into v_last, v_last_replaced
    from public.investment_plans p
    join lateral (
      select o.plan_due_date as due_date
      from public.investment_operations o
      where o.plan_id = p.id and o.deleted_at is null
      union all
      select k.due_date from public.investment_plan_skips k where k.plan_id = p.id
    ) h on true
    where p.investment_id = v_investment_id
      and (p.id = v_id or p.replaced_by_id is not null);

    if not v_suspended and v_row.suspended_at is not null and exists (
      select 1 from public.investments i where i.id = v_investment_id and i.archived_at is not null
    ) then
      v_error := 'investment_archived';
      exit op;
    end if;
    if v_start <> v_row.start_date and v_start <= greatest(v_last, v_last_replaced) then
      v_error := 'plan_start_not_valid';
      exit op;
    end if;

    if v_last is not null
      and (v_row.account_id, v_row.amount_cents, v_row.fees_cents, v_row.every_months,
           v_row.day_of_month, v_row.start_date)
        <> (v_account_id, v_amount, v_fees, v_every, v_day, v_start)
    then
      if v_successor_id is null then
        v_status := 'conflict';
        exit op;
      end if;
      if exists (select 1 from public.investment_plans p where p.id = v_successor_id) then
        raise exception 'invalid_plan';
      end if;
      if v_start <= v_last then
        v_error := 'plan_start_not_valid';
        exit op;
      end if;
      update public.investment_plans p
      set closed_at = now(), end_date = least(p.end_date, v_start - 1)
      where p.id = v_id;
      insert into public.investment_plans (
        id, investment_id, account_id, amount_cents, fees_cents, every_months, day_of_month,
        start_date, end_date, auto_link, suspended_at
      )
      values (
        v_successor_id, v_investment_id, v_account_id, v_amount, v_fees, v_every, v_day,
        v_start, v_end, v_auto, case when v_suspended then coalesce(v_row.suspended_at, now()) end
      )
      returning * into v_row;
      update public.investment_plans p set replaced_by_id = v_successor_id where p.id = v_id;
      perform public.attach_plan_purchases(v_investment_id);
      v_status := 'ok';
      exit op;
    end if;

    if (v_row.account_id, v_row.amount_cents, v_row.fees_cents, v_row.every_months,
        v_row.day_of_month, v_row.start_date, v_row.auto_link, v_row.suspended_at is not null)
      = (v_account_id, v_amount, v_fees, v_every, v_day, v_start, v_auto, v_suspended)
      and v_row.end_date is not distinct from v_end
    then
      v_status := 'unchanged';
      exit op;
    end if;

    v_suspended_day := (v_row.suspended_at at time zone 'Europe/Rome')::date;
    update public.investment_plans p
    set account_id = v_account_id,
        amount_cents = v_amount,
        fees_cents = v_fees,
        every_months = v_every,
        day_of_month = v_day,
        start_date = v_start,
        end_date = v_end,
        auto_link = v_auto,
        suspended_at = case when v_suspended then coalesce(p.suspended_at, now()) end
    where p.id = v_id
    returning p.* into v_row;
    -- The plan it replaced ends before this one, also when this moves back;
    -- one left without days (it has no payments either) is removed.
    update public.investment_plans p
    set end_date = greatest(v_start - 1, p.start_date),
        replaced_by_id = case when v_start > p.start_date then p.replaced_by_id end
    where p.replaced_by_id = v_id and p.end_date >= v_start;
    perform public.attach_plan_purchases(v_investment_id);
    if v_suspended_day is not null and not v_suspended then
      insert into public.investment_plan_skips (plan_id, due_date)
      select o.plan_id, o.due_date
      from public.open_plan_payments(v_member_id, v_today - 1) o
      where o.plan_id = v_id and o.due_date >= v_suspended_day;
    end if;
    v_status := 'ok';
  end;

  return jsonb_build_object(
    'status', v_status, 'error', v_error, 'version', v_row.version, 'plan_id', v_row.id
  );
end;
$$;

revoke all on function public.save_investment_plan(jsonb) from public, anon;
grant execute on function public.save_investment_plan(jsonb) to authenticated;

-- "Elimina": the plan is closed, its operations stay. Already closed:
-- unchanged. Errors: not_found.
create function public.delete_investment_plan(plan_id uuid, version int)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row public.investment_plans%rowtype;
  v_status text := 'error';
  v_error text;
begin
  <<op>>
  begin
    select p.* into v_row
    from public.investment_plans p
    where p.id = delete_investment_plan.plan_id
      and public.is_investment_owner(p.investment_id);
    if v_row.id is null then
      v_error := 'not_found';
      exit op;
    end if;
    perform public.lock_investment(v_row.investment_id);
    select p.* into v_row from public.investment_plans p where p.id = v_row.id;
    if v_row.closed_at is not null then
      v_status := 'unchanged';
      exit op;
    end if;
    if v_row.version is distinct from delete_investment_plan.version then
      v_status := 'conflict';
      exit op;
    end if;
    -- The plans it replaced have no payments to wait for either.
    update public.investment_plans p
    set replaced_by_id = null
    where p.investment_id = v_row.investment_id and p.replaced_by_id is not null;
    update public.investment_plans p
    set closed_at = now()
    where p.id = v_row.id
    returning p.* into v_row;
    v_status := 'ok';
  end;

  return jsonb_build_object('status', v_status, 'error', v_error, 'version', v_row.version);
end;
$$;

revoke all on function public.delete_investment_plan(uuid, int) from public, anon;
grant execute on function public.delete_investment_plan(uuid, int) to authenticated;

-- "Salta" on a payment of a plan due up to a month from now, and its
-- "Annulla" (skipped false). Already so: unchanged; version is always null.
-- Errors: not_found, payment_not_open.
create function public.skip_plan_payment(plan_id uuid, due_date date, skipped boolean default true)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_plan public.investment_plans%rowtype;
  v_status text := 'error';
  v_error text;
begin
  <<op>>
  begin
    select p.* into v_plan
    from public.investment_plans p
    where p.id = skip_plan_payment.plan_id
      and public.is_investment_owner(p.investment_id);
    if v_plan.id is null then
      v_error := 'not_found';
      exit op;
    end if;
    perform public.lock_investment(v_plan.investment_id);

    if not coalesce(skip_plan_payment.skipped, true) then
      delete from public.investment_plan_skips k
      where k.plan_id = v_plan.id
        and k.due_date = skip_plan_payment.due_date;
      v_status := case when found then 'ok' else 'unchanged' end;
      exit op;
    end if;

    if exists (
      select 1 from public.investment_plan_skips k
      where k.plan_id = v_plan.id and k.due_date = skip_plan_payment.due_date
    ) then
      v_status := 'unchanged';
      exit op;
    end if;
    if not exists (
      select 1
      from public.open_plan_payments(
        (select public.current_member_id()), least(skip_plan_payment.due_date, current_date + 31)
      ) o
      where o.plan_id = v_plan.id and o.due_date = skip_plan_payment.due_date
    ) then
      v_error := 'payment_not_open';
      exit op;
    end if;
    insert into public.investment_plan_skips (plan_id, due_date)
    values (v_plan.id, skip_plan_payment.due_date);
    v_status := 'ok';
  end;

  return jsonb_build_object('status', v_status, 'error', v_error, 'version', null);
end;
$$;

revoke all on function public.skip_plan_payment(uuid, date, boolean) from public, anon;
grant execute on function public.skip_plan_payment(uuid, date, boolean) to authenticated;

-- An archived investment: its plan is suspended, and stays so when the
-- investment is restored, until the owner resumes it.
create function public.suspend_archived_plan()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.investment_plans p
  set suspended_at = now()
  where p.investment_id = new.id and p.closed_at is null and p.suspended_at is null;
  return null;
end;
$$;

revoke all on function public.suspend_archived_plan() from public, anon, authenticated;

create trigger investments_suspend_plan
  after update of archived_at on public.investments
  for each row
  when (old.archived_at is null and new.archived_at is not null)
  execute function public.suspend_archived_plan();

-- The sync

-- The payments of the plans of a member, after the other matches
-- (docs/spec/sincronizzazione.md, 7.6): an open payment with auto_link on a
-- synced account and one movement only that can be it, from 3 days before
-- to 7 after, and that can be nothing else: another payment, the movement
-- of an operation still without one, a cash withdrawal, a payment to
-- PayPal, the bank side of a transfer entered by hand, an expense entered
-- without an account. The movement is a bank one, free, never cancelled,
-- from `since` on. It becomes a saving, with a purchase whose
-- shares are still to be entered. Returns how many. Only for the server.
create function public.match_investment_plans(member_id uuid, since date)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_member_id uuid;
  v_pair record;
  v_operation_id uuid;
  v_linked int := 0;
begin
  select m.id into v_member_id
  from public.members m
  where m.id = match_investment_plans.member_id and m.left_at is null;
  if v_member_id is null then
    raise exception 'member_not_eligible';
  end if;
  if match_investment_plans.since is null then
    raise exception 'invalid_since';
  end if;

  perform pg_advisory_xact_lock(hashtextextended('matches:' || v_member_id::text, 0));
  -- Always in the same order, as save_investment_prices.
  perform 1 from public.investments i
  where i.owner_member_id = v_member_id order by i.id for update;

  for v_pair in
    with pairs as (
      select o.*, l.line_id, l.transaction_id, l.movement_date, l.line_kind,
             count(*) over (partition by o.plan_id, o.due_date) as per_payment,
             count(*) over (partition by l.line_id) as per_line
      from public.open_plan_payments(
        v_member_id, (now() at time zone 'Europe/Rome')::date + 3
      ) o
      cross join lateral public.linkable_lines(
        v_member_id, 'buy', o.amount_cents, o.due_date - 3, o.due_date + 7
      ) l
      where l.account_id = o.account_id
        -- An expense by hand is something else; a saving could be it.
        and (l.line_kind is null or l.line_kind = 'saving')
        and not public.is_line_refused(l.line_id, o.investment_id)
    )
    select p.*
    from pairs p
    join public.transactions t on t.id = p.transaction_id
    where p.auto_link
      and p.from_bank
      and p.per_payment = 1
      and p.per_line = 1
      and p.line_kind is null
      and t.source = 'bank'
      and p.movement_date >= match_investment_plans.since
      and public.manual_match_free(p.transaction_id)
      and not ('CWDL' = any (string_to_array(upper(coalesce(t.bank_code, '')), '/')))
      and not public.is_paypal_movement(t.counterparty, t.description)
      and not exists (
        select 1
        from public.transfers tr
        join public.transactions mt on mt.id = tr.in_transaction_id
        where tr.deleted_at is null
          and tr.origin = 'manual'
          and tr.from_account_id = t.account_id
          and tr.out_transaction_id is null
          and mt.deleted_at is null
          and mt.amount_cents = -t.amount_cents
          and abs(mt.movement_date - t.movement_date) <= 7
      )
      and not exists (
        select 1
        from public.transactions mt
        where mt.source = 'manual'
          and mt.account_id is null
          and mt.paid_by_member_id = v_member_id
          and mt.deleted_at is null
          and mt.merged_into_id is null
          and mt.amount_cents = t.amount_cents
          and mt.currency = t.currency
          and abs(mt.movement_date - t.movement_date) <= 3
      )
      and not exists (
        select 1
        from public.investment_operations w
        join public.investments i on i.id = w.investment_id
        where i.owner_member_id = v_member_id
          and w.kind = 'buy'
          and w.deleted_at is null
          and w.line_id is null
          and w.link_dismissed_at is null
          and w.amount_cents = p.amount_cents
          and p.movement_date between w.operation_date - 5 and w.operation_date + 10
      )
    order by p.due_date, p.plan_id
  loop
    begin
      -- The rows again, locked: the app may have changed them meanwhile.
      perform 1 from public.transactions t where t.id = v_pair.transaction_id for update;
      perform 1 from public.transaction_lines l
      where l.transaction_id = v_pair.transaction_id order by l.id for update;
      if not public.manual_match_free(v_pair.transaction_id) then
        raise exception 'skip';
      end if;
      insert into public.investment_operations (
        investment_id, kind, operation_date, amount_cents, fees_cents, plan_id, plan_due_date
      )
      values (
        v_pair.investment_id, 'buy', v_pair.movement_date, v_pair.amount_cents, v_pair.fees_cents,
        v_pair.plan_id, v_pair.due_date
      )
      returning id into v_operation_id;
      perform public.link_operation_line(v_operation_id, v_pair.line_id, 'auto');
      set constraints all immediate;
      set constraints all deferred;
      v_linked := v_linked + 1;
    exception
      when others then
        null;
    end;
  end loop;

  return v_linked;
end;
$$;

comment on function public.match_investment_plans(uuid, date) is
  'Links the payments of the savings plans of a member to the imported movements; returns how many.';

revoke all on function public.match_investment_plans(uuid, date) from public, anon, authenticated;
grant execute on function public.match_investment_plans(uuid, date) to service_role;
