-- Notifications of what the other members do and of the consents
-- (docs/spec/notifiche.md). Invented data: Anna (a), Bruno (b) and Carla (c)
-- in "Casa di prova"; "Banca Uno" of Anna.
begin;

create extension if not exists pgtap with schema extensions;

select plan(55);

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
values (pg_temp.id('f1'), 'Casa di prova', '2025-01-01');
insert into public.members (id, household_id, user_id, start_date) values
  (pg_temp.id('a1'), pg_temp.id('f1'), pg_temp.id('a'), '2025-01-01'),
  (pg_temp.id('b1'), pg_temp.id('f1'), pg_temp.id('b'), '2025-01-01');
insert into public.bank_connections (id, member_id, aspsp_name, aspsp_country, session_id, uses_global_app, status)
values (pg_temp.id('c1'), pg_temp.id('a1'), 'Banca Uno', 'IT', 'sessione-1', false, 'active');
insert into public.accounts (id, household_id, owner_member_id, kind, currency, display_name, connection_id, provider_account_id)
values (pg_temp.id('e1'), pg_temp.id('f1'), pg_temp.id('a1'), 'bank', 'EUR', 'Conto', pg_temp.id('c1'), 'conto-1');

-- An expense of Anna; its line has the id with an l instead.
create function pg_temp.expense(n int, cents bigint, payee text)
returns void
language sql
as $$
  insert into public.transactions (
    id, household_id, account_id, source, paid_by_member_id, movement_date, amount_cents,
    currency, counterparty, created_at
  )
  values (
    pg_temp.id('70' || n), pg_temp.id('f1'), pg_temp.id('e1'), 'bank', pg_temp.id('a1'),
    ('2025-02-0' || n)::date, cents, 'EUR', payee, now() - interval '1 day'
  )
$$;
create function pg_temp.line(n int)
returns uuid
language sql
as $$ select l.id from public.transaction_lines l where l.transaction_id = pg_temp.id('70' || n) $$;
-- The expense divided between the members named by their letters.
create function pg_temp.share(n int, members text, bruno int default 1)
returns void
language sql
as $$
  select public.set_line_shares(pg_temp.line(n), (
    select jsonb_agg(jsonb_build_object(
      'member_id', pg_temp.id(m || '1'), 'weight', case m when 'b' then bruno else 1 end
    ))
    from regexp_split_to_table(members, '') as m
  ))
$$;
-- The movement divided between Anna and Bruno.
create function pg_temp.share_of(transaction uuid)
returns void
language sql
as $$
  select public.set_line_shares(l.id, jsonb_build_array(
    jsonb_build_object('member_id', pg_temp.id('a1'), 'weight', 1),
    jsonb_build_object('member_id', pg_temp.id('b1'), 'weight', 1)
  ))
  from public.transaction_lines l
  where l.transaction_id = transaction and l.deleted_at is null
$$;
-- Two minutes later: what the job queues. Each check is as a call of its
-- own, so the changes of the one before are another transaction.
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

select ok(not has_table_privilege('authenticated', 'public.notification_changes', 'select'), 'the app does not read the changes');
select ok(not has_function_privilege('authenticated', 'public.notify_household_changes()', 'execute'), 'nor queues them');

-- Who joins
delete from public.notification_changes;
insert into public.members (id, household_id, user_id, start_date)
values (pg_temp.id('c1'), pg_temp.id('f1'), pg_temp.id('c'), '2025-03-01');
select results_eq(
  'select * from pg_temp.flush()',
  $$values ('Anna', 'member_joined', '{"actor": "Carla", "count": 1}'::jsonb),
           ('Bruno', 'member_joined', '{"actor": "Carla", "count": 1}'::jsonb)$$,
  'the others hear of who joins, and not of the shares that follow'
);

-- Shares
select pg_temp.expense(1, -4000, 'Bar Finto');
select pg_temp.expense(2, -3000, 'Forno Finto');
select pg_temp.expense(3, 900, 'Rimborso Finto');
select is_empty('select * from pg_temp.flush()', 'the movements of the bank tell nothing');

select pg_temp.login('Anna');
select pg_temp.share(1, 'ab');
select is(public.notify_household_changes(), 0, 'nothing before two minutes');
select results_eq(
  'select * from pg_temp.flush()',
  $$select 'Bruno', 'share_added', jsonb_build_object(
      'actor', 'Anna', 'count', 1, 'cents', 2000, 'payee', 'Bar Finto', 'transaction', pg_temp.id('701'))$$,
  'Bruno is added, with his share; Anna hears nothing'
);
select is_empty('select * from pg_temp.flush()', 'once');

select pg_temp.login('Anna');
select pg_temp.share(1, 'ab', 3);
select results_eq(
  'select kind, data ->> ''cents'' from pg_temp.flush()',
  $$values ('share_changed', '3000')$$,
  'his share changed'
);
select pg_temp.login('Anna');
select pg_temp.share(1, 'ab', 1);
select pg_temp.share(1, 'ab', 3);
select is_empty('select * from pg_temp.flush()', 'back as it was: nothing');

select pg_temp.login('Anna');
select pg_temp.share(1, 'ab', 1);
select pg_temp.login('Bruno');
select pg_temp.share(1, 'ab', 2);
select is_empty(
  $$select * from pg_temp.flush() where who = 'Bruno'$$, 'who changes it after knows how it is'
);

select pg_temp.login('Anna');
select pg_temp.share(1, 'a');
select results_eq(
  'select kind, data from pg_temp.flush()',
  $$values ('share_removed', '{"actor": "Anna", "count": 1, "date": "2025-02-01"}'::jsonb)$$,
  'removed: only the date'
);

select pg_temp.login('Anna');
select pg_temp.share(1, 'ab');
select pg_temp.share(2, 'ab');
select results_eq(
  'select kind, data from pg_temp.flush()',
  $$values ('share_added', '{"actor": "Anna", "count": 2}'::jsonb)$$,
  'more expenses, one notification'
);
select pg_temp.login('Anna');
select pg_temp.share(2, 'a');
select pg_temp.share(3, 'ab');
select results_eq(
  'select kind, data ->> ''income'', data ->> ''cents'' from pg_temp.flush()',
  $$values ('share_added', 'true', '450'), ('share_removed', null, null)$$,
  'an income says so'
);

-- The same share on another line, in one call
select pg_temp.expense(4, -4000, 'Altro Finto');
select pg_temp.login('Anna');
select pg_temp.share(1, 'a');
select pg_temp.share(4, 'ab');
select is_empty('select * from pg_temp.flush()', 'a share that only goes to another movement tells nothing');

select pg_temp.login('Anna');
update public.transaction_lines l set deleted_at = now() where l.id = pg_temp.line(4);
select results_eq('select kind from pg_temp.flush()', $$values ('share_removed')$$, 'removed with its line');
-- The lines add up again for the checks of the functions below.
update public.transaction_lines l set deleted_at = null where l.id = pg_temp.line(4);

select pg_temp.share(2, 'ab') from (select pg_temp.login('Anna')) x;
insert into public.user_settings (user_id, preferences) values (pg_temp.id('b'), '{"notifications.shared": "off"}')
on conflict (user_id) do update set preferences = excluded.preferences;
select is((select count(*)::int from pg_temp.flush()), 0, 'not when the group is off');
update public.user_settings set preferences = preferences - 'notifications.shared' where user_id = pg_temp.id('b');

-- Entered for another member
select pg_temp.login('Anna');
insert into public.transactions (
  id, household_id, source, paid_by_member_id, entered_by_member_id, movement_date, amount_cents, currency, counterparty
) values (
  pg_temp.id('801'), pg_temp.id('f1'), 'manual', pg_temp.id('b1'), pg_temp.id('a1'), '2025-02-09', -5890, 'EUR', 'Tende Finte'
);
select results_eq(
  'select * from pg_temp.flush()',
  $$select 'Bruno', 'expense_entered', jsonb_build_object(
      'actor', 'Anna', 'count', 1, 'cents', 5890, 'payee', 'Tende Finte', 'transaction', pg_temp.id('801'))$$,
  'an expense entered for Bruno, with the whole amount'
);

select pg_temp.login('Anna');
select pg_temp.share_of(pg_temp.id('801'));
select results_eq(
  'select data ->> ''cents'' from pg_temp.flush()', $$values ('5890')$$, 'also with a share of his, all in one'
);

-- One movement, more lines
select pg_temp.login('Anna');
select pg_temp.share(1, 'ab');
select is((select count(*)::int from pg_temp.flush()), 1, 'Bruno is in the expense');
select pg_temp.login('Anna');
select public.split_line(pg_temp.line(1), jsonb_build_array(jsonb_build_object('id', pg_temp.id('7011'), 'amount_cents', -1000)));
select is_empty('select * from pg_temp.flush()', 'split, with the same share in all: nothing');
select pg_temp.login('Anna');
select public.set_line_shares(pg_temp.id('7011'), jsonb_build_array(jsonb_build_object('member_id', pg_temp.id('a1'), 'weight', 1)));
select results_eq(
  'select kind, data ->> ''cents'' from pg_temp.flush()',
  $$values ('share_changed', '1500')$$, 'out of one part: his share in the movement changes'
);

-- A manual movement goes, and comes back
select pg_temp.login('Anna');
insert into public.transactions (
  id, household_id, source, paid_by_member_id, entered_by_member_id, movement_date, amount_cents, currency, counterparty, created_at
) values (
  pg_temp.id('802'), pg_temp.id('f1'), 'manual', pg_temp.id('a1'), pg_temp.id('a1'), '2025-02-10', -6200, 'EUR', 'Vivaio Finto', now() - interval '1 day'
);
select pg_temp.share_of(pg_temp.id('802'));
select is((select count(*)::int from pg_temp.flush()), 1, 'Bruno is in a manual expense');
select pg_temp.login('Anna');
select is(public.delete_manual_movement(pg_temp.id('802'), (select t.version from public.transactions t where t.id = pg_temp.id('802'))) ->> 'status', 'ok', 'deleted');
select results_eq(
  'select who, kind, data ->> ''date'' from pg_temp.flush()', $$values ('Bruno', 'share_removed', '2025-02-10')$$, 'he hears of it'
);
select pg_temp.login('Anna');
update public.transactions set deleted_at = null where id = pg_temp.id('802');
select results_eq('select kind from pg_temp.flush()', $$values ('share_added')$$, 'and when it is back');

-- Separated from its bank movement, as separate_manual_movement does: the
-- share goes back to the manual one
select pg_temp.expense(5, -6200, 'Vivaio Finto');
select pg_temp.login('Anna');
update public.transactions set deleted_at = now() where id = pg_temp.id('802');
select pg_temp.share(5, 'ab');
delete from public.notification_changes;
select pg_temp.share(5, 'a');
update public.transactions set deleted_at = null where id = pg_temp.id('802');
select is_empty('select * from pg_temp.flush()', 'separated: the same share, on the other movement');

-- Settlements
select pg_temp.login('Anna');
insert into public.settlements (id, household_id, payer_member_id, payee_member_id, amount_cents, currency, settled_on, origin, created_by_member_id) values
  (pg_temp.id('51'), pg_temp.id('f1'), pg_temp.id('a1'), pg_temp.id('b1'), 5000, 'EUR', '2025-02-03', 'manual', pg_temp.id('a1'));
select results_eq(
  'select * from pg_temp.flush()',
  $$values ('Bruno', 'settlement_paid', '{"actor": "Anna", "count": 1, "cents": 5000}'::jsonb)$$,
  'only the other member hears of a payment'
);
select pg_temp.login('Anna');
insert into public.settlements (id, household_id, payer_member_id, payee_member_id, amount_cents, currency, settled_on, origin, created_by_member_id) values
  (pg_temp.id('52'), pg_temp.id('f1'), pg_temp.id('b1'), pg_temp.id('a1'), 700, 'EUR', '2025-02-04', 'manual', pg_temp.id('a1'));
select results_eq('select kind from pg_temp.flush()', $$values ('settlement_received')$$, 'marked as received');
select pg_temp.login('Anna');
update public.settlements set amount_cents = 4500 where id = pg_temp.id('51');
select results_eq(
  'select kind, data from pg_temp.flush()',
  $$values ('settlement_changed', '{"actor": "Anna", "count": 1, "cents": 4500, "date": "2025-02-03"}'::jsonb)$$,
  'changed'
);
select pg_temp.login('Anna');
update public.settlements set settled_on = '2025-02-05' where id = pg_temp.id('51');
select results_eq(
  'select data ->> ''date'', data ->> ''new_date'' from pg_temp.flush()',
  $$values ('2025-02-03', '2025-02-05')$$, 'also the date'
);
select pg_temp.login('Anna');
update public.settlements set deleted_at = now() where id = pg_temp.id('51');
select results_eq(
  'select kind, data from pg_temp.flush()',
  $$values ('settlement_deleted', '{"actor": "Anna", "count": 1, "cents": 4500, "date": "2025-02-05"}'::jsonb)$$,
  'deleted'
);
update public.settlements set payee_transaction_id = pg_temp.id('703') where id = pg_temp.id('52');
select pg_temp.login('Bruno');
select is(
  public.cancel_settlement(
    pg_temp.id('52'), (select s.version from public.settlements s where s.id = pg_temp.id('52'))
  ),
  '{"error": null, "status": "ok", "version": 3}'::jsonb, 'not a settlement'
);
select results_eq(
  $$select who, kind, data ->> 'transaction' from pg_temp.flush()$$,
  $$select 'Anna', 'settlement_cancelled', pg_temp.id('703')::text$$,
  'the other member classifies the movement again'
);
select pg_temp.login('Anna');
insert into public.settlements (id, household_id, payer_member_id, payee_member_id, amount_cents, currency, settled_on, origin, created_by_member_id) values
  (pg_temp.id('53'), pg_temp.id('f1'), pg_temp.id('a1'), pg_temp.id('b1'), 5000, 'EUR', '2025-02-03', 'manual', pg_temp.id('a1'));
update public.settlements set deleted_at = now() where id = pg_temp.id('53');
select is_empty('select * from pg_temp.flush()', 'marked and deleted at once: nothing');

-- Initial balance, of who starts with the household
select pg_temp.login('Anna');
select public.set_initial_balances(jsonb_build_array(
  jsonb_build_object('member_id', pg_temp.id('a1'), 'amount_cents', 1500),
  jsonb_build_object('member_id', pg_temp.id('b1'), 'amount_cents', -1500)
));
select results_eq(
  'select * from pg_temp.flush()',
  $$values ('Bruno', 'initial_balance_set', '{"actor": "Anna", "count": 1, "cents": -1500}'::jsonb)$$,
  'the initial balance, with his own; not to who joined later'
);
select pg_temp.login('Bruno');
select public.set_initial_balances(jsonb_build_array(
  jsonb_build_object('member_id', pg_temp.id('a1'), 'amount_cents', 1000),
  jsonb_build_object('member_id', pg_temp.id('b1'), 'amount_cents', -1000)
));
select results_eq(
  'select who, kind, data ->> ''cents'' from pg_temp.flush()',
  $$values ('Anna', 'initial_balance_changed', '1000')$$, 'corrected'
);
select pg_temp.login('Bruno');
select public.set_initial_balances('[]');
select public.set_initial_balances(jsonb_build_array(
  jsonb_build_object('member_id', pg_temp.id('a1'), 'amount_cents', 1000),
  jsonb_build_object('member_id', pg_temp.id('b1'), 'amount_cents', -1000)
));
select is_empty('select * from pg_temp.flush()', 'back as it was');
select pg_temp.login('Bruno');
select public.set_initial_balances('[]');
select results_eq('select kind from pg_temp.flush()', $$values ('initial_balance_none')$$, 'nothing to carry over');

-- Household
select pg_temp.login('Bruno');
select public.set_default_shares('2025-04-01', jsonb_build_array(
  jsonb_build_object('member_id', pg_temp.id('a1'), 'weight', 60),
  jsonb_build_object('member_id', pg_temp.id('b1'), 'weight', 40)
)) is not null as saved \gset
update public.households set name = 'Casa nuova' where id = pg_temp.id('f1');
select results_eq(
  'select * from pg_temp.flush() where who = ''Anna''',
  $$values ('Anna', 'default_shares_changed', '{"actor": "Bruno", "count": 1, "date": "2025-04-01"}'::jsonb),
           ('Anna', 'household_renamed', '{"actor": "Bruno", "count": 1, "name": "Casa nuova"}'::jsonb)$$,
  'the default shares and the name'
);
select is((select count(*)::int from public.notifications where user_id = pg_temp.id('c')), 2, 'also to Carla');

select pg_temp.login('Bruno');
select public.set_default_shares('2025-04-01', jsonb_build_array(
  jsonb_build_object('member_id', pg_temp.id('a1'), 'weight', 6),
  jsonb_build_object('member_id', pg_temp.id('b1'), 'weight', 4)
)) is not null as saved \gset
select is_empty('select * from pg_temp.flush()', 'the same shares again: nothing');

-- Categories and tags
insert into public.categories (id, household_id, parent_id, name, kind, scope, owner_member_id) values
  (pg_temp.id('91'), pg_temp.id('f1'), null, 'Svago', 'expense', 'shared', null),
  (pg_temp.id('92'), pg_temp.id('f1'), pg_temp.id('91'), 'Cinema', 'expense', 'shared', null),
  (pg_temp.id('93'), pg_temp.id('f1'), pg_temp.id('91'), 'Giochi', 'expense', 'shared', null),
  (pg_temp.id('94'), pg_temp.id('f1'), pg_temp.id('91'), 'Modellini', 'expense', 'personal', pg_temp.id('a1'));
insert into public.tags (id, household_id, name, scope) values
  (pg_temp.id('a91'), pg_temp.id('f1'), 'mare', 'shared'), (pg_temp.id('a92'), pg_temp.id('f1'), 'vacanze', 'shared');

select pg_temp.login('Anna');
update public.categories set name = 'Trenini' where id = pg_temp.id('94');
select is_empty('select * from pg_temp.flush()', 'a personal category is nobody else''s');
select pg_temp.login('Anna');
update public.categories set scope = 'shared', owner_member_id = null where id = pg_temp.id('94');
update public.categories set name = 'Film' where id = pg_temp.id('92');
update public.tags set name = 'spiaggia' where id = pg_temp.id('a91');
select results_eq(
  'select kind, data ->> ''name'', data ->> ''old_name'' from pg_temp.flush() where who = ''Bruno''',
  $$values ('category_renamed', 'Film', 'Cinema'), ('category_shared', 'Trenini', 'Trenini'), ('tag_renamed', 'spiaggia', 'mare')$$,
  'shared and renamed'
);
select pg_temp.login('Anna');
select public.merge_categories(pg_temp.id('92'), pg_temp.id('93'));
select public.merge_tags(pg_temp.id('a91'), pg_temp.id('a92'));
select results_eq(
  'select kind, data ->> ''name'', data ->> ''into'' from pg_temp.flush() where who = ''Bruno''',
  $$values ('category_merged', 'Film', 'Giochi'), ('tag_merged', 'spiaggia', 'vacanze')$$,
  'merged, and into what'
);
select pg_temp.login('Anna');
select public.archive_category(pg_temp.id('91'), true);
update public.tags set archived_at = now() where id = pg_temp.id('a92');
select results_eq(
  'select kind, data ->> ''name'' from pg_temp.flush() where who = ''Bruno''',
  $$values ('category_archived', 'Svago'), ('tag_archived', 'vacanze')$$,
  'a macro goes with its subcategories'
);
select pg_temp.login('Anna');
select public.archive_category(pg_temp.id('91'), false);
select is_empty('select * from pg_temp.flush()', 'brought back: nothing');

-- Who leaves
update public.members set left_at = now() where id = pg_temp.id('c1');
select results_eq(
  'select * from pg_temp.flush()',
  $$values ('Anna', 'member_left', '{"actor": "Carla", "count": 1}'::jsonb), ('Bruno', 'member_left', '{"actor": "Carla", "count": 1}'::jsonb)$$,
  'who leaves'
);

-- Consents
delete from public.notifications;
select is(public.notify_bank_consents(), 0, 'without an end nothing');
update public.bank_connections set valid_until = now() + interval '20 days';
select is(public.notify_bank_consents(), 0, 'nor when it is far');
update public.bank_connections set valid_until = now() + interval '7 days';
select is(public.notify_bank_consents(), 1, 'a week before');
select results_eq(
  'select user_id, kind, data ->> ''bank'', data ->> ''days'' from public.notifications',
  $$select pg_temp.id('a'), 'consent_expiring', 'Banca Uno', '7'$$, 'to the owner'
);
select is(public.notify_bank_consents(), 0, 'once');
update public.bank_connections set valid_until = now() - interval '1 hour';
select is(public.notify_bank_consents(), 1, 'over');
select is(public.notify_bank_consents(), 0, 'once too');
update public.bank_connections set valid_until = now() - interval '10 days', status = 'expired';
select is(public.notify_bank_consents(), 0, 'not what was over long ago');

select * from finish();
rollback;
