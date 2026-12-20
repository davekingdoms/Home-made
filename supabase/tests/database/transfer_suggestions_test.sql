-- Suggested transfers to PayPal (docs/spec/sincronizzazione.md, 7.5):
-- paypal_transfer_suggestions and dismiss_transfer_suggestion, the
-- confirmation with set_manual_transfer and the permissions.
-- Invented users: Anna (a1) and Bruno (b1) in "Casa di prova". Start date:
-- 2031-03-01. Anna has a bank without a counterparty field, a card and a
-- PayPal account funded by the bank.
begin;

create extension if not exists pgtap with schema extensions;

select plan(16);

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

create function pg_temp.acc(code text)
returns uuid
language sql
immutable
as $$
  select ('00000000-0000-4000-8000-0000000000' || code)::uuid
$$;

create function pg_temp.tx(n int)
returns uuid
language sql
immutable
as $$
  select ('00000000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;

insert into auth.users (id, aud, role) values
  ('00000000-0000-4000-8000-00000000000a', 'authenticated', 'authenticated'),
  ('00000000-0000-4000-8000-00000000000b', 'authenticated', 'authenticated');
insert into public.profiles (id, display_name) values
  ('00000000-0000-4000-8000-00000000000a', 'Anna'),
  ('00000000-0000-4000-8000-00000000000b', 'Bruno');
insert into public.households (id, name, start_date) values
  ('00000000-0000-4000-8000-0000000000f1', 'Casa di prova', '2031-03-01');
insert into public.members (id, household_id, user_id, start_date) values
  ('00000000-0000-4000-8000-0000000000a1', '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-00000000000a', '2031-03-01'),
  ('00000000-0000-4000-8000-0000000000b1', '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-00000000000b', '2031-03-01');

insert into public.bank_connections (id, member_id, aspsp_name, aspsp_country, session_id, uses_global_app, status) values
  ('00000000-0000-4000-8000-0000000000e1', '00000000-0000-4000-8000-0000000000a1',
   'Banca di Prova', 'IT', 'sessione-di-prova-1', false, 'active'),
  ('00000000-0000-4000-8000-0000000000e3', '00000000-0000-4000-8000-0000000000a1',
   'PayPal', 'IT', 'sessione-di-prova-3', false, 'active'),
  ('00000000-0000-4000-8000-0000000000e4', '00000000-0000-4000-8000-0000000000b1',
   'Banca di Prova', 'IT', 'sessione-di-prova-4', false, 'active');

insert into public.accounts (
  id, household_id, owner_member_id, kind, connection_id, provider_account_id,
  cash_account_type, currency, display_name, identifier
) values
  (pg_temp.acc('c2'), '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-0000000000a1', 'bank', '00000000-0000-4000-8000-0000000000e1',
   'conto-uid-1', 'CACC', 'EUR', 'Banca di Prova …0001', 'IT00A0000000000000000000001'),
  (pg_temp.acc('c4'), '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-0000000000a1', 'paypal', '00000000-0000-4000-8000-0000000000e3',
   'paypal-uid-1', 'OTHR', 'XXX', 'anna.paypal@example.com', 'anna.paypal@example.com'),
  (pg_temp.acc('c5'), '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-0000000000b1', 'bank', '00000000-0000-4000-8000-0000000000e4',
   'conto-uid-5', 'CACC', 'EUR', 'Banca di Prova …0005', 'IT00A0000000000000000000005');

update public.accounts set funding_account_id = pg_temp.acc('c2') where id = pg_temp.acc('c4');

create function pg_temp.movement(
  n int, account_code text, movement_date date, amount_cents bigint,
  description text, counterparty text
)
returns void
language sql
as $$
  insert into public.transactions (
    id, household_id, account_id, source, paid_by_member_id, movement_date,
    booking_date, amount_cents, currency, description, counterparty
  )
  select pg_temp.tx(movement.n), a.household_id, a.id, 'bank', a.owner_member_id,
         movement.movement_date, movement.movement_date, movement.amount_cents, 'EUR',
         movement.description, movement.counterparty
  from public.accounts a
  where a.id = pg_temp.acc(movement.account_code)
$$;

-- Classified by hand: the line of a movement becomes an expense.
create function pg_temp.classify(n int)
returns void
language sql
as $$
  update public.transaction_lines l set kind = 'expense'
  where l.transaction_id = pg_temp.tx(classify.n) and l.deleted_at is null
$$;

-- The charges in the suggestions of the caller, newest first.
create function pg_temp.suggested(today date)
returns uuid[]
language sql
as $$
  select coalesce(array_agg((e.value ->> 'transaction_id')::uuid order by e.ordinality), '{}')
  from jsonb_array_elements(public.paypal_transfer_suggestions(suggested.today))
    with ordinality as e (value, ordinality)
$$;

-- 201 → 202: a charge classified by hand, one payment of its amount.
select pg_temp.movement(201, 'c2', '2031-03-11', -3200,
  'SDD A : PAYPAL EUROPE S.A.R.L. ET CIE S.C.A 1000000000001/PAYPAL ADDEBITO SDD NUMERO 0000000001', null);
select pg_temp.movement(202, 'c4', '2031-03-08', -3200, null, 'Negozio di prova');
select pg_temp.classify(201);
-- 203: two payments of its amount, no suggestion.
select pg_temp.movement(203, 'c2', '2031-03-12', -4100,
  'SDD A : PAYPAL EUROPE S.A.R.L. ET CIE S.C.A 1000000000002/PAYPAL ADDEBITO SDD NUMERO 0000000002', null);
select pg_temp.movement(204, 'c4', '2031-03-10', -4100, null, 'Libreria Esempio');
select pg_temp.movement(205, 'c4', '2031-03-11', -4100, null, 'App Esempio');
select pg_temp.classify(203);
-- 206: a counterparty that is not PayPal.
select pg_temp.movement(206, 'c2', '2031-03-13', -900, 'PAGATO CON PAYPAL', 'FERRAMENTA PROVA');
select pg_temp.movement(207, 'c4', '2031-03-12', -900, null, 'Ferramenta Prova');
select pg_temp.classify(206);
-- 208: still to classify, the automatic rule's job.
select pg_temp.movement(208, 'c2', '2031-03-14', -1500,
  'SDD A : PAYPAL EUROPE S.A.R.L. ET CIE S.C.A 1000000000003/PAYPAL ADDEBITO SDD NUMERO 0000000003', null);
select pg_temp.movement(209, 'c4', '2031-03-13', -1500, null, 'Negozio di prova');
-- 210: the only payment is a withdrawal to the bank (211).
select pg_temp.movement(210, 'c2', '2031-03-15', -2200,
  'SDD A : PAYPAL EUROPE S.A.R.L. ET CIE S.C.A 1000000000004/PAYPAL ADDEBITO SDD NUMERO 0000000004', null);
select pg_temp.movement(212, 'c4', '2031-03-14', -2200, 'Trasferimento sul conto bancario', null);
select pg_temp.movement(211, 'c2', '2031-03-14', 2200, 'ORD:PAYPAL DT.ORD:140331 SCT ISTANTANEO', null);
select pg_temp.classify(210);
-- 213 → 214: a second suggestion, dismissed later.
select pg_temp.movement(213, 'c2', '2031-03-16', -700,
  'SDD A : PAYPAL EUROPE S.A.R.L. ET CIE S.C.A 1000000000005/PAYPAL ADDEBITO SDD NUMERO 0000000005', null);
select pg_temp.movement(214, 'c4', '2031-03-16', -700, null, 'Edicola Esempio');
select pg_temp.classify(213);

-- The helper is internal.
select ok(
  not has_function_privilege('authenticated', 'public.is_paypal_movement(text, text)', 'execute'),
  'is_paypal_movement: not for the app'
);
select ok(
  not has_function_privilege('anon', 'public.paypal_transfer_suggestions(date)', 'execute')
    and not has_function_privilege('anon', 'public.dismiss_transfer_suggestion(uuid)', 'execute'),
  'suggestions and dismissal: not for anon'
);
select ok(
  public.is_paypal_movement('PayPal Europe', null)
    and public.is_paypal_movement(null, 'ORD:PAYPAL DT.ORD:010331')
    and not public.is_paypal_movement('ANNA ESEMPIO', 'RIMBORSO PAYPAL')
    and not public.is_paypal_movement(null, 'NEGOZIOPAYPALPROVA')
    and not public.is_paypal_movement(null, null),
  'is_paypal_movement: the counterparty first, the word in the description without one'
);

set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000a');

select is(
  pg_temp.suggested('2031-03-20'),
  array[pg_temp.tx(213), pg_temp.tx(201)],
  'Anna: the charges classified by hand with one payment, newest first; not with two payments, another counterparty, to classify or a withdrawal'
);
select is(
  (
    select e.value - 'line_id' - 'line_version'
    from jsonb_array_elements(public.paypal_transfer_suggestions('2031-03-20')) as e (value)
    where (e.value ->> 'transaction_id')::uuid = pg_temp.tx(201)
  ),
  jsonb_build_object(
    'transaction_id', pg_temp.tx(201),
    'paypal_account_id', pg_temp.acc('c4'),
    'funded_transaction_id', pg_temp.tx(202),
    'funded_counterparty', 'Negozio di prova',
    'funded_date', '2031-03-08',
    'funded_amount_cents', -3200,
    'currency', 'EUR'
  ),
  'the suggestion: the PayPal account funded by the bank and the payment'
);
select is(
  pg_temp.suggested('2031-05-20'),
  '{}'::uuid[],
  'outside the 45 days: nothing'
);
select throws_ok(
  $$ select public.paypal_transfer_suggestions(null) $$,
  'P0001', 'invalid_today', 'today is required'
);

select is(
  public.dismiss_transfer_suggestion(pg_temp.tx(213)),
  '{"status": "ok"}'::jsonb,
  'Anna dismisses a suggestion'
);
select is(
  public.dismiss_transfer_suggestion(pg_temp.tx(213)),
  '{"status": "ok"}'::jsonb,
  'dismissing again is fine'
);
select is(
  pg_temp.suggested('2031-03-20'),
  array[pg_temp.tx(201)],
  'a dismissed charge is never suggested again'
);

select pg_temp.login('00000000-0000-4000-8000-00000000000b');
select is(pg_temp.suggested('2031-03-20'), '{}'::uuid[], 'Bruno: none of Anna''s');
select is(
  public.dismiss_transfer_suggestion(pg_temp.tx(201)),
  '{"status": "error", "error": "not_found"}'::jsonb,
  'Bruno cannot dismiss a movement of Anna'
);

-- The confirmation is the manual transfer with the funded payment.
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select is(
  (
    select public.set_manual_transfer(
      (e.value ->> 'line_id')::uuid,
      (e.value ->> 'line_version')::int,
      (e.value ->> 'paypal_account_id')::uuid,
      null,
      (e.value ->> 'funded_transaction_id')::uuid
    ) ->> 'status'
    from jsonb_array_elements(public.paypal_transfer_suggestions('2031-03-20')) as e (value)
    where (e.value ->> 'transaction_id')::uuid = pg_temp.tx(201)
  ),
  'ok',
  'confirmed with set_manual_transfer'
);
select is(pg_temp.suggested('2031-03-20'), '{}'::uuid[], 'a charge in a transfer is no longer suggested');

reset role;

select is(
  (select l.kind from public.transaction_lines l
   where l.transaction_id = pg_temp.tx(201) and l.deleted_at is null),
  'transfer',
  'the charge is a transfer'
);
select is(
  (select t.funded_transaction_id from public.transfers t
   where t.out_transaction_id = pg_temp.tx(201) and t.deleted_at is null),
  pg_temp.tx(202),
  'funding the payment'
);

select * from finish();
rollback;
