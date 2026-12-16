-- Credentials from the app and the return of a link (docs/spec/sincronizzazione.md,
-- 2, 3 and 9; iteration 7): my_eb_credentials, eb_save_credentials,
-- eb_credential_sessions, eb_delete_credentials, finish_link_request with
-- link_no_accounts, complete_bank_link archiving the accounts no longer
-- returned, permissions. Invented users: Anna (a1) and Bruno (b1) in "Casa
-- di prova". Invented keys (plain texts, never PEM), sessions and IBANs.
begin;

create extension if not exists pgtap with schema extensions;

select plan(41);

create function pg_temp.login(user_id uuid)
returns void
language plpgsql
as $$
begin
  perform set_config('request.jwt.claim.sub', user_id::text, true);
  perform set_config(
    'request.jwt.claims',
    json_build_object('sub', user_id, 'role', 'authenticated')::text,
    true
  );
end;
$$;

insert into auth.users (id, aud, role) values
  ('00000000-0000-4000-8000-00000000000a', 'authenticated', 'authenticated'),
  ('00000000-0000-4000-8000-00000000000b', 'authenticated', 'authenticated');
insert into public.profiles (id, display_name) values
  ('00000000-0000-4000-8000-00000000000a', 'Anna'),
  ('00000000-0000-4000-8000-00000000000b', 'Bruno');
insert into public.households (id, name, start_date) values
  ('00000000-0000-4000-8000-0000000000f1', 'Casa di prova', current_date - 60);
insert into public.members (id, household_id, user_id, start_date) values
  ('00000000-0000-4000-8000-0000000000a1', '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-00000000000a', current_date - 60),
  ('00000000-0000-4000-8000-0000000000b1', '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-00000000000b', current_date - 60);

-- Connections: Anna on her own application (active, in error, already
-- revoked, still pending without a session) and on the global one; Bruno
-- on his own.
insert into public.bank_connections (
  id, member_id, aspsp_name, aspsp_country, session_id, uses_global_app, status, last_error
) values
  ('00000000-0000-4000-8000-000000000c01', '00000000-0000-4000-8000-0000000000a1',
   'Banca di Prova', 'IT', 'sessione-anna-1', false, 'active', null),
  ('00000000-0000-4000-8000-000000000c02', '00000000-0000-4000-8000-0000000000a1',
   'Altra Banca di Prova', 'IT', 'sessione-anna-2', false, 'error', 'bank_unavailable'),
  ('00000000-0000-4000-8000-000000000c03', '00000000-0000-4000-8000-0000000000a1',
   'Terza Banca di Prova', 'IT', 'sessione-anna-3', false, 'revoked', 'consent_revoked'),
  ('00000000-0000-4000-8000-000000000c04', '00000000-0000-4000-8000-0000000000a1',
   'Quarta Banca di Prova', 'IT', null, false, 'pending', null),
  ('00000000-0000-4000-8000-000000000c05', '00000000-0000-4000-8000-0000000000a1',
   'Banca Globale di Prova', 'IT', 'sessione-anna-globale', true, 'active', null),
  ('00000000-0000-4000-8000-000000000c06', '00000000-0000-4000-8000-0000000000b1',
   'Banca di Prova', 'IT', 'sessione-bruno-1', false, 'active', null);

-- my_eb_credentials

set local role service_role;
select public.eb_set_credentials('00000000-0000-4000-8000-00000000000a', 'app-di-prova-1', 'chiave-di-prova-1');
reset role;

select pg_temp.login('00000000-0000-4000-8000-00000000000a');
set local role authenticated;
select results_eq(
  'select app_id from public.my_eb_credentials()',
  $$values ('app-di-prova-1'::text)$$,
  'my_eb_credentials gives the application id of the caller'
);
select is(
  (select updated_at is not null from public.my_eb_credentials()),
  true,
  'my_eb_credentials gives the date of the credentials'
);
reset role;
select is(
  (select p.proargnames from pg_proc p where p.oid = 'public.my_eb_credentials()'::regprocedure),
  array['app_id', 'updated_at']::text[],
  'my_eb_credentials returns only the id and the date, never the key'
);

select pg_temp.login('00000000-0000-4000-8000-00000000000b');
set local role authenticated;
select is_empty(
  'select * from public.my_eb_credentials()',
  'my_eb_credentials gives nothing without own credentials, nor those of another member'
);
reset role;

set local role anon;
select throws_ok(
  'select * from public.my_eb_credentials()',
  '42501',
  null,
  'anon cannot call my_eb_credentials'
);
reset role;

-- eb_save_credentials

set local role service_role;
select is(
  public.eb_save_credentials('00000000-0000-4000-8000-00000000000a', 'app-di-prova-1', 'chiave-di-prova-1b'),
  0,
  'the same application with a new key stops no connection'
);
reset role;
select is(
  (select decrypted_secret::text from vault.decrypted_secrets
   where name = 'eb_private_key:00000000-0000-4000-8000-00000000000a'),
  'chiave-di-prova-1b',
  'eb_save_credentials replaces the key in Vault'
);
select results_eq(
  'select status from public.bank_connections where id = ''00000000-0000-4000-8000-000000000c01''',
  $$values ('active'::text)$$,
  'with the same application the connections stay active'
);

set local role service_role;
select is(
  public.eb_save_credentials('00000000-0000-4000-8000-00000000000b', 'app-di-prova-b', 'chiave-di-prova-b'),
  0,
  'the first credentials of a person stop no connection'
);
select throws_ok(
  $$select public.eb_save_credentials('00000000-0000-4000-8000-00000000000a', ' ', 'chiave-di-prova-x')$$,
  'P0001',
  'invalid_credentials',
  'eb_save_credentials refuses an empty application id'
);
select is(
  public.eb_save_credentials('00000000-0000-4000-8000-00000000000a', 'app-di-prova-2', 'chiave-di-prova-2'),
  3,
  'another application stops the connections of the old one'
);
reset role;
select results_eq(
  $$select id::text, status, last_error from public.bank_connections
    where member_id = '00000000-0000-4000-8000-0000000000a1' order by id$$,
  $$values
    ('00000000-0000-4000-8000-000000000c01', 'revoked'::text, 'consent_revoked'::text),
    ('00000000-0000-4000-8000-000000000c02', 'revoked', 'consent_revoked'),
    ('00000000-0000-4000-8000-000000000c03', 'revoked', 'consent_revoked'),
    ('00000000-0000-4000-8000-000000000c04', 'revoked', 'consent_revoked'),
    ('00000000-0000-4000-8000-000000000c05', 'active', null)$$,
  'the own-application connections become revoked consents; the global one stays'
);
select results_eq(
  'select status from public.bank_connections where id = ''00000000-0000-4000-8000-000000000c06''',
  $$values ('active'::text)$$,
  'the connections of another person stay as they are'
);
select results_eq(
  'select app_id from public.eb_credentials where user_id = ''00000000-0000-4000-8000-00000000000a''',
  $$values ('app-di-prova-2'::text)$$,
  'eb_save_credentials saves the new application'
);

-- eb_credential_sessions

update public.bank_connections
set status = 'active', last_error = null
where id in ('00000000-0000-4000-8000-000000000c01', '00000000-0000-4000-8000-000000000c02');

set local role service_role;
select results_eq(
  $$select session_id from public.eb_credential_sessions('00000000-0000-4000-8000-00000000000a')$$,
  $$values ('sessione-anna-1'::text), ('sessione-anna-2')$$,
  'eb_credential_sessions gives the sessions of the own application not stopped'
);
select is_empty(
  $$select * from public.eb_credential_sessions('00000000-0000-4000-8000-0000000000ff')$$,
  'eb_credential_sessions gives nothing for an unknown person'
);

-- eb_delete_credentials

select is(
  public.eb_delete_credentials('00000000-0000-4000-8000-00000000000a'),
  true,
  'eb_delete_credentials deletes existing credentials'
);
reset role;
select is_empty(
  'select 1 from public.eb_credentials where user_id = ''00000000-0000-4000-8000-00000000000a''',
  'the row of the credentials is gone'
);
select is_empty(
  'select 1 from vault.secrets where name = ''eb_private_key:00000000-0000-4000-8000-00000000000a''',
  'the key is gone from Vault'
);
select results_eq(
  $$select id::text, status, last_error from public.bank_connections
    where id in ('00000000-0000-4000-8000-000000000c01', '00000000-0000-4000-8000-000000000c02',
                 '00000000-0000-4000-8000-000000000c03', '00000000-0000-4000-8000-000000000c05')
    order by id$$,
  $$values
    ('00000000-0000-4000-8000-000000000c01', 'revoked'::text, 'credentials_deleted'::text),
    ('00000000-0000-4000-8000-000000000c02', 'revoked', 'credentials_deleted'),
    ('00000000-0000-4000-8000-000000000c03', 'revoked', 'consent_revoked'),
    ('00000000-0000-4000-8000-000000000c05', 'active', null)$$,
  'the connections still running stop; stopped and global ones stay as they are'
);
select results_eq(
  'select status from public.bank_connections where id = ''00000000-0000-4000-8000-000000000c06''',
  $$values ('active'::text)$$,
  'eb_delete_credentials leaves the connections of another person'
);
select results_eq(
  'select count(*)::int from public.eb_credentials where user_id = ''00000000-0000-4000-8000-00000000000b''',
  $$values (1)$$,
  'eb_delete_credentials leaves the credentials of another person'
);
set local role service_role;
select is(
  public.eb_delete_credentials('00000000-0000-4000-8000-00000000000a'),
  false,
  'eb_delete_credentials without credentials says so and fails not'
);
reset role;

-- finish_link_request with link_no_accounts

insert into public.bank_link_requests (
  id, member_id, aspsp_name, aspsp_country, psu_type, uses_global_app, expires_at, used_at, result
) values
  ('00000000-0000-4000-8000-000000000101', '00000000-0000-4000-8000-0000000000b1',
   'Banca di Prova', 'IT', 'personal', false, now() + interval '20 minutes', now(), null),
  ('00000000-0000-4000-8000-000000000102', '00000000-0000-4000-8000-0000000000b1',
   'Banca di Prova', 'IT', 'personal', false, now() + interval '20 minutes', now(), null),
  ('00000000-0000-4000-8000-000000000103', '00000000-0000-4000-8000-0000000000b1',
   'Banca di Prova', 'IT', 'personal', false, now() + interval '20 minutes', now(), null),
  ('00000000-0000-4000-8000-000000000104', '00000000-0000-4000-8000-0000000000b1',
   'Banca di Prova', 'IT', 'personal', false, now() + interval '20 minutes', now(), null);

set local role service_role;
select lives_ok(
  $$select public.finish_link_request('00000000-0000-4000-8000-000000000101', 'link_no_accounts')$$,
  'finish_link_request takes link_no_accounts'
);
reset role;
select results_eq(
  'select result from public.bank_link_requests where id = ''00000000-0000-4000-8000-000000000101''',
  $$values ('link_no_accounts'::text)$$,
  'the request keeps link_no_accounts'
);
select results_eq(
  $$select status, session_id from public.bank_connections where id = '00000000-0000-4000-8000-000000000c06'$$,
  $$values ('active'::text, 'sessione-bruno-1'::text)$$,
  'a link without accounts leaves the existing connection as it was'
);
set local role service_role;
select throws_ok(
  $$select public.finish_link_request('00000000-0000-4000-8000-000000000102', 'link_other')$$,
  'P0001',
  'invalid_result',
  'finish_link_request still refuses unknown codes'
);

-- complete_bank_link: a renewal with fewer accounts

select results_eq(
  $q$select account_count from public.complete_bank_link('00000000-0000-4000-8000-000000000102', $${
    "session_id": "sessione-bruno-2",
    "valid_until": "2031-08-28T10:00:00+00:00",
    "accounts": [
      {"uid": "conto-uid-1", "kind": "bank", "cash_account_type": "CACC", "currency": "EUR",
       "identifier": "IT00X0000000000000000000001", "display_name": "Banca di Prova …0001", "balances": []},
      {"uid": "conto-uid-2", "kind": "bank", "cash_account_type": "CACC", "currency": "EUR",
       "identifier": "IT00X0000000000000000000002", "display_name": "Banca di Prova …0002", "balances": []},
      {"uid": "conto-uid-3", "kind": "bank", "cash_account_type": "CACC", "currency": "EUR",
       "identifier": "IT00X0000000000000000000003", "display_name": "Banca di Prova …0003", "balances": []}
    ]
  }$$::jsonb)$q$,
  $$values (3)$$,
  'a link with three accounts'
);
reset role;
select is_empty(
  $$select 1 from public.accounts
    where connection_id = '00000000-0000-4000-8000-000000000c06' and archived_at is not null$$,
  'the first link archives nothing'
);

-- The owner archives the third account herself.
update public.accounts
set archived_at = now() - interval '1 day'
where identifier = 'IT00X0000000000000000000003';

set local role service_role;
select results_eq(
  $q$select account_count from public.complete_bank_link('00000000-0000-4000-8000-000000000103', $${
    "session_id": "sessione-bruno-3",
    "valid_until": "2031-09-28T10:00:00+00:00",
    "accounts": [
      {"uid": "conto-uid-1b", "kind": "bank", "cash_account_type": "CACC", "currency": "EUR",
       "identifier": "IT00X0000000000000000000001", "display_name": "Banca di Prova …0001", "balances": []},
      {"uid": "conto-uid-3", "kind": "bank", "cash_account_type": "CACC", "currency": "EUR",
       "identifier": "IT00X0000000000000000000003", "display_name": "Banca di Prova …0003", "balances": []}
    ]
  }$$::jsonb)$q$,
  $$values (2)$$,
  'a renewal with two of the three accounts'
);
reset role;
select results_eq(
  $$select identifier, archived_at is not null from public.accounts
    where connection_id = '00000000-0000-4000-8000-000000000c06' order by identifier$$,
  $$values
    ('IT00X0000000000000000000001'::text, false),
    ('IT00X0000000000000000000002', true),
    ('IT00X0000000000000000000003', true)$$,
  'the account no longer returned is archived; the returned ones are not'
);
select results_eq(
  $$select archived_at < now() from public.accounts where identifier = 'IT00X0000000000000000000003'$$,
  $$values (true)$$,
  'an account archived by its owner that comes back stays archived, with its date'
);
select results_eq(
  $$select archived_at = now() from public.accounts where identifier = 'IT00X0000000000000000000002'$$,
  $$values (true)$$,
  'the account no longer returned is archived now'
);
select results_eq(
  $$select status, session_id from public.bank_connections where id = '00000000-0000-4000-8000-000000000c06'$$,
  $$values ('active'::text, 'sessione-bruno-3'::text)$$,
  'the renewal updates the connection'
);
select is_empty(
  $$select 1 from public.accounts a
    where a.archived_at is not null
      and a.connection_id is distinct from '00000000-0000-4000-8000-000000000c06'$$,
  'no account of another connection is archived'
);

-- Permissions

select is(
  has_function_privilege('service_role', 'public.stop_own_app_connections(uuid, text)', 'execute'),
  false,
  'stop_own_app_connections is not exposed, not even to the service role'
);
select is(
  has_function_privilege('authenticated', 'public.stop_own_app_connections(uuid, text)', 'execute'),
  false,
  'the app cannot stop connections'
);
select is(
  has_function_privilege('authenticated', 'public.eb_save_credentials(uuid, text, text)', 'execute'),
  false,
  'the app cannot save credentials directly'
);
select is(
  has_function_privilege('authenticated', 'public.eb_credential_sessions(uuid)', 'execute'),
  false,
  'the app cannot read the sessions'
);
select is(
  has_function_privilege('authenticated', 'public.eb_delete_credentials(uuid)', 'execute'),
  false,
  'the app cannot delete credentials directly'
);
select is(
  has_function_privilege('anon', 'public.eb_delete_credentials(uuid)', 'execute'),
  false,
  'anon cannot delete credentials'
);

select * from finish();
rollback;
