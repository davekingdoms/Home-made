-- The reminders of the animals in the morning (docs/spec/notifiche.md): the
-- days before each one asks for, and the day it is due. Only for the
-- households that turned the feature on, while it is still being built.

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
  'piggy_bank_added', 'month_closed', 'spending_above', 'pet_reminders'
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
    when notification_group.kind = 'pet_reminders' then 'pets'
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

-- To every active member, whoever added the reminder: one notification a
-- day with all of them. Returns how many notifications are queued.
create function public.notify_pet_reminders(today date)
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
    with due as (
      select r.household_id, r.name, r.due_date, r.due_time, r.id,
        p.id as pet_id, p.name as pet_name,
        r.due_date - notify_pet_reminders.today as days
      from public.pet_reminders r
      join public.pets p on p.id = r.pet_id and p.deleted_at is null
      join public.development_features f
        on f.household_id = r.household_id and f.feature = 'pets'
      where r.closed_at is null
        and r.deleted_at is null
        -- Null is never, not even on the day.
        and r.notify_days_before is not null
        and r.due_date - notify_pet_reminders.today in (0, r.notify_days_before)
    ),
    told as (
      select d.household_id,
        case
          when count(*) = 1 then jsonb_strip_nulls((array_agg(jsonb_build_object(
            'pet', d.pet_id, 'pet_name', d.pet_name, 'name', d.name, 'days', d.days,
            'time', to_char(d.due_time, 'HH24:MI')
          )))[1])
          else jsonb_build_object('today', count(*) filter (where d.days = 0))
        end || jsonb_build_object('date', notify_pet_reminders.today, 'count', count(*)) as data
      from due d
      group by d.household_id
    )
    select m.user_id, t.data
    from told t
    join public.members m on m.household_id = t.household_id
    where m.left_at is null
      and m.user_id is not null
      and not exists (
        select 1 from public.notifications n
        where n.user_id = m.user_id
          and n.kind = 'pet_reminders'
          and n.data ->> 'date' = notify_pet_reminders.today::text
      )
    order by m.user_id
  loop
    if public.enqueue_notification(v_one.user_id, 'pet_reminders', v_one.data) then
      v_queued := v_queued + 1;
    end if;
  end loop;

  if v_queued > 0 then
    perform public.request_notifications();
  end if;
  return v_queued;
end;
$$;

comment on function public.notify_pet_reminders(date) is
  'In the morning: queues the reminders of the animals due today or in the days each one asks for, once a day; returns how many notifications.';

revoke all on function public.notify_pet_reminders(date) from public, anon, authenticated, service_role;

-- At 8:00 in Italy: UTC, at both the hours that can match.
select cron.schedule(
  'notify-pets',
  '0 6,7 * * *',
  $$select public.notify_pet_reminders((now() at time zone 'Europe/Rome')::date) where extract(hour from now() at time zone 'Europe/Rome') = 8$$
);
