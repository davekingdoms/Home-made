-- Daily syncs of a connection (docs/spec/sincronizzazione.md, 4 and 10):
-- the banks limit the accesses without the user, each in its own way, so
-- every connection learns its own limit, for any bank. A scheduled sync
-- that ends with rate_limited lowers the syncs a day of its connection to
-- the scheduled syncs ok on that Italian day (at least 1); the limit never
-- goes up by itself and is back to 3 with a new consent (a new session).
-- The jobs stay as they are: schedule_bank_syncs tells the run of the day
-- from the hour in UTC and asks only the connections that have it.
--
-- Errors and warnings are only keys, never a value.

alter table public.bank_connections
  add column daily_syncs smallint not null default 3
    constraint bank_connections_daily_syncs check (daily_syncs between 1 and 3);

comment on column public.bank_connections.daily_syncs is
  'Scheduled syncs a day: 3 all, 2 morning and evening, 1 evening only. Lowered after rate_limited, back to 3 with a new session.';

-- After the row of a connection of a scheduled sync ends with rate_limited
-- (partial or error): the syncs a day of the connection become the
-- scheduled syncs ok of the connection started on the same Italian day,
-- this one left out, at least 1 and never more than before. The syncs by
-- hand, of a link and of the admin script never lower it.
create function public.lower_daily_syncs()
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
  'Trigger: a scheduled sync ended with rate_limited lowers daily_syncs of its connection to the scheduled syncs ok of that Italian day (at least 1).';

create trigger sync_runs_lower_daily_syncs
  after update of status on public.sync_runs
  for each row
  execute function public.lower_daily_syncs();

-- A new session (a new link or a renewed consent) starts again from 3.
create function public.reset_daily_syncs()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.session_id is distinct from old.session_id then
    new.daily_syncs := 3;
  end if;
  return new;
end;
$$;

comment on function public.reset_daily_syncs() is
  'Trigger: a connection with a new session_id is back to 3 syncs a day.';

create trigger bank_connections_reset_daily_syncs
  before update of session_id on public.bank_connections
  for each row
  execute function public.reset_daily_syncs();

-- The connections a scheduled sync at `at` asks: active, of an active
-- member, with no sync started in the 2 hours before (a skipped row does
-- not count), and with this run of the day among theirs. The run comes from
-- the hour in UTC of the jobs (6, 12, 19): before 10 the morning, before 16
-- midday, else the evening. 3 syncs a day: all; 2: morning and evening; 1:
-- the evening. In the order of the ids. Not exposed: only for
-- schedule_bank_syncs and the tests.
create function public.scheduled_bank_connections(at timestamptz)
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
    select case
      when extract(hour from scheduled_bank_connections.at at time zone 'UTC') < 10 then 'morning'
      when extract(hour from scheduled_bank_connections.at at time zone 'UTC') < 16 then 'midday'
      else 'evening'
    end as slot
  ) r
  where c.status = 'active'
    and m.left_at is null
    and (
      c.daily_syncs = 3
      or (c.daily_syncs = 2 and r.slot <> 'midday')
      or (c.daily_syncs = 1 and r.slot = 'evening')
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

comment on function public.scheduled_bank_connections(timestamptz) is
  'Connections a scheduled sync at the given time asks: active, member active, no sync in the 2 hours before, the run among its daily_syncs.';

-- Asks eb-sync, with request_bank_sync, to sync the connections chosen by
-- scheduled_bank_connections(now()). The limit of the banks is learnt by
-- each connection (daily_syncs), for any bank: three syncs and a link are
-- no longer assumed to stay within it. The rest (missing credentials, a
-- consent expired at the bank) is up to eb-sync and its codes in sync_runs.
--
-- Each request runs in its own block: the error of a connection becomes a
-- warning with only its code, and the next connections are asked anyway.
-- The function never ends with an error: it would roll back the requests
-- already queued by pg_net, which leave only at the commit. Returns the
-- number of requests queued.
create or replace function public.schedule_bank_syncs()
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_connection_id uuid;
  v_requested int := 0;
begin
  for v_connection_id in
    select s.id from public.scheduled_bank_connections(now()) as s (id)
  loop
    begin
      perform public.request_bank_sync(v_connection_id, 'schedule');
      v_requested := v_requested + 1;
    exception
      when others then
        -- Only a key: never the raw message, which could carry a value.
        raise warning '%',
          case when sqlerrm ~ '^[a-z_]{1,40}$' then sqlerrm else 'internal' end;
    end;
  end loop;

  return v_requested;
end;
$$;

comment on function public.schedule_bank_syncs() is
  'Scheduled syncs: requests eb-sync for the connections of scheduled_bank_connections(now()); returns how many. Never raises.';

-- Only the jobs and the service role call schedule_bank_syncs (as before);
-- the trigger functions and the choice of the connections nobody else, the
-- service role neither.
revoke all on function public.lower_daily_syncs() from public, anon, authenticated, service_role;
revoke all on function public.reset_daily_syncs() from public, anon, authenticated, service_role;
revoke all on function public.scheduled_bank_connections(timestamptz)
  from public, anon, authenticated, service_role;
