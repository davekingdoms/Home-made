-- Analysis and reports (docs/spec/analisi.md): the read functions of G1 and
-- G2, and what each member says of their recurring expenses.
--
-- All the read functions act on the active member of the caller
-- (current_member_id()) and take no member id. They are security definer,
-- as my_spending_by_month() and member_balances(): whoever is only involved
-- in a line never reads its transaction, so with the policies of the caller
-- a deleted transaction, or one in another currency, could not be left out.
-- They return only lines the caller already sees (analysis_lines and
-- analysis_income repeat the rules of can_see_line). Errors only as keys.

-- Lines

-- The expenses in the budget with which a member has to do, between two
-- dates and from their start date: kind expense, not deleted, not out of
-- the budget, of transactions not deleted and in EUR. Positive cents (a
-- refund classified as an expense is negative). own_cents is the share of
-- the member; null when they paid the line for others and have none: such
-- a line counts only in the 730. shared: the member has a share and someone
-- else is involved, with a share or as the payer; the same rule of
-- "Condivise" in my_spending_by_month() and in Movimenti.
create function public.analysis_lines(member_id uuid, from_date date, to_date date)
returns table (
  line_id uuid,
  movement_date date,
  counterparty text,
  category_id uuid,
  macro_id uuid,
  paid_by_member_id uuid,
  installment_plan_id uuid,
  deductible_730 boolean,
  cents bigint,
  own_cents bigint,
  shared boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  with involved as (
    select s.line_id, -s.amount_cents as own_cents
    from public.line_shares s
    where s.member_id = analysis_lines.member_id
    union all
    select l.id, null
    from public.transaction_lines l
    where l.paid_by_member_id = analysis_lines.member_id
      and l.kind = 'expense'
      and not exists (
        select 1 from public.line_shares s
        where s.line_id = l.id and s.member_id = analysis_lines.member_id
      )
  )
  select l.id, l.movement_date, l.counterparty, l.category_id, coalesce(c.parent_id, c.id),
         l.paid_by_member_id, l.installment_plan_id, l.deductible_730,
         -l.amount_cents, i.own_cents,
         i.own_cents is not null and (
           l.paid_by_member_id <> m.id
           or exists (
             select 1 from public.line_shares o
             where o.line_id = l.id and o.member_id <> m.id
           )
         )
  from public.members m
  cross join involved i
  join public.transaction_lines l on l.id = i.line_id
  join public.transactions t on t.id = l.transaction_id
  left join public.categories c on c.id = l.category_id
  where m.id = analysis_lines.member_id
    and l.kind = 'expense'
    and l.deleted_at is null
    and not l.excluded_from_budget
    and l.movement_date between greatest(analysis_lines.from_date, m.start_date) and analysis_lines.to_date
    and t.deleted_at is null
    and t.currency = 'EUR'
$$;

-- The shares of the incomes in the budget that a member sees, between two
-- dates and from their start date: the own ones, the ones in which they
-- have a share and the ones of who shows them (can_see_line).
create function public.analysis_income(member_id uuid, from_date date, to_date date)
returns table (
  line_id uuid,
  movement_date date,
  counterparty text,
  category_id uuid,
  share_member_id uuid,
  cents bigint
)
language sql
stable
security definer
set search_path = ''
as $$
  select l.id, l.movement_date, l.counterparty,
         -- A personal category of another member stays theirs.
         case
           when c.scope = 'personal' and c.owner_member_id <> m.id then c.parent_id
           else c.id
         end,
         s.member_id, s.amount_cents
  from public.members m
  join public.transaction_lines l on l.household_id = m.household_id
  join public.transactions t on t.id = l.transaction_id
  join public.line_shares s on s.line_id = l.id
  left join public.categories c on c.id = l.category_id
  where m.id = analysis_income.member_id
    and l.kind = 'income'
    and l.deleted_at is null
    and not l.excluded_from_budget
    and l.movement_date between greatest(analysis_income.from_date, m.start_date) and analysis_income.to_date
    and t.deleted_at is null
    and t.currency = 'EUR'
    and (
      l.paid_by_member_id = m.id
      or exists (
        select 1 from public.line_shares own
        where own.line_id = l.id and own.member_id = m.id
      )
      or coalesce((
        select us.show_income
        from public.members payer
        join public.user_settings us on us.user_id = payer.user_id
        where payer.id = l.paid_by_member_id
      ), true)
    )
$$;

-- G1

-- The spending of a member in a period, in one of the three ways G1 shows
-- it: 'whole' (shared lines, whole amount), 'own' (shared lines, own share)
-- and 'personal' (every own share). An object:
--   cents            spent in the whole period;
--   difference_cents spent up to today less the average of the months
--                    before (up to six, whole ones, from the start date);
--                    for the current month each one up to the same day.
--                    Null when the period is not a month, or without months;
--   year_ago_cents, year_difference_cents   the same period of the year
--                    before, up to the same day; null before the start date;
--   months           [{month, cents}] the last three months, from the start
--                    date, up to the one in which the period (or today) ends;
--   categories       [{id, name, cents, difference_cents}] by macro, the
--                    highest first; difference_cents as above.
create function public.analysis_spending(member_id uuid, view text, from_date date, to_date date, today date)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with period as (
    select p.*,
      -- The same days a year before; the end of a month stays the end.
      (p.first_day - interval '1 year')::date as year_first,
      case
        when p.until = (date_trunc('month', p.until) + interval '1 month - 1 day')::date
          then (date_trunc('month', p.until - interval '1 year') + interval '1 month - 1 day')::date
        else (p.until - interval '1 year')::date
      end as year_last,
      (date_trunc('month', p.until) - interval '2 months')::date as chart_first,
      (date_trunc('month', p.until) + interval '1 month - 1 day')::date as chart_last
    from (
      select m.start_date,
             analysis_spending.from_date as first_day,
             analysis_spending.to_date as last_day,
             greatest(least(analysis_spending.to_date, analysis_spending.today), analysis_spending.from_date) as until,
             analysis_spending.from_date = date_trunc('month', analysis_spending.from_date)::date
               and analysis_spending.to_date
                 = (date_trunc('month', analysis_spending.from_date) + interval '1 month - 1 day')::date as is_month
      from public.members m
      where m.id = analysis_spending.member_id
    ) p
  ),
  -- The months to compare with: whole ones, up to the same day.
  before as (
    select b.first_day,
           case
             when p.until < p.last_day
               then least(b.first_day + (p.until - p.first_day), (b.first_day + interval '1 month - 1 day')::date)
             else (b.first_day + interval '1 month - 1 day')::date
           end as last_day
    from period p
    cross join generate_series(1, 6) as n
    cross join lateral (select (p.first_day - interval '1 month' * n)::date as first_day) b
    where p.is_month
      and b.first_day >= p.start_date
  ),
  lines as (
    select l.movement_date, l.macro_id,
           case when analysis_spending.view = 'whole' then l.cents else l.own_cents end as cents
    from period p
    cross join lateral public.analysis_lines(
      analysis_spending.member_id,
      least(p.first_day, p.chart_first, p.year_first, (p.first_day - interval '6 months')::date),
      greatest(p.last_day, p.chart_last)
    ) l
    where l.own_cents is not null
      and (l.shared or analysis_spending.view = 'personal')
  ),
  spent as (
    select l.macro_id, l.cents, l.movement_date <= p.until as so_far
    from lines l
    cross join period p
    where l.movement_date between p.first_day and p.last_day
  ),
  spent_before as (
    select l.macro_id, l.cents
    from before b
    join lines l on l.movement_date between b.first_day and b.last_day
  ),
  count_before as (
    select nullif(count(*), 0) as months from before
  )
  select jsonb_build_object(
    'cents', (select coalesce(sum(s.cents), 0)::bigint from spent s),
    'difference_cents', (
      select (
        (select coalesce(sum(s.cents) filter (where s.so_far), 0) from spent s)
        - round((select coalesce(sum(b.cents), 0) from spent_before b)::numeric / c.months)
      )::bigint
      from count_before c
    ),
    'year_ago_cents', y.cents,
    'year_difference_cents',
      (select coalesce(sum(s.cents) filter (where s.so_far), 0)::bigint from spent s) - y.cents,
    'months', (
      select coalesce(jsonb_agg(
        jsonb_build_object('month', c.month, 'cents', c.cents) order by c.month
      ), '[]'::jsonb)
      from (
        select g.month, coalesce(sum(l.cents), 0)::bigint as cents
        from period p
        cross join lateral (
          select (p.chart_first + interval '1 month' * n)::date as month from generate_series(0, 2) as n
        ) g
        left join lines l
          on l.movement_date >= g.month and l.movement_date < (g.month + interval '1 month')::date
        where (g.month + interval '1 month')::date > p.start_date
        group by g.month
      ) c
    ),
    'categories', (
      select coalesce(jsonb_agg(
        jsonb_build_object(
          'id', t.macro_id, 'name', k.name, 'cents', t.cents, 'difference_cents', t.difference
        ) order by t.cents desc, k.name
      ), '[]'::jsonb)
      from (
        select s.macro_id, sum(s.cents)::bigint as cents,
               (
                 coalesce(sum(s.cents) filter (where s.so_far), 0) - round((
                   select coalesce(sum(b.cents), 0)
                   from spent_before b
                   where b.macro_id is not distinct from s.macro_id
                 )::numeric / (select c.months from count_before c))
               )::bigint as difference
        from spent s
        group by s.macro_id
      ) t
      left join public.categories k on k.id = t.macro_id
    )
  )
  from period p
  cross join lateral (
    select case
      when p.year_first >= p.start_date then (
        select coalesce(sum(l.cents), 0)::bigint
        from lines l
        where l.movement_date between p.year_first and p.year_last
      )
    end as cents
  ) y
$$;

-- G1 for a period: 'whole', 'own' and 'personal' as analysis_spending, and
--   income  {own_cents, cents, partial, members: [{member_id, cents,
--           lines: [{line_id, date, counterparty, category_id, category,
--           cents}]}]}: the own incomes, the ones of the household that the
--           caller sees, whether another member does not show theirs, and
--           the detail, the caller first;
--   left_cents  the own incomes less the own spending; null until an own
--           income arrives in the period.
-- One call for the three ways: the buttons of G1 change nothing on the
-- server, and the last answer is enough without a connection. `today` is
-- the local date of the phone (the server date is UTC).
create function public.my_analysis(from_date date, to_date date, today date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_member public.members%rowtype;
  v_personal jsonb;
  v_income jsonb;
  v_own bigint;
begin
  if my_analysis.from_date is null or my_analysis.to_date is null or my_analysis.today is null
    or my_analysis.from_date > my_analysis.to_date
  then
    raise exception 'invalid_period';
  end if;
  select m.* into v_member from public.members m where m.id = public.current_member_id();
  if v_member.id is null then
    raise exception 'not_member';
  end if;

  v_personal := public.analysis_spending(
    v_member.id, 'personal', my_analysis.from_date, my_analysis.to_date, my_analysis.today
  );

  with shares as (
    select i.*, c.name as category
    from public.analysis_income(v_member.id, my_analysis.from_date, my_analysis.to_date) i
    left join public.categories c on c.id = i.category_id
  ),
  by_member as (
    select s.share_member_id as member_id, sum(s.cents)::bigint as cents,
           jsonb_agg(
             jsonb_build_object(
               'line_id', s.line_id, 'date', s.movement_date, 'counterparty', s.counterparty,
               'category_id', s.category_id, 'category', s.category, 'cents', s.cents
             ) order by s.movement_date desc, s.line_id
           ) as lines
    from shares s
    group by s.share_member_id
  )
  select
    (select b.cents from by_member b where b.member_id = v_member.id),
    jsonb_build_object(
      'own_cents', coalesce((select b.cents from by_member b where b.member_id = v_member.id), 0),
      'cents', coalesce((select sum(b.cents) from by_member b), 0)::bigint,
      'partial', exists (
        select 1
        from public.members m
        join public.user_settings us on us.user_id = m.user_id
        where m.household_id = v_member.household_id
          and m.id <> v_member.id
          and not us.show_income
          -- In the household for at least a part of the period.
          and m.start_date <= my_analysis.to_date
          and (m.left_at is null or m.left_at::date >= my_analysis.from_date)
      ),
      'members', coalesce((
        select jsonb_agg(
          jsonb_build_object('member_id', b.member_id, 'cents', b.cents, 'lines', b.lines)
          order by b.member_id <> v_member.id, m.joined_at, m.id
        )
        from by_member b
        join public.members m on m.id = b.member_id
      ), '[]'::jsonb)
    )
  into v_own, v_income;

  return jsonb_build_object(
    'whole', public.analysis_spending(
      v_member.id, 'whole', my_analysis.from_date, my_analysis.to_date, my_analysis.today
    ),
    'own', public.analysis_spending(
      v_member.id, 'own', my_analysis.from_date, my_analysis.to_date, my_analysis.today
    ),
    'personal', v_personal,
    'income', v_income,
    'left_cents', v_own - (v_personal ->> 'cents')::bigint
  );
end;
$$;

comment on function public.my_analysis(date, date, date) is
  'G1 for a period: shared spending (whole and own share), personal spending, incomes. Errors: invalid_period, not_member.';

-- The cents of an amount that go to a member with these weights (0 without
-- one), by the rule of the shares.
create function public.member_part(amount bigint, weights jsonb, payer uuid, member_id uuid)
returns bigint
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select c.amount_cents
    from public.split_cents(member_part.amount, member_part.weights, member_part.payer) c
    where c.member_id = member_part.member_id
  ), 0)
$$;

-- The plans in installments still to pay that the caller sees, the next
-- one first: not deleted, not completed, with installments to come. The
-- numbers are the ones of E6: each installment before the start date counts
-- for the total over their number, the last one takes the cents left. The
-- own part follows the weights of the plan; without weights yet the plan is
-- all of the owner. shared: someone else has a weight, or the caller is not
-- the owner. Only the owner opens E6.
create function public.my_open_installments()
returns table (
  plan_id uuid,
  merchant text,
  is_owner boolean,
  shared boolean,
  paid integer,
  installments_count integer,
  left_cents bigint,
  own_left_cents bigint,
  next_date date,
  next_cents bigint,
  own_next_cents bigint
)
language sql
stable
security definer
set search_path = ''
as $$
  with me as (
    select public.current_member_id() as id
  ),
  plans as (
    select p.id, p.merchant, a.owner_member_id, p.installments_count::int as installments,
           p.next_due_date, p.purchase_date, p.total_cents,
           least(p.installments_before_start + r.arrived, p.installments_count)::int as paid,
           least(greatest(
             p.total_cents - p.installments_before_start * (p.total_cents / p.installments_count) - r.cents, 0
           ), p.total_cents)::bigint as left_cents,
           r.last_date, r.arrived, w.weights, w.others, w.mine
    from me
    cross join public.installment_plans p
    join public.accounts a on a.id = p.account_id
    cross join lateral (
      select count(*) as arrived, coalesce(sum(abs(t.amount_cents)), 0)::bigint as cents,
             max(t.movement_date) as last_date
      from public.transactions t
      where t.installment_plan_id = p.id and t.deleted_at is null
    ) r
    cross join lateral (
      select jsonb_agg(jsonb_build_object('member_id', s.member_id, 'weight', s.weight)) as weights,
             coalesce(bool_or(s.member_id <> me.id), false) as others,
             coalesce(bool_or(s.member_id = me.id), false) as mine
      from public.installment_plan_shares s
      where s.plan_id = p.id
    ) w
    where p.deleted_at is null
      and p.status = 'active'
      and (a.owner_member_id = me.id or w.mine)
  ),
  open as (
    select p.*, p.owner_member_id = me.id as is_owner,
           p.left_cents / (p.installments - p.paid) as each_cents,
           coalesce(
             p.next_due_date,
             case
               when p.last_date is null then p.purchase_date + 30 * p.paid
               else p.last_date + 30
             end
           ) as next_day,
           me.id as me
    from plans p
    cross join me
    where p.paid < p.installments
      and p.left_cents > 0
  )
  select o.id, o.merchant, o.is_owner, o.others or not o.is_owner, o.paid, o.installments,
         o.left_cents,
         case
           when o.weights is null then o.left_cents
           else public.member_part(o.left_cents, o.weights, o.owner_member_id, o.me)
         end,
         o.next_day, n.cents,
         case
           when o.weights is null then n.cents
           else public.member_part(n.cents, o.weights, o.owner_member_id, o.me)
         end
  from open o
  cross join lateral (
    select case when o.installments - o.paid = 1 then o.left_cents else o.each_cents end as cents
  ) n
  order by o.next_day, o.merchant, o.id
$$;

comment on function public.my_open_installments() is
  'Plans in installments still to pay that the caller sees, with what is left and the next one, whole and own part.';

-- Recurring expenses

-- A shop as the same one: without case and spaces around.
create function public.counterparty_key(counterparty text)
returns text
language sql
immutable
set search_path = ''
as $$
  select nullif(lower(btrim(regexp_replace(counterparty_key.counterparty, '\s+', ' ', 'g'))), '')
$$;

-- What a member says of a shop: "Non è ricorrente" (false) or "Segna come
-- ricorrente" (true). Of the member alone: nobody else sees it, and it
-- changes no total.
create table public.recurring_choices (
  member_id uuid not null references public.members (id) on delete cascade,
  counterparty_key text not null
    constraint recurring_choices_key check (counterparty_key = public.counterparty_key(counterparty_key)),
  recurring boolean not null,
  updated_at timestamptz not null default now(),
  primary key (member_id, counterparty_key)
);

comment on table public.recurring_choices is
  'Shops that a member marked as recurring or not (G1.8); written by set_recurring.';

alter table public.recurring_choices enable row level security;
revoke all on table public.recurring_choices from public, anon, authenticated;
grant select on table public.recurring_choices to authenticated;
create policy recurring_choices_select_own on public.recurring_choices
  for select to authenticated
  using (member_id = (select public.current_member_id()));

-- Saves the choice of the caller for a shop; null forgets it, and the shop
-- goes back to the automatic rule.
create function public.set_recurring(counterparty text, recurring boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_member_id uuid := public.current_member_id();
  v_key text := public.counterparty_key(set_recurring.counterparty);
begin
  if v_member_id is null then
    raise exception 'not_member';
  end if;
  if v_key is null or length(v_key) > 500 then
    raise exception 'invalid_counterparty';
  end if;
  if set_recurring.recurring is null then
    delete from public.recurring_choices r
    where r.member_id = v_member_id and r.counterparty_key = v_key;
    return;
  end if;
  insert into public.recurring_choices (member_id, counterparty_key, recurring)
  values (v_member_id, v_key, set_recurring.recurring)
  on conflict (member_id, counterparty_key) do update
    set recurring = excluded.recurring, updated_at = now();
end;
$$;

comment on function public.set_recurring(text, boolean) is
  'Marks a shop as recurring or not for the caller; null forgets it. Errors: not_member, invalid_counterparty.';

-- The recurring expenses of the caller, the next one first. A shop is
-- recurring when its last charges (up to four, at least three) come at a
-- regular distance: a month, two, three; two charges are enough at a year.
-- Installments do not count, they have their own card, unless their plan
-- was cancelled. It leaves the list when the next charge is late by more
-- than 15 days (30 for a yearly one). A shop
-- marked by hand stays, with the closest distance (a month with a single
-- charge) and the next date still to come; one marked as not recurring is
-- out. The amounts are the middle one of the last three charges; charges
-- holds those three, the last first. shared: as the last charge.
create function public.my_recurring(today date)
returns table (
  counterparty text,
  shared boolean,
  cents bigint,
  own_cents bigint,
  every_months integer,
  next_date date,
  manual boolean,
  charges jsonb
)
language sql
stable
security definer
set search_path = ''
as $$
  with me as (
    select public.current_member_id() as id
  ),
  days as (
    select public.counterparty_key(l.counterparty) as key, l.movement_date,
           max(l.counterparty) as counterparty, bool_or(l.shared) as shared,
           sum(l.cents)::bigint as cents, sum(l.own_cents)::bigint as own_cents
    from me
    cross join lateral public.analysis_lines(
      me.id, (my_recurring.today - interval '27 months')::date, my_recurring.today
    ) l
    where l.own_cents is not null
      and not exists (
        select 1
        from public.installment_plans p
        where p.id = l.installment_plan_id and p.deleted_at is null
      )
      and public.counterparty_key(l.counterparty) is not null
    group by 1, 2
    having sum(l.cents) > 0
  ),
  ranked as (
    select d.*,
           row_number() over (partition by d.key order by d.movement_date desc) as n,
           d.movement_date - lag(d.movement_date) over (partition by d.key order by d.movement_date) as gap
    from days d
  ),
  shops as (
    select r.key,
           max(r.counterparty) filter (where r.n = 1) as counterparty,
           bool_or(r.shared) filter (where r.n = 1) as shared,
           max(r.movement_date) as last_date,
           count(*) as charges_count,
           min(r.gap) filter (where r.n <= 3) as min_gap,
           max(r.gap) filter (where r.n <= 3) as max_gap,
           percentile_cont(0.5) within group (order by r.gap) filter (where r.n <= 3) as middle_gap,
           percentile_disc(0.5) within group (order by r.cents) filter (where r.n <= 3) as cents,
           percentile_disc(0.5) within group (order by r.own_cents) filter (where r.n <= 3) as own_cents,
           jsonb_agg(
             jsonb_build_object('date', r.movement_date, 'cents', r.cents, 'own_cents', r.own_cents)
             order by r.n
           ) filter (where r.n <= 3) as charges
    from ranked r
    group by r.key
  ),
  regular as (
    select s.*,
           case
             when s.charges_count >= 3 and s.min_gap >= 26 and s.max_gap <= 36 then 1
             when s.charges_count >= 3 and s.min_gap >= 55 and s.max_gap <= 67 then 2
             when s.charges_count >= 3 and s.min_gap >= 84 and s.max_gap <= 99 then 3
             when s.charges_count >= 2 and s.min_gap >= 350 and s.max_gap <= 380 then 12
           end as cadence,
           c.recurring as choice
    from shops s
    cross join me
    left join public.recurring_choices c on c.member_id = me.id and c.counterparty_key = s.key
    where c.recurring is distinct from false
  ),
  timed as (
    select r.*,
           coalesce(r.cadence, case
             when r.middle_gap is null or r.middle_gap <= 45 then 1
             when r.middle_gap <= 75 then 2
             when r.middle_gap <= 200 then 3
             else 12
           end) as months
    from regular r
    where r.cadence is not null or r.choice
  ),
  dated as (
    select t.*, d.day as next_day
    from timed t
    cross join lateral (
      select (t.last_date + interval '1 month' * t.months * g.n)::date as day
      from generate_series(1, case when t.choice then 30 else 1 end) as g (n)
      where (t.last_date + interval '1 month' * t.months * g.n)::date
        + case when g.n > 1 then 0 when t.months = 12 then 30 else 15 end >= my_recurring.today
      order by g.n
      limit 1
    ) d
  )
  select d.counterparty, d.shared, d.cents, d.own_cents, d.months, d.next_day,
         coalesce(d.choice, false), d.charges
  from dated d
  order by d.next_day, d.counterparty
$$;

comment on function public.my_recurring(date) is
  'Recurring expenses of the caller, recognized or marked by hand, with the next expected date and the last three charges.';

-- G2

-- The expenses with each tag, the most recent first, with the days from the
-- first to the last one and the categories by macro. Only the tags the
-- caller sees, the archived ones too: a trip that is over is still a
-- report. The period is the whole one of the tag.
create function public.my_tag_spending()
returns table (
  tag_id uuid,
  name text,
  first_date date,
  last_date date,
  cents bigint,
  own_cents bigint,
  categories jsonb
)
language sql
stable
security definer
set search_path = ''
as $$
  with me as (
    select public.current_member_id() as id
  ),
  tagged as (
    select g.id as tag_id, g.name, l.movement_date, l.macro_id, l.cents, l.own_cents
    from me
    cross join lateral public.analysis_lines(me.id, '-infinity', 'infinity') l
    join public.line_tags lt on lt.line_id = l.line_id
    join public.tags g on g.id = lt.tag_id
    where l.own_cents is not null
      and (g.scope = 'shared' or g.owner_member_id = me.id)
  ),
  by_macro as (
    select t.tag_id, t.macro_id, sum(t.cents)::bigint as cents, sum(t.own_cents)::bigint as own_cents
    from tagged t
    group by t.tag_id, t.macro_id
  )
  select t.tag_id, t.name, min(t.movement_date), max(t.movement_date),
         sum(t.cents)::bigint, sum(t.own_cents)::bigint,
         (
           select jsonb_agg(
             jsonb_build_object('id', b.macro_id, 'name', c.name, 'cents', b.cents, 'own_cents', b.own_cents)
             order by b.cents desc, c.name
           )
           from by_macro b
           left join public.categories c on c.id = b.macro_id
           where b.tag_id = t.tag_id
         )
  from tagged t
  group by t.tag_id, t.name
  order by max(t.movement_date) desc, t.name
$$;

comment on function public.my_tag_spending() is
  'Expenses with each tag the caller sees: days, whole and own amount, categories.';

-- The expenses of a year with the 730 flag, by who paid and by category, at
-- the whole amount of the line: the caller first, with all the ones they
-- paid; of the others only the ones in which the caller has a share. A
-- macro that is all deductible (Salute) is one row; otherwise one for each
-- subcategory, with parent as the name of its macro.
create function public.my_deductions(year integer)
returns table (
  paid_by_member_id uuid,
  category_id uuid,
  category text,
  parent text,
  macro_id uuid,
  expenses integer,
  cents bigint
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_member_id uuid := public.current_member_id();
begin
  if my_deductions.year is null or my_deductions.year not between 2000 and 2100 then
    raise exception 'invalid_year';
  end if;
  return query
  select l.paid_by_member_id, c.id, c.name, case when c.id <> l.macro_id then m.name end, l.macro_id,
         count(*)::integer, sum(l.cents)::bigint
  from public.analysis_lines(
    v_member_id, make_date(my_deductions.year, 1, 1), make_date(my_deductions.year, 12, 31)
  ) l
  left join public.categories m on m.id = l.macro_id
  left join public.categories c
    on c.id = case when m.deductible_730_default then l.macro_id else l.category_id end
  left join public.members p on p.id = l.paid_by_member_id
  where l.deductible_730
  group by l.paid_by_member_id, p.joined_at, c.id, c.name, m.name, l.macro_id
  order by l.paid_by_member_id <> v_member_id, p.joined_at, l.paid_by_member_id,
           sum(l.cents) desc, c.name;
end;
$$;

comment on function public.my_deductions(integer) is
  'Expenses with the 730 flag of a year by payer and category, whole amounts. Errors: invalid_year.';

-- Grants: the app calls only the functions without a member id.

revoke all on function public.analysis_lines(uuid, date, date) from public, anon, authenticated, service_role;
revoke all on function public.analysis_income(uuid, date, date) from public, anon, authenticated, service_role;
revoke all on function public.analysis_spending(uuid, text, date, date, date)
  from public, anon, authenticated, service_role;
revoke all on function public.member_part(bigint, jsonb, uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function public.counterparty_key(text) from public, anon, authenticated, service_role;
revoke all on function public.my_analysis(date, date, date) from public, anon;
revoke all on function public.my_open_installments() from public, anon;
revoke all on function public.my_recurring(date) from public, anon;
revoke all on function public.set_recurring(text, boolean) from public, anon;
revoke all on function public.my_tag_spending() from public, anon;
revoke all on function public.my_deductions(integer) from public, anon;
grant execute on function public.my_analysis(date, date, date) to authenticated;
grant execute on function public.my_open_installments() to authenticated;
grant execute on function public.my_recurring(date) to authenticated;
grant execute on function public.set_recurring(text, boolean) to authenticated;
grant execute on function public.my_tag_spending() to authenticated;
grant execute on function public.my_deductions(integer) to authenticated;
