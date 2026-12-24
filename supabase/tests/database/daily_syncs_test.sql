-- Daily syncs of a connection (docs/spec/sincronizzazione.md, 4 and 10):
-- the column, the lowering after rate_limited of a scheduled sync, the
-- return to 3 with a new session, the runs of the day each connection asks.
-- Invented data: Anna (a1) in "Casa di prova", connections to "Banca Uno"
-- and other invented banks; dates in January 2031 (Rome = UTC + 1).
begin;

create extension if not exists pgtap with schema extensions;

select plan(30);

insert into auth.users (id, aud, role, email) values
  ('00000000-0000-4000-8000-00000000000a', 'authenticated', 'authenticated', 'anna@example.com');
insert into public.profiles (id, display_name) values
  ('00000000-0000-4000-8000-00000000000a', 'Anna');
insert into public.households (id, name, start_date) values
  ('00000000-0000-4000-8000-0000000000f1', 'Casa di prova', '2030-12-01');
insert into public.members (id, household_id, user_id, start_date) values
  ('00000000-0000-4000-8000-0000000000a1', '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-00000000000a', '2030-12-01');

-- c1–c6 for the lowering and the return to 3, d1–d3 for the choice.
insert into public.bank_connections (
  id, member_id, aspsp_name, aspsp_country, session_id, uses_global_app, status, valid_until
)
select ('00000000-0000-4000-8000-0000000000' || v.suffix)::uuid,
       '00000000-0000-4000-8000-0000000000a1', v.bank, 'IT', 'sessione-di-prova-' || v.suffix,
       false, 'active', '2031-06-01 00:00+00'
from (values
  ('c1', 'Banca Uno'), ('c2', 'Banca Due'), ('c3', 'Banca Tre'), ('c4', 'Banca Quattro'),
  ('c5', 'Banca Cinque'), ('c6', 'Banca Nove'), ('d1', 'Banca Sei'), ('d2', 'Banca Sette'), ('d3', 'Banca Otto')
) as v (suffix, bank);

-- A sync of a connection: started as running, then closed with its
-- outcome, as finish_sync_run does.
create function pg_temp.run(
  connection_suffix text,
  run_trigger text,
  started timestamptz,
  outcome text,
  code text default null
)
returns uuid
language plpgsql
as $$
declare
  v_id uuid;
begin
  insert into public.sync_runs (connection_id, trigger, status, started_at)
  values (('00000000-0000-4000-8000-0000000000' || connection_suffix)::uuid,
          run_trigger, 'running', started)
  returning id into v_id;
  update public.sync_runs
  set status = outcome, error_code = code, finished_at = started + interval '1 minute'
  where id = v_id;
  return v_id;
end;
$$;

create function pg_temp.daily(connection_suffix text)
returns smallint
language sql
as $$
  select c.daily_syncs from public.bank_connections c
  where c.id = ('00000000-0000-4000-8000-0000000000' || connection_suffix)::uuid
$$;

-- Column
select col_default_is('public', 'bank_connections', 'daily_syncs', '3', 'three syncs a day by default');
select col_not_null('public', 'bank_connections', 'daily_syncs', 'daily_syncs is not null');
select throws_ok(
  $$update public.bank_connections set daily_syncs = 0
    where id = '00000000-0000-4000-8000-0000000000c5'$$,
  '23514', null, 'never less than 1'
);
select throws_ok(
  $$update public.bank_connections set daily_syncs = 4
    where id = '00000000-0000-4000-8000-0000000000c5'$$,
  '23514', null, 'never more than 3'
);

-- Lowering: c1, morning and midday ok, evening rate_limited → 2.
select pg_temp.run('c1', 'schedule', '2031-01-15 06:10+00', 'ok');
select pg_temp.run('c1', 'schedule', '2031-01-15 12:10+00', 'ok');
select is(pg_temp.daily('c1'), 3::smallint, 'syncs ok do not change it');
select pg_temp.run('c1', 'schedule', '2031-01-15 19:10+00', 'partial', 'rate_limited');
select is(pg_temp.daily('c1'), 2::smallint, 'rate_limited in the evening after two syncs ok: 2');
-- Next day, morning ok, evening rate_limited (error) → 1.
select pg_temp.run('c1', 'schedule', '2031-01-16 06:10+00', 'ok');
select pg_temp.run('c1', 'schedule', '2031-01-16 19:10+00', 'error', 'rate_limited');
select is(pg_temp.daily('c1'), 1::smallint, 'rate_limited after one sync ok: 1');
-- Then rate_limited with no sync ok: never below 1.
select pg_temp.run('c1', 'schedule', '2031-01-17 19:10+00', 'error', 'rate_limited');
select is(pg_temp.daily('c1'), 1::smallint, 'never below 1');

-- c2: the first sync of the day rate_limited → 1.
select pg_temp.run('c2', 'schedule', '2031-01-15 06:10+00', 'error', 'rate_limited');
select is(pg_temp.daily('c2'), 1::smallint, 'rate_limited with no sync ok that day: 1');

-- c3: by hand, of a link, of the admin script, or another code: no change.
select pg_temp.run('c3', 'manual', '2031-01-15 06:10+00', 'error', 'rate_limited');
select pg_temp.run('c3', 'link', '2031-01-15 09:10+00', 'partial', 'rate_limited');
select pg_temp.run('c3', 'admin', '2031-01-15 11:10+00', 'error', 'rate_limited');
select is(pg_temp.daily('c3'), 3::smallint, 'manual, link and admin syncs never lower it');
select pg_temp.run('c3', 'schedule', '2031-01-15 13:10+00', 'partial', 'bank_error');
select is(pg_temp.daily('c3'), 3::smallint, 'another code does not lower it');
-- A row of an account with rate_limited does not lower it either.
insert into public.sync_runs (connection_id, trigger, status, started_at)
values ('00000000-0000-4000-8000-0000000000c3', 'schedule', 'running', '2031-01-16 06:10+00');
create temp table c3_run as
  select sr.id from public.sync_runs sr
  where sr.connection_id = '00000000-0000-4000-8000-0000000000c3' and sr.status = 'running';
insert into public.accounts (
  id, household_id, owner_member_id, kind, connection_id, provider_account_id,
  cash_account_type, currency, display_name, identifier
) values (
  '00000000-0000-4000-8000-0000000000b3', '00000000-0000-4000-8000-0000000000f1',
  '00000000-0000-4000-8000-0000000000a1', 'bank', '00000000-0000-4000-8000-0000000000c3',
  'conto-di-prova-b3', 'CACC', 'EUR', 'Banca Tre', 'IT00X0000000000000000000000'
);
insert into public.sync_runs (connection_id, account_id, run_id, trigger, status, started_at)
select '00000000-0000-4000-8000-0000000000c3', '00000000-0000-4000-8000-0000000000b3', r.id,
       'schedule', 'running', '2031-01-16 06:10+00'
from c3_run r;
update public.sync_runs set status = 'error', error_code = 'rate_limited'
where account_id = '00000000-0000-4000-8000-0000000000b3';
select is(pg_temp.daily('c3'), 3::smallint, 'the row of an account does not lower it');
update public.sync_runs set status = 'ok' where id = (select r.id from c3_run r);
-- Syncs ok by hand are not counted: one scheduled ok → 1.
select pg_temp.run('c3', 'manual', '2031-01-17 06:10+00', 'ok');
select pg_temp.run('c3', 'schedule', '2031-01-17 12:10+00', 'ok');
select pg_temp.run('c3', 'schedule', '2031-01-17 19:10+00', 'partial', 'rate_limited');
select is(pg_temp.daily('c3'), 1::smallint, 'only the scheduled syncs ok count');

-- c4: the Italian day. 23:30 UTC of the 14th is the 15th in Rome and
-- counts; 19:10 UTC of the 14th does not.
select pg_temp.run('c4', 'schedule', '2031-01-14 19:10+00', 'ok');
select pg_temp.run('c4', 'schedule', '2031-01-14 23:30+00', 'ok');
select pg_temp.run('c4', 'schedule', '2031-01-15 06:10+00', 'ok');
select pg_temp.run('c4', 'schedule', '2031-01-15 19:10+00', 'partial', 'rate_limited');
select is(pg_temp.daily('c4'), 2::smallint, 'the syncs ok of the same day in Rome, not in UTC');

-- c6: rate_limited in the 24 hours after a link: no change, the next
-- morning either. Later, the usual rule.
select pg_temp.run('c6', 'link', '2031-01-15 14:00+00', 'ok');
select pg_temp.run('c6', 'schedule', '2031-01-15 19:10+00', 'partial', 'rate_limited');
select pg_temp.run('c6', 'schedule', '2031-01-16 07:30+00', 'error', 'rate_limited');
select is(pg_temp.daily('c6'), 3::smallint, 'rate_limited in the 24 hours after a link does not lower it');
select pg_temp.run('c6', 'schedule', '2031-01-16 19:10+00', 'partial', 'rate_limited');
select is(pg_temp.daily('c6'), 1::smallint, 'more than 24 hours after a link it does');

-- c5 at 1: more syncs ok never raise it.
update public.bank_connections set daily_syncs = 1
where id = '00000000-0000-4000-8000-0000000000c5';
select pg_temp.run('c5', 'schedule', '2031-01-15 06:10+00', 'ok');
select pg_temp.run('c5', 'schedule', '2031-01-15 12:10+00', 'ok');
select pg_temp.run('c5', 'schedule', '2031-01-15 19:10+00', 'partial', 'rate_limited');
select is(pg_temp.daily('c5'), 1::smallint, 'never raised by itself');

-- Return to 3: a new session; any other change keeps it.
update public.bank_connections set last_error = 'rate_limited', status = 'active'
where id = '00000000-0000-4000-8000-0000000000c1';
select is(pg_temp.daily('c1'), 1::smallint, 'a change without a new session keeps it');
update public.bank_connections set session_id = session_id
where id = '00000000-0000-4000-8000-0000000000c1';
select is(pg_temp.daily('c1'), 1::smallint, 'the same session keeps it');
update public.bank_connections set session_id = 'sessione-di-prova-nuova'
where id = '00000000-0000-4000-8000-0000000000c1';
select is(pg_temp.daily('c1'), 3::smallint, 'a new session: back to 3');

-- Choice of the connections: d1 at 3, d2 at 2, d3 at 1, no sync yet.
update public.bank_connections set daily_syncs = 2
where id = '00000000-0000-4000-8000-0000000000d2';
update public.bank_connections set daily_syncs = 1
where id = '00000000-0000-4000-8000-0000000000d3';
select set_eq(
  $$select s.id from public.scheduled_bank_connections('2031-02-01 07:30+00') as s (id)
    where s.id::text like '%0000000000d_'$$,
  $$values ('00000000-0000-4000-8000-0000000000d1'::uuid), ('00000000-0000-4000-8000-0000000000d2'),
           ('00000000-0000-4000-8000-0000000000d3')$$,
  'morning: all'
);
select set_eq(
  $$select s.id from public.scheduled_bank_connections('2031-02-01 12:10+00') as s (id)
    where s.id::text like '%0000000000d_'$$,
  $$values ('00000000-0000-4000-8000-0000000000d1'::uuid)$$,
  'midday: 3 syncs a day only'
);
select set_eq(
  $$select s.id from public.scheduled_bank_connections('2031-02-01 19:10+00') as s (id)
    where s.id::text like '%0000000000d_'$$,
  $$values ('00000000-0000-4000-8000-0000000000d1'::uuid), ('00000000-0000-4000-8000-0000000000d2')$$,
  'evening: 3 and 2 syncs a day'
);
-- In summer time (Rome = UTC + 2) the runs are an hour earlier in UTC.
select set_eq(
  $$select s.id from public.scheduled_bank_connections('2031-04-15 06:30+00') as s (id)
    where s.id::text like '%0000000000d_'$$,
  $$values ('00000000-0000-4000-8000-0000000000d1'::uuid), ('00000000-0000-4000-8000-0000000000d2'),
           ('00000000-0000-4000-8000-0000000000d3')$$,
  'morning in summer time: all'
);
select set_eq(
  $$select s.id from public.scheduled_bank_connections('2031-04-15 14:30+00') as s (id)
    where s.id::text like '%0000000000d_'$$,
  $$values ('00000000-0000-4000-8000-0000000000d1'::uuid), ('00000000-0000-4000-8000-0000000000d2')$$,
  'the run comes from the hour in Italy: 14:30 UTC in summer is already the evening one'
);
-- A late job still belongs to its run.
select set_eq(
  $$select s.id from public.scheduled_bank_connections('2031-02-01 13:40+00') as s (id)
    where s.id::text like '%0000000000d_'$$,
  $$values ('00000000-0000-4000-8000-0000000000d1'::uuid)$$,
  'a job half an hour late is still midday'
);
-- The 2 hours before the time given, as before.
select pg_temp.run('d2', 'manual', '2031-02-01 18:00+00', 'ok');
select set_eq(
  $$select s.id from public.scheduled_bank_connections('2031-02-01 19:10+00') as s (id)
    where s.id::text like '%0000000000d_'$$,
  $$values ('00000000-0000-4000-8000-0000000000d1'::uuid)$$,
  'a sync in the 2 hours before skips the scheduled one'
);

-- Permissions
select ok(
  not has_function_privilege('authenticated', 'public.scheduled_bank_connections(timestamptz)', 'execute')
    and not has_function_privilege('anon', 'public.scheduled_bank_connections(timestamptz)', 'execute')
    and not has_function_privilege('service_role', 'public.scheduled_bank_connections(timestamptz)', 'execute'),
  'the choice of the connections is not exposed'
);
select ok(
  not has_function_privilege('authenticated', 'public.lower_daily_syncs()', 'execute')
    and not has_function_privilege('authenticated', 'public.reset_daily_syncs()', 'execute'),
  'the trigger functions are not exposed'
);
select ok(
  has_function_privilege('service_role', 'public.schedule_bank_syncs()', 'execute')
    and not has_function_privilege('authenticated', 'public.schedule_bank_syncs()', 'execute'),
  'schedule_bank_syncs: the service role only, as before'
);

select * from finish();
rollback;
