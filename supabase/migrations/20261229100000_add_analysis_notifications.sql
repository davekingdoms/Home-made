-- Three more notifications (docs/spec/notifiche.md): the month that is
-- over, a category above the usual, and who is added to a piggy bank.

alter table public.notifications drop constraint notifications_kind;
alter table public.notifications add constraint notifications_kind check (kind in (
  'new_movements', 'app_release',
  'share_added', 'share_removed', 'share_changed', 'expense_entered',
  'settlement_paid', 'settlement_received', 'settlement_changed', 'settlement_deleted',
  'settlement_cancelled',
  'initial_balance_set', 'initial_balance_changed', 'initial_balance_none',
  'consent_expiring', 'consent_expired',
  'member_joined', 'member_left', 'default_shares_changed', 'household_renamed',
  'category_renamed', 'category_archived', 'category_merged', 'category_shared',
  'tag_renamed', 'tag_archived', 'tag_merged', 'tag_shared',
  'piggy_bank_added', 'month_closed', 'spending_above'
));

create or replace function public.notification_group(kind text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when notification_group.kind = 'new_movements' then 'movements'
    when notification_group.kind = 'app_release' then 'updates'
    when notification_group.kind = 'month_closed' then 'month'
    when notification_group.kind = 'spending_above' then 'spending'
    when notification_group.kind like 'share\_%'
      or notification_group.kind in ('expense_entered', 'piggy_bank_added') then 'shared'
    when notification_group.kind like 'settlement\_%' or notification_group.kind like 'initial\_balance\_%'
      then 'settlements'
    when notification_group.kind like 'consent\_%' then 'banks'
    when notification_group.kind like 'category\_%' or notification_group.kind like 'tag\_%' then 'categories'
    when notification_group.kind in (
      'member_joined', 'member_left', 'default_shares_changed', 'household_renamed'
    ) then 'household'
  end
$$;

-- Piggy banks: only who is added hears of it

alter table public.notification_changes drop constraint notification_changes_topic;
alter table public.notification_changes add constraint notification_changes_topic check (topic in (
  'share', 'settlement', 'initial_balance', 'member_joined', 'member_left',
  'default_shares', 'household', 'category', 'tag', 'piggy_bank'
));

create function public.record_piggy_bank_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    perform public.record_change(
      'piggy_bank', new.piggy_bank_id, new.member_id, public.current_member_id(), null
    );
  else
    -- Never told; who is back at once was not added.
    perform public.record_change(
      'piggy_bank', old.piggy_bank_id, old.member_id, public.current_member_id(),
      jsonb_build_object('member', true)
    );
  end if;
  return null;
end;
$$;

create trigger piggy_bank_members_record
  after insert or delete on public.piggy_bank_members
  for each row execute function public.record_piggy_bank_change();

-- As before, with the piggy banks.
create or replace function public.notify_household_changes()
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_pair record;
  v_one record;
  v_queued int := 0;
  v_rows int;
begin
  -- One run at a time, or two would tell halves of the same change.
  if not pg_try_advisory_xact_lock(hashtextextended('notify_household_changes', 0)) then
    return 0;
  end if;

  for v_pair in
    select c.member_id, c.actor_member_id
    from public.notification_changes c
    group by c.member_id, c.actor_member_id
    having min(c.changed_at) <= now() - interval '2 minutes'
    order by min(c.changed_at), c.member_id, c.actor_member_id
  loop
    -- Never waits for a member who is changing the same things, who may
    -- need what is taken here: the next run tells it all.
    select count(*) into v_rows
    from (
      select 1
      from public.notification_changes c
      where c.member_id = v_pair.member_id
        and c.actor_member_id = v_pair.actor_member_id
      for update skip locked
    ) free;
    continue when v_rows <> (
      select count(*)
      from public.notification_changes c
      where c.member_id = v_pair.member_id
        and c.actor_member_id = v_pair.actor_member_id
    );

    for v_one in
      with taken as (
        delete from public.notification_changes c
        where c.member_id = v_pair.member_id
          and c.actor_member_id = v_pair.actor_member_id
        returning c.*
      ),
      -- By movement: a part that becomes a line of its own changes nothing
      -- for who has the same share in all. The lines not changed count as
      -- they are, before and after.
      shares as (
        select t.id as transaction_id, t.movement_date, t.amount_cents as whole_cents,
          max(l.counterparty) as counterparty,
          (array_agg(c.xid) filter (where c.object_id is not null))[1] as xid,
          sum(case when c.object_id is null then s.amount_cents else (c.before ->> 'cents')::bigint end)
            as old_cents,
          sum(s.amount_cents) as new_cents,
          t.deleted_at is null
            and t.source = 'manual'
            and t.entered_by_member_id = v_pair.actor_member_id
            and t.paid_by_member_id = v_pair.member_id
            and t.created_at >= min(c.changed_at) as entered
        from public.transactions t
        join public.transaction_lines l on l.transaction_id = t.id
        left join taken c on c.topic = 'share' and c.object_id = l.id
        left join public.line_shares s
          on s.line_id = l.id and s.member_id = v_pair.member_id
          and l.deleted_at is null and t.deleted_at is null
        where t.id in (
          select cl.transaction_id
          from taken x
          join public.transaction_lines cl on cl.id = x.object_id
          where x.topic = 'share'
        )
        group by t.id
      ),
      items (kind, position, data, income) as (
        select 'expense_entered', s.movement_date::text || s.transaction_id::text,
          jsonb_build_object(
            'transaction', s.transaction_id, 'payee', s.counterparty, 'cents', abs(s.whole_cents)
          ),
          s.whole_cents > 0
        from shares s
        where s.entered
        union all
        select
          case
            when s.old_cents is null then 'share_added'
            when s.new_cents is null then 'share_removed'
            else 'share_changed'
          end,
          s.movement_date::text || s.transaction_id::text,
          case
            -- Who is out of an expense no longer sees it: only its date.
            when s.new_cents is null then jsonb_build_object('date', s.movement_date)
            else jsonb_build_object(
              'transaction', s.transaction_id, 'payee', s.counterparty, 'cents', abs(s.new_cents)
            )
          end,
          s.whole_cents > 0
        from shares s
        where not s.entered
          and s.old_cents is distinct from s.new_cents
          -- The same share that goes to another movement in one call.
          and not exists (
            select 1 from shares o
            where o.xid = s.xid
              and o.transaction_id <> s.transaction_id
              and (
                (s.new_cents is null and o.old_cents is null and o.new_cents = s.old_cents)
                or (s.old_cents is null and o.new_cents is null and o.old_cents = s.new_cents)
              )
          )
        union all
        select
          case
            when st.deleted_at is not null then
              case
                when st.payer_transaction_id is null and st.payee_transaction_id is null
                  then 'settlement_deleted'
                else 'settlement_cancelled'
              end
            when c.before is not null then 'settlement_changed'
            when st.payer_member_id = c.actor_member_id then 'settlement_paid'
            else 'settlement_received'
          end,
          st.settled_on::text || st.id::text,
          case
            when st.deleted_at is not null then
              c.before || jsonb_build_object('transaction', case
                when st.payer_member_id = c.member_id then st.payer_transaction_id
                else st.payee_transaction_id
              end)
            when c.before is not null then
              jsonb_build_object(
                'date', c.before ->> 'date', 'cents', st.amount_cents,
                'new_date', nullif(st.settled_on::text, c.before ->> 'date')
              )
            else jsonb_build_object('cents', st.amount_cents)
          end,
          null
        from taken c
        join public.settlements st on st.id = c.object_id
        where c.topic = 'settlement'
          -- Neither gone before being told, nor back as it was.
          and (c.before is not null or st.deleted_at is null)
          and (
            c.before is null
            or st.deleted_at is not null
            or (st.amount_cents, st.settled_on)
              is distinct from ((c.before ->> 'cents')::bigint, (c.before ->> 'date')::date)
          )
        union all
        select
          case
            when not exists (
              select 1 from public.initial_balances o
              where o.household_id = b.household_id and o.amount_cents <> 0
            ) then 'initial_balance_none'
            when c.before is null then 'initial_balance_set'
            else 'initial_balance_changed'
          end,
          '', jsonb_build_object('cents', b.amount_cents), null
        from taken c
        join public.initial_balances b on b.household_id = c.object_id and b.member_id = c.member_id
        where c.topic = 'initial_balance'
          and b.amount_cents is distinct from (c.before ->> 'cents')::bigint
        union all
        select 'member_joined', '', '{}'::jsonb, null
        from taken c
        join public.members m on m.id = c.object_id and m.left_at is null
        where c.topic = 'member_joined'
        union all
        select 'member_left', '', jsonb_build_object('actor', c.before ->> 'name'), null
        from taken c
        where c.topic = 'member_left'
          and not exists (
            select 1 from taken j where j.topic = 'member_joined' and j.object_id = c.object_id
          )
        union all
        select 'default_shares_changed', s.valid_from::text, jsonb_build_object('date', s.valid_from), null
        from taken c
        join public.default_share_sets s on s.id = c.object_id
        where c.topic = 'default_shares'
          and (
            c.before is null
            or not public.weights_equivalent(c.before -> 'weights', (
              select jsonb_agg(jsonb_build_object('member_id', w.member_id, 'weight', w.weight))
              from public.default_share_weights w
              where w.set_id = s.id
            ))
          )
        union all
        select 'household_renamed', '', jsonb_build_object('name', h.name), null
        from taken c
        join public.households h on h.id = c.object_id
        where c.topic = 'household'
          and h.name is distinct from c.before ->> 'name'
        union all
        -- Added, and still there; not who was out for a moment.
        select 'piggy_bank_added', p.name, jsonb_build_object('name', p.name, 'piggy_bank', p.id), null
        from taken c
        join public.piggy_banks p on p.id = c.object_id and p.archived_at is null
        join public.piggy_bank_members pm on pm.piggy_bank_id = p.id and pm.member_id = c.member_id
        where c.topic = 'piggy_bank'
          and c.before is null
        union all
        select x.topic || '_' || x.what, x.name,
          jsonb_build_object('name', x.name, 'old_name', x.old_name, 'into', x.into_name), null
        from (
          select c.topic, o.name, c.before ->> 'name' as old_name, o.into_name,
            case
              when o.archived and not (c.before ->> 'archived')::boolean then
                case when c.before ->> 'scope' = 'personal' then null
                  when o.into_name is not null then 'merged'
                  -- With its macro.
                  when exists (
                    select 1 from taken p
                    join public.categories pc on pc.id = p.object_id
                    where p.topic = 'category' and p.object_id = o.parent_id
                      and pc.archived_at is not null
                      and not (p.before ->> 'archived')::boolean
                  ) then null
                  else 'archived'
                end
              when o.archived then null
              when c.before ->> 'scope' = 'personal' then 'shared'
              when o.name <> c.before ->> 'name' then 'renamed'
            end as what
          from taken c
          join (
            select 'category' as topic, k.id, k.name, k.parent_id, k.archived_at is not null as archived,
              (select i.name from public.categories i where i.id = k.merged_into_id) as into_name
            from public.categories k
            union all
            select 'tag', g.id, g.name, null, g.archived_at is not null,
              (select t.before ->> 'into' from taken t where t.topic = 'tag' and t.object_id = g.id)
            from public.tags g
          ) o on o.topic = c.topic and o.id = c.object_id
        ) x
        where x.what is not null
      )
      select m.user_id, i.kind,
        jsonb_strip_nulls(
          jsonb_build_object(
            'actor', coalesce(
              (
                select p.display_name
                from public.members a
                join public.profiles p on p.id = a.user_id
                where a.id = v_pair.actor_member_id
              ),
              -- Taken when they left.
              (array_agg(i.data order by i.position))[1] ->> 'actor'
            ),
            'count', count(*),
            'income', nullif(bool_and(i.income), false),
            'mixed', nullif(bool_or(i.income) and not bool_and(i.income), false)
          )
          || case
            when count(*) = 1 then (array_agg(i.data))[1] - 'actor'
            else '{}'::jsonb
          end
        ) as data
      from items i
      join public.members m on m.id = v_pair.member_id and m.left_at is null
      group by m.user_id, i.kind
      order by i.kind
    loop
      if public.enqueue_notification(v_one.user_id, v_one.kind, v_one.data) then
        v_queued := v_queued + 1;
      end if;
    end loop;
  end loop;

  if v_queued > 0 then
    perform public.request_notifications();
  end if;
  return v_queued;
end;
$$;

-- Analysis

-- After the morning sync of the day today (in Italy). On the 1st, to each
-- member with expenses in the month before: it is over. Every day, to each
-- member the macros whose own spending of the month is already above the
-- average of the whole months before (up to six, at least three) by 20% and
-- 20 EUR: together, and each one once a month. A macro counts with expenses
-- in at least three of those months: what is bought now and then has no
-- usual. The numbers are the ones of "Personale" in G1. Returns how many
-- notifications are queued.
create function public.notify_analysis(today date)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_first date := date_trunc('month', notify_analysis.today)::date;
  v_one record;
  v_queued int := 0;
begin
  if notify_analysis.today = v_first then
    for v_one in
      select m.user_id, to_char(v_first - 1, 'YYYY-MM') as month
      from public.members m
      where m.left_at is null
        and m.user_id is not null
        and exists (
          select 1
          from public.analysis_lines(m.id, (v_first - interval '1 month')::date, v_first - 1) l
          where l.own_cents is not null
        )
        and not exists (
          select 1 from public.notifications n
          where n.user_id = m.user_id
            and n.kind = 'month_closed'
            and n.data ->> 'month' = to_char(v_first - 1, 'YYYY-MM')
        )
      order by m.user_id
    loop
      if public.enqueue_notification(
        v_one.user_id, 'month_closed', jsonb_build_object('month', v_one.month)
      ) then
        v_queued := v_queued + 1;
      end if;
    end loop;
  end if;

  for v_one in
    with people as (
      select m.id, m.user_id, b.first_day, b.months
      from public.members m
      cross join lateral (
        select min(x.first_day) as first_day, count(*) as months
        from (
          select (v_first - interval '1 month' * n)::date as first_day from generate_series(1, 6) as n
        ) x
        where x.first_day >= m.start_date
      ) b
      where m.left_at is null
        and m.user_id is not null
        and b.months >= 3
    ),
    by_month as (
      select p.user_id, p.months as whole_months, l.macro_id,
        date_trunc('month', l.movement_date)::date as month, sum(l.own_cents) as cents
      from people p
      cross join lateral public.analysis_lines(p.id, p.first_day, notify_analysis.today) l
      where l.own_cents is not null
        and l.macro_id is not null
      group by p.user_id, p.months, l.macro_id, date_trunc('month', l.movement_date)
    ),
    macros as (
      select b.user_id, b.macro_id,
        coalesce(sum(b.cents) filter (where b.month = v_first), 0) as cents,
        round(coalesce(sum(b.cents) filter (where b.month < v_first), 0) / b.whole_months) as average,
        -- Not the ones with only refunds.
        count(*) filter (where b.month < v_first and b.cents > 0) as months
      from by_month b
      group by b.user_id, b.whole_months, b.macro_id
    )
    select a.user_id, count(*) as count,
      jsonb_agg(
        jsonb_build_object('id', a.macro_id, 'name', c.name) order by a.cents - a.average desc, c.name
      ) as categories
    from macros a
    join public.categories c on c.id = a.macro_id
    where a.months >= 3
      and a.average > 0
      and a.cents - a.average >= 2000
      and a.cents * 5 >= a.average * 6
      and not exists (
        select 1 from public.notifications n
        where n.user_id = a.user_id
          and n.kind = 'spending_above'
          and n.data ->> 'month' = to_char(v_first, 'YYYY-MM')
          and n.data -> 'categories' @> jsonb_build_array(jsonb_build_object('id', a.macro_id))
      )
    group by a.user_id
    order by a.user_id
  loop
    if public.enqueue_notification(v_one.user_id, 'spending_above', jsonb_build_object(
      'month', to_char(v_first, 'YYYY-MM'), 'count', v_one.count, 'categories', v_one.categories
    )) then
      v_queued := v_queued + 1;
    end if;
  end loop;

  if v_queued > 0 then
    perform public.request_notifications();
  end if;
  return v_queued;
end;
$$;

comment on function public.notify_analysis(date) is
  'After the morning sync: queues the month that is over, on the 1st, and the categories above the usual, each once a month; returns how many.';

revoke all on function public.record_piggy_bank_change() from public, anon, authenticated, service_role;
revoke all on function public.notify_analysis(date) from public, anon, authenticated, service_role;

-- With the consents, 25 minutes after the morning sync (UTC, at both the
-- hours that can match).
select cron.schedule(
  'notify-analysis',
  '55 6,7 * * *',
  $$select public.notify_analysis((now() at time zone 'Europe/Rome')::date) where public.is_bank_sync_hour(now())$$
);
