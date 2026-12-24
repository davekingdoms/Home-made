-- PayPal payments in another currency (docs/spec/sincronizzazione.md, 7.1):
-- the funded payment takes the euro of the charge, by itself and by hand,
-- and gets its amount back when the transfer is undone.
-- Invented users: Anna (a1) and Bruno (b1) in "Casa di prova". Start date:
-- 2031-03-01. Anna has a bank and a PayPal account funded by it.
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

create function pg_temp.proposal(charge int, payment int)
returns jsonb
language sql
as $$
  select jsonb_build_array(jsonb_build_object(
    'from_account_id', pg_temp.acc('c2'), 'to_account_id', pg_temp.acc('c4'),
    'out_transaction_id', pg_temp.tx(charge), 'in_transaction_id', null,
    'funded_transaction_id', pg_temp.tx(payment)
  ))
$$;

create function pg_temp.amounts(n int)
returns table (amount bigint, currency text, original bigint, original_currency text, rate numeric)
language sql
as $$
  select t.amount_cents, t.currency, t.original_amount_cents, t.original_currency, t.exchange_rate
  from public.transactions t where t.id = pg_temp.tx(amounts.n)
$$;

create function pg_temp.undo(charge int)
returns jsonb
language sql
as $$
  select public.cancel_transfer(tr.id, tr.version)
  from public.transfers tr
  where tr.out_transaction_id = pg_temp.tx(undo.charge) and tr.deleted_at is null
$$;

select ok(
  not has_function_privilege('authenticated', 'public.is_payment_convertible(uuid)', 'execute')
    and not has_function_privilege('authenticated', 'public.is_plausible_cost(text, bigint, bigint)', 'execute')
    and not has_function_privilege('authenticated', 'public.convert_funded_payment(uuid)', 'execute')
    and not has_function_privilege('authenticated', 'public.restore_funded_payment()', 'execute'),
  'the helpers are internal'
);
select ok(
  public.is_plausible_cost('USD', -10000, -9200)
    and public.is_plausible_cost('GBP', -10000, -11900)
    and public.is_plausible_cost('CHF', -10000, -10800)
    and not public.is_plausible_cost('USD', -10000, -7400)
    and not public.is_plausible_cost('USD', -10000, -11100)
    and not public.is_plausible_cost('USD', -10000, 9200)
    and not public.is_plausible_cost('USD', 0, -9200)
    and not public.is_plausible_cost('SEK', -10000, -9200),
  'plausible costs: three currencies, within the bounds'
);

-- 301 funds 302, shared by halves before the conversion.
select pg_temp.movement(301, 'c2', '2031-03-12', -9201, 'EUR', 'PAYPAL');
select pg_temp.movement(302, 'c4', '2031-03-10', -10000, 'USD', 'Negozio di prova');
update public.transaction_lines l set kind = 'expense' where l.transaction_id = pg_temp.tx(302);
delete from public.line_shares s using public.transaction_lines l
where l.id = s.line_id and l.transaction_id = pg_temp.tx(302);
insert into public.line_shares (line_id, member_id, household_id, weight, amount_cents)
select l.id, m.id, l.household_id, 1, -5000
from public.transaction_lines l cross join public.members m
where l.transaction_id = pg_temp.tx(302);
set constraints all immediate;
set constraints all deferred;

select is(
  (
    select jsonb_object_agg(m ->> 'transaction_id', m -> 'convertible')
    from jsonb_array_elements(
      public.transfer_candidates(pg_temp.acc('a1'), '2031-03-01') -> 'movements'
    ) as e (m)
  ),
  jsonb_build_object(pg_temp.tx(301), false, pg_temp.tx(302), true),
  'the candidates say what can take the euro of a charge'
);
select is(public.apply_transfers(pg_temp.acc('a1'), pg_temp.proposal(301, 302)), 1, 'applied');
select results_eq(
  $$ select * from pg_temp.amounts(302) $$,
  $$ values (-9201::bigint, 'EUR', -10000::bigint, 'USD', 0.9201::numeric) $$,
  'the payment takes the euro of the charge and keeps its amount and the rate'
);
select results_eq(
  $$ select l.kind, l.amount_cents, array_agg(s.amount_cents order by s.member_id)
     from public.transaction_lines l join public.line_shares s on s.line_id = l.id
     where l.transaction_id = pg_temp.tx(302) group by l.id $$,
  $$ values ('expense', -9201::bigint, array[-4601, -4600]::bigint[]) $$,
  'the line and the shares follow, the classification stays'
);
select results_eq(
  $$ select funded_amount_cents, funded_currency from public.transfers
     where out_transaction_id = pg_temp.tx(301) $$,
  $$ values (-10000::bigint, 'USD') $$,
  'the transfer remembers it'
);

-- Undone: the amount is back.
set local role authenticated;
select pg_temp.login(pg_temp.acc('0a'));
select is(pg_temp.undo(301) ->> 'status', 'ok', 'Anna undoes the transfer');
reset role;
select results_eq(
  $$ select * from pg_temp.amounts(302) $$,
  $$ values (-10000::bigint, 'USD', null::bigint, null::text, null::numeric) $$,
  'the payment is in dollars again'
);
select results_eq(
  $$ select l.kind, array_agg(s.amount_cents order by s.member_id)
     from public.transaction_lines l join public.line_shares s on s.line_id = l.id
     where l.transaction_id = pg_temp.tx(302) group by l.id $$,
  $$ values ('expense', array[-5000, -5000]::bigint[]) $$,
  'with its shares and its classification'
);
select is(
  public.apply_transfers(pg_temp.acc('a1'), pg_temp.proposal(301, 302)), 0,
  'the automatic rules do not make it again'
);

-- By hand, then split in lines and undone.
set local role authenticated;
select is(
  (
    select public.set_manual_transfer(l.id, l.version, pg_temp.acc('c4'), null, pg_temp.tx(302)) ->> 'status'
    from public.transaction_lines l where l.transaction_id = pg_temp.tx(301)
  ),
  'ok', 'by hand, also after an undo'
);
reset role;
select is((select currency from pg_temp.amounts(302)), 'EUR', 'converted by hand');
set local role authenticated;
select lives_ok(
  $$ select public.split_line(
       (select l.id from public.transaction_lines l where l.transaction_id = pg_temp.tx(302)),
       jsonb_build_array(jsonb_build_object('id', pg_temp.tx(951), 'amount_cents', -3067))
     ) $$,
  'the payment is split in two lines'
);
select is(pg_temp.undo(301) ->> 'status', 'ok', 'undone with two lines');
reset role;
select results_eq(
  $$ select l.amount_cents from public.transaction_lines l
     where l.transaction_id = pg_temp.tx(302) and l.deleted_at is null order by l.position $$,
  $$ values (-6667::bigint), (-3333::bigint) $$,
  'each line keeps its part'
);

-- What the automatic rules refuse, checked again under the lock.
select pg_temp.movement(303, 'c2', '2031-03-12', -9200, 'EUR', 'PAYPAL');
select pg_temp.movement(304, 'c4', '2031-03-04', -10000, 'USD', 'Negozio di prova');
select pg_temp.movement(305, 'c4', '2031-03-10', -20000, 'USD', 'Negozio di prova');
select pg_temp.movement(306, 'c4', '2031-03-10', -10000, 'SEK', 'Negozio di prova');
select is(public.apply_transfers(pg_temp.acc('a1'), pg_temp.proposal(303, 304)), 0, 'more than 7 days before: no');
select is(public.apply_transfers(pg_temp.acc('a1'), pg_temp.proposal(303, 305)), 0, 'not a plausible cost: no');
select is(public.apply_transfers(pg_temp.acc('a1'), pg_temp.proposal(303, 306)), 0, 'another currency: no');

-- By hand any currency goes; linked to an advance in euro, no undo.
set local role authenticated;
select is(
  (
    select public.set_manual_transfer(l.id, l.version, pg_temp.acc('c4'), null, pg_temp.tx(306)) ->> 'status'
    from public.transaction_lines l where l.transaction_id = pg_temp.tx(303)
  ),
  'ok', 'by hand: any currency'
);
reset role;
insert into public.contacts (id, household_id, owner_member_id, name) values
  (pg_temp.tx(960), pg_temp.acc('f1'), pg_temp.acc('a1'), 'Persona di prova');
update public.transaction_lines l set kind = 'advance' where l.transaction_id = pg_temp.tx(306);
insert into public.advances (line_id, contact_id, expected_cents)
select l.id, pg_temp.tx(960), 9200
from public.transaction_lines l where l.transaction_id = pg_temp.tx(306);
set local role authenticated;
select is(
  pg_temp.undo(303) - 'version',
  '{"status": "error", "error": "funded_payment_linked"}'::jsonb,
  'a payment linked to an advance stops the undo'
);
reset role;
select is((select currency from pg_temp.amounts(306)), 'EUR', 'and nothing changes');
select is(
  (select deleted_at from public.transfers where out_transaction_id = pg_temp.tx(303)), null,
  'the transfer stays'
);

-- A payment already with a rate of the bank is not converted.
select pg_temp.movement(307, 'c4', '2031-03-10', -10000, 'USD', 'Negozio di prova');
update public.transactions set original_currency = 'GBP', original_amount_cents = -8000
where id = pg_temp.tx(307);
select ok(not public.is_payment_convertible(pg_temp.tx(307)), 'already with a rate: no');

-- A transfer written by the app itself never touches another movement.
select pg_temp.movement(308, 'c5', '2031-03-10', -5000, 'EUR', 'Libreria Esempio');
select pg_temp.movement(309, 'c2', '2031-03-12', -5000, 'EUR', 'PAYPAL');
update public.transactions set original_currency = 'USD', original_amount_cents = -1
where id = pg_temp.tx(308);
set local role authenticated;
select pg_temp.login(pg_temp.acc('0a'));
select lives_ok(
  $$ insert into public.transfers (
       id, household_id, from_account_id, to_account_id, out_transaction_id,
       funded_transaction_id, origin, funded_amount_cents, funded_currency
     ) values (
       pg_temp.tx(970), pg_temp.acc('f1'), pg_temp.acc('c2'), pg_temp.acc('c4'), pg_temp.tx(309),
       pg_temp.tx(308), 'manual', -1, 'USD'
     ) $$,
  'Anna writes a transfer that names a payment of Bruno'
);
select is(pg_temp.undo(309) ->> 'status', 'ok', 'and deletes it');
reset role;
select results_eq(
  $$ select amount, currency from pg_temp.amounts(308) $$,
  $$ values (-5000::bigint, 'EUR') $$,
  'the payment of Bruno is untouched'
);

-- A payment in euro is never converted.
select pg_temp.movement(310, 'c2', '2031-03-15', -1500, 'EUR', 'PAYPAL');
select pg_temp.movement(311, 'c4', '2031-03-14', -1500, 'EUR', 'Libreria Esempio');
select is(public.apply_transfers(pg_temp.acc('a1'), pg_temp.proposal(310, 311)), 1, 'euro as before');
select results_eq(
  $$ select t.funded_currency, a.original_currency from public.transfers t, pg_temp.amounts(311) a
     where t.out_transaction_id = pg_temp.tx(310) $$,
  $$ values (null::text, null::text) $$,
  'nothing converted'
);

select * from finish();
rollback;
