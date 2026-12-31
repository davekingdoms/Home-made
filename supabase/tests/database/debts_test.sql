-- Expenses paid by a person outside the household for a member (debts),
-- what is given back (link_repayment, save_cash_repayment), what is not
-- (waive_debt), and the offsets with the advances for the same person
-- (settle_person). Invented users: Anna (a1) and Bruno (b1) in "Casa di
-- prova"; Dario (d1) alone. Invented amounts.
begin;

create extension if not exists pgtap with schema extensions;

select plan(140);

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
as $$ select ('00000000-0000-4000-8000-' || lpad(short, 12, '0'))::uuid $$;

create function pg_temp.line(short text)
returns uuid
language sql
security definer
as $$
  select l.id from public.transaction_lines l
  where l.transaction_id = pg_temp.id(short) and l.position = 1
$$;

create function pg_temp.ver(line_id uuid)
returns int
language sql
security definer
as $$ select l.version from public.transaction_lines l where l.id = ver.line_id $$;

create function pg_temp.tver(short text)
returns int
language sql
security definer
as $$ select t.version from public.transactions t where t.id = pg_temp.id(short) $$;

create function pg_temp.debt(short text)
returns public.debts
language sql
security definer
as $$ select d from public.debts d where d.transaction_id = pg_temp.id(short) $$;

create function pg_temp.advance(short text)
returns uuid
language sql
security definer
as $$ select a.id from public.advances a where a.line_id = pg_temp.line(short) $$;

create function pg_temp.outcome(result jsonb)
returns text
language sql
as $$ select concat_ws(':', result ->> 'status', result ->> 'error') $$;

create function pg_temp.weights(variadic members text[])
returns jsonb
language sql
as $$
  select jsonb_build_object('mode', 'custom', 'weights',
    jsonb_agg(jsonb_build_object('member_id', pg_temp.id(m), 'weight', 1)))
  from unnest(members) as m
$$;

-- The lines of a movement, in order: "expense -4000 a1:-2000 b1:-2000".
create function pg_temp.show(short text)
returns text
language sql
security definer
as $$
  select string_agg(concat_ws(' ', coalesce(l.kind, 'none'), l.amount_cents, (
    select string_agg(right(s.member_id::text, 2) || ':' || s.amount_cents, ' ' order by s.member_id)
    from public.line_shares s where s.line_id = l.id
  )), ' | ' order by l.position)
  from public.transaction_lines l
  where l.transaction_id = pg_temp.id(short) and l.deleted_at is null
$$;

create function pg_temp.net()
returns text
language sql
as $$
  select string_agg(right(b.member_id::text, 2) || ':' || b.net_cents, ' ' order by b.member_id)
  from public.member_balances() b
$$;

-- The spending of the caller in the budget.
create function pg_temp.spent()
returns bigint
language sql
as $$
  select coalesce(-sum(s.amount_cents), 0)::bigint
  from public.transaction_lines l
  join public.line_shares s on s.line_id = l.id and s.member_id = public.current_member_id()
  join public.transactions t on t.id = l.transaction_id
  where l.kind = 'expense' and not l.excluded_from_budget
    and l.deleted_at is null and t.deleted_at is null
$$;

create function pg_temp.owe(
  short text, cents bigint, contact text default '601',
  shares jsonb default '{"mode": "payer_only"}', extra jsonb default '{}'
)
returns text
language sql
as $$
  select pg_temp.outcome(public.save_manual_movement(jsonb_build_object(
    'id', pg_temp.id(short), 'kind', 'expense', 'amount_cents', cents,
    'movement_date', to_char(current_date - 10, 'YYYY-MM-DD'), 'account_id', null,
    'category_id', pg_temp.id('501'), 'shares', shares, 'tag_ids', '[]'::jsonb,
    'counterparty', 'Negozio di prova', 'creditor_contact_id', pg_temp.id(contact)
  ) || extra))
$$;

create function pg_temp.repay(
  short text, debt text, cents bigint, new_line text default null, rest jsonb default null
)
returns text
language sql
as $$
  select pg_temp.outcome(public.link_repayment(
    pg_temp.line(short), pg_temp.ver(pg_temp.line(short)), (pg_temp.debt(debt)).id, cents,
    case when new_line is not null then pg_temp.id(new_line) end, rest
  ))
$$;

create function pg_temp.items(variadic pairs text[])
returns jsonb
language sql
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', split_part(p, '=', 1)::uuid, 'amount_cents', split_part(p, '=', 2)::bigint
  ) order by ord), '[]')
  from unnest(pairs) with ordinality as x (p, ord)
$$;

create function pg_temp.settle(
  settlement text, advances jsonb, debts jsonb, movement text default null, rest jsonb default null,
  contact text default '601'
)
returns text
language sql
as $$
  select pg_temp.outcome(public.settle_person(jsonb_build_object(
    'id', pg_temp.id(settlement), 'contact_id', pg_temp.id(contact), 'movement_date', to_char(current_date, 'YYYY-MM-DD'),
    'advances', advances, 'debts', debts,
    'line_id', case when movement is not null then pg_temp.line(movement) end,
    'version', case when movement is not null then pg_temp.ver(pg_temp.line(movement)) end,
    'rest', rest
  )))
$$;

create function pg_temp.left_of(debts text[], advances text[] default '{}')
returns text
language sql
as $$
  select concat_ws(' ',
    (select string_agg(public.debt_residual((pg_temp.debt(d)).id)::text, ' ' order by o)
     from unnest(debts) with ordinality as x (d, o)),
    (select string_agg(public.advance_residual(pg_temp.advance(a))::text, ' ' order by o)
     from unnest(advances) with ordinality as x (a, o)))
$$;

insert into auth.users (id, aud, role)
select pg_temp.id(u), 'authenticated', 'authenticated' from unnest(array['a', 'b', 'd']) as u;
insert into public.profiles (id, display_name) values
  (pg_temp.id('a'), 'Anna'), (pg_temp.id('b'), 'Bruno'), (pg_temp.id('d'), 'Dario');
insert into public.households (id, name, start_date) values
  (pg_temp.id('f1'), 'Casa di prova', current_date - 60),
  (pg_temp.id('f2'), 'Casa di Dario', current_date - 60);
insert into public.members (id, household_id, user_id, start_date) values
  (pg_temp.id('a1'), pg_temp.id('f1'), pg_temp.id('a'), current_date - 60);
insert into public.members (id, household_id, user_id, start_date) values
  (pg_temp.id('b1'), pg_temp.id('f1'), pg_temp.id('b'), current_date - 60);
insert into public.members (id, household_id, user_id, start_date) values
  (pg_temp.id('d1'), pg_temp.id('f2'), pg_temp.id('d'), current_date - 60);

insert into public.categories (id, household_id, parent_id, name, kind, scope, owner_member_id) values
  (pg_temp.id('501'), pg_temp.id('f1'), null, 'Spesa di prova', 'expense', 'shared', null),
  (pg_temp.id('502'), pg_temp.id('f1'), null, 'Entrata di prova', 'income', 'shared', null);

insert into public.bank_connections (id, member_id, aspsp_name, aspsp_country, status, uses_global_app) values
  (pg_temp.id('801'), pg_temp.id('a1'), 'Banca Alfa', 'IT', 'active', false);
insert into public.accounts (id, household_id, owner_member_id, connection_id, kind, display_name, currency) values
  (pg_temp.id('802'), pg_temp.id('f1'), pg_temp.id('a1'), pg_temp.id('801'), 'bank', 'Conto di prova', 'EUR'),
  (pg_temp.id('803'), pg_temp.id('f1'), pg_temp.id('a1'), pg_temp.id('801'), 'paypal', 'PayPal di prova', 'EUR');

create function pg_temp.bank(short text, cents bigint, days int default 2, account text default '802', currency text default 'EUR')
returns void
language sql
security definer
as $$
  insert into public.transactions (
    id, household_id, account_id, source, paid_by_member_id, movement_date, amount_cents, currency, counterparty
  )
  values (pg_temp.id(short), pg_temp.id('f1'), pg_temp.id(account), 'bank', pg_temp.id('a1'),
          current_date - days, cents, bank.currency, 'Marta di prova')
$$;

insert into public.contacts (id, household_id, owner_member_id, name) values
  (pg_temp.id('601'), pg_temp.id('f1'), pg_temp.id('a1'), 'Marta di prova'),
  (pg_temp.id('602'), pg_temp.id('f1'), pg_temp.id('b1'), 'Marta per Bruno'),
  (pg_temp.id('603'), pg_temp.id('f1'), pg_temp.id('a1'), 'Archiviata'),
  (pg_temp.id('604'), pg_temp.id('f1'), pg_temp.id('a1'), 'Luca di prova');
update public.contacts set archived_at = now() where id = pg_temp.id('603');
set constraints all immediate;
set constraints all deferred;

-- Permissions
select is_empty(
  $$select f from unnest(array[
      'set_debt_contact(uuid, int, uuid)', 'move_debts(uuid, uuid)', 'visible_line_ids(date)', 'waive_debt(uuid, int)', 'debt_residual(uuid)',
      'link_repayment(uuid, int, uuid, bigint, uuid, jsonb)', 'cancel_repayment(uuid, int)',
      'save_cash_repayment(uuid, uuid, bigint, date)', 'settle_person(jsonb)',
      'cancel_person_settlement(uuid)', 'offset_items(uuid, uuid, uuid, bigint, date)'
    ]) as f
    where not has_function_privilege('authenticated', 'public.' || f, 'execute')
      or has_function_privilege('anon', 'public.' || f, 'execute')$$,
  'the app executes the functions, anon does not'
);

set local role authenticated;
select pg_temp.login(pg_temp.id('a'));

-- The expense
select is(pg_temp.owe('101', 4000, '602'), 'error:contact_not_valid', 'not a person of Bruno');
select is(pg_temp.owe('101', 4000, '603'), 'error:contact_not_valid', 'nor an archived one');
select is(
  pg_temp.owe('101', 4000, extra => jsonb_build_object('paid_by_member_id', pg_temp.id('b1'))),
  'error:payer_not_allowed', 'the caller owes it, not another member'
);
select throws_ok(
  $$select pg_temp.owe('101', 4000, extra => '{"kind": "income"}')$$, 'P0001', 'invalid_movement',
  'only an expense'
);
select is(pg_temp.owe('101', 4000), 'ok', 'an expense paid by Marta');
select is(pg_temp.owe('101', 4000), 'unchanged', 'sent twice by the queue');
select is(pg_temp.show('101'), 'expense -4000 a1:-4000', 'an own expense');
select is(pg_temp.spent(), 4000::bigint, 'in the budget at once');
select is(pg_temp.net(), 'a1:0 b1:0', 'nothing between the members');
select is(pg_temp.left_of(array['101']), '4000', 'all of it is owed');
select throws_ok(
  $$insert into public.debts (transaction_id, contact_id) values (pg_temp.id('101'), pg_temp.id('601'))$$,
  '42501', null, 'the app does not write debts by itself'
);
select is(
  pg_temp.outcome(public.move_manual_to_cash(pg_temp.id('101'), pg_temp.tver('101'))),
  'error:invalid_debt', 'it does not move onto the cash'
);

-- Shared with Bruno: he owes his half to Anna, and does not see the debt
select is(pg_temp.owe('102', 6000, shares => pg_temp.weights('a1', 'b1')), 'ok', 'a shared expense');
select is(pg_temp.net(), 'a1:3000 b1:-3000', 'Bruno owes his half to Anna');
select is(pg_temp.spent(), 7000::bigint, 'only the own half in the budget');
select pg_temp.login(pg_temp.id('b'));
select is((select count(*) from public.debts), 0::bigint, 'Bruno does not see the debts');
select is(
  (select count(*) from public.transaction_lines l where l.id = pg_temp.line('102')), 1::bigint,
  'but sees the shared line'
);
select is(
  pg_temp.outcome(public.waive_debt((pg_temp.debt('102')).id, 1)), 'error:not_found', 'nor waives them'
);
select is(pg_temp.repay('102', '102', 6000), 'error:not_found', 'nor pays them back');
select pg_temp.login(pg_temp.id('a'));

-- Another person
select is(
  pg_temp.outcome(public.set_debt_contact((pg_temp.debt('102')).id, 9, pg_temp.id('604'))),
  'conflict', 'another version'
);
select is(
  pg_temp.outcome(public.set_debt_contact((pg_temp.debt('102')).id, 1, pg_temp.id('602'))),
  'error:contact_not_valid', 'not a person of Bruno'
);
select is(
  pg_temp.outcome(public.set_debt_contact((pg_temp.debt('102')).id, 1, pg_temp.id('604'))),
  'ok', 'Luca paid it'
);

-- Given back: a transfer of the bank, in part, then PayPal, then cash
select pg_temp.bank('201', -1500);
select pg_temp.bank('202', -5000, 1, '803');
select pg_temp.bank('203', 1000);
select pg_temp.bank('204', -1000, 2, '802', 'USD');
select is(pg_temp.repay('203', '101', 1000), 'error:kind_not_allowed', 'not an inflow');
select is(pg_temp.repay('204', '101', 1000), 'error:currency_not_supported', 'only EUR');
select is(pg_temp.repay('102', '101', 4000), 'error:kind_not_allowed', 'not another debt');
select is(pg_temp.repay('201', '101', 1000), 'error:invalid_amount', 'a part needs the new line');
select is(pg_temp.repay('201', '101', 1500), 'ok', 'a transfer of the bank gives back a part');
select is(pg_temp.repay('201', '101', 1500), 'unchanged', 'twice');
select is(pg_temp.show('201'), 'repayment -1500 a1:-1500', 'the kind of the line');
select is(pg_temp.left_of(array['101']), '2500', 'the rest is still owed');
select is(pg_temp.spent(), 7000::bigint, 'not in the budget a second time');
select is(pg_temp.net(), 'a1:3000 b1:-3000', 'nor between the members');
select is(pg_temp.repay('202', '101', 3000, '301'), 'error:repayment_exceeds_residual', 'not over what is left');
select is(
  pg_temp.repay('202', '101', 2500, '301', jsonb_build_object(
    'category_id', pg_temp.id('501'), 'shares', '{"mode": "payer_only"}'::jsonb)),
  'ok', 'PayPal: a part gives back the rest, the other is an expense'
);
select is(pg_temp.show('202'), 'expense -2500 a1:-2500 | repayment -2500 a1:-2500', 'two lines');
select is(pg_temp.left_of(array['101']), '0', 'closed');
select is(
  pg_temp.outcome(public.save_cash_repayment(pg_temp.id('205'), (pg_temp.debt('101')).id, 100, current_date)),
  'error:debt_not_open', 'nothing more to give back'
);
select is(
  pg_temp.outcome(public.save_cash_repayment(pg_temp.id('205'), (pg_temp.debt('102')).id, 2000, current_date)),
  'ok', 'in cash'
);
select is(
  pg_temp.outcome(public.save_cash_repayment(pg_temp.id('205'), (pg_temp.debt('102')).id, 2000, current_date)),
  'unchanged', 'sent twice'
);
select is(
  (select t.counterparty from public.transactions t where t.id = pg_temp.id('205')), 'Luca di prova',
  'with the name of the person'
);

-- What does not change while linked
select throws_ok(
  format('select public.set_line_shares(%L, %L)', pg_temp.line('201'),
         jsonb_build_array(jsonb_build_object('member_id', pg_temp.id('b1'), 'weight', 1))),
  'P0001', 'line_linked', 'a repayment is never of another member'
);
select is(
  (public.classify_lines(jsonb_build_array(jsonb_build_object(
    'line_id', pg_temp.line('201'), 'version', pg_temp.ver(pg_temp.line('201')), 'kind', 'expense',
    'category_id', pg_temp.id('501'), 'shares', '{"mode": "payer_only"}'::jsonb,
    'tag_ids', '[]'::jsonb, 'deductible_730', null, 'excluded_from_budget', false
  ))) -> 0) ->> 'error', 'line_linked', 'nor another kind'
);
select is(
  pg_temp.outcome(public.delete_manual_movement(pg_temp.id('101'), pg_temp.tver('101'))),
  'error:debt_has_repayments', 'the expense is not deleted after a repayment'
);
select is(
  pg_temp.outcome(public.set_debt_contact((pg_temp.debt('102')).id, (pg_temp.debt('102')).version, pg_temp.id('601'))),
  'error:debt_has_repayments', 'nor changes person'
);
select throws_ok(
  $$do $x$ begin
      update public.transactions set amount_cents = -1000 where id = pg_temp.id('102');
      set constraints all immediate;
    end $x$ $$,
  'P0001', 'repayment_exceeds_residual', 'nor goes under what was given back'
);
set constraints all deferred;

-- Undone
select is(
  pg_temp.outcome(public.cancel_repayment(pg_temp.line('201'), pg_temp.ver(pg_temp.line('201')))),
  'ok', 'undone from the movement'
);
select is(pg_temp.show('201'), 'none -1500 a1:-1500', 'as just arrived');
select is(pg_temp.left_of(array['101', '102']), '1500 4000', 'the debt is open again');
select is(
  pg_temp.outcome(public.delete_manual_movement(pg_temp.id('205'), pg_temp.tver('205'))),
  'ok', 'the movement in cash is deleted'
);
select is(pg_temp.left_of(array['101', '102']), '1500 6000', 'and its debt is open again');

-- Not to give back any more
select is(
  pg_temp.outcome(public.waive_debt((pg_temp.debt('101')).id, (pg_temp.debt('101')).version)),
  'ok', 'Marta does not want the rest'
);
select is(pg_temp.show('101'), 'expense -2500 a1:-2500', 'the expense is what was given back');
select is(pg_temp.left_of(array['101']), '0', 'closed');
select is(
  pg_temp.outcome(public.waive_debt((pg_temp.debt('101')).id, (pg_temp.debt('101')).version)),
  'unchanged', 'twice'
);
select is(
  pg_temp.outcome(public.waive_debt((pg_temp.debt('102')).id, (pg_temp.debt('102')).version)),
  'ok', 'Luca offers all of it'
);
select is(pg_temp.net(), 'a1:0 b1:0', 'Bruno owes nothing any more');
select is(pg_temp.spent(), 5000::bigint, 'and it leaves the budget');

-- More lines: the part not given back comes from each
select is(pg_temp.owe('103', 1000), 'ok', 'another one');
select public.split_line(pg_temp.line('103'), jsonb_build_array(
  jsonb_build_object('id', pg_temp.id('302'), 'amount_cents', -333)));
select is(
  pg_temp.outcome(public.save_cash_repayment(pg_temp.id('206'), (pg_temp.debt('103')).id, 500, current_date)),
  'ok', 'half of it given back'
);
select is(
  pg_temp.outcome(public.waive_debt((pg_temp.debt('103')).id, (pg_temp.debt('103')).version)),
  'ok', 'and the other half waived'
);
select is(pg_temp.show('103'), 'expense -334 a1:-334 | expense -166 a1:-166', 'in proportion, to the cent');

-- The two directions with the same person: Marta paid 30 for Anna, Anna 50
-- for Marta; Marta sends 20.
create function pg_temp.advance_for(short text, cents bigint, contact text default '601', shares jsonb default '{"mode": "payer_only"}')
returns text
language sql
as $$
  select pg_temp.outcome(public.save_advance(jsonb_build_object(
    'line_id', pg_temp.line(short), 'version', pg_temp.ver(pg_temp.line(short)),
    'contact_id', pg_temp.id(contact), 'expected_cents', cents, 'advance_line_id', null,
    'category_id', null, 'shares', shares, 'tag_ids', '[]'::jsonb
  )))
$$;
select is(pg_temp.owe('111', 3000), 'ok', 'Marta pays 30 for Anna');
select pg_temp.bank('112', -5000, 8);
select is(pg_temp.advance_for('112', 5000), 'ok', 'Anna pays 50 for Marta');
select pg_temp.bank('113', 2000);

select is(
  pg_temp.settle('901', pg_temp.items(pg_temp.advance('112') || '=5000'), pg_temp.items((pg_temp.debt('111')).id || '=3000')),
  'error:not_balanced', 'the difference needs its movement'
);
select is(
  pg_temp.settle('901', pg_temp.items(pg_temp.advance('112') || '=4000'), pg_temp.items((pg_temp.debt('111')).id || '=5000'), '113'),
  'error:not_balanced', 'in its direction'
);
select is(
  pg_temp.settle('901', pg_temp.items(pg_temp.advance('112') || '=5000'), pg_temp.items((pg_temp.debt('111')).id || '=3000'), '113'),
  'ok', 'the inflow closes both'
);
select is(pg_temp.left_of(array['111'], array['112']), '0 0', 'nothing left on either side');
select is(pg_temp.show('113'), 'refund 2000 a1:2000', 'the inflow is a refund of the advance');
select is(pg_temp.spent(), 8500::bigint, 'only the 30 of the own expense are new in the budget');
select is(pg_temp.net(), 'a1:0 b1:0', 'nothing between the members');
select is(
  (select sum(t.amount_cents)::bigint from public.transactions t where t.source = 'offset' and t.deleted_at is null),
  0::bigint, 'the two sides of the offset cancel out'
);
select is(
  (select count(*) from public.transactions t where t.source = 'offset' and t.account_id is not null),
  0::bigint, 'and are on no account'
);
select is(
  pg_temp.settle('901', pg_temp.items(pg_temp.advance('112') || '=5000'), pg_temp.items((pg_temp.debt('111')).id || '=3000')),
  'unchanged', 'the same settlement twice'
);

-- An offset changes only as a whole
create function pg_temp.offset_line(cents bigint)
returns uuid
language sql
security definer
as $$
  select l.id from public.transaction_lines l join public.transactions t on t.id = l.transaction_id
  where t.source = 'offset' and t.deleted_at is null and l.amount_cents = cents
$$;
select is(
  pg_temp.outcome(public.cancel_refund(pg_temp.offset_line(3000), pg_temp.ver(pg_temp.offset_line(3000)))),
  'error:offset_linked', 'not its refund alone'
);
select is(
  pg_temp.outcome(public.cancel_repayment(pg_temp.offset_line(-3000), pg_temp.ver(pg_temp.offset_line(-3000)))),
  'error:offset_linked', 'nor its repayment'
);
select throws_ok(
  $$update public.transactions set movement_date = current_date - 1 where source = 'offset'$$,
  'P0001', 'offset_linked', 'nor its movements'
);
select throws_ok(
  $$insert into public.debt_offsets (settlement_id, refund_transaction_id, repayment_transaction_id)
    values (pg_temp.id('901'), pg_temp.id('113'), pg_temp.id('112'))$$,
  '42501', null, 'the app does not write offsets'
);
select pg_temp.login(pg_temp.id('b'));
select is((select count(*) from public.debt_offsets), 0::bigint, 'Bruno does not see it');
select is(pg_temp.outcome(public.cancel_person_settlement(pg_temp.id('901'))), 'unchanged', 'nor undoes it');
select pg_temp.login(pg_temp.id('a'));
select is(pg_temp.outcome(public.cancel_person_settlement(pg_temp.id('901'))), 'ok', 'undone by Anna');
select is(pg_temp.left_of(array['111'], array['112']), '3000 5000', 'both are open again');
select is(pg_temp.show('113'), 'none 2000 a1:2000', 'and the inflow is as just arrived');
select is(pg_temp.outcome(public.cancel_person_settlement(pg_temp.id('901'))), 'unchanged', 'twice');

-- Marta sends 25 and does not want the 5 back: an income
select pg_temp.bank('114', 2500);
select is(
  pg_temp.settle('902', pg_temp.items(pg_temp.advance('112') || '=5000'), pg_temp.items((pg_temp.debt('111')).id || '=3000'),
    '114', jsonb_build_object('category_id', pg_temp.id('502'), 'shares', '{"mode": "payer_only"}'::jsonb)),
  'ok', 'more than the difference'
);
select is(pg_temp.show('114'), 'income 500 a1:500 | refund 2000 a1:2000', 'the rest is an income');
select is(pg_temp.outcome(public.cancel_person_settlement(pg_temp.id('902'))), 'ok', 'undone');

-- Equal parts without a movement: a partial offset
select is(
  pg_temp.settle('903', pg_temp.items(pg_temp.advance('112') || '=3000'), pg_temp.items((pg_temp.debt('111')).id || '=3000')),
  'ok', 'without a movement'
);
select is(pg_temp.left_of(array['111'], array['112']), '0 2000', 'Marta still owes the difference');
select is(
  pg_temp.settle('904', pg_temp.items(pg_temp.advance('112') || '=2000'), '[]', '113'),
  'ok', 'and gives it back later'
);
select is(pg_temp.left_of(array['111'], array['112']), '0 0', 'closed');

-- Anna pays the difference, for two debts, with an advance shared with
-- Bruno: his half of the advance comes back to him through Anna.
select is(pg_temp.owe('121', 7000), 'ok', 'Marta pays 70');
select is(pg_temp.owe('122', 1000), 'ok', 'and 10');
select pg_temp.bank('123', -2000, 8);
select is(pg_temp.advance_for('123', 2000, '601', pg_temp.weights('a1', 'b1')), 'ok', 'an advance shared with Bruno');
select is(pg_temp.net(), 'a1:1000 b1:-1000', 'Bruno owes his half meanwhile');
select pg_temp.bank('124', -6500);
select is(
  pg_temp.settle('905', pg_temp.items(pg_temp.advance('123') || '=2000'),
    pg_temp.items((pg_temp.debt('121')).id || '=7000', (pg_temp.debt('122')).id || '=1000'), '124'),
  'ok', 'the outflow closes three items'
);
select is(pg_temp.left_of(array['121', '122'], array['123']), '0 0 0', 'all closed');
select is(
  pg_temp.show('124'), 'none -500 a1:-500 | repayment -5000 a1:-5000 | repayment -1000 a1:-1000',
  'one line for each debt, and the rest as it was'
);
select is(pg_temp.net(), 'a1:0 b1:0', 'even with Bruno');
select is(pg_temp.outcome(public.cancel_person_settlement(pg_temp.id('905'))), 'ok', 'undone');
select is(pg_temp.left_of(array['121', '122'], array['123']), '7000 1000 2000', 'all open');
select is(pg_temp.net(), 'a1:1000 b1:-1000', 'and the balances are back');

-- Only its own lines are undone: the movement also gives back Luca's
-- advance, linked by itself; and a settlement of one side only
select pg_temp.bank('131', -1000, 8);
select is(pg_temp.advance_for('131', 1000, '604'), 'ok', 'an advance for Luca');
select pg_temp.bank('132', 3000);
select is(
  pg_temp.outcome(public.link_refund(pg_temp.line('132'), pg_temp.ver(pg_temp.line('132')),
    pg_temp.advance('131'), 1000, pg_temp.id('303'))),
  'ok', 'a part of the inflow is of Luca'
);
select is(
  pg_temp.settle('907', pg_temp.items(pg_temp.advance('123') || '=2000'), '[]', '132'),
  'ok', 'the rest settles Marta, one side only'
);
select is(
  pg_temp.settle('907', pg_temp.items(pg_temp.advance('123') || '=2000'), '[]', '132'),
  'unchanged', 'sent twice'
);
select is(pg_temp.outcome(public.cancel_person_settlement(pg_temp.id('907'))), 'ok', 'undone');
select is(pg_temp.show('132'), 'none 2000 a1:2000 | refund 1000 a1:1000', 'the part of Luca stays');
select is(
  pg_temp.settle('907', pg_temp.items(pg_temp.advance('123') || '=2000'), '[]', '132'),
  'ok', 'settled again'
);
select is(
  pg_temp.outcome(public.cancel_refund(pg_temp.line('132'), pg_temp.ver(pg_temp.line('132')))),
  'ok', 'the refund undone by itself'
);
select is((select count(*) from public.person_settlement_lines), 1::bigint, 'is no longer of the settlement');
select is(pg_temp.outcome(public.cancel_person_settlement(pg_temp.id('907'))), 'ok', 'which is undone too');

-- A charge of a payment made before the start date stays out of the budget
reset role;
select pg_temp.bank('133', -300);
update public.transactions set early_payment_on = current_date - 90 where id = pg_temp.id('133');
update public.transaction_lines set excluded_from_budget = true where id = pg_temp.line('133');
set local role authenticated;
select is(pg_temp.repay('133', '122', 300), 'ok', 'used as a repayment');
select is(
  pg_temp.outcome(public.cancel_repayment(pg_temp.line('133'), pg_temp.ver(pg_temp.line('133')))),
  'ok', 'and undone'
);
select is(
  (select l.excluded_from_budget from public.transaction_lines l where l.id = pg_temp.line('133')),
  true, 'still out of the budget'
);
select throws_ok(
  $$update public.debts set contact_id = pg_temp.id('604')$$, '42501', null,
  'the person changes only with set_debt_contact'
);

-- Another person, and errors that write nothing
select is(pg_temp.owe('125', 2000, '604'), 'ok', 'Luca pays 20');
select is(
  pg_temp.settle('906', pg_temp.items(pg_temp.advance('123') || '=2000'), pg_temp.items((pg_temp.debt('125')).id || '=2000')),
  'error:contact_mismatch', 'not what Marta owes against what Luca paid'
);
select is(
  pg_temp.settle('906', pg_temp.items(pg_temp.advance('123') || '=3000'), pg_temp.items((pg_temp.debt('121')).id || '=3000')),
  'error:refund_exceeds_residual', 'not over the advance'
);
select throws_ok(
  $$select pg_temp.settle('906', '[]', '[]')$$, 'P0001', 'invalid_settlement', 'something to close'
);
select is(pg_temp.left_of(array['121', '122'], array['123']), '7000 1000 2000', 'nothing written');

-- The matches of the bank leave a debt alone: Anna gives 70 back the same
-- days, and it is not that expense
reset role;
select pg_temp.bank('126', -7000, 10);
select lives_ok(
  $$select public.apply_manual_matches(pg_temp.id('a1'), current_date - 30)$$, 'the matches'
);
select is(pg_temp.show('126'), 'none -7000 a1:-7000', 'the movement is still to classify');
select is(
  (select t.deleted_at is null and t.merged_into_id is null from public.transactions t where t.id = pg_temp.id('121')),
  true, 'the debt is not merged'
);

-- A manual account deleted with a repayment on it
insert into public.accounts (id, household_id, owner_member_id, kind, display_name, currency) values
  (pg_temp.id('804'), pg_temp.id('f1'), pg_temp.id('a1'), 'manual', 'Conto a mano', 'EUR');
insert into public.transactions (
  id, household_id, account_id, source, paid_by_member_id, entered_by_member_id, movement_date, amount_cents, currency
) values (pg_temp.id('127'), pg_temp.id('f1'), pg_temp.id('804'), 'manual', pg_temp.id('a1'), pg_temp.id('a1'),
          current_date, -1000, 'EUR');
set local role authenticated;
select is(pg_temp.repay('127', '122', 1000), 'ok', 'given back from a manual account');
select is(
  pg_temp.outcome(public.delete_manual_account(pg_temp.id('804'),
    (select a.version from public.accounts a where a.id = pg_temp.id('804')))),
  'ok', 'the account is deleted'
);
select is(pg_temp.left_of(array['122']), '1000', 'and the debt is open again');

-- "Unisci doppioni": Marta is also Luca
select is(pg_temp.owe('128', 3000, '604'), 'ok', 'one more debt to Luca');
create temporary table before_merge as
  select count(*) filter (where d.contact_id = pg_temp.id('601')) as marta,
         count(*) filter (where d.contact_id = pg_temp.id('604')) as luca,
         (select count(*) from public.person_settlements) as settlements
  from public.debts d;
select throws_ok(
  $$select public.move_debts(pg_temp.id('601'), pg_temp.id('602'))$$, 'P0001', 'contact_not_valid',
  'not to a person of somebody else'
);
select lives_ok(
  $$select public.move_debts(pg_temp.id('601'), pg_temp.id('604'))$$, 'the debts to Marta go to Luca'
);
select is(
  (select array[count(*) filter (where d.contact_id = pg_temp.id('601')),
                count(*) filter (where d.contact_id = pg_temp.id('604'))] from public.debts d),
  (select array[0, b.marta + b.luca] from before_merge b), 'all of them, given back or not'
);
select is(
  (select count(*) from public.person_settlements p where p.contact_id = pg_temp.id('604')),
  (select b.settlements from before_merge b), 'and the settlements'
);
select is(pg_temp.left_of(array['122']), '1000', 'what is owed is the same');

-- What the cache of the app keeps: not the lines of a movement deleted
select is(
  (select count(*) from public.visible_line_ids(current_date - 60) v
   join public.transaction_lines l on l.id = v.id
   where l.transaction_id = pg_temp.id('122')),
  1::bigint, 'the line of a debt is there'
);
select is_empty(
  $$select v.id from public.visible_line_ids(current_date - 60) v where v.id = pg_temp.line('127')$$,
  'the one of a movement deleted is not'
);
select set_eq(
  $$select v.id from public.visible_line_ids(current_date - 60) v$$,
  $$select l.id from public.transaction_lines l
    join public.transactions t on t.id = l.transaction_id
    where l.movement_date >= current_date - 60 and l.deleted_at is null and t.deleted_at is null
    union
    select l.id from public.transaction_lines l
    where l.movement_date >= current_date - 60 and l.deleted_at is null
      and l.paid_by_member_id <> pg_temp.id('a1')$$,
  'and every other line Anna sees'
);
select pg_temp.login(pg_temp.id('b'));
select is_empty(
  $$select v.id from public.visible_line_ids(current_date - 60) v
    where v.id not in (select l.id from public.transaction_lines l)$$,
  'Bruno gets only lines he sees'
);

-- Outside the household
select pg_temp.login(pg_temp.id('d'));
select is((select count(*) from public.debts), 0::bigint, 'Dario sees no debt');
select is(pg_temp.repay('201', '101', 100), 'error:not_found', 'nor touches one');
select is_empty($$select v.id from public.visible_line_ids(current_date - 60) v$$, 'and no line');

select * from finish();
rollback;
