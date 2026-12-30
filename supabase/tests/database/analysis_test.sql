-- Analysis and reports (docs/spec/analisi.md): my_analysis(),
-- my_open_installments(), my_recurring(), set_recurring(),
-- my_tag_spending() and my_deductions(). Invented users: Anna (a1) and
-- Bruno (b1) in "Casa di prova" from 2031-01-01, Carla (c1) from
-- 2031-04-15; Dario (d1) alone in "Casa di Dario", for the recurring
-- expenses.
--
-- "Casa di prova", today 2031-06-10 (cents, positive):
--
--   201  01-05  Cibo     100,00  Anna, 50/50
--   202  02-05  Cibo      60,00  Anna, 50/50
--   203  02-20  Casa      40,00  Anna, 50/50 (after the 10th)
--   204  04-03  Cibo      20,00  Anna, hers
--   205  05-10  Casa      80,01  Anna, 50/50 (40,01 hers)
--   206  05-20  Cibo       9,00  Anna, a third each (after the 10th)
--   207  06-05  Cibo     200,00  Anna, 50/50
--   208  06-10  Casa      30,00  Bruno, 50/50
--   209  06-07  Cibo       7,00  Bruno, for Anna alone
--   210  06-06  Cibo       9,00  Anna, for Bruno alone: never spent by Anna
--   211  06-12  Cibo       5,00  Anna, hers, after today
--   212  06-08  Cibo      50,00  Anna, out of the budget
--   213  06-08  Cibo      60,00  Anna, deleted
--   214  06-08  Cibo      70,00  Anna, in USD
--   221  03-20  Salute    15,00  Anna, hers, 730
--   222  03-21  Salute     8,00  Anna, for Bruno alone, 730
--   223  03-22  Veterin.  62,00  Bruno, 50/50, 730
--   224  03-23  Salute     9,99  Bruno, his, 730: Anna never sees it
--   231  06-01  Stipendio 1000,00 Anna; 232 06-02 a personal category of
--                         Bruno under Varie, 800,00
begin;

create extension if not exists pgtap with schema extensions;

select plan(60);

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

create function pg_temp.id(short text)
returns uuid
language sql
immutable
as $$
  select ('00000000-0000-4000-8000-' || lpad(short, 12, '0'))::uuid
$$;

create function pg_temp.weights(anna numeric, bruno numeric, carla numeric)
returns jsonb
language sql
as $$
  select jsonb_agg(jsonb_build_object('member_id', pg_temp.id(m), 'weight', w))
  from (values ('a1', anna), ('b1', bruno), ('c1', carla)) as t (m, w)
  where w is not null
$$;

-- A subcategory (or a macro, without parent) of a household.
create function pg_temp.category(household text, parent text, name text)
returns uuid
language sql
as $$
  select c.id
  from public.categories c
  left join public.categories p on p.id = c.parent_id
  where c.household_id = pg_temp.id(category.household)
    and c.name = category.name
    and p.name is not distinct from category.parent
$$;

-- A classified movement, written by the server; shares null: of the payer.
create function pg_temp.movement(
  short text, account text, on_date date, amount bigint, kind text, category uuid,
  shares jsonb default null, counterparty text default null, currency text default 'EUR'
)
returns void
language plpgsql
as $$
declare
  v_line public.transaction_lines%rowtype;
begin
  insert into public.transactions (
    id, household_id, account_id, source, paid_by_member_id, movement_date, amount_cents, currency, counterparty
  )
  select pg_temp.id(short), a.household_id, a.id, 'bank', a.owner_member_id, on_date, amount,
         movement.currency, movement.counterparty
  from public.accounts a
  where a.id = pg_temp.id(account);
  update public.transaction_lines l
  set kind = movement.kind, category_id = movement.category
  where l.transaction_id = pg_temp.id(short)
  returning l.* into v_line;
  if movement.shares is not null then
    delete from public.line_shares s where s.line_id = v_line.id;
    insert into public.line_shares (line_id, member_id, household_id, weight, amount_cents)
    select v_line.id, c.member_id, v_line.household_id, (w ->> 'weight')::numeric, c.amount_cents
    from public.split_cents(amount, movement.shares, v_line.paid_by_member_id) c
    join jsonb_array_elements(movement.shares) w on (w ->> 'member_id')::uuid = c.member_id;
  end if;
end;
$$;

create function pg_temp.line(short text)
returns uuid
language sql
as $$
  select l.id from public.transaction_lines l where l.transaction_id = pg_temp.id(short)
$$;

insert into auth.users (id, aud, role)
select pg_temp.id(u), 'authenticated', 'authenticated' from unnest(array['a', 'b', 'c', 'd', 'e']) as u;
insert into public.profiles (id, display_name) values
  (pg_temp.id('a'), 'Anna'), (pg_temp.id('b'), 'Bruno'), (pg_temp.id('c'), 'Carla'),
  (pg_temp.id('d'), 'Dario'), (pg_temp.id('e'), 'Elena');
insert into public.households (id, name, start_date) values
  (pg_temp.id('f1'), 'Casa di prova', '2031-01-01'),
  (pg_temp.id('f2'), 'Casa di Dario', '2031-01-01');
insert into public.members (id, household_id, user_id, start_date, joined_at) values
  (pg_temp.id('a1'), pg_temp.id('f1'), pg_temp.id('a'), '2031-01-01', now() - interval '3 days');
insert into public.members (id, household_id, user_id, start_date, joined_at) values
  (pg_temp.id('b1'), pg_temp.id('f1'), pg_temp.id('b'), '2031-01-01', now() - interval '2 days');
insert into public.members (id, household_id, user_id, start_date, joined_at) values
  (pg_temp.id('c1'), pg_temp.id('f1'), pg_temp.id('c'), '2031-04-15', now() - interval '1 day'),
  (pg_temp.id('d1'), pg_temp.id('f2'), pg_temp.id('d'), '2031-01-01', now());
insert into public.user_settings (user_id) values (pg_temp.id('a')), (pg_temp.id('b'));
insert into public.bank_connections (id, member_id, aspsp_name, aspsp_country, uses_global_app, status) values
  (pg_temp.id('e1'), pg_temp.id('a1'), 'Banca di Prova', 'IT', true, 'active'),
  (pg_temp.id('e3'), pg_temp.id('b1'), 'Banca di Prova', 'IT', true, 'active'),
  (pg_temp.id('e5'), pg_temp.id('d1'), 'Banca di Prova', 'IT', true, 'active');
insert into public.accounts (
  id, household_id, owner_member_id, kind, connection_id, provider_account_id, currency, display_name
) values
  (pg_temp.id('e2'), pg_temp.id('f1'), pg_temp.id('a1'), 'bank', pg_temp.id('e1'), 'uid-1', 'EUR', 'Banca …0001'),
  (pg_temp.id('e4'), pg_temp.id('f1'), pg_temp.id('b1'), 'bank', pg_temp.id('e3'), 'uid-2', 'EUR', 'Banca …0002'),
  (pg_temp.id('e6'), pg_temp.id('f2'), pg_temp.id('d1'), 'bank', pg_temp.id('e5'), 'uid-3', 'EUR', 'Banca …0003');
insert into public.categories (id, household_id, parent_id, name, kind, scope, owner_member_id)
select pg_temp.id('71'), pg_temp.id('f1'), c.id, 'Ripetizioni', 'income', 'personal', pg_temp.id('b1')
from public.categories c
where c.household_id = pg_temp.id('f1') and c.kind = 'income' and c.name = 'Varie' and c.parent_id is null;

-- Permissions

select results_eq(
  $$select p.proname::text collate "default", p.prosecdef, p.provolatile::text collate "default"
    from pg_proc p
    where p.pronamespace = 'public'::regnamespace
      and p.proname in ('my_analysis', 'my_open_installments', 'my_recurring', 'set_recurring',
                        'my_tag_spending', 'my_deductions')
    order by p.proname$$,
  $$values ('my_analysis', true, 's'), ('my_deductions', true, 's'), ('my_open_installments', true, 's'),
           ('my_recurring', true, 's'), ('my_tag_spending', true, 's'), ('set_recurring', true, 'v')$$,
  'the read functions are security definer and stable'
);
select is_empty(
  $$select p.proname
    from pg_proc p
    cross join unnest(array['anon', 'authenticated', 'service_role']) as r
    where p.pronamespace = 'public'::regnamespace
      and p.proname in ('analysis_lines', 'analysis_income', 'analysis_spending', 'member_part', 'counterparty_key')
      and has_function_privilege(r, p.oid, 'execute')$$,
  'nobody calls the functions that take a member'
);
set local role anon;
select throws_ok(
  $$select public.my_analysis('2031-06-01', '2031-06-30', '2031-06-10')$$,
  '42501', null, 'anon cannot call my_analysis'
);
reset role;

-- Without a household

set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000e');
select throws_ok(
  $$select public.my_analysis('2031-06-01', '2031-06-30', '2031-06-10')$$,
  'P0001', 'not_member', 'without a household there is no analysis'
);
select throws_ok($$select public.set_recurring('Bar Finto', true)$$, 'P0001', 'not_member', 'nor a choice');
select is_empty('select * from public.my_open_installments()', 'nor plans');
select is_empty($$select * from public.my_recurring('2031-06-10')$$, 'nor recurring expenses');
select is_empty('select * from public.my_tag_spending()', 'nor tags');
select is_empty('select * from public.my_deductions(2031)', 'nor expenses for the 730');
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select throws_ok(
  $$select public.my_analysis('2031-06-30', '2031-06-01', '2031-06-10')$$,
  'P0001', 'invalid_period', 'the period does not end before it starts'
);
select throws_ok(
  $$select public.my_analysis('2031-06-01', '2031-06-30', null)$$,
  'P0001', 'invalid_period', 'today is needed'
);
select throws_ok('select public.my_deductions(null)', 'P0001', 'invalid_year', 'a year is needed');
reset role;

-- G1: the movements

select pg_temp.movement('201', 'e2', '2031-01-05', -10000, 'expense', pg_temp.category('f1', 'Cibo', 'Spesa'), pg_temp.weights(1, 1, null));
select pg_temp.movement('202', 'e2', '2031-02-05', -6000, 'expense', pg_temp.category('f1', 'Cibo', 'Spesa'), pg_temp.weights(1, 1, null));
select pg_temp.movement('203', 'e2', '2031-02-20', -4000, 'expense', pg_temp.category('f1', 'Casa', 'Luce'), pg_temp.weights(1, 1, null));
select pg_temp.movement('204', 'e2', '2031-04-03', -2000, 'expense', pg_temp.category('f1', 'Cibo', 'Ristoranti'));
select pg_temp.movement('205', 'e2', '2031-05-10', -8001, 'expense', pg_temp.category('f1', 'Casa', 'Luce'), pg_temp.weights(1, 1, null));
select pg_temp.movement('206', 'e2', '2031-05-20', -900, 'expense', pg_temp.category('f1', 'Cibo', 'Spesa'), pg_temp.weights(1, 1, 1));
select pg_temp.movement('207', 'e2', '2031-06-05', -20000, 'expense', pg_temp.category('f1', 'Cibo', 'Spesa'), pg_temp.weights(1, 1, null));
select pg_temp.movement('208', 'e4', '2031-06-10', -3000, 'expense', pg_temp.category('f1', 'Casa', 'Gas'), pg_temp.weights(1, 1, null));
select pg_temp.movement('209', 'e4', '2031-06-07', -700, 'expense', pg_temp.category('f1', 'Cibo', 'Spesa'), pg_temp.weights(1, null, null));
select pg_temp.movement('210', 'e2', '2031-06-06', -900, 'expense', pg_temp.category('f1', 'Cibo', 'Spesa'), pg_temp.weights(null, 1, null));
select pg_temp.movement('211', 'e2', '2031-06-12', -500, 'expense', pg_temp.category('f1', 'Cibo', 'Spesa'));
select pg_temp.movement('212', 'e2', '2031-06-08', -5000, 'expense', pg_temp.category('f1', 'Cibo', 'Spesa'));
update public.transaction_lines set excluded_from_budget = true where id = pg_temp.line('212');
select pg_temp.movement('214', 'e2', '2031-06-08', -7000, 'expense', pg_temp.category('f1', 'Cibo', 'Spesa'), null, null, 'USD');
insert into public.transactions (
  id, household_id, account_id, source, paid_by_member_id, entered_by_member_id, movement_date, amount_cents, currency
)
select pg_temp.id('213'), pg_temp.id('f1'), a.id, 'manual', pg_temp.id('a1'), pg_temp.id('a1'), '2031-06-08', -6000, 'EUR'
from public.accounts a where a.owner_member_id = pg_temp.id('a1') and a.kind = 'cash';
update public.transaction_lines set kind = 'expense', category_id = pg_temp.category('f1', 'Cibo', 'Spesa')
  where id = pg_temp.line('213');
update public.transactions set deleted_at = now() where id = pg_temp.id('213');
select pg_temp.movement('221', 'e2', '2031-03-20', -1500, 'expense', pg_temp.category('f1', 'Salute', 'Farmaci'));
select pg_temp.movement('222', 'e2', '2031-03-21', -800, 'expense', pg_temp.category('f1', 'Salute', 'Ottico'), pg_temp.weights(null, 1, null));
select pg_temp.movement('223', 'e4', '2031-03-22', -6200, 'expense', pg_temp.category('f1', 'Animali', 'Veterinario'), pg_temp.weights(1, 1, null));
select pg_temp.movement('224', 'e4', '2031-03-23', -999, 'expense', pg_temp.category('f1', 'Salute', 'Farmaci'));
update public.transaction_lines set deductible_730 = true
  where transaction_id in (pg_temp.id('221'), pg_temp.id('222'), pg_temp.id('223'), pg_temp.id('224'));
select pg_temp.movement('231', 'e2', '2031-06-01', 100000, 'income', pg_temp.category('f1', null, 'Stipendio'), null, 'Azienda Prova');
select pg_temp.movement('232', 'e4', '2031-06-02', 80000, 'income', pg_temp.id('71'), null, 'Scuola Esempio');
set constraints all immediate;
set constraints all deferred;

-- G1: the current month of Anna

set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
create temporary view june as
  select public.my_analysis('2031-06-01', '2031-06-30', '2031-06-10') as a;
select is((select a #>> '{whole,cents}' from june), '23700', 'the shared lines, whole: also the one Bruno paid for Anna alone');
select is((select a #>> '{own,cents}' from june), '12200', 'the own share of the shared lines');
select is((select a #>> '{personal,cents}' from june), '12700', 'every own share, up to the end of the month');
select is(
  (select (a #>> '{personal,cents}')::bigint from june),
  (select s.shared_cents + s.personal_cents from public.my_spending_by_month('2031-06-10', 1) s),
  'the same number as the hub and the Riepilogo'
);
select is(
  (select (a #>> '{own,cents}')::bigint from june),
  (select s.shared_cents from public.my_spending_by_month('2031-06-10', 1) s),
  'and as "Condivise (tua quota)"'
);
select is((select a #>> '{whole,difference_cents}' from june), '18900',
  'against the average of five months up to the 10th: 23700 less 24001 / 5');
select is((select a #>> '{own,difference_cents}' from june), '9800', 'the same for the own share');
select is((select a #>> '{personal,difference_cents}' from june), '9400',
  'and for the personal view, without what comes after today');
select is(
  (select a #> '{whole,months}' from june),
  '[{"month": "2031-04-01", "cents": 0}, {"month": "2031-05-01", "cents": 8901}, {"month": "2031-06-01", "cents": 23700}]'::jsonb,
  'the months of the quarter'
);
select is(
  (select jsonb_agg(m ->> 'month') from public.my_analysis('2031-04-01', '2031-04-30', '2031-06-10') a,
    jsonb_array_elements(a #> '{whole,months}') m),
  '["2031-04-01", "2031-05-01", "2031-06-01"]'::jsonb,
  'the whole quarter also from its first month'
);
select is(
  (select jsonb_agg(m ->> 'month') from public.my_analysis('2031-04-01', '2031-04-30', '2031-05-10') a,
    jsonb_array_elements(a #> '{whole,months}') m),
  '["2031-04-01", "2031-05-01"]'::jsonb,
  'not the months to come'
);
select is(
  (select jsonb_agg(m ->> 'month') from public.my_analysis('2031-01-01', '2031-12-31', '2031-07-01') a,
    jsonb_array_elements(a #> '{whole,months}') m),
  '["2031-07-01"]'::jsonb,
  'a year going on has the quarter of today, a new one starts alone'
);
select is(
  (select jsonb_agg(c - 'id'::text) from june, jsonb_array_elements(a #> '{whole,categories}') c),
  '[{"name": "Cibo", "cents": 20700, "difference_cents": 17500}, {"name": "Casa", "cents": 3000, "difference_cents": 1400}]'::jsonb,
  'the categories by macro, the highest first, each against its own average'
);
select is((select a #>> '{whole,year_ago_cents}' from june), null, 'nothing to compare with a year before');

-- Incomes

select is(
  (select (a -> 'income') - 'members' from june),
  '{"own_cents": 100000, "cents": 180000, "partial": false}'::jsonb,
  'the own incomes and the ones of the household'
);
select is((select a ->> 'left_cents' from june), '87300', 'what is left: the own incomes less the own spending');
select is(
  (select jsonb_agg(jsonb_build_array(m ->> 'member_id', m -> 'cents', m #>> '{lines,0,counterparty}', m #>> '{lines,0,category}'))
   from june, jsonb_array_elements(a #> '{income,members}') m),
  '[["00000000-0000-4000-8000-0000000000a1", 100000, "Azienda Prova", "Stipendio"],
    ["00000000-0000-4000-8000-0000000000b1", 80000, "Scuola Esempio", "Varie"]]'::jsonb,
  'the caller first; the personal category of Bruno shows as its macro'
);
reset role;
update public.user_settings set show_income = false where user_id = pg_temp.id('b');
set local role authenticated;
select is(
  (select (a -> 'income') - 'members' from june),
  '{"own_cents": 100000, "cents": 100000, "partial": true}'::jsonb,
  'Bruno no longer shows his: out of the total, and the total says it is partial'
);
select is(
  (select jsonb_array_length(a #> '{income,members}') from june), 1, 'and out of the detail'
);
select is(
  (select a #>> '{income,partial}' from public.my_analysis('2031-01-01', '2031-01-31', '2031-06-10') a), 'true',
  'also in another month of Bruno'
);
select pg_temp.login('00000000-0000-4000-8000-00000000000b');
select is(
  (select (a -> 'income') - 'members' from june),
  '{"own_cents": 80000, "cents": 180000, "partial": false}'::jsonb,
  'Bruno sees his own and the ones of Anna'
);
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select is(
  (select public.my_analysis('2031-05-01', '2031-05-31', '2031-06-10') ->> 'left_cents'), null,
  'without own incomes nothing is left to show'
);

-- Other periods

select is(
  (select (a -> 'whole') - array['months', 'categories']
   from public.my_analysis('2031-02-01', '2031-02-28', '2031-06-10') a),
  '{"cents": 10000, "difference_cents": 0, "year_ago_cents": null, "year_difference_cents": null}'::jsonb,
  'a month that is over against whole months'
);
select is(
  (select (a -> 'whole') - array['months', 'categories']
   from public.my_analysis('2031-01-01', '2031-01-31', '2031-06-10') a),
  '{"cents": 10000, "difference_cents": null, "year_ago_cents": null, "year_difference_cents": null}'::jsonb,
  'the first month has nothing before'
);
select is(
  (select (a -> 'whole') - 'categories' from public.my_analysis('2031-01-01', '2031-03-31', '2031-06-10') a),
  '{"cents": 26200, "difference_cents": null, "year_ago_cents": null, "year_difference_cents": null,
    "months": [{"month": "2031-01-01", "cents": 10000}, {"month": "2031-02-01", "cents": 10000},
               {"month": "2031-03-01", "cents": 6200}]}'::jsonb,
  'a quarter has no average'
);
select is(
  (select (a -> 'whole') - array['months', 'categories', 'difference_cents']
   from public.my_analysis('2032-06-01', '2032-06-30', '2032-06-10') a),
  '{"cents": 0, "year_ago_cents": 23700, "year_difference_cents": -23700}'::jsonb,
  'the same month of the year before, up to the same day'
);
select is(
  (select a #>> '{personal,year_ago_cents}' from public.my_analysis('2032-06-01', '2032-06-30', '2032-06-10') a),
  '12200', 'without the expense of the 12th'
);

-- Carla, from the middle of April

select pg_temp.login('00000000-0000-4000-8000-00000000000c');
select is(
  (select (a -> 'whole') - 'categories' from public.my_analysis('2031-05-01', '2031-05-31', '2031-06-10') a),
  '{"cents": 900, "difference_cents": null, "year_ago_cents": null, "year_difference_cents": null,
    "months": [{"month": "2031-04-01", "cents": 0}, {"month": "2031-05-01", "cents": 900},
               {"month": "2031-06-01", "cents": 0}]}'::jsonb,
  'Carla counts only her lines; the half month she joined in is not an average, March is not there'
);
select is(
  (select a #>> '{whole,difference_cents}' from june), '0', 'from June, May is'
);

-- Plans in installments

reset role;
insert into public.installment_plans (
  id, household_id, account_id, merchant, total_cents, installments_count, purchase_date,
  installments_before_start, next_due_date, status, deleted_at
) values
  (pg_temp.id('501'), pg_temp.id('f1'), pg_temp.id('e2'), 'Arredi Esempio', 90000, 10, '2030-11-20', 2, '2031-06-20', 'active', null),
  (pg_temp.id('502'), pg_temp.id('f1'), pg_temp.id('e2'), 'Telefonia Prova', 10000, 3, '2031-04-01', 0, null, 'active', null),
  (pg_temp.id('503'), pg_temp.id('f1'), pg_temp.id('e2'), 'Finito Esempio', 10000, 2, '2031-04-01', 0, null, 'completed', null),
  (pg_temp.id('504'), pg_temp.id('f1'), pg_temp.id('e2'), 'Annullato Esempio', 10000, 2, '2031-04-01', 0, null, 'active', now());
insert into public.installment_plan_shares (plan_id, member_id, weight) values
  (pg_temp.id('501'), pg_temp.id('a1'), 1), (pg_temp.id('501'), pg_temp.id('b1'), 1);
insert into public.transactions (
  id, household_id, account_id, source, paid_by_member_id, movement_date, amount_cents, currency, installment_plan_id
) values
  (pg_temp.id('511'), pg_temp.id('f1'), pg_temp.id('e2'), 'bank', pg_temp.id('a1'), '2031-05-21', -9000, 'EUR', pg_temp.id('501')),
  (pg_temp.id('512'), pg_temp.id('f1'), pg_temp.id('e2'), 'bank', pg_temp.id('a1'), '2031-04-01', -3333, 'EUR', pg_temp.id('502')),
  (pg_temp.id('513'), pg_temp.id('f1'), pg_temp.id('e2'), 'bank', pg_temp.id('a1'), '2031-05-01', -3333, 'EUR', pg_temp.id('502'));
set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select results_eq(
  $$select merchant, is_owner, shared, paid, installments_count, left_cents, own_left_cents, next_date, next_cents,
           own_next_cents
    from public.my_open_installments()$$,
  $$values ('Telefonia Prova', true, false, 2, 3, 3334::bigint, 3334::bigint, '2031-05-31'::date, 3334::bigint, 3334::bigint),
           ('Arredi Esempio', true, true, 3, 10, 63000::bigint, 31500::bigint, '2031-06-20'::date, 9000::bigint, 4500::bigint)$$,
  'the plans still to pay: the last installment takes the cents left; not the completed nor the deleted one'
);
select pg_temp.login('00000000-0000-4000-8000-00000000000b');
select results_eq(
  'select merchant, is_owner, shared, own_left_cents from public.my_open_installments()',
  $$values ('Arredi Esempio', false, true, 31500::bigint)$$,
  'Bruno sees only the plan in which he has a weight'
);

-- Tags and 730

reset role;
insert into public.tags (id, household_id, name, scope, owner_member_id) values
  (pg_temp.id('601'), pg_temp.id('f1'), 'Weekend al lago', 'shared', null),
  (pg_temp.id('602'), pg_temp.id('f1'), 'Corsa', 'personal', pg_temp.id('b1'));
insert into public.line_tags (line_id, tag_id) values
  (pg_temp.line('203'), pg_temp.id('601')), (pg_temp.line('205'), pg_temp.id('601')),
  (pg_temp.line('207'), pg_temp.id('601')), (pg_temp.line('212'), pg_temp.id('601')),
  (pg_temp.line('224'), pg_temp.id('602'));
set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select results_eq(
  $$select name, first_date, last_date, cents, own_cents,
           (select jsonb_agg(c - 'id') from jsonb_array_elements(categories) c)
    from public.my_tag_spending()$$,
  $$values ('Weekend al lago', '2031-02-20'::date, '2031-06-05'::date, 32001::bigint, 16001::bigint,
            '[{"name": "Cibo", "cents": 20000, "own_cents": 10000},
              {"name": "Casa", "cents": 12001, "own_cents": 6001}]'::jsonb)$$,
  'a tag with its days, amounts and categories; not the personal one of Bruno'
);
select results_eq(
  $$select paid_by_member_id, category, parent, expenses, cents from public.my_deductions(2031)$$,
  $$values ('00000000-0000-4000-8000-0000000000a1'::uuid, 'Salute', null, 2, 2300::bigint),
           ('00000000-0000-4000-8000-0000000000b1'::uuid, 'Veterinario', 'Animali', 1, 6200::bigint)$$,
  'the 730: all the ones Anna paid, also for Bruno alone; of Bruno only the shared one'
);
select is_empty('select * from public.my_deductions(2030)', 'nothing in another year');

-- Recurring expenses of Dario, today 2032-03-01

reset role;
select pg_temp.movement('301', 'e6', '2031-10-04', -8260, 'expense', pg_temp.category('f2', 'Casa', 'Luce'), null, 'Luce Esempio');
select pg_temp.movement('302', 'e6', '2031-12-03', -7410, 'expense', pg_temp.category('f2', 'Casa', 'Luce'), null, 'Luce Esempio');
select pg_temp.movement('303', 'e6', '2032-02-03', -7840, 'expense', pg_temp.category('f2', 'Casa', 'Luce'), null, 'Luce Esempio');
select pg_temp.movement('311', 'e6', '2031-12-05', -3900, 'expense', pg_temp.category('f2', 'Tempo libero', 'Sport'), null, 'PALESTRA  prova');
select pg_temp.movement('312', 'e6', '2032-01-05', -3900, 'expense', pg_temp.category('f2', 'Tempo libero', 'Sport'), null, 'Palestra Prova');
select pg_temp.movement('313', 'e6', '2032-02-05', -3900, 'expense', pg_temp.category('f2', 'Tempo libero', 'Sport'), null, 'Palestra Prova');
select pg_temp.movement('321', 'e6', '2031-08-05', -999, 'expense', pg_temp.category('f2', 'Tempo libero', 'Sport'), null, 'Vecchio Esempio');
select pg_temp.movement('322', 'e6', '2031-09-05', -999, 'expense', pg_temp.category('f2', 'Tempo libero', 'Sport'), null, 'Vecchio Esempio');
select pg_temp.movement('323', 'e6', '2031-10-05', -999, 'expense', pg_temp.category('f2', 'Tempo libero', 'Sport'), null, 'Vecchio Esempio');
select pg_temp.movement('331', 'e6', '2031-03-01', -30000, 'expense', pg_temp.category('f2', 'Finanza', 'Altre assicurazioni'), null, 'Polizza Esempio');
select pg_temp.movement('332', 'e6', '2032-02-29', -31000, 'expense', pg_temp.category('f2', 'Finanza', 'Altre assicurazioni'), null, 'Polizza Esempio');
select pg_temp.movement('341', 'e6', '2032-02-01', -1200, 'expense', pg_temp.category('f2', 'Cibo', 'Ristoranti'), null, 'Bar Finto');
select pg_temp.movement('342', 'e6', '2032-02-09', -800, 'expense', pg_temp.category('f2', 'Cibo', 'Ristoranti'), null, 'Bar Finto');
select pg_temp.movement('343', 'e6', '2032-02-20', -700, 'expense', pg_temp.category('f2', 'Cibo', 'Ristoranti'), null, 'Bar Finto');
select pg_temp.movement('351', 'e6', '2031-11-15', -5000, 'expense', pg_temp.category('f2', 'Varie', 'Varie'), null, 'Unico Esempio');
set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000d');
create temporary view recurring as
  select counterparty, cents, every_months, next_date, manual from public.my_recurring('2032-03-01');
select results_eq(
  'select * from recurring',
  $$values ('Palestra Prova', 3900::bigint, 1, '2032-03-05'::date, false),
           ('Luce Esempio', 7840::bigint, 2, '2032-04-03'::date, false),
           ('Polizza Esempio', 30000::bigint, 12, '2033-02-28'::date, false)$$,
  'monthly, every two months, yearly from the second charge; not the one that stopped nor the bar'
);
select is(
  (select charges from public.my_recurring('2032-03-01') where counterparty = 'Luce Esempio'),
  '[{"date": "2032-02-03", "cents": 7840, "own_cents": 7840}, {"date": "2031-12-03", "cents": 7410, "own_cents": 7410},
    {"date": "2031-10-04", "cents": 8260, "own_cents": 8260}]'::jsonb,
  'with its last charges'
);
select throws_ok($$select public.set_recurring('  ', true)$$, 'P0001', 'invalid_counterparty', 'a shop has a name');
select lives_ok(
  $$select public.set_recurring('palestra prova ', false), public.set_recurring('Bar Finto', true),
           public.set_recurring('Unico Esempio', true)$$,
  'Dario corrects the list'
);
select results_eq(
  'select * from recurring',
  $$values ('Unico Esempio', 5000::bigint, 1, '2032-03-15'::date, true),
           ('Bar Finto', 800::bigint, 1, '2032-03-20'::date, true),
           ('Luce Esempio', 7840::bigint, 2, '2032-04-03'::date, false),
           ('Polizza Esempio', 30000::bigint, 12, '2033-02-28'::date, false)$$,
  'out what is not recurring, in what is, with the next date still to come'
);
select is((select count(*) from public.recurring_choices), 3::bigint, 'he reads his choices');
select throws_ok(
  $$insert into public.recurring_choices (member_id, counterparty_key, recurring)
    values ('00000000-0000-4000-8000-0000000000d1', 'altro', true)$$,
  '42501', null, 'but writes them only with the function'
);
select lives_ok(
  $$select public.set_recurring('Palestra Prova', null), public.set_recurring('Bar Finto', null)$$,
  'and takes them back'
);
select results_eq(
  'select counterparty from recurring',
  array['Palestra Prova', 'Unico Esempio', 'Luce Esempio', 'Polizza Esempio'],
  'the automatic rule decides again'
);
select ok(
  exists (select 1 from public.my_recurring('2032-03-20') where counterparty = 'Palestra Prova'),
  'a charge late by 15 days is still expected'
);
select ok(
  not exists (select 1 from public.my_recurring('2032-03-21') where counterparty = 'Palestra Prova'),
  'by more it is over'
);
-- The three charges of the gym as installments: of a plan in progress they
-- do not count, of a cancelled one they are expenses like the others.
reset role;
insert into public.installment_plans (
  id, household_id, account_id, merchant, total_cents, installments_count, purchase_date
) values (pg_temp.id('505'), pg_temp.id('f2'), pg_temp.id('e6'), 'Palestra Prova', 39000, 10, '2031-12-01');
update public.transactions set installment_plan_id = pg_temp.id('505')
  where id in (pg_temp.id('311'), pg_temp.id('312'), pg_temp.id('313'));
update public.transaction_lines set installment_plan_id = pg_temp.id('505')
  where transaction_id in (pg_temp.id('311'), pg_temp.id('312'), pg_temp.id('313'));
set local role authenticated;
select ok(
  not exists (select 1 from recurring where counterparty = 'Palestra Prova'), 'installments are not recurring'
);
select public.cancel_plan(pg_temp.id('505'), 1);
select ok(exists (select 1 from recurring where counterparty = 'Palestra Prova'), 'unless their plan was cancelled');
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select is_empty('select * from public.recurring_choices', 'Anna does not see the choices of Dario');

select * from finish();
rollback;
