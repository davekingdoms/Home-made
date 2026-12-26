-- Payments rewritten by the bank (docs/spec/sincronizzazione.md, 5 and 12,
-- case 20): a card without references whose bank sends each payment as an
-- authorization, then as a provisional row dated the day it is read, then as
-- a booked row, one at a time. Invented rows on the format of such a card.
-- Anna (a1) in "Casa di prova", start date 2031-03-01.

begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select plan(38);

insert into auth.users (id, aud, role) values
  ('00000000-0000-4000-8000-00000000000a', 'authenticated', 'authenticated');
insert into public.profiles (id, display_name) values
  ('00000000-0000-4000-8000-00000000000a', 'Anna');
insert into public.households (id, name, start_date) values
  ('00000000-0000-4000-8000-0000000000f1', 'Casa di prova', '2031-03-01');
insert into public.members (id, household_id, user_id, start_date) values
  ('00000000-0000-4000-8000-0000000000a1', '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-00000000000a', '2031-03-01');
insert into public.bank_connections (id, member_id, aspsp_name, aspsp_country, session_id, uses_global_app, status) values
  ('00000000-0000-4000-8000-0000000000e1', '00000000-0000-4000-8000-0000000000a1',
   'Banca di Prova', 'IT', 'sessione-di-prova-1', false, 'active');
insert into public.accounts (
  id, household_id, owner_member_id, kind, connection_id, provider_account_id,
  cash_account_type, currency, display_name, identifier
)
select format('00000000-0000-4000-8000-0000000000c%s', n)::uuid,
       '00000000-0000-4000-8000-0000000000f1', '00000000-0000-4000-8000-0000000000a1', 'card',
       '00000000-0000-4000-8000-0000000000e1', 'carta-uid-' || n, 'CARD', 'EUR',
       'Carta …000' || n, '000000******000' || n
from generate_series(1, 9) as n;

-- A row without a reference; the hash as in eb-sync holds date, status,
-- amount and description (here with the same fields, another separator).
create function pg_temp.r(day date, cents bigint, description text, status text default 'BOOK')
returns jsonb
language sql
immutable
as $$
  select jsonb_build_object(
    'entry_reference', null, 'status', r.status, 'booking_date', null, 'value_date', null,
    'transaction_date', r.day::text, 'amount_cents', r.cents, 'currency', 'EUR',
    'dedup_hash', encode(sha256(convert_to(
      r.day || '/' || r.status || '/' || r.cents || '/' || r.description, 'UTF8')), 'hex'),
    'description', r.description,
    'payload', jsonb_build_object(
      'transaction_date', r.day::text,
      'remittance_information', jsonb_build_array(r.description))
  )
$$;

-- {raw rows added, movements created} by an import of the account n.
create function pg_temp.import(n int, date_from date, variadic rows jsonb[])
returns int[]
language sql
as $$
  select array[i.raw_inserted, i.transactions_created]
  from public.ingest_bank_rows(
    format('00000000-0000-4000-8000-0000000000c%s', import.n)::uuid,
    to_jsonb(import.rows), import.date_from) i
$$;

create function pg_temp.movements(n int)
returns table (movement_date date, amount_cents bigint, description text)
language sql
stable
as $$
  select t.movement_date, t.amount_cents, t.description
  from public.transactions t
  where t.account_id = format('00000000-0000-4000-8000-0000000000c%s', movements.n)::uuid
    and t.deleted_at is null
$$;

-- The life of a payment: one movement, from the first row.
select is(
  pg_temp.import(1, '2031-03-01', pg_temp.r('2031-03-10', -1890, 'PAGAMENTO XY*Mercatino Via Prova 1 Cittaprova 00000 ZZZ')),
  array[1, 1], 'the authorization is a movement'
);
update public.transaction_lines l
set kind = 'saving'
where l.transaction_id = (
  select t.id from public.transactions t
  where t.account_id = '00000000-0000-4000-8000-0000000000c1'
);
select is(
  pg_temp.import(1, '2031-03-01', pg_temp.r('2031-03-13', -1890, 'Pagamento POS-XY*Mercatino - 10/03/31 ora 00:00 PAGAMENTO del10/03/2031 ora 00.00.00')),
  array[0, 0], 'the provisional row takes the place of the authorization'
);
select is(
  pg_temp.import(1, '2031-03-01', pg_temp.r('2031-03-14', -1890, 'Pagamento POS-XY*Mercatino - 10/03/31 ora 00:00 PAGAMENTO del10/03/2031 ora 00.00.00')),
  array[0, 0], 'the provisional row dated the day after adds nothing'
);
select is(
  pg_temp.import(1, '2031-03-01', pg_temp.r('2031-03-13', -1890, 'PAGAMENTO POS-XY*MERCATINO - 10/03/31 ORA 00:00 PAGAMENTO DEL10/03/2031 ORA 00.00.00')),
  array[0, 0], 'the booked row, dated before the provisional one, adds nothing'
);
select is(
  pg_temp.import(1, '2031-03-01', pg_temp.r('2031-03-13', -1890, 'PAGAMENTO POS-XY*MERCATINO - 10/03/31 ORA 00:00 PAGAMENTO DEL10/03/2031 ORA 00.00.00')),
  array[0, 0], 'the booked row downloaded again adds nothing'
);
select results_eq(
  'select * from pg_temp.movements(1)',
  $$values ('2031-03-10'::date, -1890::bigint, 'PAGAMENTO XY*Mercatino Via Prova 1 Cittaprova 00000 ZZZ')$$,
  'one movement, with the date and description of the first row'
);
select results_eq(
  $$select l.kind::text from public.transaction_lines l
    join public.transactions t on t.id = l.transaction_id
    where t.account_id = '00000000-0000-4000-8000-0000000000c1'$$,
  $$values ('saving')$$,
  'and its classification'
);
select results_eq(
  $$select r.transaction_date, r.dedup_ordinal, r.payload ->> 'transaction_date', r.missing_since is null,
           r.transaction_id = (select t.id from public.transactions t where t.raw_id = r.id)
    from public.bank_raw_transactions r
    where r.account_id = '00000000-0000-4000-8000-0000000000c1'$$,
  $$values ('2031-03-13'::date, 1, '2031-03-13', true, true)$$,
  'the raw row is the last one sent, still linked to the movement'
);

-- Equal payments that are both true stay two.
select is(
  pg_temp.import(2, '2031-03-01',
    pg_temp.r('2031-03-10', -520, 'PAGAMENTO Parcheggio Esempio'),
    pg_temp.r('2031-03-10', -520, 'PAGAMENTO Parcheggio Esempio')),
  array[2, 2], 'two identical payments are two movements'
);
select is(
  pg_temp.import(2, '2031-03-01',
    pg_temp.r('2031-03-10', -520, 'PAGAMENTO Parcheggio Esempio'),
    pg_temp.r('2031-03-12', -520, 'Pagamento POS-Parcheggio Esempio - 10/03/31')),
  array[0, 0], 'one of the two is rewritten, the other is not'
);
select results_eq(
  $$select r.transaction_date, r.dedup_ordinal from public.bank_raw_transactions r
    where r.account_id = '00000000-0000-4000-8000-0000000000c2' order by 1$$,
  $$values ('2031-03-10'::date, 1), ('2031-03-12'::date, 1)$$,
  'the ordinals of the identical rows stay without gaps'
);
select is(
  pg_temp.import(2, '2031-03-01',
    pg_temp.r('2031-03-10', -520, 'PAGAMENTO Parcheggio Esempio'),
    pg_temp.r('2031-03-12', -520, 'Pagamento POS-Parcheggio Esempio - 10/03/31'),
    pg_temp.r('2031-03-13', -520, 'PAGAMENTO Parcheggio Esempio')),
  array[1, 1], 'a third equal payment, with the other two still sent, is a new movement'
);

-- In doubt the row is new.
select is(
  pg_temp.import(3, '2031-03-01',
    pg_temp.r('2031-03-10', -1120, 'PAGAMENTO Ferramenta Esempio'),
    pg_temp.r('2031-03-10', -2270, 'PAGAMENTO Distributore Esempio'),
    pg_temp.r('2031-03-02', -3340, 'PAGAMENTO Panetteria Esempio')),
  array[3, 3], 'three payments'
);
select is(
  pg_temp.import(3, '2031-03-01',
    pg_temp.r('2031-03-12', -1120, 'Pagamento POS-Libreria - 12/03/31 PAGAMENTO del 12/03/2031'),
    pg_temp.r('2031-03-12', -2410, 'Pagamento POS-Distributore Esempio'),
    pg_temp.r('2031-03-13', -3340, 'Pagamento POS-Panetteria Esempio')),
  array[3, 3], 'another shop, another amount, eleven days later: new movements'
);
select is(
  (select count(*)::int from public.bank_raw_transactions r
   where r.account_id = '00000000-0000-4000-8000-0000000000c3' and r.missing_since is not null),
  3, 'the three rows not sent any more are missing'
);
select is(
  pg_temp.import(3, '2031-03-01',
    pg_temp.r('2031-03-12', -1120, 'Pagamento POS-Libreria - 12/03/31 PAGAMENTO del 12/03/2031'),
    pg_temp.r('2031-03-12', -2410, 'Pagamento POS-Distributore Esempio'),
    pg_temp.r('2031-03-13', -3340, 'Pagamento POS-Panetteria Esempio'),
    pg_temp.r('2031-03-14', -1120, 'PAGAMENTO Ferramenta Esempio')),
  array[1, 1], 'a row missing since an earlier import does not take a new payment'
);

-- A row that comes back is not missing any more, and can be rewritten.
select is(
  pg_temp.import(4, '2031-03-01', pg_temp.r('2031-03-10', -730, 'PAGAMENTO Cinema Esempio')),
  array[1, 1], 'a payment'
);
select is(
  (select array[i.rows_received, i.raw_inserted]
   from public.ingest_bank_rows('00000000-0000-4000-8000-0000000000c4', '[]', '2031-03-01') i),
  array[0, 0], 'an answer without rows'
);
select is(
  pg_temp.import(4, '2031-03-01', pg_temp.r('2031-03-10', -730, 'PAGAMENTO Cinema Esempio')),
  array[0, 0], 'the row comes back'
);
select is(
  pg_temp.import(4, '2031-03-01', pg_temp.r('2031-03-12', -730, 'Pagamento POS-Cinema Esempio')),
  array[0, 0], 'and is rewritten'
);

-- The window: a row out of it is not missing.
select is(
  pg_temp.import(5, '2031-03-01', pg_temp.r('2031-03-10', -860, 'PAGAMENTO Edicola Esempio')),
  array[1, 1], 'a payment'
);
select is(
  pg_temp.import(5, '2031-03-10', pg_temp.r('2031-03-14', -860, 'PAGAMENTO Edicola Esempio')),
  array[1, 1], 'a saved row of the first day downloaded may be cut: the new one is a movement'
);
select is(
  pg_temp.import(5, null, pg_temp.r('2031-03-15', -860, 'PAGAMENTO Edicola Esempio')),
  array[1, 1], 'without the window nothing is missing'
);

-- The shop, not any word in common.
create function pg_temp.shop(a text, b text)
returns int
language sql
immutable
as $$
  select public.same_shop_words(
    jsonb_build_object('remittance_information', jsonb_build_array(shop.a)),
    jsonb_build_object('remittance_information', jsonb_build_array(shop.b)))
$$;
select is(
  pg_temp.shop('PAGAMENTO Mercatino Via Prova 1 Cittaprova ZZZ', 'PAGAMENTO Libreria Via Prova 1 Cittaprova ZZZ'),
  0, 'the same address is not the same shop'
);
select is(
  pg_temp.shop('Pagamento POS-Mercatino - 10/03/31 ora 00:00 PAGAMENTO del10/03/2031 ora 00.00.00',
    'Pagamento POS-Libreria - 10/03/31 ora 00:00 PAGAMENTO del10/03/2031 ora 00.00.00'),
  0, 'the same day is not the same shop'
);
select is(
  pg_temp.shop('PAGAMENTO XY*Mercatino Via Prova', 'Pagamento POS-XY*Libreria - 10/03/31'),
  0, 'the same payment service is not the same shop'
);
select is(
  pg_temp.shop('PAGAMENTO Mercatino Via Prova', 'Pagamento POS-MERCATINO - 10/03/31 ora 00:00'),
  1, 'a shop of one word'
);
select is(
  pg_temp.shop('PAGAMENTO Bottega Prova IT 5 Via Prova', 'Pagamento POS-BOTTEGA Prova IT*A1B2 - 10/03/31'),
  3, 'a code after the shop'
);
select is(public.same_shop_words('{}', '{"remittance_information": null}'), 0, 'without a description no shop is the same');
select is(
  pg_temp.import(8, '2031-03-01', pg_temp.r('2031-03-10', -1470, 'PAGAMENTO Mercatino Via Prova 1 Cittaprova ZZZ')),
  array[1, 1], 'a payment'
);
select is(
  pg_temp.import(8, '2031-03-01',
    pg_temp.r('2031-03-12', -1470, 'PAGAMENTO Libreria Via Prova 9 Cittaprova ZZZ'),
    pg_temp.r('2031-03-12', -1470, 'Pagamento POS-Mercatino - 10/03/31 ora 00:00')),
  array[1, 1], 'an equal payment in another shop of the same city, before the rewritten one, is the new movement'
);

-- The ordinals after a row missing before is left above a rewritten one.
select is(
  array[
    pg_temp.import(9, '2031-03-01',
      pg_temp.r('2031-03-10', -560, 'PAGAMENTO Lavanderia Prova'),
      pg_temp.r('2031-03-10', -560, 'PAGAMENTO Lavanderia Prova')),
    pg_temp.import(9, '2031-03-01', pg_temp.r('2031-03-10', -560, 'PAGAMENTO Lavanderia Prova')),
    pg_temp.import(9, '2031-03-01', pg_temp.r('2031-03-12', -560, 'Pagamento POS-Lavanderia Prova - 10/03/31'))
  ],
  array[array[2, 2], array[0, 0], array[0, 0]],
  'of two identical payments one goes away, then the other is rewritten'
);
select results_eq(
  $$select r.transaction_date, r.dedup_ordinal, r.missing_since is null from public.bank_raw_transactions r
    where r.account_id = '00000000-0000-4000-8000-0000000000c9' order by 1$$,
  $$values ('2031-03-10'::date, 1, false), ('2031-03-12'::date, 1, true)$$,
  'the row left takes the free ordinal'
);
select is(
  pg_temp.import(9, '2031-03-01',
    pg_temp.r('2031-03-10', -560, 'PAGAMENTO Lavanderia Prova'),
    pg_temp.r('2031-03-10', -560, 'PAGAMENTO Lavanderia Prova'),
    pg_temp.r('2031-03-12', -560, 'Pagamento POS-Lavanderia Prova - 10/03/31')),
  array[1, 1], 'and the two identical rows can come back'
);

-- Before the start date, and the status.
select is(
  pg_temp.import(6, '2031-02-01', pg_temp.r('2031-02-27', -1310, 'PAGAMENTO Teatro Esempio')),
  array[1, 0], 'a payment before the start date is only a raw row'
);
select is(
  pg_temp.import(6, '2031-02-01', pg_temp.r('2031-03-03', -1310, 'Pagamento POS-Teatro Esempio - 27/02/31')),
  array[0, 0], 'booked after the start date, it still is not a movement'
);
select is(
  array[
    pg_temp.import(7, '2031-03-01', pg_temp.r('2031-03-10', -640, 'PAGAMENTO Museo Esempio', 'PDNG')),
    pg_temp.import(7, '2031-03-01', pg_temp.r('2031-03-11', -640, 'PAGAMENTO Museo Esempio'))
  ],
  array[array[1, 0], array[1, 1]], 'a pending row is not rewritten: the booked one is a movement'
);

-- Permissions
select is_empty(
  $$select r from unnest(array['anon', 'authenticated']) r
    where has_function_privilege(r, 'public.same_shop_words(jsonb, jsonb)', 'execute')
       or has_function_privilege(r, 'public.bank_row_shop_words(jsonb)', 'execute')$$,
  'the app and anon do not execute the comparison of the shops'
);

select * from finish();
rollback;
