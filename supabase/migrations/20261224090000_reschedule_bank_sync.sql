-- Scheduled syncs at Italian times (docs/spec/sincronizzazione.md, 4 and
-- 10): 8:30, 13:10 and 20:10 in Italy, all the year. pg_cron works in UTC,
-- so each job starts at both the UTC hours that can match (standard and
-- summer time) and asks the syncs only at the right one.
--
-- A connection with one sync a day has it in the morning, no longer in the
-- evening. And the rate_limited of the 24 hours after a link no longer
-- lowers the syncs a day: the first download already used the accesses of
-- the bank, so it says nothing about its usual limit.

-- True in the hour of a scheduled sync in Italy (8, 13 and 20): the jobs
-- start twice, an hour apart, and only one of the two is in that hour. Not
-- exposed: only for the jobs and the tests.
create function public.is_bank_sync_hour(at timestamptz)
returns boolean
language sql
stable
set search_path = ''
as $$
  select extract(hour from is_bank_sync_hour.at at time zone 'Europe/Rome') in (8, 13, 20)
$$;

comment on function public.is_bank_sync_hour(timestamptz) is
  'True in the Italian hours of the scheduled syncs (8, 13, 20): the jobs start in both the UTC hours that can match.';

revoke all on function public.is_bank_sync_hour(timestamptz)
  from public, anon, authenticated, service_role;

-- As before, with the run of the day told from the hour in Italy (before 10
-- the morning, before 16 midday, else the evening), and with 1 sync a day
-- in the morning.
create or replace function public.scheduled_bank_connections(at timestamptz)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select c.id
  from public.bank_connections c
  join public.members m on m.id = c.member_id
  cross join lateral (
    select extract(hour from scheduled_bank_connections.at at time zone 'Europe/Rome') as hour
  ) h
  cross join lateral (
    select case
      when h.hour < 10 then 'morning'
      when h.hour < 16 then 'midday'
      else 'evening'
    end as slot
  ) r
  where c.status = 'active'
    and m.left_at is null
    and (
      c.daily_syncs = 3
      or (c.daily_syncs = 2 and r.slot <> 'midday')
      or (c.daily_syncs = 1 and r.slot = 'morning')
    )
    and not exists (
      select 1
      from public.sync_runs sr
      where sr.connection_id = c.id
        and sr.account_id is null
        and sr.status <> 'skipped'
        and sr.started_at > scheduled_bank_connections.at - interval '2 hours'
    )
  order by c.id
$$;

-- As before, except in the 24 hours after the sync of a link.
create or replace function public.lower_daily_syncs()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ok int;
begin
  if new.account_id is not null
    or new.trigger <> 'schedule'
    or old.status <> 'running'
    or new.status not in ('partial', 'error')
    or new.error_code is distinct from 'rate_limited'
  then
    return null;
  end if;

  if exists (
    select 1
    from public.sync_runs sr
    where sr.connection_id = new.connection_id
      and sr.account_id is null
      and sr.trigger = 'link'
      and sr.started_at > new.started_at - interval '24 hours'
      and sr.started_at <= new.started_at
  ) then
    return null;
  end if;

  select count(*)::int
  into v_ok
  from public.sync_runs sr
  where sr.connection_id = new.connection_id
    and sr.account_id is null
    and sr.id <> new.id
    and sr.trigger = 'schedule'
    and sr.status = 'ok'
    and (sr.started_at at time zone 'Europe/Rome')::date
      = (new.started_at at time zone 'Europe/Rome')::date;

  update public.bank_connections c
  set daily_syncs = greatest(1, least(c.daily_syncs, v_ok))
  where c.id = new.connection_id
    and c.daily_syncs <> greatest(1, least(c.daily_syncs, v_ok));

  return null;
end;
$$;

comment on function public.lower_daily_syncs() is
  'Trigger: a scheduled sync ended with rate_limited lowers daily_syncs of its connection to the scheduled syncs ok of that Italian day (at least 1), except in the 24 hours after a link.';

comment on column public.bank_connections.daily_syncs is
  'Scheduled syncs a day: 3 all, 2 morning and evening, 1 morning only. Lowered after rate_limited, except in the 24 hours after a link; back to 3 with a new session.';

-- The connections at 1 learnt it with the old rule: they try again morning
-- and evening, and go back to 1 by themselves if the bank refuses.
update public.bank_connections
set daily_syncs = 2
where daily_syncs = 1;

-- 8:30 in Italy is 6:30 UTC in summer time and 7:30 in standard time;
-- 13:10 and 20:10 are 11:10 and 18:10, or 12:10 and 19:10.
select cron.schedule(
  'bank-sync-morning',
  '30 6,7 * * *',
  'select public.schedule_bank_syncs() where public.is_bank_sync_hour(now())'
);
select cron.schedule(
  'bank-sync',
  '10 11,12,18,19 * * *',
  'select public.schedule_bank_syncs() where public.is_bank_sync_hour(now())'
);
