-- Push notifications (docs/spec/notifiche.md): the queue, the choices of
-- the account, the new movements of the scheduled syncs, the versions of the
-- app. The Edge Function notify writes the texts and sends them with FCM.
--
-- As for the bank sync: the errors are only keys, never a value, and the
-- jobs run as the owner of the functions.

-- Queue

create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  kind text not null
    constraint notifications_kind check (kind in ('new_movements', 'app_release')),
  -- What the text needs, by kind: {count} or {version, url}.
  data jsonb not null default '{}'
    constraint notifications_data_object check (jsonb_typeof(data) = 'object'),
  status text not null default 'pending'
    constraint notifications_status check (status in ('pending', 'sent', 'no_device', 'failed')),
  attempts smallint not null default 0,
  -- Not sent before; a claim moves it forward, so a lost send starts again.
  next_attempt_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  finished_at timestamptz
);

comment on table public.notifications is
  'Push notifications to send and sent, one for each person; kept 30 days. Not exposed to the app.';

create index notifications_user_id on public.notifications (user_id);
create index notifications_pending on public.notifications (next_attempt_at) where status = 'pending';

alter table public.notifications enable row level security;
revoke all on table public.notifications from public, anon, authenticated;

-- Versions of the app

create table public.app_releases (
  -- The build number of Android: it always grows. The name is the version
  -- people read (0.6.0).
  build int primary key constraint app_releases_build check (build > 0),
  name text not null constraint app_releases_name check (name ~ '^[0-9]+\.[0-9]+\.[0-9]+$'),
  -- Where the build is installed from; null when it is not known.
  url text constraint app_releases_url check (url ~ '^https://[^[:space:]]+$'),
  released_at timestamptz not null default now()
);

comment on table public.app_releases is
  'Versions of the app sent to the household, written by the release workflow.';

alter table public.app_releases enable row level security;
revoke all on table public.app_releases from public, anon, authenticated;
grant select on table public.app_releases to authenticated;
create policy app_releases_select on public.app_releases
  for select to authenticated using (true);

-- Queueing

-- The group of the settings (I11) of a kind, as in the preferences of the
-- account: notifications.<group>.
create function public.notification_group(kind text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case notification_group.kind
    when 'new_movements' then 'movements'
    when 'app_release' then 'updates'
  end
$$;

-- Puts a notification in the queue, unless the person turned its group off
-- ("off"; any other value, or none, is on). Returns whether it is queued.
create function public.enqueue_notification(user_id uuid, kind text, data jsonb)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  if exists (
    select 1
    from public.user_settings s
    where s.user_id = enqueue_notification.user_id
      and s.preferences ->> ('notifications.' || public.notification_group(enqueue_notification.kind)) = 'off'
  ) then
    return false;
  end if;
  insert into public.notifications (user_id, kind, data)
  values (enqueue_notification.user_id, enqueue_notification.kind, enqueue_notification.data);
  return true;
end;
$$;

comment on function public.enqueue_notification(uuid, text, jsonb) is
  'Queues a push notification, unless the person turned its group off; returns whether it is queued.';

-- Starts notify with an HTTP request of pg_net, sent at the commit, with
-- the URL and the secret of the jobs of Vault, as request_bank_sync. It
-- never raises: the queue stays, and the next job asks again.
create function public.request_notifications()
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_url text;
  v_secret text;
begin
  select btrim(s.decrypted_secret) into v_url
  from vault.decrypted_secrets s
  where s.name = 'project_url';
  select s.decrypted_secret into v_secret
  from vault.decrypted_secrets s
  where s.name = 'sync_cron_secret';
  if v_url is null or v_url !~ '^https?://[^/[:space:]]+/*$' then
    raise warning 'project_url_missing';
    return false;
  end if;
  if coalesce(v_secret, '') = '' then
    raise warning 'sync_secret_missing';
    return false;
  end if;

  perform net.http_post(
    url := regexp_replace(v_url, '/+$', '') || '/functions/v1/notify',
    body := '{}'::jsonb,
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-sync-secret', v_secret)
  );
  return true;
exception
  when others then
    raise warning 'internal';
    return false;
end;
$$;

comment on function public.request_notifications() is
  'Asks notify to send the queue (pg_net, secret from Vault). Never raises.';

-- New movements

-- When the syncs of a connection were told to its owner.
alter table public.sync_runs add column notified_at timestamptz;

comment on column public.sync_runs.notified_at is
  'Scheduled syncs, row of the connection: when their new movements were counted for the notification.';

-- One notification for each person with all the movements that the
-- scheduled syncs of the last hour brought, of all the banks together. The
-- movements that are only transfers between the own accounts do not count.
-- Each sync counts once. While another sync of the same person still runs
-- they wait for the next job, up to 20 minutes, so that the notification is
-- one. Returns how many notifications are queued.
create function public.notify_new_movements()
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_person record;
  v_queued int := 0;
begin
  for v_person in
    with runs as (
      update public.sync_runs sr
      set notified_at = now()
      where sr.account_id is null
        and sr.trigger = 'schedule'
        and sr.status in ('ok', 'partial')
        and sr.notified_at is null
        and sr.started_at > now() - interval '1 hour'
        and not exists (
          select 1
          from public.sync_runs other
          join public.bank_connections oc on oc.id = other.connection_id
          join public.bank_connections c on c.member_id = oc.member_id
          where c.id = sr.connection_id
            and other.account_id is null
            and other.trigger = 'schedule'
            and other.status = 'running'
            and other.started_at > now() - interval '20 minutes'
        )
      returning sr.connection_id, sr.started_at, sr.finished_at
    )
    select m.user_id, count(distinct t.id)::int as movements
    from runs r
    join public.accounts a on a.connection_id = r.connection_id
    join public.members m on m.id = a.owner_member_id and m.left_at is null
    join public.transactions t
      on t.account_id = a.id
      and t.source = 'bank'
      and t.created_at between r.started_at and coalesce(r.finished_at, now())
    where exists (
      select 1
      from public.transaction_lines l
      where l.transaction_id = t.id
        and l.deleted_at is null
        and l.kind is distinct from 'transfer'
    )
    group by m.user_id
    order by m.user_id
  loop
    if public.enqueue_notification(
      v_person.user_id, 'new_movements', jsonb_build_object('count', v_person.movements)
    ) then
      v_queued := v_queued + 1;
    end if;
  end loop;

  if v_queued > 0 then
    perform public.request_notifications();
  end if;
  return v_queued;
end;
$$;

comment on function public.notify_new_movements() is
  'After the scheduled syncs: queues one notification for each person with their new movements; returns how many.';

-- New version

-- A version newer than every other: everyone with a device hears of it.
create function public.notify_app_release()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if exists (select 1 from public.app_releases r where r.build > new.build) then
    return null;
  end if;
  perform public.enqueue_notification(
    d.user_id, 'app_release',
    jsonb_strip_nulls(jsonb_build_object('version', new.name, 'url', new.url))
  )
  from (select distinct user_id from public.devices where fcm_token is not null) d;
  perform public.request_notifications();
  return null;
end;
$$;

create trigger app_releases_notify
  after insert on public.app_releases
  for each row execute function public.notify_app_release();

-- Sending

-- Gives notify the notifications to send, each with the devices of its
-- person, and keeps them for five minutes: a send lost starts again, five
-- times at most, each time later. The ones older than a day are no longer news.
create function public.claim_notifications()
returns table (id uuid, kind text, data jsonb, devices jsonb)
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.notifications n
  set status = 'failed', finished_at = now()
  where n.status = 'pending'
    and n.next_attempt_at <= now()
    and (n.attempts >= 5 or n.created_at < now() - interval '1 day');

  return query
  with claimed as (
    update public.notifications n
    set attempts = n.attempts + 1,
        next_attempt_at = now() + (
          array['5 minutes', '30 minutes', '2 hours', '6 hours', '10 hours']::interval[]
        )[n.attempts + 1]
    where n.id in (
      select p.id
      from public.notifications p
      where p.status = 'pending'
        and p.next_attempt_at <= now()
      order by p.created_at
      limit 100
      for update skip locked
    )
    returning n.id, n.kind, n.data, n.user_id, n.created_at
  )
  select c.id, c.kind, c.data,
    coalesce(
      (
        select jsonb_agg(jsonb_build_object('id', d.id, 'token', d.fcm_token) order by d.id)
        from public.devices d
        where d.user_id = c.user_id
          and d.fcm_token is not null
      ),
      '[]'::jsonb
    )
  from claimed c
  order by c.created_at, c.id;
end;
$$;

comment on function public.claim_notifications() is
  'The notifications to send, with the devices of each person; kept for five minutes, then longer at each attempt. Only for notify.';

-- Closes a notification, and forgets the tokens that FCM no longer knows,
-- unless the device saved another one meanwhile.
create function public.finish_notification(notification_id uuid, status text, dead_devices jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if finish_notification.status is null
    or finish_notification.status not in ('sent', 'no_device', 'failed')
  then
    raise exception 'invalid_status';
  end if;
  update public.notifications n
  set status = finish_notification.status, finished_at = now()
  where n.id = finish_notification.notification_id
    and n.status = 'pending';
  update public.devices d
  set fcm_token = null
  from jsonb_to_recordset(coalesce(finish_notification.dead_devices, '[]'::jsonb)) as dead (id uuid, token text)
  where d.id = dead.id
    and d.fcm_token = dead.token;
end;
$$;

comment on function public.finish_notification(uuid, text, jsonb) is
  'Closes a notification and removes the tokens FCM no longer knows. Only for notify. Errors: invalid_status.';

-- Device

-- The token of this device for FCM, or none. A token is of one device: the
-- row that another account left on the same phone loses it.
create function public.set_device_token(device_id uuid, token text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_token text := nullif(btrim(set_device_token.token), '');
begin
  if not exists (
    select 1 from public.devices d
    where d.id = set_device_token.device_id and d.user_id = auth.uid()
  ) then
    raise exception 'device_not_found';
  end if;
  if length(v_token) > 4096 then
    raise exception 'invalid_token';
  end if;
  update public.devices d
  set fcm_token = null
  where d.fcm_token = v_token
    and d.id <> set_device_token.device_id;
  update public.devices d
  set fcm_token = v_token
  where d.id = set_device_token.device_id
    and d.fcm_token is distinct from v_token;
end;
$$;

comment on function public.set_device_token(uuid, text) is
  'Saves the FCM token of an own device, or removes it. Errors: device_not_found, invalid_token.';

-- Grants

revoke all on function public.notification_group(text) from public, anon, authenticated, service_role;
revoke all on function public.enqueue_notification(uuid, text, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.request_notifications() from public, anon, authenticated, service_role;
revoke all on function public.notify_new_movements() from public, anon, authenticated, service_role;
revoke all on function public.notify_app_release() from public, anon, authenticated, service_role;
revoke all on function public.claim_notifications() from public, anon, authenticated;
revoke all on function public.finish_notification(uuid, text, jsonb) from public, anon, authenticated;
revoke all on function public.set_device_token(uuid, text) from public, anon;
grant execute on function public.claim_notifications() to service_role;
grant execute on function public.finish_notification(uuid, text, jsonb) to service_role;
grant execute on function public.set_device_token(uuid, text) to authenticated;

-- Jobs (UTC): 5, 15 and 25 minutes after each scheduled sync, for the slow
-- ones, at both the hours that can match, as the syncs; every ten minutes what is left to send; the
-- weekly cleanup.
select cron.schedule(
  'notify-movements-morning',
  '35,45,55 6,7 * * *',
  'select public.notify_new_movements() where public.is_bank_sync_hour(now())'
);
select cron.schedule(
  'notify-movements',
  '15,25,35 11,12,18,19 * * *',
  'select public.notify_new_movements() where public.is_bank_sync_hour(now())'
);
select cron.schedule(
  'notify-pending',
  '*/10 * * * *',
  $$select public.request_notifications() where exists (select 1 from public.notifications where status = 'pending' and next_attempt_at <= now())$$
);
select cron.schedule(
  'notify-cleanup',
  '40 3 * * 0',
  $$delete from public.notifications where created_at < now() - interval '30 days'$$
);
