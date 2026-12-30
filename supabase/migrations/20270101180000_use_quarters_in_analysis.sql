-- The months of G1.5 (docs/spec/analisi.md) are the ones of a calendar quarter
-- (Q1 January - March, and so on), no longer the last three: the quarter in
-- which the period ends, up to the current month. The rest of the function is
-- as in 20261227100000_add_analysis.sql.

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
--   months           [{month, cents}] the calendar quarter in which the
--                    period (or today) ends: its months from the start date
--                    up to the current one;
--   categories       [{id, name, cents, difference_cents}] by macro, the
--                    highest first; difference_cents as above.
create or replace function public.analysis_spending(member_id uuid, view text, from_date date, to_date date, today date)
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
      date_trunc('quarter', p.until)::date as chart_first,
      (date_trunc('quarter', p.until) + interval '3 months - 1 day')::date as chart_last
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
          and g.month <= greatest(p.until, analysis_spending.today)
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
