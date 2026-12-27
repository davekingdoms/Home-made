-- The expenses for the 730 (docs/spec/analisi.md, G2.2): also out of the
-- budget and to be given back by a third person, less what came back, and
-- the 730 flag of an advance. Invented data: Anna (a1) and Bruno (b1) in
-- "Casa di prova", since 10 January 2031.
begin;

create extension if not exists pgtap with schema extensions;

select plan(27);

create function pg_temp.id(short text)
returns uuid
language sql
immutable
as $$ select ('00000000-0000-4000-8000-' || lpad(short, 12, '0'))::uuid $$;
create function pg_temp.login(who text)
returns void
language plpgsql
as $$
begin
  perform set_config('request.jwt.claim.sub', pg_temp.id(who)::text, true);
  perform set_config(
    'request.jwt.claims', json_build_object('sub', pg_temp.id(who), 'role', 'authenticated')::text, true
  );
end;
$$;
create function pg_temp.line(short text)
returns public.transaction_lines
language sql
security definer
as $$
  select l from public.transaction_lines l where l.transaction_id = pg_temp.id(short) and l.position = 1
$$;
create function pg_temp.advance(short text)
returns public.advances
language sql
security definer
as $$ select a from public.advances a where a.line_id = (pg_temp.line(short)).id $$;

insert into auth.users (id, aud, role)
select pg_temp.id(u), 'authenticated', 'authenticated' from unnest(array['a', 'b']) as u;
insert into public.profiles (id, display_name) values (pg_temp.id('a'), 'Anna'), (pg_temp.id('b'), 'Bruno');
insert into public.households (id, name, start_date) values (pg_temp.id('f1'), 'Casa di prova', '2031-01-10');
insert into public.members (id, household_id, user_id, start_date) values
  (pg_temp.id('a1'), pg_temp.id('f1'), pg_temp.id('a'), '2031-01-10'),
  (pg_temp.id('b1'), pg_temp.id('f1'), pg_temp.id('b'), '2031-01-10');
insert into public.categories (id, household_id, parent_id, name, kind, scope, deductible_730_default) values
  (pg_temp.id('501'), pg_temp.id('f1'), null, 'Cure finte', 'expense', 'shared', true),
  (pg_temp.id('502'), pg_temp.id('f1'), null, 'Cibo finto', 'expense', 'shared', false);
insert into public.contacts (id, household_id, owner_member_id, name) values
  (pg_temp.id('601'), pg_temp.id('f1'), pg_temp.id('a1'), 'Marta di prova');

-- A movement in cash; an expense in the category, or to be classified.
create function pg_temp.movement(short text, member text, cents bigint, day date, category text default null)
returns void
language plpgsql
security definer
as $$
begin
  insert into public.transactions (
    id, household_id, account_id, source, paid_by_member_id, entered_by_member_id,
    movement_date, amount_cents, currency, counterparty
  )
  select pg_temp.id(short), m.household_id, a.id, 'manual', m.id, m.id, day, cents, 'EUR', 'Negozio finto'
  from public.members m join public.accounts a on a.owner_member_id = m.id and a.kind = 'cash'
  where m.id = pg_temp.id(member);
  update public.transaction_lines l
  set kind = 'expense', category_id = pg_temp.id(category), deductible_730 = (category = '501')
  where l.transaction_id = pg_temp.id(short) and category is not null;
end;
$$;
-- save_advance on the whole line, only of who paid unless said otherwise.
create function pg_temp.save(short text, category text, deductible jsonb default null, members text[] default '{a1}')
returns text
language sql
as $$
  select concat_ws(':', r ->> 'status', r ->> 'error')
  from public.save_advance(jsonb_build_object(
    'line_id', (pg_temp.line(short)).id, 'version', (pg_temp.line(short)).version,
    'contact_id', pg_temp.id('601'), 'expected_cents', -(pg_temp.line(short)).amount_cents,
    'advance_line_id', null, 'category_id', pg_temp.id(category), 'tag_ids', '[]'::jsonb,
    'shares', jsonb_build_object('mode', 'custom', 'weights', (
      select jsonb_agg(jsonb_build_object('member_id', pg_temp.id(m), 'weight', 1)) from unnest(members) as m
    ))
  ) || case when deductible is null then '{}'::jsonb else jsonb_build_object('deductible_730', deductible) end) as r
$$;
create function pg_temp.report()
returns table (payer text, category text, expenses int, cents bigint)
language sql
as $$
  select right(d.paid_by_member_id::text, 2), d.category, d.expenses, d.cents from public.my_deductions(2031) d
$$;

select pg_temp.movement('101', 'a1', -10000, '2031-03-01', '501');
select pg_temp.movement('102', 'a1', -2000, '2031-03-02', '501');
select pg_temp.movement('103', 'a1', 3000, '2031-03-20');
select pg_temp.movement('104', 'a1', 7000, '2031-03-21');
select pg_temp.movement('106', 'a1', -5000, '2031-04-01', '502');
select pg_temp.movement('107', 'b1', -900, '2031-04-02', '501');
set constraints all immediate;
set constraints all deferred;

set local role authenticated;
select pg_temp.login('a');
select results_eq(
  'select * from pg_temp.report()', $$values ('a1', 'Cure finte', 2, 12000::bigint)$$,
  'the expenses with the flag; not a personal one of Bruno'
);

-- Out of the budget
reset role;
update public.transaction_lines set excluded_from_budget = true where id = (pg_temp.line('102')).id;
set local role authenticated;
select results_eq(
  'select * from pg_temp.report()', $$values ('a1', 'Cure finte', 2, 12000::bigint)$$,
  'also out of the budget'
);

-- An advance keeps the flag
select is(pg_temp.save('101', '501', null, array['a1', 'b1']), 'ok', 'an expense to be given back');
select ok((pg_temp.line('101')).deductible_730, 'still for the 730');
select results_eq(
  'select * from pg_temp.report()', $$values ('a1', 'Cure finte', 2, 12000::bigint)$$,
  'it counts whole until something comes back'
);
select pg_temp.login('b');
select results_eq(
  'select * from pg_temp.report()',
  $$values ('b1', 'Cure finte', 1, 900::bigint), ('a1', 'Cure finte', 1, 10000::bigint)$$,
  'Bruno sees the one he has a share of'
);
select pg_temp.login('a');

-- Refunds
select is(
  public.link_refund((pg_temp.line('103')).id, (pg_temp.line('103')).version, (pg_temp.advance('101')).id, 3000)
    ->> 'status', 'ok', 'a part comes back'
);
select results_eq(
  'select * from pg_temp.report()', $$values ('a1', 'Cure finte', 2, 9000::bigint)$$,
  'what came back does not count'
);
select is(
  public.link_refund((pg_temp.line('104')).id, (pg_temp.line('104')).version, (pg_temp.advance('101')).id, 7000)
    ->> 'status', 'ok', 'then the rest'
);
select results_eq(
  'select * from pg_temp.report()', $$values ('a1', 'Cure finte', 1, 2000::bigint)$$,
  'given back in full: not there any more'
);
select pg_temp.login('b');
select results_eq(
  'select * from pg_temp.report()', $$values ('b1', 'Cure finte', 1, 900::bigint)$$, 'nor for Bruno'
);
select pg_temp.login('a');

-- The flag by hand, and the one of a new category
select is(pg_temp.save('106', '502'), 'ok', 'an advance of another category');
select ok(not (pg_temp.line('106')).deductible_730, 'which is not for the 730');
select is(pg_temp.save('106', '502', 'true'), 'ok', 'turned on by hand');
select ok((pg_temp.line('106')).deductible_730, 'it is');
select is(pg_temp.save('106', '502', 'true'), 'unchanged', 'once');
select is(pg_temp.save('106', '502'), 'unchanged', 'an app without the flag leaves it');
select is(pg_temp.save('106', '501', 'false'), 'ok', 'a new category with the flag off');
select ok(not (pg_temp.line('106')).deductible_730, 'the choice wins over the category');
select is(pg_temp.save('106', '502'), 'ok', 'back to the other category');
select is(pg_temp.save('106', '501'), 'ok', 'a new category without a choice');
select ok((pg_temp.line('106')).deductible_730, 'brings its own flag');
select throws_ok($$select pg_temp.save('106', '501', '"si"')$$, 'P0001', 'invalid_advance', 'only true or false');

-- No longer an advance: the flag stays
select is(pg_temp.save('106', '501', 'false'), 'ok', 'turned off by hand');
select public.clear_advance((pg_temp.line('106')).id, (pg_temp.line('106')).version);
select is(
  (select concat_ws(' ', l.kind, l.deductible_730) from pg_temp.line('106') l), 'expense f', '"Non rimborsabile"'
);
select is(pg_temp.save('106', '502', 'true'), 'ok', 'an advance again');
select public.write_off_advance((pg_temp.advance('106')).id, (pg_temp.advance('106')).version, pg_temp.id('502'));
select is(
  (select concat_ws(' ', l.kind, l.deductible_730) from pg_temp.line('106') l), 'expense t', '"Trasforma in spesa"'
);

select * from finish();
rollback;
