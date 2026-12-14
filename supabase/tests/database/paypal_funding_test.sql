-- The funding account of a PayPal account and the payment split between the
-- PayPal balance and the bank (docs/spec/schema.md, 4, 5 and 9;
-- docs/spec/sincronizzazione.md, 6.4 and 7.1): the trigger on
-- accounts.funding_account_id, the permission on the column,
-- transfer_candidates with the column, apply_transfers and
-- set_manual_transfer with a greater funded payment, the default name
-- "PayPal". Invented users: Anna (a1) and Bruno (b1) in "Casa di prova".
-- Start date: 2031-03-01.
begin;

create extension if not exists pgtap with schema extensions;

select plan(36);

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

create function pg_temp.line(n int)
returns uuid
language sql
as $$
  select l.id from public.transaction_lines l
  where l.transaction_id = pg_temp.tx(line.n) and l.deleted_at is null
$$;

create function pg_temp.funding(code text)
returns uuid
language sql
as $$
  select a.funding_account_id from public.accounts a where a.id = pg_temp.acc(funding.code)
$$;

-- One transfer from the charge to the PayPal account, funding a payment.
create function pg_temp.to_paypal(out_n int, funded_n int)
returns jsonb
language sql
immutable
as $$
  select jsonb_build_array(jsonb_build_object(
    'from_account_id', pg_temp.acc('c1'),
    'to_account_id', pg_temp.acc('c3'),
    'out_transaction_id', pg_temp.tx(to_paypal.out_n),
    'in_transaction_id', null,
    'funded_transaction_id', pg_temp.tx(to_paypal.funded_n)
  ))
$$;

create function pg_temp.funded_of(out_n int)
returns uuid
language sql
as $$
  select tr.funded_transaction_id from public.transfers tr
  where tr.out_transaction_id = pg_temp.tx(funded_of.out_n) and tr.deleted_at is null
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
   'Banca Uno', 'IT', 'sessione-di-prova-1', false, 'active'),
  ('00000000-0000-4000-8000-0000000000e2', '00000000-0000-4000-8000-0000000000a1',
   'PayPal', 'IT', 'sessione-di-prova-2', false, 'active'),
  ('00000000-0000-4000-8000-0000000000e3', '00000000-0000-4000-8000-0000000000b1',
   'Banca Uno', 'IT', 'sessione-di-prova-3', false, 'active');

-- Anna: a current account, a card, two PayPal accounts (the second renamed
-- by her), an archived account. Bruno: a current account. Anna has a manual
-- account and, from the trigger, her cash account.
insert into public.accounts (
  id, household_id, owner_member_id, kind, connection_id, provider_account_id,
  cash_account_type, currency, display_name, identifier, archived_at
) values
  (pg_temp.acc('c1'), '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-0000000000a1', 'bank', '00000000-0000-4000-8000-0000000000e1',
   'conto-uid-1', 'CACC', 'EUR', 'Banca Uno …0001', 'IT00A0000000000000000000001', null),
  (pg_temp.acc('c2'), '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-0000000000a1', 'card', '00000000-0000-4000-8000-0000000000e1',
   'carta-uid-2', 'CARD', 'EUR', 'Carta …0002', '000000******0002', null),
  (pg_temp.acc('c3'), '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-0000000000a1', 'paypal', '00000000-0000-4000-8000-0000000000e2',
   'paypal-uid-3', 'OTHR', 'XXX', 'anna@example.com', 'anna@example.com', null),
  (pg_temp.acc('c4'), '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-0000000000a1', 'paypal', '00000000-0000-4000-8000-0000000000e2',
   'paypal-uid-4', 'OTHR', 'XXX', 'PayPal di casa', 'anna.casa@example.com', null),
  (pg_temp.acc('c5'), '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-0000000000a1', 'bank', '00000000-0000-4000-8000-0000000000e1',
   'conto-uid-5', 'CACC', 'EUR', 'Banca Uno …0005', 'IT00A0000000000000000000005',
   '2031-03-02 10:00+00'),
  (pg_temp.acc('c6'), '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-0000000000b1', 'bank', '00000000-0000-4000-8000-0000000000e3',
   'conto-uid-6', 'CACC', 'EUR', 'Banca Uno …0006', 'IT00A0000000000000000000006', null);
insert into public.accounts (id, household_id, owner_member_id, kind, currency, display_name) values
  (pg_temp.acc('c7'), '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-0000000000a1', 'manual', 'EUR', 'Salvadanaio di prova');

create function pg_temp.movement(n int, account_code text, movement_date date, amount_cents bigint)
returns void
language sql
as $$
  insert into public.transactions (
    id, household_id, account_id, source, paid_by_member_id, movement_date,
    booking_date, amount_cents, currency, counterparty
  )
  select pg_temp.tx(movement.n), a.household_id, a.id, 'bank', a.owner_member_id,
         movement.movement_date, movement.movement_date, movement.amount_cents, 'EUR',
         case when a.kind = 'paypal' then 'Negozio di prova' else 'PAYPAL EUROPE' end
  from public.accounts a
  where a.id = pg_temp.acc(movement.account_code)
$$;

-- Charges of the current account to PayPal and payments of PayPal.
select pg_temp.movement(101, 'c1', '2031-03-12', -3000);
select pg_temp.movement(102, 'c3', '2031-03-10', -7500);
select pg_temp.movement(103, 'c1', '2031-03-14', -2000);
select pg_temp.movement(104, 'c3', '2031-03-13', -2000);
select pg_temp.movement(105, 'c1', '2031-03-16', -1000);
select pg_temp.movement(106, 'c3', '2031-03-15', -1500);
select pg_temp.movement(107, 'c1', '2031-03-18', -4000);
select pg_temp.movement(108, 'c3', '2031-03-17', -3500);

-- The column and its permission

select has_column('public', 'accounts', 'funding_account_id', 'accounts has the funding account');
select ok(
  has_column_privilege('authenticated', 'public.accounts', 'funding_account_id', 'UPDATE'),
  'authenticated may update the funding account'
);

-- The trigger, as Anna

set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000a');

select lives_ok(
  $$update public.accounts set funding_account_id = '00000000-0000-4000-8000-0000000000c2'
    where id = '00000000-0000-4000-8000-0000000000c3'$$,
  'a card of the owner funds her PayPal account'
);
select lives_ok(
  $$update public.accounts set funding_account_id = null
    where id = '00000000-0000-4000-8000-0000000000c3'$$,
  'null: no funding account'
);
select throws_ok(
  $$update public.accounts set funding_account_id = '00000000-0000-4000-8000-0000000000c6'
    where id = '00000000-0000-4000-8000-0000000000c3'$$,
  'P0001', 'funding_account_not_valid',
  'an account of another owner: funding_account_not_valid'
);
select throws_ok(
  format(
    $$update public.accounts set funding_account_id = %L
      where id = '00000000-0000-4000-8000-0000000000c3'$$,
    (select a.id from public.accounts a
     where a.owner_member_id = '00000000-0000-4000-8000-0000000000a1' and a.kind = 'cash')
  ),
  'P0001', 'funding_account_not_valid',
  'the cash account: funding_account_not_valid'
);
select throws_ok(
  $$update public.accounts set funding_account_id = '00000000-0000-4000-8000-0000000000c7'
    where id = '00000000-0000-4000-8000-0000000000c3'$$,
  'P0001', 'funding_account_not_valid',
  'a manual account: funding_account_not_valid'
);
select throws_ok(
  $$update public.accounts set funding_account_id = '00000000-0000-4000-8000-0000000000c4'
    where id = '00000000-0000-4000-8000-0000000000c3'$$,
  'P0001', 'funding_account_not_valid',
  'another PayPal account: funding_account_not_valid'
);
select throws_ok(
  $$update public.accounts set funding_account_id = '00000000-0000-4000-8000-0000000000c5'
    where id = '00000000-0000-4000-8000-0000000000c3'$$,
  'P0001', 'funding_account_not_valid',
  'an archived account: funding_account_not_valid'
);
select throws_ok(
  $$update public.accounts set funding_account_id = '00000000-0000-4000-8000-0000000000c1'
    where id = '00000000-0000-4000-8000-0000000000c2'$$,
  'P0001', 'funding_account_not_valid',
  'on an account that is not PayPal: funding_account_not_valid'
);
select lives_ok(
  $$update public.accounts set funding_account_id = '00000000-0000-4000-8000-0000000000c1'
    where id = '00000000-0000-4000-8000-0000000000c3'$$,
  'the current account of the owner funds her PayPal account'
);
select is(pg_temp.funding('c3'), pg_temp.acc('c1'), 'the funding account is saved');

-- Bruno does not see Anna's accounts: his update changes nothing.
select pg_temp.login('00000000-0000-4000-8000-00000000000b');
select is_empty(
  $$with u as (
      update public.accounts set funding_account_id = null
      where id = '00000000-0000-4000-8000-0000000000c3' returning id
    )
    select id from u$$,
  'another member cannot change the funding account'
);
reset role;
select is(pg_temp.funding('c3'), pg_temp.acc('c1'), 'the funding account of Anna stays');

-- Archived later, the funding account stays, and the PayPal account still
-- changes its other columns.
update public.accounts set funding_account_id = pg_temp.acc('c2') where id = pg_temp.acc('c4');
update public.accounts set archived_at = '2031-03-20 10:00+00' where id = pg_temp.acc('c2');
select lives_ok(
  $$update public.accounts set display_name = 'PayPal di famiglia'
    where id = '00000000-0000-4000-8000-0000000000c4'$$,
  'an archived funding account written before stays'
);
update public.accounts set display_name = 'PayPal di casa', funding_account_id = null
where id = pg_temp.acc('c4');
update public.accounts set archived_at = null where id = pg_temp.acc('c2');

-- transfer_candidates

select is(
  (select a -> 'funding_account_id'
   from jsonb_array_elements(
     public.transfer_candidates('00000000-0000-4000-8000-0000000000a1', '2031-03-01') -> 'accounts'
   ) as e (a)
   where (a ->> 'id')::uuid = pg_temp.acc('c3')),
  to_jsonb(pg_temp.acc('c1')::text),
  'the candidates carry the funding account of a PayPal account'
);
select is(
  (select a -> 'funding_account_id'
   from jsonb_array_elements(
     public.transfer_candidates('00000000-0000-4000-8000-0000000000a1', '2031-03-01') -> 'accounts'
   ) as e (a)
   where (a ->> 'id')::uuid = pg_temp.acc('c1')),
  'null'::jsonb,
  'null for an account that is not PayPal'
);

-- apply_transfers: the greater payment only from the funding account

update public.accounts set funding_account_id = pg_temp.acc('c2') where id = pg_temp.acc('c3');
select is(
  public.apply_transfers('00000000-0000-4000-8000-0000000000a1', pg_temp.to_paypal(101, 102)),
  0,
  'a greater payment with another funding account: not written'
);
update public.accounts set funding_account_id = null where id = pg_temp.acc('c3');
select is(
  public.apply_transfers('00000000-0000-4000-8000-0000000000a1', pg_temp.to_paypal(101, 102)),
  0,
  'a greater payment without a funding account: not written'
);
update public.accounts set funding_account_id = pg_temp.acc('c1') where id = pg_temp.acc('c3');
select is(
  public.apply_transfers('00000000-0000-4000-8000-0000000000a1', pg_temp.to_paypal(101, 102)),
  1,
  'a greater payment with the funding account of the charge: written'
);
select is(pg_temp.funded_of(101), pg_temp.tx(102), 'the greater payment is funded');
select is(
  public.apply_transfers('00000000-0000-4000-8000-0000000000a1', pg_temp.to_paypal(103, 104)),
  1,
  'the same amount, as before'
);
select is(pg_temp.funded_of(103), pg_temp.tx(104), 'the payment of the same amount is funded');
select is(
  public.apply_transfers('00000000-0000-4000-8000-0000000000a1', pg_temp.to_paypal(105, 106)),
  1,
  'a smaller charge funding a greater payment, from the funding account'
);
select is(
  public.apply_transfers('00000000-0000-4000-8000-0000000000a1', pg_temp.to_paypal(107, 108)),
  0,
  'a payment smaller than the charge: never'
);

-- set_manual_transfer: a greater payment, without the funding account

update public.accounts set funding_account_id = null where id = pg_temp.acc('c3');
select pg_temp.movement(111, 'c1', '2031-03-20', -2500);
select pg_temp.movement(112, 'c3', '2031-03-19', -6000);
select pg_temp.movement(113, 'c3', '2031-03-19', -2400);
set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select is(
  public.set_manual_transfer(pg_temp.line(111), 1, pg_temp.acc('c3'), null, pg_temp.tx(113)) ->> 'error',
  'transfer_side_not_valid',
  'by hand, a payment smaller than the line: transfer_side_not_valid'
);
select is(
  public.set_manual_transfer(pg_temp.line(111), 1, pg_temp.acc('c3'), null, pg_temp.tx(112)) ->> 'status',
  'ok',
  'by hand, a greater payment without a funding account'
);
reset role;
select is(pg_temp.funded_of(111), pg_temp.tx(112), 'the greater payment funded by hand');

-- The default name "PayPal"

update public.accounts set display_name = identifier where id in (pg_temp.acc('c1'), pg_temp.acc('c3'));
select is(public.rename_default_paypal_accounts(), 1, 'one PayPal account never renamed');
select results_eq(
  $$select a.id, a.display_name from public.accounts a
    where a.id in ('00000000-0000-4000-8000-0000000000c1', '00000000-0000-4000-8000-0000000000c3',
                   '00000000-0000-4000-8000-0000000000c4')
    order by a.id$$,
  $$values ('00000000-0000-4000-8000-0000000000c1'::uuid, 'IT00A0000000000000000000001'::text),
           ('00000000-0000-4000-8000-0000000000c3'::uuid, 'PayPal'::text),
           ('00000000-0000-4000-8000-0000000000c4'::uuid, 'PayPal di casa'::text)$$,
  'never renamed becomes PayPal; renamed and other kinds stay'
);
select is(public.rename_default_paypal_accounts(), 0, 'run again, nothing changes');

-- Permissions of the functions

set local role authenticated;
select throws_ok(
  $$select public.rename_default_paypal_accounts()$$, '42501', null,
  'authenticated cannot rename the accounts'
);
reset role;
select ok(
  not has_function_privilege('authenticated', 'public.check_account_funding()', 'execute'),
  'authenticated cannot call the trigger function'
);
set local role anon;
select throws_ok(
  $$select public.rename_default_paypal_accounts()$$, '42501', null,
  'anon cannot rename the accounts'
);
reset role;
select ok(
  not has_function_privilege('authenticated', 'public.transfer_candidates(uuid, date)', 'execute'),
  'transfer_candidates stays for the service role'
);
select ok(
  has_function_privilege('authenticated', 'public.set_manual_transfer(uuid, int, uuid, uuid, uuid)', 'execute'),
  'set_manual_transfer stays for authenticated'
);

select * from finish();
rollback;
