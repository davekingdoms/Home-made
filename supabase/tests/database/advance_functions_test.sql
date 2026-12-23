-- Advances and refunds by hand: save_advance, clear_advance, link_refund,
-- cancel_refund, save_cash_refund, write_off_advance, and the functions that
-- changed with them. Invented users: Anna (a1), Bruno (b1) and Carla (c1) in
-- "Casa di prova"; Dario (d1) alone. Invented amounts.
begin;

create extension if not exists pgtap with schema extensions;

select plan(130);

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

-- Ids: pg_temp.id('a1') is 00000000-0000-4000-8000-0000000000a1.
create function pg_temp.id(short text)
returns uuid
language sql
immutable
as $$ select ('00000000-0000-4000-8000-' || lpad(short, 12, '0'))::uuid $$;

create function pg_temp.line(transaction_id uuid)
returns uuid
language sql
security definer
as $$
  select l.id from public.transaction_lines l
  where l.transaction_id = line.transaction_id and l.position = 1
$$;

create function pg_temp.ver(line_id uuid)
returns int
language sql
security definer
as $$ select l.version from public.transaction_lines l where l.id = ver.line_id $$;

create function pg_temp.advance_of(line_id uuid)
returns public.advances
language sql
security definer
as $$ select a from public.advances a where a.line_id = advance_of.line_id $$;

create function pg_temp.category(key text)
returns uuid
language sql
immutable
as $$ select pg_temp.id(case category.key when 'expense' then '501' else '502' end) $$;

-- "status" or "status:error".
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

create function pg_temp.save(
  line_id uuid, cents bigint, new_line text default null, shares jsonb default '{"mode": "payer_only"}',
  contact text default '601', category uuid default null, version int default null
)
returns text
language sql
as $$
  select pg_temp.outcome(public.save_advance(jsonb_build_object(
    'line_id', line_id, 'version', coalesce(version, pg_temp.ver(line_id)),
    'contact_id', pg_temp.id(contact), 'expected_cents', cents,
    'advance_line_id', case when new_line is not null then pg_temp.id(new_line) end,
    'category_id', category, 'shares', shares, 'tag_ids', '[]'::jsonb
  )))
$$;

create function pg_temp.link(
  line_id uuid, advance_id uuid, cents bigint, new_line text default null, rest jsonb default null
)
returns text
language sql
as $$
  select pg_temp.outcome(public.link_refund(
    line_id, pg_temp.ver(line_id), advance_id, cents,
    case when new_line is not null then pg_temp.id(new_line) end, rest
  ))
$$;

-- Kind, amount and shares of a line: "advance -4000 a1:-2000 b1:-2000".
create function pg_temp.show(line_id uuid)
returns text
language sql
security definer
as $$
  select concat_ws(' ', coalesce(l.kind, 'none'), l.amount_cents, (
    select string_agg(right(s.member_id::text, 2) || ':' || s.amount_cents, ' ' order by s.member_id)
    from public.line_shares s where s.line_id = l.id
  ))
  from public.transaction_lines l where l.id = show.line_id
$$;

create function pg_temp.net()
returns text
language sql
as $$
  select string_agg(right(b.member_id::text, 2) || ':' || b.net_cents, ' ' order by b.member_id)
  from public.member_balances() b
$$;

insert into auth.users (id, aud, role)
select pg_temp.id(u), 'authenticated', 'authenticated' from unnest(array['a', 'b', 'c', 'd']) as u;
insert into public.profiles (id, display_name) values
  (pg_temp.id('a'), 'Anna'), (pg_temp.id('b'), 'Bruno'), (pg_temp.id('c'), 'Carla'), (pg_temp.id('d'), 'Dario');
insert into public.households (id, name, start_date) values
  (pg_temp.id('f1'), 'Casa di prova', current_date - 60),
  (pg_temp.id('f2'), 'Casa di Dario', current_date - 60);
insert into public.members (id, household_id, user_id, start_date) values
  (pg_temp.id('a1'), pg_temp.id('f1'), pg_temp.id('a'), current_date - 60);
insert into public.members (id, household_id, user_id, start_date) values
  (pg_temp.id('b1'), pg_temp.id('f1'), pg_temp.id('b'), current_date - 60);
insert into public.members (id, household_id, user_id, start_date) values
  (pg_temp.id('c1'), pg_temp.id('f1'), pg_temp.id('c'), current_date - 60);
insert into public.members (id, household_id, user_id, start_date) values
  (pg_temp.id('d1'), pg_temp.id('f2'), pg_temp.id('d'), current_date - 60);

insert into public.categories (id, household_id, parent_id, name, kind, scope, owner_member_id) values
  (pg_temp.id('501'), pg_temp.id('f1'), null, 'Spesa di prova', 'expense', 'shared', null),
  (pg_temp.id('502'), pg_temp.id('f1'), null, 'Entrata di prova', 'income', 'shared', null);

-- The movements, on the cash accounts unless said otherwise.
create function pg_temp.movement(id text, member text, cents bigint, days int default 5, currency text default 'EUR')
returns void
language sql
security definer
as $$
  insert into public.transactions (
    id, household_id, account_id, source, paid_by_member_id, entered_by_member_id,
    movement_date, amount_cents, currency, counterparty
  )
  select pg_temp.id(movement.id), m.household_id, a.id, 'manual', m.id, m.id,
         current_date - days, cents, movement.currency, 'Negozio di prova'
  from public.members m
  join public.accounts a on a.owner_member_id = m.id and a.kind = 'cash'
  where m.id = pg_temp.id(member)
$$;

select pg_temp.movement('101', 'a1', -12000);
select pg_temp.movement('102', 'a1', 5000);
select pg_temp.movement('103', 'a1', 10000);
select pg_temp.movement('104', 'a1', -3000);
select pg_temp.movement('105', 'b1', 2000);
select pg_temp.movement('106', 'a1', -4000);
select pg_temp.movement('107', 'a1', 1500);
select pg_temp.movement('108', 'c1', 1000);
select pg_temp.movement('109', 'a1', -2000, 5, 'USD');
select pg_temp.movement('110', 'a1', -2500);
select pg_temp.movement('111', 'd1', -2500);

insert into public.contacts (id, household_id, owner_member_id, name) values
  (pg_temp.id('601'), pg_temp.id('f1'), pg_temp.id('a1'), 'Marta di prova'),
  (pg_temp.id('602'), pg_temp.id('f1'), pg_temp.id('b1'), 'Marta per Bruno'),
  (pg_temp.id('603'), pg_temp.id('f1'), pg_temp.id('a1'), 'Archiviata');
update public.contacts set archived_at = now() where id = pg_temp.id('603');
set constraints all immediate;
set constraints all deferred;

-- Permissions
select is_empty(
  $$select f from unnest(array[
      'save_advance(jsonb)', 'clear_advance(uuid, int)',
      'link_refund(uuid, int, uuid, bigint, uuid, jsonb)', 'cancel_refund(uuid, int)',
      'save_cash_refund(uuid, uuid, bigint, date)', 'write_off_advance(uuid, int, uuid, uuid)',
      'advance_residual(uuid)'
    ]) as f
    where not has_function_privilege('authenticated', 'public.' || f, 'execute')
      or has_function_privilege('anon', 'public.' || f, 'execute')
      or (select p.prosecdef from pg_proc p where p.oid = ('public.' || f)::regprocedure)$$,
  'the app executes the functions, anon does not, none is security definer'
);

set local role authenticated;
select pg_temp.login(pg_temp.id('a'));

-- save_advance: errors, nothing written
select throws_ok(
  $$select public.save_advance('{"line_id": "x"}')$$, 'P0001', 'invalid_advance', 'a wrong shape'
);
select is(pg_temp.save(pg_temp.line(pg_temp.id('102')), 5000), 'error:kind_not_allowed', 'not an inflow');
select is(pg_temp.save(pg_temp.line(pg_temp.id('109')), 2000), 'error:currency_not_supported', 'only EUR');
select is(pg_temp.save(pg_temp.line(pg_temp.id('101')), 13000), 'error:invalid_amount', 'not over the line');
select is(pg_temp.save(pg_temp.line(pg_temp.id('101')), 8000), 'error:invalid_amount', 'a part needs the new line');
select is(
  pg_temp.save(pg_temp.line(pg_temp.id('101')), 12000, null, '{"mode": "payer_only"}', '602'),
  'error:contact_not_valid', 'not a person of the address book of Bruno'
);
select is(
  pg_temp.save(pg_temp.line(pg_temp.id('101')), 12000, null, '{"mode": "payer_only"}', '603'),
  'error:contact_not_valid', 'nor an archived one'
);
select is(
  pg_temp.save(pg_temp.line(pg_temp.id('101')), 12000, null, '{"mode": "payer_only"}', '601',
               pg_temp.category('income')),
  'error:category_kind_mismatch', 'the category is of expenses'
);
select is(
  pg_temp.save(pg_temp.line(pg_temp.id('101')), 12000, null, '{"mode": "payer_only"}', '601', null, 99),
  'conflict', 'another version'
);
select is(pg_temp.save(pg_temp.line(pg_temp.id('111')), 2500), 'error:not_found', 'nor a line of Dario');
select is(pg_temp.show(pg_temp.line(pg_temp.id('101'))), 'none -12000 a1:-12000', 'nothing written');

-- save_advance: a part, shared with Bruno
select is(
  pg_temp.save(pg_temp.line(pg_temp.id('101')), 8000, '201', pg_temp.weights('a1', 'b1')),
  'ok', 'a part of the line is an advance shared with Bruno'
);
select is(pg_temp.show(pg_temp.id('201')), 'advance -8000 a1:-4000 b1:-4000', 'the new line is the advance');
select is(pg_temp.show(pg_temp.line(pg_temp.id('101'))), 'none -4000 a1:-4000', 'the rest stays as it was');
select is(
  pg_temp.save(pg_temp.line(pg_temp.id('101')), 8000, '201', pg_temp.weights('a1', 'b1'), '601', null, 1),
  'unchanged', 'the same split sent twice'
);
select is(pg_temp.net(), 'a1:4000 b1:-4000 c1:0', 'Bruno owes his half until the refund');
select is(
  (public.classify_lines(jsonb_build_array(jsonb_build_object(
    'line_id', pg_temp.id('201'), 'version', pg_temp.ver(pg_temp.id('201')), 'kind', 'expense',
    'category_id', pg_temp.category('expense'), 'shares', '{"mode": "payer_only"}'::jsonb,
    'tag_ids', '[]'::jsonb, 'deductible_730', null, 'excluded_from_budget', false
  ))) -> 0) ->> 'error',
  'line_linked', 'an open advance is not classified'
);

-- Changes before the first refund
select is(
  pg_temp.save(pg_temp.id('201'), 8000, null, pg_temp.weights('a1', 'b1', 'c1'), '601', pg_temp.category('expense')),
  'ok', 'category and shares change'
);
select is(
  pg_temp.save(pg_temp.id('201'), 8000, null, pg_temp.weights('a1', 'b1', 'c1'), '601', pg_temp.category('expense')),
  'unchanged', 'the same again'
);
select is(
  pg_temp.save(pg_temp.id('201'), 7000, '209', pg_temp.weights('a1', 'b1')),
  'error:invalid_amount', 'the amount of an advance does not change'
);
select is(pg_temp.save(pg_temp.id('201'), 8000, null, pg_temp.weights('a1', 'b1')), 'ok', 'back to two');

-- Bruno, only involved
select pg_temp.login(pg_temp.id('b'));
select is(
  pg_temp.save(pg_temp.id('201'), 8000, null, pg_temp.weights('a1', 'b1'), '602'),
  'ok', 'who is involved puts a person of his own address book'
);
select is((select contact_name from public.advances), 'Marta per Bruno', 'with the name copied');
select is(public.advance_residual((pg_temp.advance_of(pg_temp.id('201'))).id), 8000::bigint, 'he sees what is left');
select pg_temp.login(pg_temp.id('c'));
select is_empty('select 1 from public.advances', 'Carla, not involved, does not see it');
select is(public.advance_residual((pg_temp.advance_of(pg_temp.id('201'))).id), null::bigint, 'nor what is left');
select is(
  pg_temp.link(pg_temp.line(pg_temp.id('108')), (pg_temp.advance_of(pg_temp.id('201'))).id, 1000),
  'error:advance_not_found', 'nor links a refund to it'
);

-- Refunds: Bruno receives 20,00, Anna 50,00 and 100,00 for the last 10,00
select pg_temp.login(pg_temp.id('b'));
select is(
  pg_temp.link(pg_temp.line(pg_temp.id('102')), (pg_temp.advance_of(pg_temp.id('201'))).id, 5000),
  'error:not_found', 'Bruno does not link a movement of Anna'
);
select is(
  pg_temp.link(pg_temp.line(pg_temp.id('105')), (pg_temp.advance_of(pg_temp.id('201'))).id, 2000),
  'ok', 'a creditor who did not pay links the refund he received'
);
select is(pg_temp.show(pg_temp.line(pg_temp.id('105'))), 'refund 2000 a1:1000 b1:1000', 'with the shares of the advance');
select is(pg_temp.net(), 'a1:5000 b1:-5000 c1:0', 'he holds also the part of Anna');

select pg_temp.login(pg_temp.id('a'));
select is(
  pg_temp.link(pg_temp.line(pg_temp.id('102')), (pg_temp.advance_of(pg_temp.id('201'))).id, 5000),
  'ok', 'a second refund of the same advance'
);
select is(
  (public.link_refund(pg_temp.line(pg_temp.id('102')), 1, (pg_temp.advance_of(pg_temp.id('201'))).id, 5000)) ->> 'status',
  'unchanged', 'sent twice'
);
select is(
  pg_temp.save(pg_temp.id('201'), 8000, null, pg_temp.weights('a1'), '602'),
  'error:advance_has_refunds', 'after a refund the shares do not change'
);
select is(
  pg_temp.save(pg_temp.id('201'), 8000, null, pg_temp.weights('a1', 'b1'), '601'),
  'ok', 'the person does'
);
select is(
  pg_temp.outcome(public.clear_advance(pg_temp.id('201'), pg_temp.ver(pg_temp.id('201')))),
  'error:advance_has_refunds', 'nor is it removed'
);
select is(
  pg_temp.link(pg_temp.line(pg_temp.id('103')), (pg_temp.advance_of(pg_temp.id('201'))).id, 10000),
  'error:refund_exceeds_residual', 'a refund is not over what is left'
);
select is(
  pg_temp.link(pg_temp.line(pg_temp.id('103')), (pg_temp.advance_of(pg_temp.id('201'))).id, 1000),
  'error:invalid_amount', 'a part needs the new line'
);
select is(
  pg_temp.link(pg_temp.line(pg_temp.id('103')), (pg_temp.advance_of(pg_temp.id('201'))).id, 1000, '203',
    jsonb_build_object('category_id', pg_temp.category('expense'), 'shares', '{"mode": "payer_only"}'::jsonb)),
  'error:category_kind_mismatch', 'the rest is an income: a wrong category stops everything'
);
select is(pg_temp.show(pg_temp.line(pg_temp.id('103'))), 'none 10000 a1:10000', 'nothing split');
select is(
  (public.link_refund(pg_temp.line(pg_temp.id('103')), pg_temp.ver(pg_temp.line(pg_temp.id('103'))),
    (pg_temp.advance_of(pg_temp.id('201'))).id, 5000, pg_temp.id('203')) ->> 'version')::int,
  pg_temp.ver(pg_temp.line(pg_temp.id('103'))), 'an error returns the version of the line asked'
);
select throws_ok(
  $$select public.set_line_shares(pg_temp.id('201'), '[{"member_id": "00000000-0000-4000-8000-0000000000a1", "weight": 1}]')$$,
  'P0001', 'line_linked', 'the shares of an advance with refunds do not change directly'
);
select throws_ok(
  $$select public.set_line_shares(pg_temp.line(pg_temp.id('102')), '[{"member_id": "00000000-0000-4000-8000-0000000000a1", "weight": 1}]')$$,
  'P0001', 'line_linked', 'nor those of a refund'
);
select is(
  pg_temp.link(pg_temp.line(pg_temp.id('103')), (pg_temp.advance_of(pg_temp.id('201'))).id, 1000, '203',
    jsonb_build_object('category_id', pg_temp.category('income'), 'shares', '{"mode": "payer_only"}'::jsonb)),
  'ok', 'what is left as refund, the rest as income'
);
select is(pg_temp.show(pg_temp.id('203')), 'refund 1000 a1:500 b1:500', 'the refund');
select is(pg_temp.show(pg_temp.line(pg_temp.id('103'))), 'income 9000 a1:9000', 'the income');
select is(pg_temp.net(), 'a1:2000 b1:-2000 c1:0', 'Anna paid 80 and holds 60: Bruno holds 20 and owes 20 to her');
select is(
  pg_temp.link(pg_temp.line(pg_temp.id('107')), (pg_temp.advance_of(pg_temp.id('201'))).id, 1500),
  'error:advance_not_open', 'a closed advance takes no refund'
);
select is(
  pg_temp.link(pg_temp.id('203'), (pg_temp.advance_of(pg_temp.id('201'))).id, 500, '208'),
  'error:line_linked', 'a refund is of one advance only'
);

-- cancel_refund
select pg_temp.login(pg_temp.id('b'));
select is(
  pg_temp.outcome(public.cancel_refund(pg_temp.id('203'), pg_temp.ver(pg_temp.id('203')))),
  'error:not_found', 'Bruno does not undo a refund received by Anna'
);
delete from public.advance_repayments where line_id = pg_temp.id('203');
select is(
  public.advance_residual((pg_temp.advance_of(pg_temp.id('201'))).id), 0::bigint, 'not even with a direct delete'
);
select throws_ok(
  $$update public.advances set contact_id = pg_temp.id('603') where line_id = pg_temp.id('201')$$,
  'P0001', 'contact_not_valid', 'nor uses a person of the address book of Anna'
);
select pg_temp.login(pg_temp.id('a'));
select is(
  pg_temp.outcome(public.cancel_refund(pg_temp.id('203'), 99)), 'conflict', 'another version'
);
select is(
  pg_temp.outcome(public.cancel_refund(pg_temp.id('203'), pg_temp.ver(pg_temp.id('203')))),
  'ok', 'Anna does'
);
select is(pg_temp.show(pg_temp.id('203')), 'none 1000 a1:1000', 'the line is as just arrived');
select is(public.advance_residual((pg_temp.advance_of(pg_temp.id('201'))).id), 1000::bigint, 'the advance is open again');
select is(
  pg_temp.outcome(public.cancel_refund(pg_temp.id('203'), 1)), 'unchanged', 'undone twice'
);

-- save_cash_refund
select is(
  pg_temp.outcome(public.save_cash_refund(pg_temp.id('301'), (pg_temp.advance_of(pg_temp.id('201'))).id, 1100, current_date)),
  'error:refund_exceeds_residual', 'in cash neither over what is left'
);
select is_empty(
  $$select 1 from public.transactions where id = pg_temp.id('301')$$, 'and no movement is left behind'
);
select is(
  pg_temp.outcome(public.save_cash_refund(pg_temp.id('301'), (pg_temp.advance_of(pg_temp.id('201'))).id, 400, current_date - 90)),
  'error:movement_before_start_date', 'not before the start date'
);
select is(
  pg_temp.outcome(public.save_cash_refund(pg_temp.id('301'), (pg_temp.advance_of(pg_temp.id('201'))).id, 400, current_date + 5)),
  'error:movement_in_future', 'nor in the future'
);
select is(
  pg_temp.outcome(public.save_cash_refund(pg_temp.id('301'), (pg_temp.advance_of(pg_temp.id('201'))).id, 400, current_date)),
  'ok', 'a partial refund in cash'
);
select is(
  pg_temp.outcome(public.save_cash_refund(pg_temp.id('301'), (pg_temp.advance_of(pg_temp.id('201'))).id, 400, current_date)),
  'unchanged', 'sent twice'
);
select is(
  pg_temp.outcome(public.save_cash_refund(pg_temp.id('110'), (pg_temp.advance_of(pg_temp.id('201'))).id, 400, current_date)),
  'error:invalid_movement_id', 'not with the id of another movement'
);
select results_eq(
  $$select t.counterparty, t.amount_cents, a.kind
    from public.transactions t join public.accounts a on a.id = t.account_id
    where t.id = pg_temp.id('301')$$,
  $$values ('Marta di prova'::text, 400::bigint, 'cash'::text)$$,
  'on her cash, with the name of the person'
);
select is(pg_temp.show(pg_temp.line(pg_temp.id('301'))), 'refund 400 a1:200 b1:200', 'a refund');
select is(
  pg_temp.outcome(public.delete_manual_movement(pg_temp.id('301'),
    (select version from public.transactions where id = pg_temp.id('301')))),
  'ok', 'she deletes it from E1'
);
select is(public.advance_residual((pg_temp.advance_of(pg_temp.id('201'))).id), 1000::bigint, 'and the advance is open again');

-- write_off_advance with refunds: the line is split
select pg_temp.login(pg_temp.id('b'));
select is(
  pg_temp.outcome(public.write_off_advance((pg_temp.advance_of(pg_temp.id('201'))).id,
    (pg_temp.advance_of(pg_temp.id('201'))).version, pg_temp.category('expense'), pg_temp.id('202'))),
  'error:split_not_allowed', 'after a refund only who paid makes the rest an expense'
);
select pg_temp.login(pg_temp.id('a'));
select is(
  pg_temp.outcome(public.write_off_advance((pg_temp.advance_of(pg_temp.id('201'))).id, 1,
    pg_temp.category('expense'), pg_temp.id('202'))),
  'conflict', 'a refund arrived meanwhile is a conflict'
);
select is(
  pg_temp.outcome(public.write_off_advance((pg_temp.advance_of(pg_temp.id('201'))).id,
    (pg_temp.advance_of(pg_temp.id('201'))).version, null, pg_temp.id('202'))),
  'error:category_required', 'the expense has a category'
);
select is(pg_temp.show(pg_temp.id('201')), 'advance -8000 a1:-4000 b1:-4000', 'nothing split');
select is(
  pg_temp.outcome(public.write_off_advance((pg_temp.advance_of(pg_temp.id('201'))).id,
    (pg_temp.advance_of(pg_temp.id('201'))).version, pg_temp.category('expense'), pg_temp.id('202'))),
  'ok', 'what is left becomes an expense'
);
select is(pg_temp.show(pg_temp.id('201')), 'advance -7000 a1:-3500 b1:-3500', 'the advance is what came back');
select is(pg_temp.show(pg_temp.id('202')), 'expense -1000 a1:-500 b1:-500', 'the rest is an expense');
select is(
  pg_temp.outcome(public.write_off_advance((pg_temp.advance_of(pg_temp.id('201'))).id, 1,
    pg_temp.category('expense'), pg_temp.id('202'))),
  'unchanged', 'sent twice'
);
select is(
  pg_temp.save(pg_temp.id('202'), 1000, null, pg_temp.weights('a1', 'b1')),
  'ok', 'the expense can be an advance again'
);

-- write_off_advance without refunds, and back
select is(pg_temp.save(pg_temp.line(pg_temp.id('104')), 3000), 'ok', 'a whole line');
select is(
  pg_temp.outcome(public.write_off_advance((pg_temp.advance_of(pg_temp.line(pg_temp.id('104')))).id,
    (pg_temp.advance_of(pg_temp.line(pg_temp.id('104')))).version, pg_temp.category('expense'))),
  'ok', 'never given back'
);
select is(pg_temp.show(pg_temp.line(pg_temp.id('104'))), 'expense -3000 a1:-3000', 'a normal expense');
select isnt((pg_temp.advance_of(pg_temp.line(pg_temp.id('104')))).written_off_at, null, 'the advance stays, closed');
select is(
  pg_temp.link(pg_temp.line(pg_temp.id('107')), (pg_temp.advance_of(pg_temp.line(pg_temp.id('104')))).id, 1500),
  'error:advance_not_open', 'and takes no refund'
);
select ok(not public.is_line_linked(pg_temp.line(pg_temp.id('104'))), 'the line is free');
select is(pg_temp.save(pg_temp.line(pg_temp.id('104')), 3000), 'ok', 'it is an advance again');
select is((pg_temp.advance_of(pg_temp.line(pg_temp.id('104')))).written_off_at, null, 'open');

-- clear_advance
select is(
  pg_temp.outcome(public.clear_advance(pg_temp.line(pg_temp.id('104')), pg_temp.ver(pg_temp.line(pg_temp.id('104'))))),
  'ok', '"Non rimborsabile"'
);
select is(pg_temp.show(pg_temp.line(pg_temp.id('104'))), 'none -3000 a1:-3000', 'without a category it is to be classified');
select is(
  pg_temp.outcome(public.clear_advance(pg_temp.line(pg_temp.id('104')), 1)), 'unchanged', 'removed twice'
);
select is(
  pg_temp.save(pg_temp.line(pg_temp.id('106')), 4000, null, pg_temp.weights('b1'), '601', pg_temp.category('expense')),
  'ok', 'paid by Anna, only for Bruno'
);
select is(
  pg_temp.link(pg_temp.line(pg_temp.id('107')), (pg_temp.advance_of(pg_temp.line(pg_temp.id('106')))).id, 1500),
  'ok', 'who paid without a share links a refund too'
);
select is(pg_temp.show(pg_temp.line(pg_temp.id('107'))), 'refund 1500 b1:1500', 'it is all of Bruno');
select is(
  pg_temp.outcome(public.cancel_refund(pg_temp.line(pg_temp.id('107')), pg_temp.ver(pg_temp.line(pg_temp.id('107'))))),
  'ok', 'and undoes it'
);
select is(
  pg_temp.outcome(public.clear_advance(pg_temp.line(pg_temp.id('106')), pg_temp.ver(pg_temp.line(pg_temp.id('106'))))),
  'ok', 'without refunds again, it is removed'
);
select is(pg_temp.show(pg_temp.line(pg_temp.id('106'))), 'expense -4000 b1:-4000', 'with its category it is an expense');

-- classify_lines: a refund without advance ("Spesa prima dell'inizio")
create function pg_temp.classify_refund(line_id uuid, category uuid default null)
returns text
language sql
as $$
  select pg_temp.outcome(public.classify_lines(jsonb_build_array(jsonb_build_object(
    'line_id', line_id, 'version', pg_temp.ver(line_id), 'kind', 'refund',
    'category_id', category, 'shares', '{"mode": "payer_only"}'::jsonb,
    'tag_ids', '[]'::jsonb, 'deductible_730', null, 'excluded_from_budget', false
  ))) -> 0)
$$;
select is(pg_temp.classify_refund(pg_temp.line(pg_temp.id('110'))), 'error:kind_not_allowed', 'not an outflow');
select is(
  pg_temp.classify_refund(pg_temp.line(pg_temp.id('107')), pg_temp.category('income')),
  'error:category_kind_mismatch', 'without category'
);
select is(pg_temp.classify_refund(pg_temp.line(pg_temp.id('107'))), 'ok', 'an inflow');
select is(pg_temp.classify_refund(pg_temp.line(pg_temp.id('107'))), 'unchanged', 'twice');
select results_eq(
  $$select kind, excluded_from_budget from public.transaction_lines where id = pg_temp.line(pg_temp.id('107'))$$,
  $$values ('refund'::text, true)$$, 'out of the budget'
);

-- Writes that go around the functions
select is(pg_temp.save(pg_temp.line(pg_temp.id('110')), 2500), 'ok', 'an advance of 25,00');
select throws_ok(
  $$update public.transaction_lines set kind = 'expense' where id = pg_temp.line(pg_temp.id('110'));
    set constraints all immediate$$,
  'P0001', 'invalid_advance', 'the line of an open advance keeps its kind'
);
select throws_ok(
  $$insert into public.advance_repayments (advance_id, line_id, amount_cents)
    values ((pg_temp.advance_of(pg_temp.line(pg_temp.id('110')))).id, pg_temp.line(pg_temp.id('107')), 700);
    set constraints all immediate$$,
  'P0001', 'invalid_refund', 'a refund is the whole line'
);
select throws_ok(
  $$insert into public.advance_repayments (advance_id, line_id, amount_cents)
    values ((pg_temp.advance_of(pg_temp.line(pg_temp.id('110')))).id, pg_temp.line(pg_temp.id('102')), 5000)$$,
  '23505', null, 'a line refunds one advance only'
);

-- Bruno, only involved, leaves himself out
select is(
  pg_temp.save(pg_temp.line(pg_temp.id('106')), 4000, null, pg_temp.weights('a1', 'b1')), 'ok', 'shared with Bruno'
);
select pg_temp.login(pg_temp.id('b'));
select is(
  pg_temp.save(pg_temp.line(pg_temp.id('106')), 4000, null, pg_temp.weights('a1'), '602'),
  'ok', 'he changes the person and leaves himself out'
);
select is(
  (pg_temp.advance_of(pg_temp.line(pg_temp.id('106')))).contact_name || ' ' || pg_temp.show(pg_temp.line(pg_temp.id('106'))),
  'Marta per Bruno advance -4000 a1:-4000', 'both are saved'
);

-- Cents: 40,00 among three, back in four times. The difference from the
-- balances before is always zero when all is back.
reset role;
select pg_temp.movement('130', 'a1', -4000);
set constraints all immediate;
set constraints all deferred;
create temporary table before_cents on commit drop as select '' as net;
grant all on before_cents to authenticated;
create function pg_temp.cash_back(movement text, cents bigint)
returns text
language sql
as $$
  select pg_temp.outcome(public.save_cash_refund(pg_temp.id(movement),
    (pg_temp.advance_of(pg_temp.line(pg_temp.id('130')))).id, cents, current_date))
$$;
create function pg_temp.undo(movement text)
returns text
language sql
as $$
  select pg_temp.outcome(public.delete_manual_movement(t.id, t.version))
  from public.transactions t where t.id = pg_temp.id(movement)
$$;
-- The shares of the refunds of the advance, added up for each member.
create function pg_temp.refunded()
returns text
language sql
security definer
as $$
  select string_agg(right(x.member_id::text, 2) || ':' || x.cents, ' ' order by x.member_id)
  from (
    select s.member_id, sum(s.amount_cents) as cents
    from public.advance_repayments r
    join public.line_shares s on s.line_id = r.line_id
    where r.advance_id = (pg_temp.advance_of(pg_temp.line(pg_temp.id('130')))).id
    group by s.member_id
  ) x
$$;
set local role authenticated;
select pg_temp.login(pg_temp.id('a'));
update before_cents set net = pg_temp.net();
select is(
  pg_temp.save(pg_temp.line(pg_temp.id('130')), 4000, null, pg_temp.weights('a1', 'b1', 'c1')), 'ok', '40,00 among three'
);
select is(
  pg_temp.show(pg_temp.line(pg_temp.id('130'))), 'advance -4000 a1:-1334 b1:-1333 c1:-1333', 'one pays a cent more'
);
select is(
  array[pg_temp.cash_back('131', 1000), pg_temp.cash_back('132', 1000), pg_temp.cash_back('133', 1000)],
  array['ok', 'ok', 'ok'], 'three refunds of 10,00'
);
select is(pg_temp.undo('132'), 'ok', 'the second undone');
select is(pg_temp.refunded(), 'a1:667 b1:667 c1:666', 'the others add up to the shares of 20,00');
select is(
  array[pg_temp.cash_back('134', 1000), pg_temp.cash_back('135', 1000)], array['ok', 'ok'], 'and the last two'
);
select is(pg_temp.refunded(), 'a1:1334 b1:1333 c1:1333', 'all back: the same cents as the advance');
select is(pg_temp.net(), (select net from before_cents), 'and no cent stays in the balances');
select is(pg_temp.undo('135'), 'ok', 'one undone again');
select is(
  pg_temp.outcome(public.write_off_advance((pg_temp.advance_of(pg_temp.line(pg_temp.id('130')))).id,
    (pg_temp.advance_of(pg_temp.line(pg_temp.id('130')))).version, pg_temp.category('expense'), pg_temp.id('205'))),
  'ok', 'the rest becomes an expense'
);
select is(
  pg_temp.refunded() || ' ' || pg_temp.show(pg_temp.line(pg_temp.id('130'))),
  'a1:1000 b1:1000 c1:1000 advance -3000 a1:-1000 b1:-1000 c1:-1000', 'the closed part cancels out too'
);

-- Dario, of another household
select pg_temp.login(pg_temp.id('d'));
select is(
  pg_temp.outcome(public.write_off_advance((pg_temp.advance_of(pg_temp.id('202'))).id, 1, pg_temp.category('expense'))),
  'error:not_found', 'Dario does not touch the advances of another household'
);
select is(
  pg_temp.outcome(public.save_cash_refund(pg_temp.id('302'), (pg_temp.advance_of(pg_temp.id('202'))).id, 100, current_date)),
  'error:advance_not_found', 'nor refunds them'
);

-- The merge with the imported movement: an expense entered by Bruno as paid
-- by Anna, marked as an advance by Anna, then refunded.
reset role;
insert into public.bank_connections (id, member_id, aspsp_name, aspsp_country, uses_global_app, status) values
  (pg_temp.id('701'), pg_temp.id('a1'), 'Banca di Prova', 'IT', true, 'active');
insert into public.accounts (id, household_id, owner_member_id, kind, connection_id, currency, display_name) values
  (pg_temp.id('702'), pg_temp.id('f1'), pg_temp.id('a1'), 'bank', pg_temp.id('701'), 'EUR', 'Conto di prova');
insert into public.transactions (
  id, household_id, account_id, source, paid_by_member_id, entered_by_member_id, movement_date, amount_cents, currency
) values
  (pg_temp.id('120'), pg_temp.id('f1'), null, 'manual', pg_temp.id('a1'), pg_temp.id('b1'), current_date - 4, -6100, 'EUR');
set constraints all immediate;
set constraints all deferred;
set local role authenticated;
select pg_temp.login(pg_temp.id('a'));
select is(
  pg_temp.save(pg_temp.line(pg_temp.id('120')), 6100, null, pg_temp.weights('a1', 'b1'), '601', pg_temp.category('expense')),
  'ok', 'an advance on a movement without account'
);
select is(
  pg_temp.outcome(public.save_cash_refund(pg_temp.id('303'), (pg_temp.advance_of(pg_temp.line(pg_temp.id('120')))).id, 100, current_date)),
  'ok', 'with a refund'
);
select is(
  pg_temp.outcome(public.delete_manual_movement(pg_temp.id('120'),
    (select version from public.transactions where id = pg_temp.id('120')))),
  'error:line_linked', 'a movement with an open advance is not deleted'
);
reset role;
insert into public.transactions (
  id, household_id, account_id, source, paid_by_member_id, movement_date, amount_cents, currency, counterparty
) values
  (pg_temp.id('121'), pg_temp.id('f1'), pg_temp.id('702'), 'bank', pg_temp.id('a1'), current_date - 3, -6100, 'EUR', 'NEGOZIO');
set constraints all immediate;
set constraints all deferred;
set local role service_role;
select is(
  public.apply_manual_matches(pg_temp.id('a1'), current_date - 30) ->> 'merged', '1',
  'the manual movement is merged into the imported one'
);
reset role;
select is(pg_temp.show(pg_temp.line(pg_temp.id('121'))), 'advance -6100 a1:-3050 b1:-3050', 'which is the advance now');
select is((pg_temp.advance_of(pg_temp.line(pg_temp.id('120')))).id, null, 'the manual one no longer');
set local role authenticated;
select pg_temp.login(pg_temp.id('a'));
select is(
  public.advance_residual((pg_temp.advance_of(pg_temp.line(pg_temp.id('121')))).id), 6000::bigint,
  'with its refund'
);
select is(
  pg_temp.outcome(public.separate_manual_movement(pg_temp.id('121'),
    (select version from public.transactions where id = pg_temp.id('121')))),
  'error:line_linked', 'they are not separated while the advance is open'
);

-- Bruno leaves: what is left of an advance shared with him is still closed.
reset role;
update public.members set left_at = now() where id = pg_temp.id('b1');
set local role authenticated;
select pg_temp.login(pg_temp.id('a'));
select is(
  pg_temp.outcome(public.write_off_advance((pg_temp.advance_of(pg_temp.line(pg_temp.id('121')))).id,
    (pg_temp.advance_of(pg_temp.line(pg_temp.id('121')))).version, pg_temp.category('expense'), pg_temp.id('204'))),
  'ok', 'the rest becomes an expense also with a former member'
);
select is(pg_temp.show(pg_temp.id('204')), 'expense -6000 a1:-3000 b1:-3000', 'with the same shares');

select * from finish();
rollback;
