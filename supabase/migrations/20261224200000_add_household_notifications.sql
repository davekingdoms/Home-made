-- Notifications of what the other members do and of the consents of the
-- banks (docs/spec/notifiche.md): shared expenses, settlements and initial
-- balance, household, shared categories and tags.
--
-- The triggers only write down what changed and how it was before. Two
-- minutes after the first change of a member, a job compares it with how
-- things are now and queues one notification for each person and kind: many
-- expenses are one notification, and what was undone is none.
--
-- Only what a signed-in member does counts: the syncs, the jobs and the
-- automatic matches have no author.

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
  'tag_renamed', 'tag_archived', 'tag_merged', 'tag_shared'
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
    when notification_group.kind like 'share\_%' or notification_group.kind = 'expense_entered' then 'shared'
    when notification_group.kind like 'settlement\_%' or notification_group.kind like 'initial\_balance\_%'
      then 'settlements'
    when notification_group.kind like 'consent\_%' then 'banks'
    when notification_group.kind like 'category\_%' or notification_group.kind like 'tag\_%' then 'categories'
    when notification_group.kind in (
      'member_joined', 'member_left', 'default_shares_changed', 'household_renamed'
    ) then 'household'
  end
$$;

-- Changes to tell

create table public.notification_changes (
  topic text not null
    constraint notification_changes_topic check (topic in (
      'share', 'settlement', 'initial_balance', 'member_joined', 'member_left',
      'default_shares', 'household', 'category', 'tag'
    )),
  -- The line, settlement, household, member, version, category or tag.
  object_id uuid not null,
  -- Who hears of it, and who did it.
  member_id uuid not null references public.members (id) on delete cascade,
  actor_member_id uuid not null references public.members (id) on delete cascade,
  -- How it was before the first change; null when it did not exist.
  before jsonb,
  changed_at timestamptz not null default now(),
  -- A share that goes from a line to another in one call was not touched.
  xid xid8 not null default pg_current_xact_id(),
  primary key (topic, object_id, member_id)
);

comment on table public.notification_changes is
  'What a member changed in the last minutes and the others have to hear; emptied by notify_household_changes. Not exposed to the app.';

create index notification_changes_member_id on public.notification_changes (member_id);
create index notification_changes_actor_member_id on public.notification_changes (actor_member_id);
create index notification_changes_changed_at on public.notification_changes (changed_at);

alter table public.notification_changes enable row level security;
revoke all on table public.notification_changes from public, anon, authenticated;

-- Writes a change down for one member. The first state before wins; the
-- last author signs. Who acts on something knows how it is: nothing to
-- tell them anymore.
create function public.record_change(
  p_topic text, p_object_id uuid, p_member_id uuid, p_actor_member_id uuid, p_before jsonb
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_actor_member_id is null or p_member_id is null then
    return;
  end if;
  if p_actor_member_id = p_member_id then
    delete from public.notification_changes c
    where c.topic = p_topic and c.object_id = p_object_id and c.member_id = p_member_id;
    return;
  end if;
  insert into public.notification_changes (topic, object_id, member_id, actor_member_id, before)
  values (p_topic, p_object_id, p_member_id, p_actor_member_id, p_before)
  on conflict (topic, object_id, member_id) do update
    set actor_member_id = excluded.actor_member_id;
end;
$$;

-- The same for every active member of a household.
create function public.record_household_change(
  p_topic text, p_object_id uuid, p_household_id uuid, p_actor_member_id uuid, p_before jsonb
)
returns void
language sql
security definer
set search_path = ''
as $$
  select public.record_change(p_topic, p_object_id, m.id, p_actor_member_id, p_before)
  from public.members m
  where m.household_id = p_household_id
    and m.left_at is null
  order by m.id
$$;

-- Shares: added, removed, changed; also with the line that goes or comes back.
create function public.record_share_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := public.current_member_id();
  v_line_id uuid := case when tg_op = 'DELETE' then old.line_id else new.line_id end;
  v_member_id uuid := case when tg_op = 'DELETE' then old.member_id else new.member_id end;
begin
  if v_actor is null
    or exists (
      select 1
      from public.transaction_lines l
      join public.transactions t on t.id = l.transaction_id
      where l.id = v_line_id
        and (l.deleted_at is not null or t.deleted_at is not null)
    )
  then
    return null;
  end if;
  perform public.record_change(
    'share', v_line_id, v_member_id, v_actor,
    case when tg_op <> 'INSERT' then jsonb_build_object('cents', old.amount_cents) end
  );
  return null;
end;
$$;

create trigger line_shares_record_insert_delete
  after insert or delete on public.line_shares
  for each row execute function public.record_share_change();
create trigger line_shares_record_update
  after update on public.line_shares
  for each row when (old.amount_cents is distinct from new.amount_cents)
  execute function public.record_share_change();

create function public.record_line_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := public.current_member_id();
begin
  if v_actor is null then
    return null;
  end if;
  if tg_op = 'INSERT' then
    -- An expense entered for another member, who may have no share.
    if new.paid_by_member_id <> v_actor and exists (
      select 1 from public.transactions t
      where t.id = new.transaction_id and t.entered_by_member_id = v_actor
    ) then
      perform public.record_change('share', new.id, new.paid_by_member_id, v_actor, null);
    end if;
    return null;
  end if;
  perform public.record_change(
    'share', new.id, s.member_id, v_actor,
    case when old.deleted_at is null then jsonb_build_object('cents', s.amount_cents) end
  )
  from public.line_shares s
  where s.line_id = new.id;
  return null;
end;
$$;

create trigger transaction_lines_record_insert
  after insert on public.transaction_lines
  for each row execute function public.record_line_change();
create trigger transaction_lines_record_delete
  after update of deleted_at on public.transaction_lines
  for each row when ((old.deleted_at is null) <> (new.deleted_at is null))
  execute function public.record_line_change();

-- A manual movement deleted, or back, with its lines as they are.
create function public.record_transaction_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := public.current_member_id();
begin
  if v_actor is null then
    return null;
  end if;
  perform public.record_change(
    'share', l.id, s.member_id, v_actor,
    case when old.deleted_at is null then jsonb_build_object('cents', s.amount_cents) end
  )
  from public.transaction_lines l
  join public.line_shares s on s.line_id = l.id
  where l.transaction_id = new.id
    and l.deleted_at is null
  order by l.id, s.member_id;
  return null;
end;
$$;

create trigger transactions_record_delete
  after update of deleted_at on public.transactions
  for each row when ((old.deleted_at is null) <> (new.deleted_at is null))
  execute function public.record_transaction_change();

-- Settlements, for the other of the two members.
create function public.record_settlement_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := public.current_member_id();
begin
  if v_actor is null or v_actor not in (new.payer_member_id, new.payee_member_id) then
    return null;
  end if;
  perform public.record_change(
    'settlement', new.id, x.member_id, v_actor,
    case when tg_op = 'UPDATE' and old.deleted_at is null then
      jsonb_build_object('cents', old.amount_cents, 'date', old.settled_on)
    end
  )
  from (values (new.payer_member_id), (new.payee_member_id)) as x (member_id);
  return null;
end;
$$;

create trigger settlements_record_insert
  after insert on public.settlements
  for each row execute function public.record_settlement_change();
create trigger settlements_record_update
  after update on public.settlements
  for each row when (
    (old.amount_cents, old.settled_on, old.deleted_at is null)
      is distinct from (new.amount_cents, new.settled_on, new.deleted_at is null)
  )
  execute function public.record_settlement_change();

-- Initial balance: each member hears of their own.
create function public.record_initial_balance_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.record_change(
    'initial_balance', new.household_id, new.member_id, public.current_member_id(),
    case when tg_op = 'UPDATE' then jsonb_build_object('cents', old.amount_cents) end
  );
  return null;
end;
$$;

create trigger initial_balances_record_insert
  after insert on public.initial_balances
  for each row execute function public.record_initial_balance_change();
create trigger initial_balances_record_update
  after update on public.initial_balances
  for each row when (old.amount_cents is distinct from new.amount_cents)
  execute function public.record_initial_balance_change();

-- Household: who joins, who leaves (with the name, which may go away with
-- the account), its name, its default shares.
create function public.record_member_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    perform public.record_household_change('member_joined', new.id, new.household_id, new.id, null);
  else
    perform public.record_household_change(
      'member_left', new.id, new.household_id, new.id,
      jsonb_build_object('name', (select p.display_name from public.profiles p where p.id = new.user_id))
    );
  end if;
  return null;
end;
$$;

create trigger members_record_insert
  after insert on public.members
  for each row execute function public.record_member_change();
create trigger members_record_leave
  after update of left_at on public.members
  for each row when (old.left_at is null and new.left_at is not null)
  execute function public.record_member_change();

create function public.record_household_name_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.record_household_change(
    'household', new.id, new.id, public.current_member_id(), jsonb_build_object('name', old.name)
  );
  return null;
end;
$$;

create trigger households_record_name
  after update of name on public.households
  for each row when (old.name is distinct from new.name)
  execute function public.record_household_name_change();

-- Only the versions a member saves; the weight that a new member gets in
-- them is part of joining. A version saved again loses its weights and gets
-- the new ones: what it had is in the first of the two.
create function public.record_default_shares_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := public.current_member_id();
begin
  if v_actor is null then
    return null;
  end if;
  perform public.record_household_change(
    'default_shares', s.id, s.household_id, v_actor,
    case when tg_op = 'DELETE' then jsonb_build_object('weights', c.weights) end
  )
  from (
    select w.set_id,
      jsonb_agg(jsonb_build_object('member_id', w.member_id, 'weight', w.weight)) as weights
    from changed w
    group by w.set_id
  ) c
  join public.default_share_sets s on s.id = c.set_id
  where s.reason = 'manual'
    and s.created_by_member_id = v_actor;
  return null;
end;
$$;

create trigger default_share_weights_record_delete
  after delete on public.default_share_weights
  referencing old table as changed
  for each statement execute function public.record_default_shares_change();
create trigger default_share_weights_record_insert
  after insert on public.default_share_weights
  referencing new table as changed
  for each statement execute function public.record_default_shares_change();

-- Shared categories and tags; the topic is the argument of the trigger.
create function public.record_category_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.record_household_change(
    tg_argv[0], new.id, new.household_id, public.current_member_id(),
    jsonb_build_object(
      'name', old.name, 'scope', old.scope, 'archived', old.archived_at is not null
    )
  );
  return null;
end;
$$;

create trigger categories_record
  after update on public.categories
  for each row when (
    new.scope = 'shared'
    and (old.name, old.scope, old.archived_at is null)
      is distinct from (new.name, new.scope, new.archived_at is null)
  )
  execute function public.record_category_change('category');
create trigger tags_record
  after update on public.tags
  for each row when (
    new.scope = 'shared'
    and (old.name, old.scope, old.archived_at is null)
      is distinct from (new.name, new.scope, new.archived_at is null)
  )
  execute function public.record_category_change('tag');

-- As before, and the change says where the tag went: a tag, unlike a
-- category, does not keep it.
create or replace function public.merge_tags(from_id uuid, into_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_member_id uuid := public.current_member_id();
  v_household_id uuid := public.current_household_id();
  v_from public.tags%rowtype;
  v_into public.tags%rowtype;
begin
  if v_member_id is null then
    raise exception 'not_member';
  end if;

  -- Both locked, as in merge_categories.
  perform 1
  from public.tags t
  where t.id in (merge_tags.from_id, merge_tags.into_id)
    and t.household_id = v_household_id
  order by t.id
  for update;

  select t.* into v_from
  from public.tags t
  where t.id = merge_tags.from_id
    and t.household_id = v_household_id
    and (t.scope = 'shared' or t.owner_member_id = v_member_id);

  select t.* into v_into
  from public.tags t
  where t.id = merge_tags.into_id
    and t.household_id = v_household_id
    and (t.scope = 'shared' or t.owner_member_id = v_member_id);

  if v_from.id is null
    or v_into.id is null
    or v_from.id = v_into.id
    or (v_from.scope = 'shared' and v_into.scope = 'personal')
    or v_from.archived_at is not null
    or v_into.archived_at is not null
  then
    raise exception 'tag_not_mergeable';
  end if;

  update public.transaction_lines l
  set position = l.position
  where exists (
    select 1 from public.line_tags lt where lt.line_id = l.id and lt.tag_id = v_from.id
  );

  insert into public.line_tags (line_id, tag_id)
  select lt.line_id, v_into.id
  from public.line_tags lt
  where lt.tag_id = v_from.id
  on conflict (line_id, tag_id) do nothing;

  delete from public.line_tags lt where lt.tag_id = v_from.id;

  update public.tags t
  set archived_at = now()
  where t.id = v_from.id;

  update public.notification_changes c
  set before = c.before || jsonb_build_object('into', v_into.name)
  where c.topic = 'tag'
    and c.object_id = v_from.id;
end;
$$;

-- From the changes to the notifications

-- Queues the notifications of the changes of who started at least two
-- minutes ago; returns how many. A change that is no longer one, because
-- it was undone, goes away in silence.
create function public.notify_household_changes()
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

comment on function public.notify_household_changes() is
  'Queues what the members changed at least two minutes ago for the others, one notification for person, author and kind; returns how many.';

-- Consents of the banks, only for their owner: within seven days of the end
-- and when it is over, once each. A renewal has another end, so it starts
-- again. The queue keeps 30 days: what is older than a week is not told.
create function public.notify_bank_consents()
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_one record;
  v_queued int := 0;
begin
  for v_one in
    select x.*
    from (
      select m.user_id, c.id, c.aspsp_name, c.valid_until,
        case
          when c.status = 'expired'
            or (c.status = 'revoked' and c.last_error = 'consent_revoked')
            or (c.status = 'active' and c.valid_until <= now())
            then 'consent_expired'
          when c.status = 'active' then 'consent_expiring'
        end as kind,
        (c.valid_until at time zone 'Europe/Rome')::date
          - (now() at time zone 'Europe/Rome')::date as days,
        case when c.status = 'revoked' then c.updated_at else c.valid_until end as ended_at
      from public.bank_connections c
      join public.members m on m.id = c.member_id and m.left_at is null
      where exists (
        select 1 from public.accounts a
        where a.connection_id = c.id and a.archived_at is null
      )
    ) x
    where x.valid_until is not null
      and (
        (x.kind = 'consent_expiring' and x.days <= 7)
        or (x.kind = 'consent_expired' and x.ended_at > now() - interval '7 days')
      )
      and not exists (
        select 1 from public.notifications n
        where n.user_id = x.user_id
          and n.kind = x.kind
          and n.data ->> 'connection' = x.id::text
          and (n.data ->> 'until')::timestamptz = x.valid_until
      )
    order by x.user_id, x.aspsp_name, x.id
  loop
    if public.enqueue_notification(v_one.user_id, v_one.kind, jsonb_strip_nulls(jsonb_build_object(
      'bank', v_one.aspsp_name, 'connection', v_one.id, 'until', v_one.valid_until,
      'days', case when v_one.kind = 'consent_expiring' then v_one.days end
    ))) then
      v_queued := v_queued + 1;
    end if;
  end loop;

  if v_queued > 0 then
    perform public.request_notifications();
  end if;
  return v_queued;
end;
$$;

comment on function public.notify_bank_consents() is
  'After the morning sync: queues the consents that end within seven days or are over, once each; returns how many.';

-- Grants

revoke all on function public.record_change(text, uuid, uuid, uuid, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.record_household_change(text, uuid, uuid, uuid, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.record_share_change() from public, anon, authenticated, service_role;
revoke all on function public.record_line_change() from public, anon, authenticated, service_role;
revoke all on function public.record_transaction_change() from public, anon, authenticated, service_role;
revoke all on function public.record_settlement_change() from public, anon, authenticated, service_role;
revoke all on function public.record_initial_balance_change() from public, anon, authenticated, service_role;
revoke all on function public.record_member_change() from public, anon, authenticated, service_role;
revoke all on function public.record_household_name_change() from public, anon, authenticated, service_role;
revoke all on function public.record_default_shares_change() from public, anon, authenticated, service_role;
revoke all on function public.record_category_change() from public, anon, authenticated, service_role;
revoke all on function public.notify_household_changes() from public, anon, authenticated, service_role;
revoke all on function public.notify_bank_consents() from public, anon, authenticated, service_role;

-- Jobs (UTC): every minute what is two minutes old; the consents 25 minutes
-- after the morning sync, at both the hours that can match.
select cron.schedule(
  'notify-changes',
  '* * * * *',
  $$select public.notify_household_changes() where exists (select 1 from public.notification_changes where changed_at <= now() - interval '2 minutes')$$
);
select cron.schedule(
  'notify-consents',
  '55 6,7 * * *',
  'select public.notify_bank_consents() where public.is_bank_sync_hour(now())'
);
-- A job each minute writes a row each minute.
select cron.schedule(
  'notify-cleanup-runs',
  '50 3 * * *',
  $$delete from cron.job_run_details where end_time < now() - interval '7 days'$$
);
