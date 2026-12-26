-- Piggy banks (docs/spec/schema.md, 11): the tables are read with the
-- policies and written only with the functions; every member manages the
-- piggy bank, the last one stays; each one puts money aside on their own
-- accounts and sees the entries of the others, never the accounts; a saving
-- linked follows its line. Invented users:
-- Anna (a1), Bruno (b1) and Carla (c1) in "Casa di prova", with a former
-- member (e9); Dario (d1) alone in his household.
begin;

create extension if not exists pgtap with schema extensions;

select plan(89);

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

create function pg_temp.cash_of(member_id uuid)
returns uuid
language sql
security definer
as $$
  select a.id from public.accounts a where a.owner_member_id = cash_of.member_id and a.kind = 'cash'
$$;

insert into auth.users (id, aud, role) values
  ('00000000-0000-4000-8000-00000000000a', 'authenticated', 'authenticated'),
  ('00000000-0000-4000-8000-00000000000b', 'authenticated', 'authenticated'),
  ('00000000-0000-4000-8000-00000000000c', 'authenticated', 'authenticated'),
  ('00000000-0000-4000-8000-00000000000d', 'authenticated', 'authenticated');
insert into public.profiles (id, display_name) values
  ('00000000-0000-4000-8000-00000000000a', 'Anna'),
  ('00000000-0000-4000-8000-00000000000b', 'Bruno'),
  ('00000000-0000-4000-8000-00000000000c', 'Carla'),
  ('00000000-0000-4000-8000-00000000000d', 'Dario');
insert into public.households (id, name, start_date) values
  ('00000000-0000-4000-8000-0000000000f1', 'Casa di prova', current_date - 60),
  ('00000000-0000-4000-8000-0000000000f2', 'Casa di Dario', current_date - 60);
insert into public.members (id, household_id, user_id, start_date) values
  ('00000000-0000-4000-8000-0000000000a1', '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-00000000000a', current_date - 60);
insert into public.members (id, household_id, user_id, start_date) values
  ('00000000-0000-4000-8000-0000000000b1', '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-00000000000b', current_date - 60);
insert into public.members (id, household_id, user_id, start_date) values
  ('00000000-0000-4000-8000-0000000000c1', '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-00000000000c', current_date - 60);
insert into public.members (id, household_id, user_id, start_date, left_at) values
  ('00000000-0000-4000-8000-0000000000e9', '00000000-0000-4000-8000-0000000000f1',
   null, current_date - 60, now());
insert into public.members (id, household_id, user_id, start_date) values
  ('00000000-0000-4000-8000-0000000000d1', '00000000-0000-4000-8000-0000000000f2',
   '00000000-0000-4000-8000-00000000000d', current_date - 60);
insert into public.bank_connections (id, member_id, aspsp_name, aspsp_country, uses_global_app, status) values
  ('00000000-0000-4000-8000-0000000000e1', '00000000-0000-4000-8000-0000000000a1',
   'Banca di Prova', 'IT', true, 'active');
insert into public.accounts (id, household_id, owner_member_id, kind, connection_id, currency, display_name) values
  ('00000000-0000-4000-8000-0000000000e2', '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-0000000000a1', 'bank', '00000000-0000-4000-8000-0000000000e1', 'EUR', 'Banca di Prova');
-- A movement of Bruno, from his cash.
insert into public.transactions (
  id, household_id, account_id, source, paid_by_member_id, entered_by_member_id, movement_date, amount_cents, currency
) values (
  '00000000-0000-4000-8000-000000000101', '00000000-0000-4000-8000-0000000000f1',
  pg_temp.cash_of('00000000-0000-4000-8000-0000000000b1'), 'manual',
  '00000000-0000-4000-8000-0000000000b1', '00000000-0000-4000-8000-0000000000b1', current_date - 1, -5000, 'EUR'
);

-- The movement is a saving, and Anna has two to classify.
update public.transaction_lines set kind = 'saving'
  where transaction_id = '00000000-0000-4000-8000-000000000101';
insert into public.transactions (
  id, household_id, account_id, source, paid_by_member_id, entered_by_member_id, movement_date, amount_cents, currency
) values
  ('00000000-0000-4000-8000-000000000102', '00000000-0000-4000-8000-0000000000f1',
   pg_temp.cash_of('00000000-0000-4000-8000-0000000000a1'), 'manual',
   '00000000-0000-4000-8000-0000000000a1', '00000000-0000-4000-8000-0000000000a1', current_date - 2, -7000, 'EUR'),
  ('00000000-0000-4000-8000-000000000103', '00000000-0000-4000-8000-0000000000f1',
   pg_temp.cash_of('00000000-0000-4000-8000-0000000000a1'), 'manual',
   '00000000-0000-4000-8000-0000000000a1', '00000000-0000-4000-8000-0000000000a1', current_date - 2, 900, 'EUR');

insert into public.categories (id, household_id, parent_id, name, kind, scope) values
  ('00000000-0000-4000-8000-000000000301', '00000000-0000-4000-8000-0000000000f1', null,
   'Macro di prova', 'expense', 'shared');
insert into public.categories (id, household_id, parent_id, name, kind, scope) values
  ('00000000-0000-4000-8000-000000000302', '00000000-0000-4000-8000-0000000000f1',
   '00000000-0000-4000-8000-000000000301', 'Spesa di prova', 'expense', 'shared');

-- The first line of a movement.
create function pg_temp.line_of(transaction_id uuid)
returns uuid
language sql
security definer
as $$
  select l.id from public.transaction_lines l
  where l.transaction_id = line_of.transaction_id and l.deleted_at is null
  order by l.position limit 1
$$;

-- The version of a row now.
create function pg_temp.bank_version(bank_id uuid)
returns int language sql security definer
as $$ select b.version from public.piggy_banks b where b.id = bank_version.bank_id $$;
create function pg_temp.entry_version(entry_id uuid)
returns int language sql security definer
as $$ select e.version from public.piggy_bank_entries e where e.id = entry_version.entry_id $$;

-- The outcome of a function, without the version.
create function pg_temp.outcome(result jsonb)
returns text language sql
as $$ select concat_ws(' ', outcome.result ->> 'status', outcome.result ->> 'error') $$;

select has_table('public', 'piggy_banks', 'piggy_banks exists');
select has_table('public', 'piggy_bank_members', 'piggy_bank_members exists');
select has_table('public', 'piggy_bank_entries', 'piggy_bank_entries exists');

-- Anna creates a piggy bank with Bruno.
set local role authenticated;
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select is(
  pg_temp.outcome(public.save_piggy_bank(
    '00000000-0000-4000-8000-000000000701', null, ' Vacanze di prova ', 100000, array['00000000-0000-4000-8000-0000000000b1']::uuid[]
  )),
  'ok',
  'a member creates a piggy bank with the id generated on the device'
);
select is(
  (select jsonb_build_object('name', p.name, 'target', p.target_cents, 'archived', p.archived, 'members', p.members, 'total', p.total_cents, 'entries', p.entries, 'months', p.months)
   from public.my_piggy_banks(current_date) p),
  jsonb_build_object('name', 'Vacanze di prova', 'target', 100000, 'archived', false, 'members', (
    select jsonb_agg(m.id order by m.joined_at, m.id) from public.members m
    where m.id in ('00000000-0000-4000-8000-0000000000a1', '00000000-0000-4000-8000-0000000000b1')
  ), 'total', 0, 'entries', '[]'::jsonb, 'months', '[]'::jsonb),
  'whoever creates it is a member too, and it is empty'
);
select is(
  pg_temp.outcome(public.save_piggy_bank(
    '00000000-0000-4000-8000-000000000701', null, 'Vacanze di prova', 100000, array['00000000-0000-4000-8000-0000000000a1', '00000000-0000-4000-8000-0000000000b1']::uuid[]
  )),
  'unchanged',
  'the same data sent again: unchanged'
);
select is(
  pg_temp.outcome(public.save_piggy_bank(
    '00000000-0000-4000-8000-000000000701', null, 'Vacanze di prova', 120000, array['00000000-0000-4000-8000-0000000000a1', '00000000-0000-4000-8000-0000000000b1']::uuid[]
  )),
  'ok',
  'other data with the same id: the last typed stay'
);
select is(
  pg_temp.outcome(public.save_piggy_bank(
    '00000000-0000-4000-8000-000000000701', 1, 'Altro nome', 120000, array['00000000-0000-4000-8000-0000000000a1', '00000000-0000-4000-8000-0000000000b1']::uuid[]
  )),
  'conflict',
  'an old version: conflict'
);
select is(
  pg_temp.outcome(public.save_piggy_bank(
    '00000000-0000-4000-8000-000000000709', 1, 'Che non esiste', null, array['00000000-0000-4000-8000-0000000000a1']::uuid[]
  )),
  'error not_found',
  'a piggy bank that is not there'
);
select is(
  pg_temp.outcome(public.save_piggy_bank(
    '00000000-0000-4000-8000-000000000701', pg_temp.bank_version('00000000-0000-4000-8000-000000000701'), 'Vacanze di prova', 120000, array['00000000-0000-4000-8000-0000000000a1', '00000000-0000-4000-8000-0000000000d1']::uuid[]
  )),
  'error member_not_eligible',
  'Dario, of another household, does not join it'
);
select is(
  pg_temp.outcome(public.save_piggy_bank(
    '00000000-0000-4000-8000-000000000701', pg_temp.bank_version('00000000-0000-4000-8000-000000000701'), 'Vacanze di prova', 120000, array['00000000-0000-4000-8000-0000000000a1', '00000000-0000-4000-8000-0000000000e9']::uuid[]
  )),
  'error member_not_eligible',
  'nor a member who left'
);
select is(
  pg_temp.outcome(public.save_piggy_bank(
    '00000000-0000-4000-8000-000000000708', null, 'Mai creato', null, array['00000000-0000-4000-8000-0000000000e9']::uuid[]
  )),
  'error member_not_eligible',
  'not even with a new one'
);
select is_empty(
  $$select 1 from public.piggy_banks where id = '00000000-0000-4000-8000-000000000708'$$,
  'that is not left behind'
);
select throws_ok(
  $$select public.save_piggy_bank('00000000-0000-4000-8000-000000000702', null, '  ', null, '{}')$$,
  'P0001', 'invalid_piggy_bank',
  'a name is needed'
);
select throws_ok(
  $$select public.save_piggy_bank('00000000-0000-4000-8000-000000000702', null, 'Zero', 0, '{}')$$,
  'P0001', 'invalid_piggy_bank',
  'a target is more than zero'
);

-- The tables are not written directly.
select throws_ok(
  $$insert into public.piggy_banks (household_id, name, created_by_member_id)
    values ('00000000-0000-4000-8000-0000000000f1', 'Altro', '00000000-0000-4000-8000-0000000000a1')$$,
  '42501', null,
  'the app does not insert a piggy bank'
);
select throws_ok(
  $$update public.piggy_banks set name = 'Altro'$$,
  '42501', null,
  'nor changes it'
);
select throws_ok(
  $$delete from public.piggy_bank_members$$,
  '42501', null,
  'nor removes a member'
);
select throws_ok(
  $$insert into public.piggy_bank_entries (piggy_bank_id, member_id, kind, amount_cents, entry_date)
    values ('00000000-0000-4000-8000-000000000701', '00000000-0000-4000-8000-0000000000a1', 'virtual', 1000, current_date)$$,
  '42501', null,
  'nor inserts an entry'
);
select throws_ok(
  $$select account_id from public.piggy_bank_entries$$,
  '42501', null,
  'and the account of an entry is not readable'
);

-- Anna puts money aside.
select is(
  pg_temp.outcome(public.save_piggy_bank_entry(
    '00000000-0000-4000-8000-000000000711', null, '00000000-0000-4000-8000-000000000701',
    '00000000-0000-4000-8000-0000000000e2', 20000, current_date
  )),
  'ok',
  'a member puts money aside on her own account'
);
select is(
  pg_temp.outcome(public.save_piggy_bank_entry(
    '00000000-0000-4000-8000-000000000711', null, '00000000-0000-4000-8000-000000000701',
    '00000000-0000-4000-8000-0000000000e2', 20000, current_date
  )),
  'unchanged',
  'sent again: unchanged'
);
select is(
  pg_temp.outcome(public.save_piggy_bank_entry(
    '00000000-0000-4000-8000-000000000711', pg_temp.entry_version('00000000-0000-4000-8000-000000000711'), '00000000-0000-4000-8000-000000000701',
    '00000000-0000-4000-8000-0000000000e2', 25000, current_date
  )),
  'ok',
  'she changes the amount'
);
select is(
  pg_temp.outcome(public.save_piggy_bank_entry(
    '00000000-0000-4000-8000-000000000711', 1, '00000000-0000-4000-8000-000000000701',
    '00000000-0000-4000-8000-0000000000e2', 30000, current_date
  )),
  'conflict',
  'an old version: conflict'
);
select is(
  pg_temp.outcome(public.save_piggy_bank_entry(
    '00000000-0000-4000-8000-000000000712', null, '00000000-0000-4000-8000-000000000701',
    pg_temp.cash_of('00000000-0000-4000-8000-0000000000b1'), 1000, current_date
  )),
  'error account_not_allowed',
  'only on her own accounts'
);
select is(
  pg_temp.outcome(public.save_piggy_bank_entry(
    '00000000-0000-4000-8000-000000000712', null, '00000000-0000-4000-8000-000000000701',
    pg_temp.cash_of('00000000-0000-4000-8000-0000000000a1'), 1000, current_date + 5
  )),
  'error entry_in_future',
  'not in the future'
);
select is(
  pg_temp.outcome(public.save_piggy_bank_entry(
    '00000000-0000-4000-8000-000000000712', null, '00000000-0000-4000-8000-000000000701',
    pg_temp.cash_of('00000000-0000-4000-8000-0000000000a1'), -25001, current_date
  )),
  'error not_enough_saved',
  'she does not take out more than she put in'
);
select is(
  pg_temp.outcome(public.save_piggy_bank_entry(
    '00000000-0000-4000-8000-000000000712', null, '00000000-0000-4000-8000-000000000701',
    pg_temp.cash_of('00000000-0000-4000-8000-0000000000a1'), -5000, current_date - 40
  )),
  'ok',
  'she takes money out'
);
select is(
  pg_temp.outcome(public.delete_piggy_bank_entry('00000000-0000-4000-8000-000000000711', pg_temp.entry_version('00000000-0000-4000-8000-000000000711'))),
  'error not_enough_saved',
  'an entry already taken out in part is not deleted'
);
select is(
  (select p.months from public.my_piggy_banks(current_date) p),
  (
    select jsonb_agg(
      jsonb_build_object('month', g.month::date, 'cents', case
        when g.month = date_trunc('month', current_date::timestamp) then 20000
        else -5000
      end) order by g.month
    )
    from generate_series(
      date_trunc('month', (current_date - 40)::timestamp),
      date_trunc('month', current_date::timestamp), interval '1 month'
    ) as g (month)
  ),
  'the history has the total at the end of each month'
);
select throws_ok(
  $$select public.save_piggy_bank_entry('00000000-0000-4000-8000-000000000713', null, '00000000-0000-4000-8000-000000000701', pg_temp.cash_of('00000000-0000-4000-8000-0000000000a1'), 0, current_date)$$,
  'P0001', 'invalid_entry',
  'an entry is not zero'
);
select throws_ok(
  'select transaction_id from public.piggy_bank_entries',
  '42501', null,
  'nor is its movement readable'
);

-- Bruno, member of the piggy bank
select pg_temp.login('00000000-0000-4000-8000-00000000000b');
select results_eq(
  'select name from public.piggy_banks',
  $$values ('Vacanze di prova'::text)$$,
  'a member sees the piggy bank'
);
select is(
  (select jsonb_agg(e.value -> 'account_id') from public.my_piggy_banks(current_date) p, jsonb_array_elements(p.entries) e),
  '[null, null]'::jsonb,
  'and the entries of Anna without the accounts'
);
select is_empty(
  $$select 1 from public.accounts where id = '00000000-0000-4000-8000-0000000000e2'$$,
  'nor the accounts themselves'
);
select is(
  pg_temp.outcome(public.save_piggy_bank_entry(
    '00000000-0000-4000-8000-000000000711', pg_temp.entry_version('00000000-0000-4000-8000-000000000711'), '00000000-0000-4000-8000-000000000701',
    pg_temp.cash_of('00000000-0000-4000-8000-0000000000b1'), 1, current_date
  )),
  'error not_found',
  'he does not change the entry of Anna'
);
select is(
  pg_temp.outcome(public.delete_piggy_bank_entry('00000000-0000-4000-8000-000000000712', pg_temp.entry_version('00000000-0000-4000-8000-000000000712'))),
  'error not_found',
  'nor deletes it'
);
select is(
  pg_temp.outcome(public.link_saving(pg_temp.line_of('00000000-0000-4000-8000-000000000101'), '00000000-0000-4000-8000-000000000701')),
  'ok',
  'he links a saving of his own'
);
select is(
  pg_temp.outcome(public.link_saving(pg_temp.line_of('00000000-0000-4000-8000-000000000101'), '00000000-0000-4000-8000-000000000701')),
  'unchanged',
  'linked again: unchanged'
);
select is(
  pg_temp.outcome(public.link_saving(pg_temp.line_of('00000000-0000-4000-8000-000000000102'), '00000000-0000-4000-8000-000000000701')),
  'error not_found',
  'not a movement of Anna'
);
select is(
  (select jsonb_build_array(e.value ->> 'kind', e.value -> 'amount_cents', e.value ->> 'entry_date', e.value ->> 'transaction_id', e.value ->> 'line_id' = pg_temp.line_of('00000000-0000-4000-8000-000000000101')::text)
   from public.my_piggy_banks(current_date) p, jsonb_array_elements(p.entries) e
   where e.value ->> 'member_id' = '00000000-0000-4000-8000-0000000000b1'),
  jsonb_build_array('real', 5000, (current_date - 1)::text, '00000000-0000-4000-8000-000000000101', true),
  'an outflow is put in, with the day of the movement'
);
select is(
  (select jsonb_agg(m.value -> 'cents') from public.my_piggy_banks(current_date) p, jsonb_array_elements(p.by_member) m),
  '[20000, 5000]'::jsonb,
  'how much each one put in, the most first'
);
select is(
  (select p.total_cents from public.my_piggy_banks(current_date) p),
  25000::bigint,
  'and the total'
);

-- The entry follows its line: split, no longer a saving, deleted.
select public.split_line(
  pg_temp.line_of('00000000-0000-4000-8000-000000000101'), '[{"id": "00000000-0000-4000-8000-000000000121", "amount_cents": -2000}]'
);
select is(
  (select jsonb_agg(e.value -> 'amount_cents' order by e.value ->> 'entry_date', e.value ->> 'id')
   from public.my_piggy_banks(current_date) p, jsonb_array_elements(p.entries) e
   where e.value ->> 'member_id' = '00000000-0000-4000-8000-0000000000b1'),
  '[3000]'::jsonb,
  'split, the entry has what is left on its line'
);
select is(
  pg_temp.outcome(public.link_saving('00000000-0000-4000-8000-000000000121', '00000000-0000-4000-8000-000000000701')),
  'ok',
  'the other line is linked on its own'
);
select is(
  (select jsonb_agg(e.value -> 'amount_cents' order by e.value -> 'amount_cents')
   from public.my_piggy_banks(current_date) p, jsonb_array_elements(p.entries) e
   where e.value ->> 'member_id' = '00000000-0000-4000-8000-0000000000b1'),
  '[2000, 3000]'::jsonb,
  'two entries of one movement'
);
select is(
  public.classify_lines(jsonb_build_array(jsonb_build_object(
    'line_id', '00000000-0000-4000-8000-000000000121', 'version', (
      select l.version from public.transaction_lines l where l.id = '00000000-0000-4000-8000-000000000121'
    ),
    'kind', 'expense', 'category_id', '00000000-0000-4000-8000-000000000302',
    'shares', jsonb_build_object('mode', 'payer_only'),
    'tag_ids', '[]'::jsonb, 'deductible_730', false, 'excluded_from_budget', false
  ))) -> 0 ->> 'status',
  'ok',
  'the other line is classified again'
);
select is(
  (select jsonb_agg(e.value -> 'amount_cents' order by e.value ->> 'entry_date', e.value ->> 'id')
   from public.my_piggy_banks(current_date) p, jsonb_array_elements(p.entries) e
   where e.value ->> 'member_id' = '00000000-0000-4000-8000-0000000000b1'),
  '[3000]'::jsonb,
  'a line no longer a saving leaves the piggy bank'
);

-- Carla, not a member
select pg_temp.login('00000000-0000-4000-8000-00000000000c');
select is_empty(
  $$select 1 from public.piggy_banks$$,
  'a member of the household outside the piggy bank does not see it'
);
select is_empty(
  $$select 1 from public.piggy_bank_entries$$,
  'nor its entries'
);
select is_empty(
  $$select 1 from public.my_piggy_banks(current_date)$$,
  'nor in the list'
);
select is(
  pg_temp.outcome(public.save_piggy_bank_entry(
    '00000000-0000-4000-8000-000000000714', null, '00000000-0000-4000-8000-000000000701',
    pg_temp.cash_of('00000000-0000-4000-8000-0000000000c1'), 1000, current_date
  )),
  'error not_found',
  'nor puts money in it'
);
select is(
  pg_temp.outcome(public.save_piggy_bank(
    '00000000-0000-4000-8000-000000000701', pg_temp.bank_version('00000000-0000-4000-8000-000000000701'), 'Vacanze di prova', null, array['00000000-0000-4000-8000-0000000000c1']::uuid[]
  )),
  'error not_found',
  'nor joins it alone'
);
select is(
  pg_temp.outcome(public.archive_piggy_bank('00000000-0000-4000-8000-000000000701', pg_temp.bank_version('00000000-0000-4000-8000-000000000701'), true)),
  'error not_found',
  'nor archives it'
);
select pg_temp.login('00000000-0000-4000-8000-00000000000d');
select is_empty(
  $$select 1 from public.piggy_banks$$,
  'Dario does not see it'
);

-- A saving goes from a piggy bank to another, and to none.
select pg_temp.login('00000000-0000-4000-8000-00000000000a');
select is(
  pg_temp.outcome(public.save_piggy_bank(
    '00000000-0000-4000-8000-000000000702', null, 'Fondo di prova', null, array[]::uuid[]
  )),
  'ok',
  'a personal piggy bank, without a target'
);
select is(
  (select p.members from public.my_piggy_banks(current_date) p where p.id = '00000000-0000-4000-8000-000000000702'),
  jsonb_build_array('00000000-0000-4000-8000-0000000000a1'),
  'of its creator alone'
);
reset role;
update public.transaction_lines
set kind = 'expense', category_id = '00000000-0000-4000-8000-000000000302'
where transaction_id = '00000000-0000-4000-8000-000000000103';
set local role authenticated;
select is(
  pg_temp.outcome(public.link_saving(pg_temp.line_of('00000000-0000-4000-8000-000000000103'), '00000000-0000-4000-8000-000000000702')),
  'error line_not_linkable',
  'a refund of an expense is not a saving'
);
reset role;
update public.transaction_lines set kind = 'saving', category_id = null
where transaction_id = '00000000-0000-4000-8000-000000000103';
set local role authenticated;
select is(
  pg_temp.outcome(public.link_saving(pg_temp.line_of('00000000-0000-4000-8000-000000000102'), '00000000-0000-4000-8000-000000000701')),
  'ok',
  'a movement still to classify is linked'
);
select is(
  (select l.kind from public.transaction_lines l
   where l.id = pg_temp.line_of('00000000-0000-4000-8000-000000000102')),
  'saving',
  'and becomes a saving'
);
select is(
  pg_temp.outcome(public.link_saving(pg_temp.line_of('00000000-0000-4000-8000-000000000102'), '00000000-0000-4000-8000-000000000702')),
  'ok',
  'then moved to another piggy bank'
);
select is(
  pg_temp.outcome(public.link_saving(pg_temp.line_of('00000000-0000-4000-8000-000000000103'), '00000000-0000-4000-8000-000000000702')),
  'ok',
  'an inflow of a saving is taken out'
);
select is(
  (select jsonb_object_agg(p.name, p.total_cents) from public.my_piggy_banks(current_date) p),
  '{"Vacanze di prova": 23000, "Fondo di prova": 6100}'::jsonb,
  'each saving is in one piggy bank'
);
select is(
  pg_temp.outcome(public.link_saving(pg_temp.line_of('00000000-0000-4000-8000-000000000103'), null)),
  'ok',
  'a saving goes out of its piggy bank'
);
select is(
  (select p.total_cents from public.my_piggy_banks(current_date) p where p.id = '00000000-0000-4000-8000-000000000702'),
  7000::bigint,
  'and no longer counts'
);
reset role;
update public.transactions set deleted_at = now()
  where id = '00000000-0000-4000-8000-000000000102';
set local role authenticated;
select is(
  (select p.total_cents from public.my_piggy_banks(current_date) p where p.id = '00000000-0000-4000-8000-000000000702'),
  0::bigint,
  'a movement deleted leaves the piggy bank'
);

-- Archived
select is(
  pg_temp.outcome(public.archive_piggy_bank('00000000-0000-4000-8000-000000000702', 99, true)),
  'conflict',
  'an old version is not archived'
);
select is(
  pg_temp.outcome(public.archive_piggy_bank('00000000-0000-4000-8000-000000000702', pg_temp.bank_version('00000000-0000-4000-8000-000000000702'), true)),
  'ok',
  'a member archives it'
);
select is(
  pg_temp.outcome(public.archive_piggy_bank('00000000-0000-4000-8000-000000000702', 1, true)),
  'unchanged',
  'archived again: unchanged'
);
select is(
  pg_temp.outcome(public.save_piggy_bank_entry(
    '00000000-0000-4000-8000-000000000715', null, '00000000-0000-4000-8000-000000000702',
    '00000000-0000-4000-8000-0000000000e2', 1000, current_date
  )),
  'error piggy_bank_archived',
  'archived, it takes no money'
);
select is(
  pg_temp.outcome(public.link_saving(pg_temp.line_of('00000000-0000-4000-8000-000000000103'), '00000000-0000-4000-8000-000000000702')),
  'error piggy_bank_archived',
  'nor savings'
);
select is(
  pg_temp.outcome(public.archive_piggy_bank('00000000-0000-4000-8000-000000000702', pg_temp.bank_version('00000000-0000-4000-8000-000000000702'), false)),
  'ok',
  'and it is restored'
);
select is(
  pg_temp.outcome(public.save_piggy_bank_entry(
    '00000000-0000-4000-8000-000000000715', null, '00000000-0000-4000-8000-000000000702',
    '00000000-0000-4000-8000-0000000000e2', 1000, current_date
  )),
  'ok',
  'then it takes money again'
);
select is(
  pg_temp.outcome(public.delete_piggy_bank_entry('00000000-0000-4000-8000-000000000715', 9)),
  'conflict',
  'an old version is not deleted'
);
select is(
  pg_temp.outcome(public.delete_piggy_bank_entry('00000000-0000-4000-8000-000000000715', 1)),
  'ok',
  'an entry is deleted'
);
select is(
  pg_temp.outcome(public.delete_piggy_bank_entry('00000000-0000-4000-8000-000000000715', 1)),
  'unchanged',
  'deleted again: unchanged'
);

-- The savings of an archived one stay.
select is(
  pg_temp.outcome(public.link_saving(pg_temp.line_of('00000000-0000-4000-8000-000000000103'), '00000000-0000-4000-8000-000000000702')),
  'ok',
  'an inflow goes out of the piggy bank'
);
reset role;
update public.transactions set movement_date = current_date - 9 where id = '00000000-0000-4000-8000-000000000103';
set local role authenticated;
select is(
  (select e.value ->> 'entry_date' from public.my_piggy_banks(current_date) p, jsonb_array_elements(p.entries) e where p.id = '00000000-0000-4000-8000-000000000702'),
  (current_date - 9)::text,
  'the entry follows the day of its movement'
);
select public.archive_piggy_bank('00000000-0000-4000-8000-000000000702', pg_temp.bank_version('00000000-0000-4000-8000-000000000702'), true);
select is(
  pg_temp.outcome(public.link_saving(pg_temp.line_of('00000000-0000-4000-8000-000000000103'), null)),
  'error piggy_bank_archived',
  'a saving does not leave an archived one'
);
select is(
  pg_temp.outcome(public.link_saving(pg_temp.line_of('00000000-0000-4000-8000-000000000103'), '00000000-0000-4000-8000-000000000701')),
  'error piggy_bank_archived',
  'nor goes to another'
);
select public.archive_piggy_bank('00000000-0000-4000-8000-000000000702', pg_temp.bank_version('00000000-0000-4000-8000-000000000702'), false);
select throws_ok(
  $$select public.save_piggy_bank_entry('00000000-0000-4000-8000-000000000716', null, '00000000-0000-4000-8000-000000000702', '00000000-0000-4000-8000-0000000000e2', 1000, '1999-12-31')$$,
  'P0001', 'invalid_entry',
  'a day too far back'
);
reset role;
update public.transactions set paid_by_member_id = '00000000-0000-4000-8000-0000000000b1', account_id = null where id = '00000000-0000-4000-8000-000000000103';
select is(
  (select count(*) from public.piggy_bank_entries e where e.transaction_id = '00000000-0000-4000-8000-000000000103' and e.deleted_at is null),
  0::bigint,
  'with another payer the saving leaves the piggy bank'
);
set local role authenticated;

-- Members who go
select is(
  pg_temp.outcome(public.save_piggy_bank(
    '00000000-0000-4000-8000-000000000702', pg_temp.bank_version('00000000-0000-4000-8000-000000000702'), 'Fondo di prova', null, array[]::uuid[]
  )),
  'error piggy_bank_last_member',
  'the last member is not removed'
);
select is(
  pg_temp.outcome(public.save_piggy_bank(
    '00000000-0000-4000-8000-000000000701', pg_temp.bank_version('00000000-0000-4000-8000-000000000701'), 'Vacanze di prova', 120000, array['00000000-0000-4000-8000-0000000000a1']::uuid[]
  )),
  'ok',
  'Anna removes Bruno'
);
select is(
  (select jsonb_agg(m.value -> 'cents') from public.my_piggy_banks(current_date) p, jsonb_array_elements(p.by_member) m where p.id = '00000000-0000-4000-8000-000000000701'),
  '[20000, 3000]'::jsonb,
  'what he put in stays'
);
select pg_temp.login('00000000-0000-4000-8000-00000000000b');
select is_empty(
  $$select 1 from public.piggy_banks$$,
  'who is removed no longer sees the piggy bank'
);
select is(
  pg_temp.outcome(public.link_saving(pg_temp.line_of('00000000-0000-4000-8000-000000000101'), null)),
  'ok',
  'but takes his saving back'
);

-- The server neither writes member ids of other households.
reset role;
select throws_ok(
  $$insert into public.piggy_banks (household_id, name, created_by_member_id)
    values ('00000000-0000-4000-8000-0000000000f1', 'Di Dario', '00000000-0000-4000-8000-0000000000d1')$$,
  'P0001', 'member_not_eligible',
  'a piggy bank is created by a member of its household'
);
select throws_ok(
  $$insert into public.piggy_bank_entries (piggy_bank_id, member_id, kind, amount_cents, entry_date)
    values ('00000000-0000-4000-8000-000000000701', '00000000-0000-4000-8000-0000000000d1', 'virtual', 1000, current_date)$$,
  'P0001', 'member_not_eligible',
  'an entry is of a member of the household'
);

select * from finish();
rollback;
