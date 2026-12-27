-- Name, notes and time of the movements (docs/spec/schema.md, 5 and 13;
-- docs/spec/sincronizzazione.md, 6.2 and 12): the day and the time read
-- from the text of the bank, at the import and for a row rewritten by the
-- bank; the name given by who paid, copied on the lines; the notes of who is
-- involved; the time of the manual movements; what a merge brings.
-- Invented users: Anna (a1) and Bruno (b1) in "Casa di prova", from 30
-- days ago; Dario (d1) alone in another household.
begin;

create extension if not exists pgtap with schema extensions;

select plan(56);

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

create function pg_temp.id(n int)
returns uuid
language sql
immutable
as $$
  select ('00000000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;

create function pg_temp.m(code text)
returns uuid
language sql
immutable
as $$
  select ('00000000-0000-4000-8000-0000000000' || code)::uuid
$$;

create function pg_temp.day(offset_days int)
returns date
language sql
stable
as $$ select current_date + day.offset_days $$;

create function pg_temp.cash_of(member_id uuid)
returns uuid
language sql
security definer
as $$
  select a.id from public.accounts a where a.owner_member_id = cash_of.member_id and a.kind = 'cash'
$$;

-- A movement for save_manual_movement.
create function pg_temp.mv(
  n int, kind text, amount bigint, on_date date, account_id uuid,
  category_id uuid default null, shares jsonb default '{"mode": "payer_only"}',
  paid_by uuid default null
)
returns jsonb
language sql
immutable
as $$
  select jsonb_build_object(
    'id', pg_temp.id(mv.n), 'kind', mv.kind, 'amount_cents', mv.amount,
    'movement_date', mv.on_date, 'account_id', mv.account_id,
    'paid_by_member_id', mv.paid_by, 'category_id', mv.category_id,
    'shares', mv.shares, 'tag_ids', '[]'::jsonb, 'counterparty', 'Negozio di prova'
  )
$$;

create function pg_temp.tr(n int, amount bigint, on_date date, from_id uuid, to_id uuid, pair int)
returns jsonb
language sql
immutable
as $$
  select jsonb_build_object(
    'id', pg_temp.id(tr.n), 'kind', 'transfer', 'amount_cents', tr.amount,
    'movement_date', tr.on_date, 'account_id', tr.from_id, 'to_account_id', tr.to_id,
    'pair_id', pg_temp.id(tr.pair)
  )
$$;

-- Movements of the banks, as the sync creates them.
create function pg_temp.bank(n int, account_id uuid, on_date date, amount bigint, bank_code text default null)
returns void
language sql
as $$
  insert into public.transactions (
    id, household_id, account_id, source, paid_by_member_id, movement_date,
    amount_cents, currency, counterparty, bank_code
  )
  select pg_temp.id(bank.n), a.household_id, a.id, 'bank', a.owner_member_id,
         bank.on_date, bank.amount, 'EUR', 'Esercente di prova', bank.bank_code
  from public.accounts a
  where a.id = bank.account_id
$$;

insert into auth.users (id, aud, role) values
  ('00000000-0000-4000-8000-00000000000a', 'authenticated', 'authenticated'),
  ('00000000-0000-4000-8000-00000000000b', 'authenticated', 'authenticated'),
  ('00000000-0000-4000-8000-00000000000d', 'authenticated', 'authenticated');
insert into public.profiles (id, display_name) values
  ('00000000-0000-4000-8000-00000000000a', 'Anna'),
  ('00000000-0000-4000-8000-00000000000b', 'Bruno'),
  ('00000000-0000-4000-8000-00000000000d', 'Dario');
insert into public.households (id, name, start_date) values
  ('00000000-0000-4000-8000-0000000000f1', 'Casa di prova', current_date - 30),
  ('00000000-0000-4000-8000-0000000000f2', 'Altra casa di prova', current_date - 30);
insert into public.members (id, household_id, user_id, start_date, joined_at) values
  (pg_temp.m('a1'), '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-00000000000a', current_date - 30, now() - interval '2 days');
insert into public.members (id, household_id, user_id, start_date, joined_at) values
  (pg_temp.m('b1'), '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-00000000000b', current_date - 30, now() - interval '1 day');
insert into public.members (id, household_id, user_id, start_date) values
  (pg_temp.m('d1'), '00000000-0000-4000-8000-0000000000f2',
   '00000000-0000-4000-8000-00000000000d', current_date - 30);

insert into public.bank_connections (id, member_id, aspsp_name, aspsp_country, uses_global_app, status) values
  ('00000000-0000-4000-8000-0000000000e1', pg_temp.m('a1'), 'Banca di Prova', 'IT', true, 'active'),
  ('00000000-0000-4000-8000-0000000000e2', pg_temp.m('b1'), 'Banca di Prova', 'IT', true, 'active');

-- Anna: a current account (c1), a card (c2), a manual account (c3).
-- Bruno: a current account (c5).
insert into public.accounts (id, household_id, owner_member_id, kind, connection_id, currency, display_name) values
  (pg_temp.m('c1'), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('a1'), 'bank',
   '00000000-0000-4000-8000-0000000000e1', 'EUR', 'Conto di prova'),
  (pg_temp.m('c2'), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('a1'), 'card',
   '00000000-0000-4000-8000-0000000000e1', 'EUR', 'Carta di prova'),
  (pg_temp.m('c5'), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('b1'), 'bank',
   '00000000-0000-4000-8000-0000000000e2', 'EUR', 'Conto di Bruno');
insert into public.accounts (id, household_id, owner_member_id, kind, cash_account_type, currency, display_name) values
  (pg_temp.m('c3'), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('a1'), 'manual', 'CARD',
   'EUR', 'Carta manuale di prova');

insert into public.categories (id, household_id, parent_id, name, kind, scope, owner_member_id) values
  (pg_temp.id(301), '00000000-0000-4000-8000-0000000000f1', null, 'Macro di prova', 'expense', 'shared', null),
  (pg_temp.id(306), '00000000-0000-4000-8000-0000000000f1', null, 'Entrate di prova', 'income', 'shared', null);
insert into public.categories (id, household_id, parent_id, name, kind, scope, owner_member_id) values
  (pg_temp.id(302), '00000000-0000-4000-8000-0000000000f1', pg_temp.id(301), 'Spesa di prova', 'expense', 'shared', null),
  (pg_temp.id(305), '00000000-0000-4000-8000-0000000000f1', pg_temp.id(301), 'Mia di prova', 'expense', 'personal', pg_temp.m('a1')),
  (pg_temp.id(307), '00000000-0000-4000-8000-0000000000f1', pg_temp.id(306), 'Regalo di prova', 'income', 'shared', null);

-- The first line of a movement, as the server sees it.
create function pg_temp.line(n int)
returns public.transaction_lines
language sql
security definer
as $$
  select l.* from public.transaction_lines l
  where l.transaction_id = pg_temp.id(line.n) and l.deleted_at is null
  order by l.position, l.id limit 1
$$;

create function pg_temp.moment(description text, bank_date date default '2031-03-10')
returns text
language sql
as $$
  select m.moved_on || ' ' || coalesce(to_char(m.moved_at, 'HH24:MI'), '-')
  from public.bank_text_moment(moment.description, moment.bank_date) m
$$;

-- The text of the bank.

select is(pg_temp.moment('POS CARTA 00000000 DEL 05/03/31 ORE 18.45 NEGOZIO DI PROVA'), '2031-03-05 18:45', 'a point after ORE');
select is(pg_temp.moment('Pag. 10/03/31,ORE 09:05,C.0000 NEGOZIO'), '2031-03-10 09:05', 'a comma between day and time');
select is(pg_temp.moment('Pagamento POS-NEGOZIO - 07/03/31 ora 21:30 PAGAMENTO del07/03/2031 ora 21.30.12'), '2031-03-07 21:30', 'the first one counts');
select is(pg_temp.moment('PAGAMENTO CARTA DEL 06/03/2031 08:15:59'), '2031-03-06 08:15', 'four digits of the year, no ORE');
select is(pg_temp.moment('NEGOZIO - 07/03/31 ORA 00:00 DEL 07/03/2031 ORA 00.00.00'), '2031-03-07 -', 'midnight: a day without a time');
select is(pg_temp.moment('SALDO FATTURA DEL 05/03/2031'), null, 'a date alone says nothing');
select is(pg_temp.moment('FATTURA DEL 05/03/2031 12.50 EURO'), null, 'an amount is not a time');
select is(pg_temp.moment('NEGOZIO 31/02/31 ORE 10:00'), null, 'a day that does not exist');
select is(pg_temp.moment('NEGOZIO 05/13/31 ORE 10:00'), null, 'a month that does not exist');
select is(pg_temp.moment('NEGOZIO 05/03/31 ORE 24:10'), null, 'an hour that does not exist');
select is(pg_temp.moment('NEGOZIO 11/03/31 ORE 10:00'), null, 'a day after the date of the bank');
select is(pg_temp.moment('NEGOZIO 27/02/31 ORE 10:00'), null, 'a day more than 10 days before');
select is(pg_temp.moment('NEGOZIO 01/01/31 ORE 10:00 - 09/03/31 ORE 11:00'), '2031-03-09 11:00', 'a wrong one does not hide the next');
select is(pg_temp.moment(null), null, 'no text');
select is(pg_temp.moment('NEGOZIO ０５/０３/３１ ORE １８:４５'), null, 'other digits than the usual ones are not a date, nor an error');

-- The import. The card c2 sends the accounting date, the shop is in the text.
create function pg_temp.r(day int, cents bigint, description text)
returns jsonb
language sql
stable
as $$
  select jsonb_build_object(
    'entry_reference', null, 'status', 'BOOK', 'booking_date', null, 'value_date', null,
    'transaction_date', pg_temp.day(r.day)::text, 'amount_cents', r.cents, 'currency', 'EUR',
    'dedup_hash', encode(sha256(convert_to(r.day || '/' || r.cents || '/' || r.description, 'UTF8')), 'hex'),
    'description', r.description,
    'payload', jsonb_build_object('remittance_information', jsonb_build_array(r.description))
  )
$$;
create function pg_temp.text_day(day int)
returns text
language sql
stable
as $$ select to_char(pg_temp.day(text_day.day), 'DD/MM/YY') $$;
-- {movements created, before the start} by an import of c2.
create function pg_temp.import(variadic rows jsonb[])
returns int[]
language sql
as $$
  select array[i.transactions_created, i.skipped_before_start]
  from public.ingest_bank_rows(pg_temp.m('c2'), to_jsonb(import.rows), pg_temp.day(-40)) i
$$;
create function pg_temp.imported(cents bigint)
returns text
language sql
stable
as $$
  select (t.movement_date - current_date) || ' ' || coalesce(to_char(t.movement_time, 'HH24:MI'), '-')
    || ' ' || (l.movement_date = t.movement_date and l.movement_time is not distinct from t.movement_time)
  from public.transactions t
  join public.transaction_lines l on l.transaction_id = t.id
  where t.account_id = pg_temp.m('c2') and t.amount_cents = imported.cents
$$;

select is(
  pg_temp.import(
    pg_temp.r(-5, -1100, 'PAGAMENTO POS-NEGOZIO UNO - ' || pg_temp.text_day(-9) || ' ORA 18:45 PAGAMENTO'),
    pg_temp.r(-5, -1200, 'PAGAMENTO NEGOZIO DUE'),
    pg_temp.r(-28, -1300, 'PAGAMENTO POS-NEGOZIO TRE - ' || pg_temp.text_day(-32) || ' ORA 18:45 PAGAMENTO')
  ),
  array[2, 1],
  'a purchase before the start, booked after it, stays out'
);
select is(pg_temp.imported(-1100), '-9 18:45 true', 'day and time of the text, also on the line');
select is(pg_temp.imported(-1200), '-5 - true', 'without them the date of the bank and no time');

-- The bank writes a payment again, now with the time.
select is(pg_temp.import(pg_temp.r(-2, -1400, 'PAGAMENTO NEGOZIO QUATTRO')), array[1, 0], 'an authorization');
select is(
  pg_temp.import(pg_temp.r(-1, -1400, 'PAGAMENTO POS-NEGOZIO QUATTRO - ' || pg_temp.text_day(-2) || ' ORA 07:20 PAGAMENTO')),
  array[0, 0],
  'its booked row makes no movement'
);
select is(pg_temp.imported(-1400), '-2 07:20 true', 'and gives its time to the first one');

-- A time taken away by hand does not come back with another version.
select is(pg_temp.import(pg_temp.r(-2, -1600, 'PAGAMENTO POS-NEGOZIO SEI - ' || pg_temp.text_day(-2) || ' ORA 07:20 PROVVISORIO')), array[1, 0], 'a payment with a time');
update public.transactions t set movement_time = null where t.amount_cents = -1600;
select is(
  pg_temp.import(pg_temp.r(-1, -1600, 'PAGAMENTO POS-NEGOZIO SEI - ' || pg_temp.text_day(-2) || ' ORA 07:20 PAGAMENTO')),
  array[0, 0], 'written again by the bank'
);
select is(pg_temp.imported(-1600), '-2 - true', 'keeps no time');

-- The movements already saved.
select pg_temp.bank(50, pg_temp.m('c1'), pg_temp.day(-3), -900);
select public.read_movement_moment(pg_temp.id(50), 'NEGOZIO ' || pg_temp.text_day(-6) || ' ORE 10:10', pg_temp.day(-3));
select is(
  (select row(l.movement_date, l.movement_time)::text from pg_temp.line(50) l),
  row(pg_temp.day(-6), time '10:10')::text,
  'a saved movement takes day and time'
);
select public.read_movement_moment(pg_temp.id(50), 'NEGOZIO ' || pg_temp.text_day(-7) || ' ORE 11:11', pg_temp.day(-6));
select is((select l.movement_time from pg_temp.line(50) l), time '10:10', 'one with a time keeps it');
select pg_temp.bank(51, pg_temp.m('c1'), pg_temp.day(-3), -900);
select public.read_movement_moment(pg_temp.id(51), 'NEGOZIO ' || pg_temp.text_day(-6) || ' ORE 10:10', pg_temp.day(-2));
select is(
  (select row(l.movement_date, l.movement_time)::text from pg_temp.line(51) l),
  row(pg_temp.day(-3), time '10:10')::text,
  'a date changed by hand stays'
);
select pg_temp.bank(52, pg_temp.m('c1'), pg_temp.day(-28), -900);
select public.read_movement_moment(pg_temp.id(52), 'NEGOZIO ' || pg_temp.text_day(-31) || ' ORE 10:10', pg_temp.day(-28));
select is((select l.movement_date from pg_temp.line(52) l), pg_temp.day(-28), 'never before the start of who paid');

-- The name: who paid, seen by who is involved. The line of 50 is shared.
update public.transaction_lines l set kind = 'expense' where l.transaction_id = pg_temp.id(50);
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select public.set_line_shares((pg_temp.line(50)).id, jsonb_build_array(
  jsonb_build_object('member_id', pg_temp.m('a1'), 'weight', 1),
  jsonb_build_object('member_id', pg_temp.m('b1'), 'weight', 1)
));
create temp table lines as
  select n, (pg_temp.line(n)).id from unnest(array[50, 51]) as n;
grant select on lines to authenticated;

set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
update public.transactions t set custom_name = 'Cena di prova' where t.id = pg_temp.id(50);
select throws_ok(
  $$update public.transactions t set custom_name = '  ' where t.id = pg_temp.id(50)$$,
  '23514', null, 'a blank name is refused'
);
select pg_temp.login('00000000-0000-4000-8000-00000000000b');
select is(
  (select l.custom_name || ' / ' || l.counterparty from public.transaction_lines l where l.transaction_id = pg_temp.id(50)),
  'Cena di prova / Esercente di prova',
  'Bruno, with a share, sees the name; the original one stays'
);
update public.transactions t set custom_name = 'Altro nome' where t.id = pg_temp.id(50);
update public.transaction_lines l set custom_name = 'Altro nome', movement_time = '01:01'
where l.transaction_id = pg_temp.id(50);
select is(
  (select l.custom_name || ' ' || l.movement_time from public.transaction_lines l where l.transaction_id = pg_temp.id(50)),
  'Cena di prova 10:10:00',
  'but he does not change it, nor the time'
);
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
update public.transactions t set custom_name = null, movement_time = null where t.id = pg_temp.id(50);
select is(
  (select row(l.custom_name, l.movement_time)::text from public.transaction_lines l where l.transaction_id = pg_temp.id(50)),
  '(,)',
  'who paid takes away the name and the time'
);

-- The notes: who is involved in the line, nobody else.
select pg_temp.login('00000000-0000-4000-8000-00000000000b');
select lives_ok(
  $$insert into public.line_notes (line_id, note) select l.id, 'Nota di Bruno' from lines l where l.n = 50$$,
  'Bruno writes a note on a line with his share'
);
select throws_ok(
  $$insert into public.line_notes (line_id, note) select l.id, 'Nota di Bruno' from lines l where l.n = 51$$,
  '42501', null, 'not on a line of Anna alone'
);
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
insert into public.line_notes (line_id, note)
select l.id, 'Nota di Anna' from lines l
on conflict (line_id) do update set note = excluded.note;
select is(
  (select string_agg(n.note, ', ') from public.line_notes n),
  'Nota di Anna, Nota di Anna',
  'Anna writes over it, and on hers'
);
select throws_ok(
  $$update public.line_notes set note = ' '$$, '23514', null, 'a blank note is refused'
);
select throws_ok(
  $$update public.line_notes set note = repeat('a', 501)$$, '23514', null, 'a note is at most 500 characters'
);
select pg_temp.login('00000000-0000-4000-8000-00000000000b');
select is((select count(*) from public.line_notes), 1::bigint, 'Bruno sees only the shared one');
select pg_temp.login('00000000-0000-4000-8000-00000000000d');
select is((select count(*) from public.line_notes), 0::bigint, 'another household sees none');
reset role;

-- An income shown to the other members: the line, not its note.
select pg_temp.bank(53, pg_temp.m('c1'), pg_temp.day(-3), 90000);
update public.transaction_lines l set kind = 'income' where l.transaction_id = pg_temp.id(53);
insert into public.line_notes (line_id, note) values ((pg_temp.line(53)).id, 'Nota privata');
update public.transactions t set custom_name = 'Premio di prova' where t.id = pg_temp.id(53);
select is(
  (select i.counterparty from public.analysis_income(pg_temp.m('b1'), pg_temp.day(-3), current_date) i),
  'Premio di prova',
  'in the Analysis it has the name written by Anna'
);
set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000b');
select is(
  (select row(count(l.id), count(n.line_id))::text
   from public.transaction_lines l
   left join public.line_notes n on n.line_id = l.id
   where l.transaction_id = pg_temp.id(53)),
  '(1,0)',
  'Bruno sees the income of Anna without its note'
);
delete from public.line_notes;
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select is((select count(*) from public.line_notes), 2::bigint, 'he takes away only the note of the shared line');
reset role;
set local role anon;
select throws_ok('select * from public.line_notes', '42501', null, 'anon reads no note');
reset role;

-- The manual movements: an optional time.
set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select is(
  public.save_manual_movement(
    pg_temp.mv(60, 'expense', 700, pg_temp.day(-2), pg_temp.cash_of(pg_temp.m('a1')), pg_temp.id(302))
      || '{"movement_time": "13:05"}') ->> 'status',
  'ok', 'an expense with a time'
);
select is(
  public.save_manual_movement(pg_temp.tr(61, 800, pg_temp.day(-2), pg_temp.cash_of(pg_temp.m('a1')), pg_temp.m('c3'), 62)
    || '{"movement_time": "08:00"}') ->> 'status',
  'ok', 'a transfer with a time'
);
select is(
  public.save_manual_movement(pg_temp.mv(63, 'expense', 700, pg_temp.day(-2), pg_temp.cash_of(pg_temp.m('a1')), pg_temp.id(302))) ->> 'status',
  'ok', 'one without, as the apps not updated send it'
);
select is(
  (select string_agg(coalesce(to_char(t.movement_time, 'HH24:MI'), '-'), ',' order by t.id)
   from public.transactions t where t.id in (pg_temp.id(60), pg_temp.id(61), pg_temp.id(62), pg_temp.id(63))),
  '13:05,08:00,08:00,-',
  'the times saved, on both sides of the transfer'
);
select throws_ok(
  format('select public.save_manual_movement(%L)',
    pg_temp.mv(64, 'expense', 700, pg_temp.day(-2), pg_temp.cash_of(pg_temp.m('a1')), pg_temp.id(302))
      || '{"movement_time": "25:00"}'),
  'P0001', 'invalid_movement', 'a time that does not exist'
);

-- Anna enters an expense paid by Bruno, with a name, a time and a note.
select is(
  public.save_manual_movement(
    pg_temp.mv(70, 'expense', 3300, pg_temp.day(-4), null, pg_temp.id(302), paid_by => pg_temp.m('b1'))
      || '{"movement_time": "20:30"}') ->> 'status',
  'ok', 'an expense paid by Bruno'
);
update public.transactions t set custom_name = 'Pizza di prova' where t.id = pg_temp.id(70);
reset role;
insert into public.line_notes (line_id, note) values ((pg_temp.line(70)).id, 'Nota sulla pizza');
select pg_temp.bank(71, pg_temp.m('c5'), pg_temp.day(-3), -3300);
select is(
  public.apply_manual_matches(pg_temp.m('b1'), current_date - 30) ->> 'merged', '1', 'merged into the one of the bank'
);
create function pg_temp.details(n int)
returns text
language sql
as $$
  select row(l.custom_name, to_char(l.movement_time, 'HH24:MI'), n.note)::text
  from pg_temp.line(details.n) l left join public.line_notes n on n.line_id = l.id
$$;
select is(pg_temp.details(71), '("Pizza di prova",20:30,"Nota sulla pizza")', 'which takes name, time and note');
set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000b');
select is(
  public.separate_manual_movement(pg_temp.id(71), (select t.version from public.transactions t where t.id = pg_temp.id(71))) ->> 'status',
  'ok', 'separated'
);
reset role;
select is(pg_temp.details(71), '(,20:30,)', 'the one of the bank leaves name and note');
select is(pg_temp.details(70), '("Pizza di prova",20:30,"Nota sulla pizza")', 'the manual one has them all');

-- A withdrawal of just before midnight, entered by hand with the day after.
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select public.save_manual_movement(
  pg_temp.tr(80, 5000, pg_temp.day(-2), pg_temp.m('c1'), pg_temp.cash_of(pg_temp.m('a1')), 81)
);
insert into public.bank_raw_transactions (
  id, account_id, dedup_hash, dedup_ordinal, status, value_date, amount_cents, currency, payload
) values
  (pg_temp.id(90), pg_temp.m('c1'), repeat('8', 64), 1, 'BOOK', pg_temp.day(-1), -5000, 'EUR', '{}'),
  (pg_temp.id(91), pg_temp.m('c1'), repeat('9', 64), 1, 'BOOK', pg_temp.day(-1), -6000, 'EUR', '{}');
insert into public.transactions (
  id, household_id, account_id, source, raw_id, paid_by_member_id, movement_date, movement_time,
  amount_cents, currency, counterparty, bank_code
)
select pg_temp.id(x.n), '00000000-0000-4000-8000-0000000000f1', pg_temp.m('c1'), 'bank', pg_temp.id(x.raw),
       pg_temp.m('a1'), pg_temp.day(-3), '23:50', x.cents, 'EUR', 'Sportello di prova', x.code
from (values (82, 90, -5000, null), (83, 91, -6000, 'PMNT/CWDL')) as x (n, raw, cents, code);
select is(
  public.apply_manual_matches(pg_temp.m('a1'), current_date - 30) - 'merged',
  '{"linked": 1, "withdrawals": 1}'::jsonb,
  'it is linked by the date of the bank'
);
select is(
  (select row(t.movement_date, t.movement_time)::text
   from public.transfers tr join public.transactions t on t.id = tr.in_transaction_id
   where tr.out_transaction_id = pg_temp.id(83)),
  row(pg_temp.day(-3), time '23:50')::text,
  'the cash side of one recognised by its code has its day and time'
);

select * from finish();
rollback;
