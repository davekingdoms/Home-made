-- Suggested transfers to PayPal (docs/spec/sincronizzazione.md, 7.5):
-- paypal_transfer_suggestions and dismiss_transfer_suggestion, the
-- confirmation with set_manual_transfer and the permissions.
-- Invented users: Anna (a1) and Bruno (b1) in "Casa di prova". Start date:
-- 2031-03-01. Anna has a bank without a counterparty field, a card and a
-- PayPal account funded by the bank.
begin;

create extension if not exists pgtap with schema extensions;

select plan(28);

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

-- The whole list and the conversion.
-- 215: an old charge without a payment, before the 45 days; 216, a payment
-- of PayPal even older. 217: a charge before any movement of PayPal.
select pg_temp.movement(216, 'c4', '2031-03-02', -100, null, 'Bar Prova');
select pg_temp.movement(215, 'c2', '2031-03-03', -5500,
  'SDD A : PAYPAL EUROPE S.A.R.L. ET CIE S.C.A 1000000000006/PAYPAL ADDEBITO SDD NUMERO 0000000006', null);
select pg_temp.classify(215);
select pg_temp.movement(217, 'c2', '2031-03-01', -6600,
  'SDD A : PAYPAL EUROPE S.A.R.L. ET CIE S.C.A 1000000000007/PAYPAL ADDEBITO SDD NUMERO 0000000007', null);
select pg_temp.classify(217);
-- 218 → 219: shared, with a category, a tag and the 730 flag.
insert into public.categories (id, household_id, scope, kind, name) values
  (pg_temp.tx(901), '00000000-0000-4000-8000-0000000000f1', 'shared', 'expense', 'Categoria di prova');
insert into public.tags (id, household_id, scope, owner_member_id, name) values
  (pg_temp.tx(902), '00000000-0000-4000-8000-0000000000f1', 'shared', null,
   'etichetta di prova');
select pg_temp.movement(218, 'c2', '2031-03-19', -1001,
  'SDD A : PAYPAL EUROPE S.A.R.L. ET CIE S.C.A 1000000000008/PAYPAL ADDEBITO SDD NUMERO 0000000008', null);
select pg_temp.movement(219, 'c4', '2031-03-18', -1001, null, 'Cartoleria Esempio');
update public.transaction_lines l
set kind = 'expense', category_id = pg_temp.tx(901), deductible_730 = true
where l.transaction_id = pg_temp.tx(218);
delete from public.line_shares s
using public.transaction_lines l
where l.id = s.line_id and l.transaction_id = pg_temp.tx(218);
insert into public.line_shares (line_id, member_id, household_id, weight, amount_cents)
select l.id, m.id, l.household_id, 1,
       case when m.id = l.paid_by_member_id then -501 else -500 end
from public.transaction_lines l
cross join public.members m
where l.transaction_id = pg_temp.tx(218);
insert into public.line_tags (line_id, tag_id)
select l.id, pg_temp.tx(902) from public.transaction_lines l where l.transaction_id = pg_temp.tx(218);

create function pg_temp.item(n int, funded int, version_shift int default 0)
returns jsonb
language sql
security definer
as $$
  select jsonb_build_object(
    'line_id', l.id, 'version', l.version + item.version_shift,
    'paypal_account_id', pg_temp.acc('c4'),
    'funded_transaction_id', pg_temp.tx(item.funded)
  )
  from public.transaction_lines l
  where l.transaction_id = pg_temp.tx(item.n) and l.deleted_at is null
$$;
grant execute on function pg_temp.item(int, int, int) to authenticated;

select ok(
  not has_function_privilege('anon', 'public.paypal_charges(date)', 'execute')
    and not has_function_privilege('anon', 'public.convert_paypal_charges(jsonb)', 'execute'),
  'list and conversion: not for anon'
);

set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select results_eq(
  $$ select (e.value ->> 'transaction_id')::uuid, (e.value ->> 'funded_transaction_id')::uuid
     from jsonb_array_elements(public.paypal_charges('2031-06-20')) with ordinality as e (value, ord)
     order by e.ord $$,
  $$ values (pg_temp.tx(218), pg_temp.tx(219)), (pg_temp.tx(210), null::uuid),
            (pg_temp.tx(203), null), (pg_temp.tx(215), null) $$,
  'every charge since PayPal is there, with its payment when unique; not the dismissed one'
);
select is(pg_temp.suggested('2031-03-20'), array[pg_temp.tx(218)], 'the suggestions: only with a payment');
select throws_ok(
  $$ select public.convert_paypal_charges('[{"line_id": "x"}]') $$,
  'P0001', 'invalid_charges', 'the shape is checked'
);

select pg_temp.login('00000000-0000-4000-8000-00000000000b');
select is(
  public.convert_paypal_charges(jsonb_build_array(pg_temp.item(218, 219))),
  '{"converted": 0, "moved": 0, "failed": 1, "error": "not_found"}'::jsonb,
  'Bruno, who shares the expense, cannot convert the charge of Anna'
);

select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select is(
  public.convert_paypal_charges(jsonb_build_array(
    pg_temp.item(210, null, 5), pg_temp.item(218, 219), pg_temp.item(215, null)
  )),
  '{"converted": 2, "moved": 1, "failed": 1, "error": "conflict"}'::jsonb,
  'one refused does not stop the others'
);
reset role;
select results_eq(
  $$ select l.kind, l.category_id, l.deductible_730 from public.transaction_lines l
     where l.transaction_id = pg_temp.tx(219) $$,
  $$ values ('expense', pg_temp.tx(901), true) $$,
  'the payment takes kind, category and 730 flag'
);
select results_eq(
  $$ select s.member_id, s.amount_cents from public.line_shares s
     join public.transaction_lines l on l.id = s.line_id
     where l.transaction_id = pg_temp.tx(219) order by 1 $$,
  $$ values ('00000000-0000-4000-8000-0000000000a1'::uuid, -501::bigint),
            ('00000000-0000-4000-8000-0000000000b1'::uuid, -500::bigint) $$,
  'the shares'
);
select results_eq(
  $$ select l.transaction_id from public.line_tags lt
     join public.transaction_lines l on l.id = lt.line_id where lt.tag_id = pg_temp.tx(902) $$,
  $$ values (pg_temp.tx(219)) $$,
  'and the tags, which leave the charge'
);
select results_eq(
  $$ select l.kind, l.category_id, (select count(*) from public.line_shares s where s.line_id = l.id)
     from public.transaction_lines l where l.transaction_id = pg_temp.tx(218) $$,
  $$ values ('transfer', null::uuid, 1::bigint) $$,
  'the charge is a transfer'
);

-- A payment already classified keeps its own.
select pg_temp.movement(220, 'c2', '2031-03-20', -1200,
  'SDD A : PAYPAL EUROPE S.A.R.L. ET CIE S.C.A 1000000000009/PAYPAL ADDEBITO SDD NUMERO 0000000009', null);
select pg_temp.movement(221, 'c4', '2031-03-20', -1200, null, 'Vivaio Esempio');
update public.transaction_lines l set kind = 'expense', category_id = pg_temp.tx(901)
where l.transaction_id = pg_temp.tx(220);
update public.transaction_lines l set kind = 'saving' where l.transaction_id = pg_temp.tx(221);
set local role authenticated;
select is(
  public.convert_paypal_charges(jsonb_build_array(pg_temp.item(220, 221))),
  '{"converted": 1, "moved": 0, "failed": 0, "error": null}'::jsonb,
  'converted, nothing moved'
);
reset role;
select is(
  (select l.kind from public.transaction_lines l where l.transaction_id = pg_temp.tx(221)),
  'saving', 'the payment keeps its classification'
);

select * from finish();
rollback;
