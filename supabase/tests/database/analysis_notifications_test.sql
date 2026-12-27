-- The month that is over, the categories above the usual and who is added
-- to a piggy bank (docs/spec/notifiche.md). Invented data: Anna (a), Bruno
-- (b) and Carla (c, from June) in "Casa di prova".
begin;

create extension if not exists pgtap with schema extensions;

select plan(34);

create function pg_temp.login(name text)
returns void
language plpgsql
as $$
declare
  v_id text := '00000000-0000-4000-8000-00000000000' || left(lower(name), 1);
begin
  perform set_config('request.jwt.claim.sub', v_id, true);
  perform set_config(
    'request.jwt.claims', json_build_object('sub', v_id, 'role', 'authenticated')::text, true
  );
end;
$$;
create function pg_temp.logout()
returns void
language sql
as $$
  select set_config('request.jwt.claim.sub', '', true), set_config('request.jwt.claims', '', true)
$$;
create function pg_temp.id(short text)
returns uuid
language sql
immutable
as $$ select ('00000000-0000-4000-8000-' || lpad(short, 12, '0'))::uuid $$;

insert into auth.users (id, aud, role)
select pg_temp.id(s), 'authenticated', 'authenticated' from unnest(array['a', 'b', 'c']) as s;
insert into public.profiles (id, display_name)
values (pg_temp.id('a'), 'Anna'), (pg_temp.id('b'), 'Bruno'), (pg_temp.id('c'), 'Carla');
insert into public.households (id, name, start_date)
values (pg_temp.id('f1'), 'Casa di prova', '2025-01-15');
insert into public.members (id, household_id, user_id, start_date) values
  (pg_temp.id('a1'), pg_temp.id('f1'), pg_temp.id('a'), '2025-01-15'),
  (pg_temp.id('b1'), pg_temp.id('f1'), pg_temp.id('b'), '2025-01-15');
insert into public.members (id, household_id, user_id, start_date) values
  (pg_temp.id('c1'), pg_temp.id('f1'), pg_temp.id('c'), '2025-06-01');
insert into public.categories (id, household_id, parent_id, name, kind, scope) values
  (pg_temp.id('91'), pg_temp.id('f1'), null, 'Cibo finto', 'expense', 'shared'),
  (pg_temp.id('92'), pg_temp.id('f1'), null, 'Casa finta', 'expense', 'shared'),
  (pg_temp.id('93'), pg_temp.id('f1'), null, 'Viaggi finti', 'expense', 'shared');
insert into public.categories (id, household_id, parent_id, name, kind, scope) values
  (pg_temp.id('94'), pg_temp.id('f1'), pg_temp.id('91'), 'Spesa finta', 'expense', 'shared');

create function pg_temp.flush()
returns table (who text, kind text, data jsonb)
language plpgsql
as $$
begin
  perform pg_temp.logout();
  delete from public.notifications;
  update public.notification_changes c set changed_at = now() - interval '3 minutes';
  perform public.notify_household_changes();
  return query
  select p.display_name, n.kind, n.data
  from public.notifications n join public.profiles p on p.id = n.user_id
  order by p.display_name, n.kind;
end;
$$;


-- An expense in cash of the member with this letter, only theirs.
create function pg_temp.expense(who text, day date, cents bigint, category text)
returns void
language plpgsql
as $$
declare
  v_id uuid := gen_random_uuid();
begin
  insert into public.transactions (
    id, household_id, account_id, source, paid_by_member_id, entered_by_member_id,
    movement_date, amount_cents, currency, counterparty
  )
  select v_id, a.household_id, a.id, 'manual', a.owner_member_id, a.owner_member_id,
    expense.day, -expense.cents, 'EUR', 'Negozio Finto'
  from public.accounts a
  where a.owner_member_id = pg_temp.id(expense.who || '1') and a.kind = 'cash';
  update public.transaction_lines l
  set kind = 'expense', category_id = pg_temp.id(expense.category)
  where l.transaction_id = v_id;
end;
$$;
create function pg_temp.told(a_kind text)
returns table (who text, data jsonb)
language sql
as $$
  select p.display_name, n.data
  from public.notifications n join public.profiles p on p.id = n.user_id
  where n.kind = told.a_kind
  order by p.display_name, n.created_at
$$;
create function pg_temp.names()
returns table (who text, names text)
language sql
as $$
  select t.who, (select string_agg(c.value ->> 'name', ', ') from jsonb_array_elements(t.data -> 'categories') c)
  from pg_temp.told('spending_above') t
$$;

select ok(
  not has_function_privilege('authenticated', 'public.notify_analysis(date)', 'execute')
    and not has_function_privilege('service_role', 'public.notify_analysis(date)', 'execute'),
  'nobody else queues them'
);
select is(public.notification_group('month_closed'), 'month', 'the month has its switch');
select is(public.notification_group('spending_above'), 'spending', 'the categories too');
select is(public.notification_group('piggy_bank_added'), 'shared', 'the piggy banks are with the shared expenses');
select is(public.notification_group('category_renamed'), 'categories', 'the others stay as they were');

-- Anna: 100.00 of food each month from February, 5.00 more in June.
select pg_temp.expense('a', make_date(2025, m, 10), 10000, '94') from generate_series(2, 4) as m;
delete from public.notification_changes;
select is(public.notify_analysis('2025-04-20'), 0, 'in line with the usual: nothing');

-- The month that is over
select is(public.notify_analysis('2025-05-02'), 0, 'the month is told only on the 1st');
select is(public.notify_analysis('2025-05-01'), 1, 'on the 1st');
select results_eq(
  $$select * from pg_temp.told('month_closed')$$,
  $$values ('Anna', '{"month": "2025-04"}'::jsonb)$$,
  'only to who has expenses in it, without amounts'
);
select is(public.notify_analysis('2025-05-01'), 0, 'once');
insert into public.user_settings (user_id, preferences)
values (pg_temp.id('a'), '{"notifications.month": "off"}')
on conflict (user_id) do update set preferences = excluded.preferences;
delete from public.notifications;
select is(public.notify_analysis('2025-05-01'), 0, 'not who turned it off');
update public.user_settings set preferences = '{}' where user_id = pg_temp.id('a');

-- Above the usual: February, March and April are the whole months.
select pg_temp.expense('a', '2025-04-12', 13000, '92');
select pg_temp.expense('a', '2025-04-05', 1990, '91');
select is(public.notify_analysis('2025-04-20'), 0, 'with two whole months nothing');
update public.transactions t set deleted_at = now() where t.amount_cents in (-13000, -1990);

select pg_temp.expense('a', '2025-05-05', 11999, '94');
select is(public.notify_analysis('2025-05-20'), 0, 'less than 20 EUR above: nothing');
select pg_temp.expense('a', '2025-05-06', 1, '91');
select is(public.notify_analysis('2025-05-05'), 0, 'nor what comes after today');
select is(public.notify_analysis('2025-05-20'), 1, '20 EUR and 20% above');
select results_eq(
  $$select who, data - 'categories' from pg_temp.told('spending_above')$$,
  $$values ('Anna', '{"month": "2025-05", "count": 1}'::jsonb)$$,
  'only to who spent, without amounts'
);
select results_eq(
  'select * from pg_temp.names()', $$values ('Anna', 'Cibo finto')$$,
  'the macro, with its subcategories'
);
select is(public.notify_analysis('2025-05-21'), 0, 'once in the month');

-- In June: a category with no usual, one 20 EUR above but not 20%, two above.
select pg_temp.expense('a', make_date(2025, m, 1), 50000, '92') from generate_series(2, 5) as m;
select pg_temp.expense('a', '2025-06-02', 30000, '93');
select pg_temp.expense('a', '2025-06-03', 52000, '92');
select is(public.notify_analysis('2025-06-15'), 0, 'neither a trip, nor less than 20%');
select pg_temp.expense('a', '2025-06-04', 40000, '92');
select pg_temp.expense('a', '2025-06-04', 20000, '94');
select is(public.notify_analysis('2025-06-15'), 1, 'two categories, one notification');
select results_eq(
  $$select * from pg_temp.names() where names <> 'Cibo finto'$$, $$values ('Anna', 'Casa finta, Cibo finto')$$,
  'what is most above first'
);
delete from public.notifications;
insert into public.user_settings (user_id, preferences)
values (pg_temp.id('a'), '{"notifications.spending": "off"}')
on conflict (user_id) do update set preferences = excluded.preferences;
select is(public.notify_analysis('2025-06-15'), 0, 'not who turned it off');

-- Shared: only the own share. A refund alone is not a month of expenses.
delete from public.user_settings;
delete from public.notifications;
select pg_temp.expense('b', make_date(2025, m, 3), 10000, '91') from generate_series(2, 4) as m;
select pg_temp.expense('b', '2025-05-03', 20000, '91');
select pg_temp.login('b');
select public.set_line_shares(l.id, jsonb_build_array(
  jsonb_build_object('member_id', pg_temp.id('a1'), 'weight', 1),
  jsonb_build_object('member_id', pg_temp.id('b1'), 'weight', 1)
))
from public.transaction_lines l
where l.paid_by_member_id = pg_temp.id('b1') and l.amount_cents = -20000;
select pg_temp.logout();
select public.notify_analysis('2025-05-20');
select is_empty(
  $$select 1 from pg_temp.names() where who = 'Bruno'$$, 'only the own share of a shared expense counts'
);
select pg_temp.expense('b', '2025-05-04', 12000, '94');
update public.transactions t set amount_cents = 500
  where t.paid_by_member_id = pg_temp.id('b1') and t.movement_date = '2025-02-03';
select public.notify_analysis('2025-05-21');
select is_empty(
  $$select 1 from pg_temp.names() where who = 'Bruno'$$, 'a month with only a refund does not make a usual'
);
update public.transactions t set amount_cents = -10000
  where t.paid_by_member_id = pg_temp.id('b1') and t.movement_date = '2025-02-03';
select public.notify_analysis('2025-05-22');
select results_eq(
  $$select names from pg_temp.names() where who = 'Bruno'$$, $$values ('Cibo finto')$$, 'three months do'
);
-- Not who left, nor who started less than three whole months ago.
delete from public.notifications;
update public.members set left_at = '2025-05-10' where id = pg_temp.id('b1');
select public.notify_analysis('2025-05-23');
select is_empty(
  $$select 1 from pg_temp.names() where who = 'Bruno'$$, 'not who left'
);
update public.members set left_at = null, start_date = '2025-02-10' where id = pg_temp.id('b1');
select public.notify_analysis('2025-05-24');
select is_empty(
  $$select 1 from pg_temp.names() where who = 'Bruno'$$, 'not who has fewer than three whole months'
);
update public.members set start_date = '2025-01-15' where id = pg_temp.id('b1');
delete from public.notifications;
delete from public.notification_changes;

-- Piggy banks
select pg_temp.login('Anna');
select public.save_piggy_bank(pg_temp.id('701'), null, 'Vacanze', null, array[pg_temp.id('a1'), pg_temp.id('b1')]);
select results_eq(
  'select * from pg_temp.flush()',
  $$select 'Bruno', 'piggy_bank_added', jsonb_build_object(
      'actor', 'Anna', 'count', 1, 'name', 'Vacanze', 'piggy_bank', pg_temp.id('701'))$$,
  'who is added to a new one hears of it, not who creates it'
);
-- Not the status itself: a bare "ok" would count as a test.
create function pg_temp.members(variadic letters text[])
returns boolean
language sql
as $$
  select public.save_piggy_bank(p.id, p.version, p.name, null, (
    select array_agg(pg_temp.id(l || '1')) from unnest(letters) as l
  )) ->> 'status' = 'ok'
  from public.piggy_banks p where p.id = pg_temp.id('701')
$$;
select pg_temp.login('Anna');
select ok(pg_temp.members('a'), 'Bruno is removed');
select is_empty('select * from pg_temp.flush()', 'and hears nothing');
select pg_temp.login('Anna');
select pg_temp.members('a', 'c');
select pg_temp.members('a');
select is_empty('select * from pg_temp.flush()', 'added and removed: nothing');
select pg_temp.login('Anna');
select pg_temp.members('a', 'c');
select results_eq('select who, kind from pg_temp.flush()', $$values ('Carla', 'piggy_bank_added')$$, 'Carla is added');
select pg_temp.login('Anna');
select pg_temp.members('a');
select pg_temp.members('a', 'c');
select is_empty('select * from pg_temp.flush()', 'removed and added back: nothing');
select pg_temp.login('Anna');
select public.save_piggy_bank(pg_temp.id('702'), null, 'Regali', null, array[pg_temp.id('b1')]);
select public.save_piggy_bank(pg_temp.id('703'), null, 'Bici', null, array[pg_temp.id('b1')]);
select results_eq(
  'select who, kind, data from pg_temp.flush()',
  $$values ('Bruno', 'piggy_bank_added', '{"actor": "Anna", "count": 2}'::jsonb)$$,
  'two, one notification'
);

select * from finish();
rollback;
