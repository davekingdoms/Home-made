-- Accounts of the app (docs/spec/conti.md; iteration 7, PR 7.3):
-- my_accounts() and my_accounts_total() with the same rule, accounts
-- archived by the server and restored by a renewal, cash_account_type of a
-- manual account, permissions. Invented users: Anna (a1) and Bruno (b1) in
-- "Casa di prova". Invented sessions, IBANs and amounts.
begin;

create extension if not exists pgtap with schema extensions;

select plan(29);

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

insert into public.bank_connections (
  id, member_id, aspsp_name, aspsp_country, session_id, uses_global_app, status
) values
  ('00000000-0000-4000-8000-000000000c01', '00000000-0000-4000-8000-0000000000a1',
   'Banca di Prova', 'IT', 'sessione-anna-1', false, 'active'),
  ('00000000-0000-4000-8000-000000000c02', '00000000-0000-4000-8000-0000000000b1',
   'Banca di Prova', 'IT', 'sessione-bruno-1', false, 'active');

-- Anna: a bank account with three types, a card with only OTHR, a PayPal
-- account with EUR and USD, an account with only USD, her cash with an
-- opening balance, a manual card. Bruno: a bank account.
insert into public.accounts (
  id, household_id, owner_member_id, kind, connection_id, provider_account_id, currency, display_name
) values
  ('00000000-0000-4000-8000-0000000000e1', '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-0000000000a1', 'bank', '00000000-0000-4000-8000-000000000c01', 'uid-1', 'EUR',
   'Banca di Prova …0001'),
  ('00000000-0000-4000-8000-0000000000e2', '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-0000000000a1', 'card', '00000000-0000-4000-8000-000000000c01', 'uid-2', 'EUR',
   'Carta …0002'),
  ('00000000-0000-4000-8000-0000000000e3', '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-0000000000a1', 'paypal', '00000000-0000-4000-8000-000000000c01', 'uid-3', 'XXX',
   'PayPal'),
  ('00000000-0000-4000-8000-0000000000e4', '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-0000000000a1', 'bank', '00000000-0000-4000-8000-000000000c01', 'uid-4', 'USD',
   'Banca di Prova …0004'),
  ('00000000-0000-4000-8000-0000000000e9', '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-0000000000b1', 'bank', '00000000-0000-4000-8000-000000000c02', 'uid-9', 'EUR',
   'Banca di Prova …0009');
insert into public.account_balances (account_id, currency, balance_type, amount_cents, fetched_at) values
  ('00000000-0000-4000-8000-0000000000e1', 'EUR', 'CLBD', 100000, '2031-01-10 12:00+00'),
  ('00000000-0000-4000-8000-0000000000e1', 'EUR', 'XPCD', 90000, '2031-01-10 12:00+00'),
  ('00000000-0000-4000-8000-0000000000e1', 'EUR', 'ITAV', 80000, '2031-01-10 12:00+00'),
  ('00000000-0000-4000-8000-0000000000e2', 'EUR', 'OTHR', 150000, '2031-01-10 12:00+00'),
  ('00000000-0000-4000-8000-0000000000e3', 'EUR', 'XPCD', 2000, '2031-01-10 12:00+00'),
  ('00000000-0000-4000-8000-0000000000e3', 'USD', 'XPCD', 5000, '2031-01-10 12:00+00'),
  ('00000000-0000-4000-8000-0000000000e4', 'USD', 'ITAV', 7000, '2031-01-10 12:00+00'),
  ('00000000-0000-4000-8000-0000000000e9', 'EUR', 'ITAV', 33300, '2031-01-10 12:00+00');
update public.accounts
set opening_balance_cents = 5000
where owner_member_id = '00000000-0000-4000-8000-0000000000a1' and kind = 'cash';
insert into public.transactions (
  household_id, account_id, source, paid_by_member_id, entered_by_member_id, movement_date,
  amount_cents, currency, deleted_at
)
select a.household_id, a.id, 'manual', a.owner_member_id, a.owner_member_id, current_date, v.amount,
       v.currency, v.deleted_at
from public.accounts a
cross join (values (-1200::bigint, 'EUR', null::timestamptz), (-300, 'EUR', now()), (-999, 'USD', null))
  as v (amount, currency, deleted_at)
where a.owner_member_id = '00000000-0000-4000-8000-0000000000a1' and a.kind = 'cash';

-- Structure and permissions

select has_column('public', 'accounts', 'archived_by_server', 'accounts.archived_by_server exists');
select has_function('public', 'my_accounts', array[]::text[], 'my_accounts() exists');
select results_eq(
  $$select p.prosecdef, p.provolatile = 's', p.proconfig = array['search_path=""']
    from pg_proc p where p.oid = 'public.my_accounts()'::regprocedure$$,
  $$values (false, true, true)$$,
  'my_accounts is security invoker and stable, with an empty search path'
);
select results_eq(
  $$select has_function_privilege('authenticated', 'public.my_accounts()', 'execute'),
           has_function_privilege('anon', 'public.my_accounts()', 'execute')$$,
  $$values (true, false)$$,
  'authenticated executes my_accounts, anon not'
);

-- my_accounts(): the rule of the total

set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select results_eq(
  $$select a.kind, m.balance_cents, m.balance_type
    from public.my_accounts() m join public.accounts a on a.id = m.account_id
    order by a.kind, m.balance_cents$$,
  $$values ('bank'::text, 80000::bigint, 'ITAV'::text),
           ('card', 150000, 'OTHR'),
           ('cash', 3800, null),
           ('paypal', 2000, 'XPCD')$$,
  'default types; cash = opening + movements not deleted in EUR; no row without a balance in EUR'
);
select results_eq(
  $$select balance_fetched_at from public.my_accounts()
    where account_id = '00000000-0000-4000-8000-0000000000e1'$$,
  $$values ('2031-01-10 12:00+00'::timestamptz)$$,
  'the date of the balance shown'
);
select is(public.my_accounts_total(), 235800::bigint, 'the total is the sum of the rows');

update public.accounts set preferred_balance_type = 'CLBD'
where id = '00000000-0000-4000-8000-0000000000e1';
select results_eq(
  $$select balance_cents, balance_type from public.my_accounts()
    where account_id = '00000000-0000-4000-8000-0000000000e1'$$,
  $$values (100000::bigint, 'CLBD'::text)$$,
  'the preferred type wins'
);
update public.accounts set preferred_balance_type = 'OTHR'
where id = '00000000-0000-4000-8000-0000000000e1';
select results_eq(
  $$select balance_type from public.my_accounts()
    where account_id = '00000000-0000-4000-8000-0000000000e1'$$,
  $$values ('ITAV'::text)$$,
  'a preferred type missing in EUR falls back on the default'
);

update public.accounts set excluded_from_total = true
where id = '00000000-0000-4000-8000-0000000000e2';
update public.accounts set archived_at = now()
where id = '00000000-0000-4000-8000-0000000000e3';
select is(
  (select count(*) from public.my_accounts())::int, 4,
  'excluded and archived accounts keep their row'
);
select is(public.my_accounts_total(), 83800::bigint, 'but leave the total');

select pg_temp.login('00000000-0000-4000-8000-00000000000b');
select results_eq(
  $$select a.kind, m.balance_cents from public.my_accounts() m
    join public.accounts a on a.id = m.account_id order by a.kind$$,
  $$values ('bank'::text, 33300::bigint), ('cash', 0)$$,
  'Bruno reads only his own accounts'
);
reset role;

-- Manual accounts with their type

set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select lives_ok(
  $$insert into public.accounts (
      id, household_id, owner_member_id, kind, currency, display_name, cash_account_type,
      opening_balance_cents
    ) values (
      '00000000-0000-4000-8000-0000000000e5', '00000000-0000-4000-8000-0000000000f1',
      '00000000-0000-4000-8000-0000000000a1', 'manual', 'EUR', 'Carta di prova', 'CARD', -4500
    )$$,
  'the app creates a manual card with its type and its debt'
);
select results_eq(
  $$select balance_cents from public.my_accounts() where account_id = '00000000-0000-4000-8000-0000000000e5'$$,
  $$values (-4500::bigint)$$,
  'its balance is the opening balance'
);
select throws_ok(
  $$insert into public.accounts (
      household_id, owner_member_id, kind, currency, display_name, cash_account_type
    ) values (
      '00000000-0000-4000-8000-0000000000f1', '00000000-0000-4000-8000-0000000000a1',
      'manual', 'EUR', 'Conto di prova', 'SVGS'
    )$$,
  '23514', null,
  'a manual account takes only CACC, CARD or OTHR'
);
select throws_ok(
  $$insert into public.accounts (
      household_id, owner_member_id, kind, currency, display_name, cash_account_type,
      connection_id
    ) values (
      '00000000-0000-4000-8000-0000000000f1', '00000000-0000-4000-8000-0000000000a1',
      'bank', 'EUR', 'Conto di prova', 'CACC', '00000000-0000-4000-8000-000000000c01'
    )$$,
  '42501', null,
  'the app still cannot create a bank account'
);
reset role;

-- Archived by the server, restored by a renewal

insert into public.bank_link_requests (
  id, member_id, aspsp_name, aspsp_country, psu_type, uses_global_app, expires_at, used_at, result
) values
  ('00000000-0000-4000-8000-000000000101', '00000000-0000-4000-8000-0000000000b1',
   'Banca di Prova', 'IT', 'personal', false, now() + interval '20 minutes', now(), null),
  ('00000000-0000-4000-8000-000000000102', '00000000-0000-4000-8000-0000000000b1',
   'Banca di Prova', 'IT', 'personal', false, now() + interval '20 minutes', now(), null),
  ('00000000-0000-4000-8000-000000000103', '00000000-0000-4000-8000-0000000000b1',
   'Banca di Prova', 'IT', 'personal', false, now() + interval '20 minutes', now(), null);

set local role service_role;
select results_eq(
  $q$select account_count from public.complete_bank_link('00000000-0000-4000-8000-000000000101', $${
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

-- Bruno archives the third account himself.
update public.accounts set archived_at = now() - interval '1 day'
where identifier = 'IT00X0000000000000000000003';

set local role service_role;
select results_eq(
  $q$select account_count from public.complete_bank_link('00000000-0000-4000-8000-000000000102', $${
    "session_id": "sessione-bruno-3",
    "valid_until": "2031-09-28T10:00:00+00:00",
    "accounts": [
      {"uid": "conto-uid-1", "kind": "bank", "cash_account_type": "CACC", "currency": "EUR",
       "identifier": "IT00X0000000000000000000001", "display_name": "Banca di Prova …0001", "balances": []}
    ]
  }$$::jsonb)$q$,
  $$values (1)$$,
  'a renewal with one of the three accounts'
);
reset role;
select results_eq(
  $$select identifier, archived_at is not null, archived_by_server from public.accounts
    where connection_id = '00000000-0000-4000-8000-000000000c02' and identifier is not null
    order by identifier$$,
  $$values
    ('IT00X0000000000000000000001'::text, false, false),
    ('IT00X0000000000000000000002', true, true),
    ('IT00X0000000000000000000003', true, false)$$,
  'the account no longer returned is archived by the server; the one of the owner stays his'
);

set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000b');
select throws_ok(
  $$update public.accounts set archived_at = null where identifier = 'IT00X0000000000000000000002'$$,
  '23514', null,
  'the owner cannot restore an account archived by the server'
);
select throws_ok(
  $$update public.accounts set archived_by_server = false where identifier = 'IT00X0000000000000000000002'$$,
  '42501', null,
  'nor change the mark'
);
select lives_ok(
  $$update public.accounts set display_name = 'Conto vecchio' where identifier = 'IT00X0000000000000000000002'$$,
  'but he can still rename it'
);
reset role;

set local role service_role;
select results_eq(
  $q$select account_count from public.complete_bank_link('00000000-0000-4000-8000-000000000103', $${
    "session_id": "sessione-bruno-4",
    "valid_until": "2031-10-28T10:00:00+00:00",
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
  'a renewal with the three accounts again'
);
reset role;
select results_eq(
  $$select identifier, archived_at is not null, archived_by_server, display_name from public.accounts
    where connection_id = '00000000-0000-4000-8000-000000000c02' and identifier is not null
    order by identifier$$,
  $$values
    ('IT00X0000000000000000000001'::text, false, false, 'Banca di Prova …0001'::text),
    ('IT00X0000000000000000000002', false, false, 'Conto vecchio'),
    ('IT00X0000000000000000000003', true, false, 'Banca di Prova …0003')$$,
  'the account archived by the server comes back with its name; the one of the owner stays archived'
);

-- The default name without the ellipsis

update public.accounts set display_name = 'Banca di Prova …0001', identifier = 'IT00X0000000000000000000001'
where id = '00000000-0000-4000-8000-0000000000e1';
update public.accounts set display_name = 'Carta …0002', identifier = '000000******0002'
where id = '00000000-0000-4000-8000-0000000000e2';
update public.accounts set display_name = 'Conto di casa', identifier = 'IT00X0000000000000000000004'
where id = '00000000-0000-4000-8000-0000000000e4';
update public.accounts set display_name = 'Vacanze …2031', identifier = 'IT00X0000000000000000000009'
where id = '00000000-0000-4000-8000-0000000000e9';
select is(
  (
    select count(*)::int from public.accounts a
    where a.kind in ('bank', 'card')
      and a.display_name ~ ' …\d{4}$'
      and right(a.display_name, 4) = right(regexp_replace(a.identifier, '\D', '', 'g'), 4)
  ),
  public.rename_default_bank_accounts(),
  'every account never renamed changes its name'
);
select results_eq(
  $$select a.display_name from public.accounts a
    where a.id in ('00000000-0000-4000-8000-0000000000e1', '00000000-0000-4000-8000-0000000000e2',
                   '00000000-0000-4000-8000-0000000000e4', '00000000-0000-4000-8000-0000000000e9')
    order by a.id$$,
  array['Banca di Prova 0001', 'Carta 0002', 'Conto di casa', 'Vacanze …2031'],
  'the default names lose the ellipsis; the names of the owner stay'
);
select is(public.rename_default_bank_accounts(), 0, 'run again, nothing changes');
select ok(
  not has_function_privilege('authenticated', 'public.rename_default_bank_accounts()', 'execute'),
  'authenticated cannot rename the accounts'
);
select ok(
  not has_function_privilege('anon', 'public.rename_default_bank_accounts()', 'execute'),
  'anon cannot rename the accounts'
);

select * from finish();
rollback;
