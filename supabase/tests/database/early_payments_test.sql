-- Charges of a PayPal payment made before the start date
-- (docs/spec/sincronizzazione.md, 7.1): the automatic transfer says which
-- payment it is and stays out of the budget, also once undone.
-- Invented users: Anna (a1) and Bruno (b1) in "Casa di prova". Start date:
-- 2031-03-01. Anna has a bank and a PayPal account funded by it.
begin;

create extension if not exists pgtap with schema extensions;

select plan(23);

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
  (pg_temp.acc('0a'), 'authenticated', 'authenticated'),
  (pg_temp.acc('0b'), 'authenticated', 'authenticated');
insert into public.profiles (id, display_name) values
  (pg_temp.acc('0a'), 'Anna'),
  (pg_temp.acc('0b'), 'Bruno');
insert into public.households (id, name, start_date) values
  (pg_temp.acc('f1'), 'Casa di prova', '2031-03-01');
insert into public.members (id, household_id, user_id, start_date) values
  (pg_temp.acc('a1'), pg_temp.acc('f1'), pg_temp.acc('0a'), '2031-03-01'),
  (pg_temp.acc('b1'), pg_temp.acc('f1'), pg_temp.acc('0b'), '2031-03-01');
insert into public.bank_connections (id, member_id, aspsp_name, aspsp_country, session_id, uses_global_app, status) values
  (pg_temp.acc('e1'), pg_temp.acc('a1'), 'Banca di Prova', 'IT', 'sessione-di-prova-1', false, 'active'),
  (pg_temp.acc('e3'), pg_temp.acc('a1'), 'PayPal', 'IT', 'sessione-di-prova-3', false, 'active'),
  (pg_temp.acc('e4'), pg_temp.acc('b1'), 'PayPal', 'IT', 'sessione-di-prova-4', false, 'active');
insert into public.accounts (
  id, household_id, owner_member_id, kind, connection_id, provider_account_id,
  cash_account_type, currency, display_name, identifier
) values
  (pg_temp.acc('c2'), pg_temp.acc('f1'), pg_temp.acc('a1'), 'bank', pg_temp.acc('e1'),
   'conto-uid-1', 'CACC', 'EUR', 'Banca di Prova …0001', 'IT00A0000000000000000000001'),
  (pg_temp.acc('c4'), pg_temp.acc('f1'), pg_temp.acc('a1'), 'paypal', pg_temp.acc('e3'),
   'paypal-uid-1', 'OTHR', 'XXX', 'anna.paypal@example.com', 'anna.paypal@example.com'),
  (pg_temp.acc('c5'), pg_temp.acc('f1'), pg_temp.acc('b1'), 'paypal', pg_temp.acc('e4'),
   'paypal-uid-2', 'OTHR', 'XXX', 'bruno.paypal@example.com', 'bruno.paypal@example.com');
update public.accounts set funding_account_id = pg_temp.acc('c2') where id = pg_temp.acc('c4');

create function pg_temp.movement(
  n int, account_code text, movement_date date, amount_cents bigint, currency text, counterparty text
)
returns void
language sql
as $$
  insert into public.transactions (
    id, household_id, account_id, source, paid_by_member_id, movement_date,
    booking_date, amount_cents, currency, counterparty
  )
  select pg_temp.tx(movement.n), a.household_id, a.id, 'bank', a.owner_member_id,
         movement.movement_date, movement.movement_date, movement.amount_cents,
         movement.currency, movement.counterparty
  from public.accounts a
  where a.id = pg_temp.acc(movement.account_code)
$$;

create function pg_temp.undo(charge int)
returns jsonb
language sql
as $$
  select public.cancel_transfer(tr.id, tr.version)
  from public.transfers tr
  where tr.out_transaction_id = pg_temp.tx(undo.charge) and tr.deleted_at is null
$$;


-- A row of the PayPal account, only in the raw data.
create function pg_temp.raw(
  n int, movement_date date, amount_cents bigint, currency text, name text,
  sub_code text default 'PAYMENT', status text default 'BOOK', transaction_id uuid default null
)
returns void
language sql
as $$
  insert into public.bank_raw_transactions (
    id, account_id, entry_reference, dedup_hash, dedup_ordinal, status, transaction_date,
    amount_cents, currency, payload, transaction_id
  )
  values (
    pg_temp.tx(raw.n), pg_temp.acc('c4'), 'PP' || raw.n, 'hash-' || raw.n, 1, raw.status,
    raw.movement_date, raw.amount_cents, raw.currency,
    jsonb_build_object(
      'creditor', case when raw.name is not null then jsonb_build_object('name', raw.name) end,
      'bank_transaction_code', jsonb_build_object('code', 'PAYMENT', 'sub_code', raw.sub_code)
    ),
    raw.transaction_id
  )
$$;

-- The automatic transfer of a charge to the PayPal account.
create function pg_temp.apply(charge int)
returns int
language sql
as $$
  select public.apply_transfers(pg_temp.acc('a1'), jsonb_build_array(jsonb_build_object(
    'from_account_id', pg_temp.acc('c2'), 'to_account_id', pg_temp.acc('c4'),
    'out_transaction_id', pg_temp.tx(charge), 'in_transaction_id', null,
    'funded_transaction_id', null
  )))
$$;

create function pg_temp.early(n int)
returns text
language sql
as $$
  select concat_ws(' ', l.kind, coalesce(t.early_payment_on::text, '-'),
    coalesce(t.early_payment_name, '-'), case when l.excluded_from_budget then 'out' else 'in' end)
  from public.transactions t
  join public.transaction_lines l on l.transaction_id = t.id and l.deleted_at is null
  where t.id = pg_temp.tx(early.n)
$$;

select ok(
  not has_function_privilege('authenticated', 'public.mark_early_payment(uuid, uuid)', 'execute')
    and not has_function_privilege('authenticated', 'public.mark_transfer_early_payment()', 'execute'),
  'the functions are internal'
);

-- The payment of 26 February, charged on 1 March.
select pg_temp.raw(501, '2031-02-26', -1500, 'EUR', '  Negozio   di prova ');
select pg_temp.movement(401, 'c2', '2031-03-01', -1500, 'EUR', 'PAYPAL');
select is(pg_temp.apply(401), 1, 'the charge is a transfer');
select is(
  pg_temp.early(401), 'transfer 2031-02-26 Negozio di prova out',
  'with the day and the name of the payment, out of the budget'
);

-- Another charge of the same amount: the payment is already taken.
select pg_temp.movement(402, 'c2', '2031-03-02', -1500, 'EUR', 'PAYPAL');
select pg_temp.apply(402);
select is(pg_temp.early(402), 'transfer - - in', 'a payment is taken by one charge only');

-- No payment; one of more than 7 days before; one not booked; a withdrawal.
select pg_temp.raw(502, '2031-02-22', -2000, 'EUR', 'Negozio di prova');
select pg_temp.raw(503, '2031-02-27', -2000, 'EUR', 'Negozio di prova', status => 'PDNG');
select pg_temp.raw(504, '2031-02-27', -2000, 'EUR', null, 'MONEY_TRANSFER');
select pg_temp.movement(403, 'c2', '2031-03-02', -2000, 'EUR', 'PAYPAL');
select pg_temp.apply(403);
select is(pg_temp.early(403), 'transfer - - in', 'too old, not booked or a withdrawal: nothing');

-- Two payments on a par.
select pg_temp.raw(505, '2031-02-27', -2500, 'EUR', 'Negozio di prova');
select pg_temp.raw(506, '2031-02-28', -2500, 'EUR', 'Libreria di prova');
select pg_temp.movement(404, 'c2', '2031-03-02', -2500, 'EUR', 'PAYPAL');
select pg_temp.apply(404);
select is(pg_temp.early(404), 'transfer - - in', 'two payments on a par: nothing');

-- On a par with a payment of the app.
select pg_temp.raw(507, '2031-02-28', -3000, 'EUR', 'Negozio di prova');
select pg_temp.movement(311, 'c4', '2031-03-01', -3000, 'EUR', 'Libreria di prova');
select pg_temp.raw(508, '2031-03-01', -3000, 'EUR', 'Libreria di prova', transaction_id => pg_temp.tx(311));
select pg_temp.movement(405, 'c2', '2031-03-02', -3000, 'EUR', 'PAYPAL');
select pg_temp.apply(405);
select is(pg_temp.early(405), 'transfer - - in', 'on a par with a payment after the start date: nothing');

-- The same, once that payment has its charge.
select pg_temp.raw(509, '2031-02-28', -3500, 'EUR', 'Negozio di prova');
select pg_temp.movement(312, 'c4', '2031-03-01', -3500, 'EUR', 'Libreria di prova');
select pg_temp.raw(510, '2031-03-01', -3500, 'EUR', 'Libreria di prova', transaction_id => pg_temp.tx(312));
select pg_temp.movement(406, 'c2', '2031-03-02', -3500, 'EUR', 'PAYPAL');
select pg_temp.movement(407, 'c2', '2031-03-03', -3500, 'EUR', 'PAYPAL');
select public.apply_transfers(pg_temp.acc('a1'), jsonb_build_array(jsonb_build_object(
  'from_account_id', pg_temp.acc('c2'), 'to_account_id', pg_temp.acc('c4'),
  'out_transaction_id', pg_temp.tx(407), 'in_transaction_id', null,
  'funded_transaction_id', pg_temp.tx(312)
)));
select pg_temp.apply(406);
select is(pg_temp.early(407), 'transfer - - in', 'a charge with its payment: nothing');
select is(
  pg_temp.early(406), 'transfer 2031-02-28 Negozio di prova out',
  'a payment with its charge is not on a par'
);

-- An installment, without the name of PayPal.
select pg_temp.raw(511, '2031-02-27', -4000, 'EUR', 'PayPal', 'LOAN');
select pg_temp.movement(408, 'c2', '2031-03-01', -4000, 'EUR', 'PAYPAL');
select pg_temp.apply(408);
select is(pg_temp.early(408), 'transfer 2031-02-27 - out', 'an installment: the day only');

-- In dollars, with a plausible cost.
select pg_temp.raw(512, '2031-02-27', -5000, 'USD', 'Negozio di prova');
select pg_temp.movement(409, 'c2', '2031-03-01', -4600, 'EUR', 'PAYPAL');
select pg_temp.apply(409);
select is(
  pg_temp.early(409), 'transfer 2031-02-27 Negozio di prova out',
  'a payment in another currency, with a plausible cost'
);

-- The same payment for a charge of another plausible amount: already taken.
select pg_temp.movement(411, 'c2', '2031-03-02', -4500, 'EUR', 'PAYPAL');
select pg_temp.apply(411);
select is(pg_temp.early(411), 'transfer - - in', 'a payment another charge took: nothing');

-- A transfer to the bank account, by hand or with an inflow is not looked at.
insert into public.transfers (household_id, from_account_id, to_account_id, out_transaction_id, origin)
select pg_temp.acc('f1'), pg_temp.acc('c2'), pg_temp.acc('c4'), pg_temp.tx(410), 'manual'
from (select pg_temp.raw(513, '2031-02-27', -6000, 'EUR', 'Negozio di prova'),
             pg_temp.movement(410, 'c2', '2031-03-01', -6000, 'EUR', 'PAYPAL')) as made;
select is(
  (select t.early_payment_on from public.transactions t where t.id = pg_temp.tx(410)), null::date,
  'a transfer made by hand: nothing'
);

-- The transfer undone by Anna: to classify, still out of the budget.
set local role authenticated;
select pg_temp.login(pg_temp.acc('0a'));
select is(pg_temp.undo(401) ->> 'status', 'ok', 'Anna undoes the transfer');
select is(
  pg_temp.early(401), '2031-02-26 Negozio di prova out',
  'to classify, with its payment, still out of the budget'
);
select is(pg_temp.undo(403) ->> 'status', 'ok', 'Anna undoes another one');
select is(pg_temp.early(403), '- - in', 'without a payment before the start date: in the budget');

-- The app does not write the payment, but can put the line in the budget.
select throws_ok(
  $$update public.transactions set early_payment_on = '2031-02-20' where id = pg_temp.tx(402)$$,
  '42501', null, 'the app does not write the day'
);
select throws_ok(
  $$update public.transactions set early_payment_name = 'Altro' where id = pg_temp.tx(401)$$,
  '42501', null, 'the app does not write the name'
);
update public.transaction_lines set excluded_from_budget = false where transaction_id = pg_temp.tx(401);
select is(pg_temp.early(401), '2031-02-26 Negozio di prova in', 'the owner can count it');

-- Linked by hand to its real payment, imported later: no longer marked.
reset role;
select pg_temp.movement(412, 'c4', '2031-03-01', -4600, 'EUR', 'Negozio di prova');
set local role authenticated;
select is(pg_temp.undo(409) ->> 'status', 'ok', 'Anna undoes the charge in another currency');
select public.set_manual_transfer(l.id, l.version, pg_temp.acc('c4'), null, pg_temp.tx(412))
from public.transaction_lines l where l.transaction_id = pg_temp.tx(409);
select is(pg_temp.early(409), 'transfer - - in', 'linked to its payment: no longer marked');

-- Bruno does not see it.
select pg_temp.login(pg_temp.acc('0b'));
select is(
  (select count(*)::int from public.transactions t where t.id = pg_temp.tx(401)), 0,
  'the other members do not see the payment'
);

select * from finish();
rollback;
