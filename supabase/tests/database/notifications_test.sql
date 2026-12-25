-- Push notifications (docs/spec/notifiche.md): the new movements of the
-- scheduled syncs, the versions of the app, the queue, the token of a
-- device. Invented data: Anna (a) and Bruno (b) in "Casa di prova", with
-- "Banca Uno" and "Banca Due" of Anna and "Banca Tre" of Bruno.
begin;

create extension if not exists pgtap with schema extensions;

select plan(31);

insert into auth.users (id, aud, role, email)
select ('00000000-0000-4000-8000-00000000000' || v.suffix)::uuid, 'authenticated', 'authenticated', v.name || '@example.com'
from (values ('a', 'anna'), ('b', 'bruno')) as v (suffix, name);
insert into public.profiles (id, display_name) values
  ('00000000-0000-4000-8000-00000000000a', 'Anna'),
  ('00000000-0000-4000-8000-00000000000b', 'Bruno');
insert into public.households (id, name, start_date) values
  ('00000000-0000-4000-8000-0000000000f1', 'Casa di prova', '2025-01-01');
insert into public.members (id, household_id, user_id, start_date) values
  ('00000000-0000-4000-8000-0000000000a1', '00000000-0000-4000-8000-0000000000f1', '00000000-0000-4000-8000-00000000000a', '2025-01-01'),
  ('00000000-0000-4000-8000-0000000000b1', '00000000-0000-4000-8000-0000000000f1', '00000000-0000-4000-8000-00000000000b', '2025-01-01');
insert into public.bank_connections (id, member_id, aspsp_name, aspsp_country, session_id, uses_global_app, status) values
  ('00000000-0000-4000-8000-0000000000c1', '00000000-0000-4000-8000-0000000000a1', 'Banca Uno', 'IT', 'sessione-1', false, 'active'),
  ('00000000-0000-4000-8000-0000000000c2', '00000000-0000-4000-8000-0000000000a1', 'Banca Due', 'IT', 'sessione-2', false, 'active'),
  ('00000000-0000-4000-8000-0000000000c3', '00000000-0000-4000-8000-0000000000b1', 'Banca Tre', 'IT', 'sessione-3', false, 'active');
insert into public.accounts (id, household_id, owner_member_id, kind, currency, display_name, connection_id, provider_account_id)
select ('00000000-0000-4000-8000-0000000000e' || v.n)::uuid, '00000000-0000-4000-8000-0000000000f1',
       ('00000000-0000-4000-8000-0000000000' || v.member)::uuid, 'bank', 'EUR', 'Conto ' || v.n,
       ('00000000-0000-4000-8000-0000000000c' || v.n)::uuid, 'conto-' || v.n
from (values (1, 'a1'), (2, 'a1'), (3, 'b1')) as v (n, member);
insert into public.devices (id, user_id, platform, fcm_token) values
  ('00000000-0000-4000-8000-0000000000d1', '00000000-0000-4000-8000-00000000000a', 'android', 'token-anna'),
  ('00000000-0000-4000-8000-0000000000d2', '00000000-0000-4000-8000-00000000000a', 'android', null),
  ('00000000-0000-4000-8000-0000000000d3', '00000000-0000-4000-8000-00000000000b', 'android', null);

create function pg_temp.run(n int, run_trigger text, started interval, outcome text default 'ok')
returns void
language sql
as $$
  insert into public.sync_runs (connection_id, trigger, status, started_at, finished_at)
  values (('00000000-0000-4000-8000-0000000000c' || n)::uuid, run_trigger, outcome,
          now() - started, now() - started + interval '1 minute')
$$;
create function pg_temp.movement(n int, created interval)
returns uuid
language sql
as $$
  insert into public.transactions (
    household_id, account_id, source, paid_by_member_id, movement_date, amount_cents, currency, created_at
  )
  select a.household_id, a.id, 'bank', a.owner_member_id, current_date, -100, 'EUR', now() - created
  from public.accounts a
  where a.id = ('00000000-0000-4000-8000-0000000000e' || n)::uuid
  returning id
$$;

-- Not for the app
select ok(not has_table_privilege('authenticated', 'public.notifications', 'select'), 'the app does not read the queue');
select ok(not has_function_privilege('authenticated', 'public.claim_notifications()', 'execute'), 'nor claims it');
select ok(not has_function_privilege('service_role', 'public.enqueue_notification(uuid, text, jsonb)', 'execute'), 'nobody queues from outside');
select ok(not has_table_privilege('authenticated', 'public.app_releases', 'insert'), 'the app does not write the versions');

-- New movements: the scheduled syncs of this round, all the banks together
select pg_temp.run(1, 'schedule', '5 minutes');
select pg_temp.run(2, 'schedule', '5 minutes', 'partial');
select pg_temp.run(3, 'schedule', '5 minutes');
select pg_temp.movement(1, '4 minutes 30 seconds');
select pg_temp.movement(1, '4 minutes 30 seconds');
select pg_temp.movement(2, '4 minutes 30 seconds');
-- Not of this round: before the sync.
select pg_temp.movement(1, '3 hours');
-- Only a transfer between the own accounts.
create temp table transferred as select pg_temp.movement(2, '4 minutes 30 seconds') as id;
update public.transaction_lines l set kind = 'transfer' from transferred t where l.transaction_id = t.id;

update public.sync_runs set status = 'running', finished_at = null
where connection_id = '00000000-0000-4000-8000-0000000000c2';
select is(public.notify_new_movements(), 0, 'while a bank of hers still syncs, Anna waits');
update public.sync_runs set status = 'partial', finished_at = started_at + interval '1 minute'
where connection_id = '00000000-0000-4000-8000-0000000000c2';
select is(public.notify_new_movements(), 1, 'one notification, only for who has new movements');
select results_eq(
  $$select user_id, kind, data from public.notifications$$,
  $$values ('00000000-0000-4000-8000-00000000000a'::uuid, 'new_movements', '{"count": 3}'::jsonb)$$,
  'all the banks together, without the transfers'
);
select is(public.notify_new_movements(), 0, 'each sync counts once');

select pg_temp.run(3, 'manual', '5 minutes');
select pg_temp.run(3, 'schedule', '2 hours');
select pg_temp.run(3, 'schedule', '4 minutes', 'error');
select pg_temp.movement(3, '4 minutes 30 seconds');
select pg_temp.movement(3, '1 hour 59 minutes 30 seconds');
select is(public.notify_new_movements(), 0, 'not after a sync by hand, an old one or a failed one');

-- The choice of the account
insert into public.user_settings (user_id, preferences) values
  ('00000000-0000-4000-8000-00000000000b', '{"notifications.movements": "off"}');
select pg_temp.run(3, 'schedule', '3 minutes');
select pg_temp.movement(3, '2 minutes 30 seconds');
select is(public.notify_new_movements(), 0, 'turned off: nothing');
select is(
  public.enqueue_notification('00000000-0000-4000-8000-00000000000b', 'app_release', '{"version": "1.0.0"}'),
  true, 'the other groups stay on'
);
delete from public.notifications where kind = 'app_release';

-- The queue
create temp table claimed as select * from public.claim_notifications();
select results_eq(
  $$select kind, data, devices from claimed$$,
  $$values ('new_movements', '{"count": 3}'::jsonb,
            '[{"id": "00000000-0000-4000-8000-0000000000d1", "token": "token-anna"}]'::jsonb)$$,
  'a notification comes with the devices that have a token'
);
select is_empty('select * from public.claim_notifications()', 'and is kept for who claimed it');
update public.notifications set next_attempt_at = now();
select is((select count(*)::int from public.claim_notifications()), 1, 'lost, it starts again');
select is(
  (select next_attempt_at - now() from public.notifications),
  interval '30 minutes', 'later each time'
);
select throws_ok(
  $$select public.finish_notification((select id from claimed), 'pending', '[]')$$,
  'P0001', 'invalid_status', 'only a final status closes it'
);
select public.finish_notification(
  (select id from claimed), 'sent', '[{"id": "00000000-0000-4000-8000-0000000000d1", "token": "token-vecchio"}]'
);
select results_eq(
  'select status, finished_at is not null from public.notifications',
  $$values ('sent', true)$$, 'closed'
);
select is(
  (select fcm_token from public.devices where id = '00000000-0000-4000-8000-0000000000d1'),
  'token-anna', 'a token changed meanwhile stays'
);
select public.finish_notification(
  (select id from claimed), 'sent', '[{"id": "00000000-0000-4000-8000-0000000000d1", "token": "token-anna"}]'
);
select is(
  (select fcm_token from public.devices where id = '00000000-0000-4000-8000-0000000000d1'),
  null, 'a dead token goes'
);
insert into public.notifications (user_id, kind, attempts, created_at) values
  ('00000000-0000-4000-8000-00000000000a', 'app_release', 5, now()),
  ('00000000-0000-4000-8000-00000000000a', 'app_release', 0, now() - interval '25 hours');
select is_empty('select * from public.claim_notifications()', 'five attempts, or a day, are enough');
select is((select count(*)::int from public.notifications where status = 'failed'), 2, 'both are failed');
delete from public.notifications;

-- The token of a device
create function pg_temp.login(suffix text)
returns void
language sql
as $$
  select set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-4000-8000-00000000000' || suffix, 'role', 'authenticated')::text, true)
$$;
set local role authenticated;
select pg_temp.login('a');
select lives_ok($$select public.set_device_token('00000000-0000-4000-8000-0000000000d1', 'token-nuovo')$$, 'Anna saves the token of her phone');
select throws_ok(
  $$select public.set_device_token('00000000-0000-4000-8000-0000000000d3', 'token-altro')$$,
  'P0001', 'device_not_found', 'not of the phone of Bruno'
);
select pg_temp.login('b');
select lives_ok($$select public.set_device_token('00000000-0000-4000-8000-0000000000d3', 'token-nuovo')$$, 'Bruno enters on the same phone');
reset role;
select results_eq(
  'select id, fcm_token from public.devices order by id',
  $$values ('00000000-0000-4000-8000-0000000000d1'::uuid, null),
           ('00000000-0000-4000-8000-0000000000d2', null),
           ('00000000-0000-4000-8000-0000000000d3', 'token-nuovo')$$,
  'the token is of one device only'
);

-- A new version
insert into public.app_releases (build, name, url) values (1010, '0.7.0', 'https://example.com/app');
select results_eq(
  'select user_id, data from public.notifications',
  $$values ('00000000-0000-4000-8000-00000000000b'::uuid, '{"url": "https://example.com/app", "version": "0.7.0"}'::jsonb)$$,
  'everyone with a token hears of a new version'
);
insert into public.app_releases (build, name) values (1009, '0.6.9 (1009)');
select is((select count(*)::int from public.notifications), 1, 'not of an older one, named with its build');
select throws_ok(
  $$insert into public.app_releases (build, name) values (1011, 'ultima')$$,
  '23514', null, 'the name is a version'
);
set local role authenticated;
select results_eq('select build from public.app_releases order by build', 'values (1009), (1010)', 'the app reads the versions');
reset role;

-- Jobs
select is(
  (select count(*)::int from cron.job where jobname like 'notify-%' and active), 7, 'seven jobs'
);
select ok(not public.request_notifications(), 'without the URL of the project nothing is asked, and nothing raises');

select * from finish();
rollback;
