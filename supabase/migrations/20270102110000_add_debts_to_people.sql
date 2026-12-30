-- Expenses paid by a person outside the household for a member, and the
-- money given back to them (docs/spec/schema.md, 11; docs/spec/dettaglio.md,
-- "Restituzioni"; docs/spec/inserimento.md, "Pagato da").
--
-- The opposite of an advance. The expense is a manual movement without
-- account, paid and entered by the member who owes the money: it counts in
-- the budget on its date, its lines are classified and shared like any other
-- (the other members owe their shares to that member). What is given back is
-- a line of kind 'repayment', out of the budget, linked to the debt; a debt
-- is open until its repayments make the whole amount.
--
-- When the same person also owes money (an open advance), the two can be
-- offset: a pair of movements with source 'offset', without account, one a
-- refund of the advance and one a repayment of the debt, of the same amount.
-- settle_person closes items of both directions together, with or without
-- the movement that pays the difference.
--
-- New functions: add_debt_movement, debt_residual, set_debt_contact, waive_debt,
-- link_repayment, cancel_repayment, save_cash_repayment, offset_items,
-- settle_person, cancel_person_settlement. Changed: save_manual_movement
-- (creditor_contact_id), is_line_linked, set_line_shares,
-- apply_manual_matches (never a debt).

alter table public.transaction_lines
  drop constraint transaction_lines_kind,
  add constraint transaction_lines_kind check (kind in (
    'expense', 'income', 'saving', 'transfer', 'settlement', 'advance', 'refund', 'repayment'
  ));

-- An offset is written only by the server, without account, and can be
-- undone like a manual movement.
alter table public.transactions
  drop constraint transactions_source,
  add constraint transactions_source check (source in ('bank', 'manual', 'offset')),
  drop constraint transactions_account_for_bank,
  add constraint transactions_account_for_bank check (account_id is not null or source <> 'bank'),
  drop constraint transactions_entered_by_for_manual,
  add constraint transactions_entered_by_for_manual
    check ((entered_by_member_id is not null) = (source <> 'bank')),
  drop constraint transactions_deleted_for_manual,
  add constraint transactions_deleted_for_manual check (deleted_at is null or source <> 'bank'),
  add constraint transactions_offset_without_account
    check (source <> 'offset' or (account_id is null and currency = 'EUR'));

-- Tables

create table public.debts (
  id uuid primary key default gen_random_uuid(),
  -- The expense the person paid: the whole movement is owed.
  transaction_id uuid not null unique references public.transactions (id) on delete cascade,
  contact_id uuid not null references public.contacts (id),
  version int not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table public.debts is
  'Expenses paid by a person outside the household for a member, who owes them the whole movement.';

create index debts_contact_id on public.debts (contact_id);

create trigger debts_touch_row
  before update on public.debts
  for each row execute function public.touch_row();

create table public.debt_repayments (
  debt_id uuid not null references public.debts (id) on delete cascade,
  -- The line of the money given back: of one debt only.
  line_id uuid not null unique references public.transaction_lines (id) on delete cascade,
  amount_cents bigint not null
    constraint debt_repayments_amount_positive check (amount_cents > 0),
  primary key (debt_id, line_id)
);

comment on table public.debt_repayments is 'Money given back for a debt: line and amount.';

create table public.person_settlements (
  -- Generated on the device.
  id uuid primary key,
  member_id uuid not null references public.members (id) on delete cascade,
  contact_id uuid not null references public.contacts (id) on delete cascade,
  created_at timestamptz not null default now()
);

comment on table public.person_settlements is
  'Advances and debts with a person closed together by a member, and undone together.';

create index person_settlements_member_id on public.person_settlements (member_id);
create index person_settlements_contact_id on public.person_settlements (contact_id);

create table public.person_settlement_lines (
  -- A refund or a repayment, part of the movement that paid the difference.
  line_id uuid primary key references public.transaction_lines (id) on delete cascade,
  settlement_id uuid not null references public.person_settlements (id) on delete cascade
);

comment on table public.person_settlement_lines is
  'The lines of the movement that paid the difference of a settlement with a person.';

create index person_settlement_lines_settlement_id
  on public.person_settlement_lines (settlement_id);

create table public.debt_offsets (
  id uuid primary key default gen_random_uuid(),
  settlement_id uuid not null references public.person_settlements (id) on delete cascade,
  refund_transaction_id uuid not null unique
    references public.transactions (id) on delete cascade,
  repayment_transaction_id uuid not null unique
    references public.transactions (id) on delete cascade
);

comment on table public.debt_offsets is
  'What a person owes set against what a member owes them: the two movements of each offset.';

create index debt_offsets_settlement_id on public.debt_offsets (settlement_id);

-- Row level security: only who owes the money. The other members of the
-- lines see an expense paid by that member.

alter table public.debts enable row level security;
alter table public.debt_repayments enable row level security;
alter table public.person_settlements enable row level security;
alter table public.person_settlement_lines enable row level security;
alter table public.debt_offsets enable row level security;

revoke all on table public.debts from anon, authenticated;
revoke all on table public.debt_repayments from anon, authenticated;
revoke all on table public.person_settlements from anon, authenticated;
revoke all on table public.person_settlement_lines from anon, authenticated;
revoke all on table public.debt_offsets from anon, authenticated;

grant select on table public.debts to authenticated;

create policy debts_select_own on public.debts
  for select to authenticated
  using (public.can_see_transaction(transaction_id));

grant select, insert, delete on table public.debt_repayments to authenticated;

create policy debt_repayments_select_own on public.debt_repayments
  for select to authenticated
  using (exists (select 1 from public.debts d where d.id = debt_id));

create policy debt_repayments_insert_own on public.debt_repayments
  for insert to authenticated
  with check (
    exists (select 1 from public.debts d where d.id = debt_id)
    and exists (
      select 1 from public.transaction_lines l
      where l.id = line_id and l.paid_by_member_id = (select public.current_member_id())
    )
  );

create policy debt_repayments_delete_own on public.debt_repayments
  for delete to authenticated
  using (exists (select 1 from public.debts d where d.id = debt_id));

grant select, insert (id, member_id, contact_id)
  on table public.person_settlements to authenticated;

create policy person_settlements_select_own on public.person_settlements
  for select to authenticated
  using (member_id = (select public.current_member_id()));

create policy person_settlements_insert_own on public.person_settlements
  for insert to authenticated
  with check (
    member_id = (select public.current_member_id())
    and exists (select 1 from public.contacts c where c.id = contact_id)
  );

grant select, insert on table public.person_settlement_lines to authenticated;

create policy person_settlement_lines_select_own on public.person_settlement_lines
  for select to authenticated
  using (exists (select 1 from public.person_settlements p where p.id = settlement_id));

create policy person_settlement_lines_insert_own on public.person_settlement_lines
  for insert to authenticated
  with check (
    exists (select 1 from public.person_settlements p where p.id = settlement_id)
    and exists (
      select 1 from public.transaction_lines l
      where l.id = line_id
        and l.paid_by_member_id = (select public.current_member_id())
        and l.kind in ('refund', 'repayment')
    )
  );

grant select on table public.debt_offsets to authenticated;

create policy debt_offsets_select_own on public.debt_offsets
  for select to authenticated
  using (public.can_see_transaction(refund_transaction_id));

-- An offset does not change from the app, and a debt never moves onto an
-- account ("Sposta sui miei Contanti").
create function public.restrict_debt_update()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user = 'authenticated' and old.source = 'offset' then
    raise exception 'offset_linked';
  end if;
  if new.account_id is distinct from old.account_id
    and exists (select 1 from public.debts d where d.transaction_id = new.id)
  then
    raise exception 'invalid_debt';
  end if;
  return new;
end;
$$;

revoke all on function public.restrict_debt_update() from public, anon, authenticated;

create trigger transactions_restrict_debt
  before update on public.transactions
  for each row execute function public.restrict_debt_update();

-- Before a repayment the debt is locked: two at the same time add up one
-- after the other. After any change of its repayments the debt is updated:
-- its version and updated_at tell the app.
create function public.lock_repaid_debt()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform 1 from public.debts d where d.id = new.debt_id for update;
  return new;
end;
$$;

create trigger debt_repayments_lock_debt
  before insert or update on public.debt_repayments
  for each row execute function public.lock_repaid_debt();

create function public.touch_repaid_debt()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op <> 'INSERT' then
    update public.debts d set updated_at = now() where d.id = old.debt_id;
  end if;
  if tg_op <> 'DELETE' then
    update public.debts d set updated_at = now() where d.id = new.debt_id;
  end if;
  return null;
end;
$$;

create trigger debt_repayments_touch_debt
  after insert or update or delete on public.debt_repayments
  for each row execute function public.touch_repaid_debt();

-- A movement deleted (by hand, or with its account): the debt it paid back
-- is open again for that amount.
create function public.drop_deleted_repayments()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.debt_repayments r
  using public.transaction_lines l
  where l.id = r.line_id
    and l.transaction_id = new.id;
  return null;
end;
$$;

create trigger transactions_drop_repayments
  after update of deleted_at on public.transactions
  for each row
  when (new.deleted_at is not null and old.deleted_at is null)
  execute function public.drop_deleted_repayments();

-- A line unlinked by itself is no longer of its settlement.
create function public.drop_settlement_line()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.person_settlement_lines p where p.line_id = old.line_id;
  return null;
end;
$$;

create trigger debt_repayments_drop_settlement_line
  after delete on public.debt_repayments
  for each row execute function public.drop_settlement_line();

create trigger advance_repayments_drop_settlement_line
  after delete on public.advance_repayments
  for each row execute function public.drop_settlement_line();

revoke all on function public.drop_settlement_line() from public, anon, authenticated;
revoke all on function public.lock_repaid_debt() from public, anon, authenticated;
revoke all on function public.touch_repaid_debt() from public, anon, authenticated;
revoke all on function public.drop_deleted_repayments() from public, anon, authenticated;

-- At the end of the transaction:
--   - a debt is a manual expense in EUR without account, paid and entered by
--     who owes it, towards a person of their address book (invalid_debt);
--   - its repayments are not over it (repayment_exceeds_residual), and with
--     repayments it is not deleted (debt_has_repayments).
create function public.check_transaction_debt(transaction_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_transaction public.transactions%rowtype;
  v_debt public.debts%rowtype;
  v_repaid bigint;
begin
  -- Locked first: a repayment saved meanwhile is either already counted
  -- below or waits, and then sees this movement as it is now.
  select d.* into v_debt
  from public.debts d
  where d.transaction_id = check_transaction_debt.transaction_id
  for update;
  if v_debt.id is null then
    return;
  end if;
  select t.* into v_transaction from public.transactions t where t.id = v_debt.transaction_id;

  select coalesce(sum(r.amount_cents), 0) into v_repaid
  from public.debt_repayments r
  where r.debt_id = v_debt.id;

  if v_transaction.deleted_at is not null then
    if v_repaid > 0 then
      raise exception 'debt_has_repayments';
    end if;
    return;
  end if;

  if v_transaction.source <> 'manual'
    or v_transaction.account_id is not null
    or v_transaction.amount_cents >= 0
    or v_transaction.currency <> 'EUR'
    or v_transaction.paid_by_member_id <> v_transaction.entered_by_member_id
    or not exists (
      select 1 from public.contacts c
      where c.id = v_debt.contact_id
        and c.owner_member_id = v_transaction.paid_by_member_id
    )
  then
    raise exception 'invalid_debt';
  end if;

  if v_repaid > -v_transaction.amount_cents then
    raise exception 'repayment_exceeds_residual';
  end if;
end;
$$;

-- At the end of the transaction, for a line not deleted of a movement not
-- deleted: kind 'repayment' if and only if it is in a repayment, of the
-- whole line, in EUR, of who owes the debt and only their own (line_linked);
-- a line of an offset is always in a refund or in a repayment
-- (offset_linked). A line in a repayment is not deleted by itself
-- (line_linked).
create function public.check_line_repayment(line_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_line public.transaction_lines%rowtype;
  v_transaction public.transactions%rowtype;
  v_repayment public.debt_repayments%rowtype;
begin
  select l.* into v_line
  from public.transaction_lines l
  where l.id = check_line_repayment.line_id;
  if v_line.id is null then
    return;
  end if;
  select t.* into v_transaction from public.transactions t where t.id = v_line.transaction_id;
  select r.* into v_repayment from public.debt_repayments r where r.line_id = v_line.id;

  if v_line.deleted_at is not null or v_transaction.deleted_at is not null then
    if v_repayment.line_id is not null then
      raise exception 'line_linked';
    end if;
    return;
  end if;

  if (v_line.kind is not distinct from 'repayment') <> (v_repayment.line_id is not null) then
    raise exception 'line_linked';
  end if;

  if v_repayment.line_id is not null and (
    v_repayment.amount_cents <> -v_line.amount_cents
    or v_transaction.currency <> 'EUR'
    or exists (
      select 1 from public.line_shares s
      where s.line_id = v_line.id and s.member_id <> v_line.paid_by_member_id
    )
    or not exists (
      select 1
      from public.debts d
      join public.transactions t on t.id = d.transaction_id
      where d.id = v_repayment.debt_id
        and t.id <> v_transaction.id
        and t.paid_by_member_id = v_line.paid_by_member_id
    )
  ) then
    raise exception 'line_linked';
  end if;

  if v_transaction.source = 'offset'
    and v_repayment.line_id is null
    and not exists (select 1 from public.advance_repayments r where r.line_id = v_line.id)
  then
    raise exception 'offset_linked';
  end if;
end;
$$;

create function public.check_debt_trigger()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_table_name = 'transactions' then
    perform public.check_transaction_debt(new.id);
    if tg_op = 'UPDATE' then
      perform public.check_line_repayment(l.id)
      from public.transaction_lines l
      where l.transaction_id = new.id;
    end if;
  elsif tg_table_name = 'transaction_lines' then
    perform public.check_line_repayment(new.id);
  elsif tg_table_name = 'debts' then
    if tg_op <> 'INSERT' then
      perform public.check_transaction_debt(old.transaction_id);
    end if;
    if tg_op <> 'DELETE' then
      perform public.check_transaction_debt(new.transaction_id);
    end if;
  else
    -- debt_repayments and advance_repayments: the line; and the debt.
    if tg_op <> 'INSERT' then
      perform public.check_line_repayment(old.line_id);
    end if;
    if tg_op <> 'DELETE' then
      perform public.check_line_repayment(new.line_id);
      if tg_table_name = 'debt_repayments' then
        perform public.check_transaction_debt(d.transaction_id)
        from public.debts d
        where d.id = new.debt_id;
      end if;
    end if;
  end if;
  return null;
end;
$$;

revoke all on function public.check_transaction_debt(uuid) from public, anon, authenticated;
revoke all on function public.check_line_repayment(uuid) from public, anon, authenticated;
revoke all on function public.check_debt_trigger() from public, anon, authenticated;

create constraint trigger transactions_check_debt
  after insert or update of source, account_id, amount_cents, currency, deleted_at,
    paid_by_member_id, entered_by_member_id
  on public.transactions
  deferrable initially deferred
  for each row execute function public.check_debt_trigger();

create constraint trigger transaction_lines_check_repayment
  after insert or update of kind, amount_cents, deleted_at, paid_by_member_id
  on public.transaction_lines
  deferrable initially deferred
  for each row execute function public.check_debt_trigger();

create constraint trigger debts_check_transaction
  after insert or update or delete on public.debts
  deferrable initially deferred
  for each row execute function public.check_debt_trigger();

create constraint trigger debt_repayments_check_line
  after insert or update or delete on public.debt_repayments
  deferrable initially deferred
  for each row execute function public.check_debt_trigger();

create constraint trigger advance_repayments_check_offset
  after delete on public.advance_repayments
  deferrable initially deferred
  for each row execute function public.check_debt_trigger();

-- What a member still owes for a debt; 0 when closed or deleted. Under the
-- policies of the caller.
create function public.debt_residual(debt_id uuid)
returns bigint
language sql
stable
set search_path = ''
as $$
  select case when t.deleted_at is null
    then -t.amount_cents - coalesce(
      (select sum(r.amount_cents) from public.debt_repayments r where r.debt_id = d.id), 0
    )::bigint
    else 0 end
  from public.debts d
  join public.transactions t on t.id = d.transaction_id
  where d.id = debt_residual.debt_id
$$;

comment on function public.debt_residual(uuid) is
  'What the caller still owes a person for a debt; 0 when closed.';

revoke all on function public.debt_residual(uuid) from public, anon;
grant execute on function public.debt_residual(uuid) to authenticated;

-- As before, plus a line in a repayment.
create or replace function public.is_line_linked(line_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select l.transfer_id is not null
      or l.settlement_id is not null
      or exists (
        select 1 from public.advances a where a.line_id = l.id and a.written_off_at is null
      )
      or exists (select 1 from public.advance_repayments r where r.line_id = l.id)
      or exists (select 1 from public.debt_repayments r where r.line_id = l.id)
      or exists (
        select 1 from public.investment_operations o
        where o.line_id = l.id and o.deleted_at is null
      )
    from public.transaction_lines l
    where l.id = is_line_linked.line_id
      and public.can_edit_line(l.id)
  ), false)
$$;

-- As before, plus a line in a repayment.
create or replace function public.set_line_shares(line_id uuid, shares jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_line public.transaction_lines%rowtype;
begin
  select l.* into v_line
  from public.transaction_lines l
  where l.id = set_line_shares.line_id
  for update;

  if v_line.id is null or not public.can_edit_line(v_line.id) then
    raise exception 'the line cannot be changed' using errcode = 'insufficient_privilege';
  end if;

  -- A refund has the shares of its advance: with refunds neither changes.
  -- Nor does the line of a repayment, always of who owes it, or of an
  -- investment.
  if exists (
    select 1
    from public.advance_repayments r
    join public.advances a on a.id = r.advance_id
    where v_line.id in (r.line_id, a.line_id)
  ) or exists (
    select 1 from public.debt_repayments r where r.line_id = v_line.id
  ) or exists (
    select 1 from public.investment_operations o
    where o.line_id = v_line.id and o.deleted_at is null
  ) then
    raise exception 'line_linked';
  end if;

  if set_line_shares.shares is null
    or jsonb_typeof(set_line_shares.shares) <> 'array'
    or jsonb_array_length(set_line_shares.shares) = 0
  then
    raise exception 'no_members';
  end if;

  -- Left the household, or starting after the date of the line.
  if exists (
    select 1
    from jsonb_array_elements(set_line_shares.shares) as e
    left join public.members m on m.id = (e ->> 'member_id')::uuid
    where m.id is null
      or m.household_id <> v_line.household_id
      or m.left_at is not null
      or m.start_date > v_line.movement_date
  ) then
    raise exception 'member_not_eligible';
  end if;

  if exists (
    select 1
    from jsonb_array_elements(set_line_shares.shares) as e
    where coalesce((e ->> 'weight')::numeric, 0) <= 0
  ) then
    raise exception 'a weight is greater than zero' using errcode = 'check_violation';
  end if;

  delete from public.line_shares s where s.line_id = v_line.id;

  insert into public.line_shares (line_id, member_id, household_id, weight, amount_cents)
  select v_line.id, c.member_id, v_line.household_id, (e ->> 'weight')::numeric, c.amount_cents
  from jsonb_array_elements(set_line_shares.shares) as e
  join public.split_cents(v_line.amount_cents, set_line_shares.shares, v_line.paid_by_member_id) c
    on c.member_id = (e ->> 'member_id')::uuid;
end;
$$;

-- The movement of a debt of the caller and the debt, inside
-- save_manual_movement, which classifies it. Raises: contact_not_valid,
-- invalid_amount, movement_in_future. Security definer: from the app an own
-- movement without account is written only here (transactions_insert_manual).
create function public.add_debt_movement(
  id uuid,
  contact_id uuid,
  amount_cents bigint,
  movement_date date,
  movement_time time default null,
  counterparty text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_contact public.contacts%rowtype;
begin
  select c.* into v_contact
  from public.contacts c
  where c.id = add_debt_movement.contact_id
    and c.owner_member_id = (select public.current_member_id())
    and c.archived_at is null;
  if v_contact.id is null then
    raise exception 'contact_not_valid';
  end if;
  if add_debt_movement.amount_cents is null
    or add_debt_movement.amount_cents not between 1 and 100000000000
  then
    raise exception 'invalid_amount';
  end if;
  if add_debt_movement.movement_date is null
    or add_debt_movement.movement_date > current_date + 1
  then
    raise exception 'movement_in_future';
  end if;

  insert into public.transactions (
    id, household_id, source, paid_by_member_id, entered_by_member_id,
    movement_date, movement_time, amount_cents, currency, counterparty
  )
  values (
    add_debt_movement.id, v_contact.household_id, 'manual', v_contact.owner_member_id,
    v_contact.owner_member_id, add_debt_movement.movement_date, add_debt_movement.movement_time,
    -add_debt_movement.amount_cents, 'EUR',
    nullif(left(btrim(add_debt_movement.counterparty), 200), '')
  );
  insert into public.debts (transaction_id, contact_id)
  values (add_debt_movement.id, v_contact.id);
end;
$$;

comment on function public.add_debt_movement(uuid, uuid, bigint, date, time, text) is
  'An expense a person outside the household paid for the caller, still to classify; for save_manual_movement.';

revoke all on function public.add_debt_movement(uuid, uuid, bigint, date, time, text) from public, anon;
grant execute on function public.add_debt_movement(uuid, uuid, bigint, date, time, text) to authenticated;

-- As before, plus creditor_contact_id: a person of the caller's address book
-- who paid the expense (kind expense, no account, paid_by_member_id null or
-- the caller). The movement is a debt of the caller. New error:
-- contact_not_valid.
create or replace function public.save_manual_movement(movement jsonb)
returns jsonb
language plpgsql
set search_path = ''
as $$
declare
  v_id uuid;
  v_pair_id uuid;
  v_kind text;
  v_amount bigint;
  v_date date;
  v_time time;
  v_account_id uuid;
  v_to_id uuid;
  v_payer_id uuid;
  v_creditor_id uuid;
  v_counterparty text;
  v_me public.members%rowtype;
  v_account public.accounts%rowtype;
  v_to public.accounts%rowtype;
  v_line_id uuid;
  v_result jsonb;
  v_out_id uuid;
  v_in_id uuid;
  v_transfer_id uuid;
  v_status text;
  v_error text;
  v_message text;
begin
  -- Shape and types, before writing anything.
  begin
    if jsonb_typeof(save_manual_movement.movement) is distinct from 'object'
      or exists (
        select 1 from jsonb_object_keys(save_manual_movement.movement) as k (key)
        where k.key not in (
          'id', 'kind', 'amount_cents', 'movement_date', 'account_id', 'to_account_id',
          'pair_id', 'paid_by_member_id', 'category_id', 'shares', 'tag_ids', 'counterparty',
          'movement_time', 'creditor_contact_id'
        )
      )
      or jsonb_typeof(movement -> 'id') is distinct from 'string'
      or jsonb_typeof(movement -> 'kind') is distinct from 'string'
      or jsonb_typeof(movement -> 'amount_cents') is distinct from 'number'
      or jsonb_typeof(movement -> 'movement_date') is distinct from 'string'
      or coalesce(jsonb_typeof(movement -> 'account_id'), 'null') not in ('string', 'null')
      or coalesce(jsonb_typeof(movement -> 'counterparty'), 'null') not in ('string', 'null')
      or coalesce(jsonb_typeof(movement -> 'creditor_contact_id'), 'null') not in ('string', 'null')
      or coalesce(jsonb_typeof(movement -> 'movement_time'), 'null') not in ('string', 'null')
      or (movement ->> 'movement_time') !~ '^([01]\d|2[0-3]):[0-5]\d$'
    then
      raise exception 'invalid_movement';
    end if;

    v_id := (movement ->> 'id')::uuid;
    v_kind := movement ->> 'kind';
    v_amount := (movement ->> 'amount_cents')::bigint;
    v_date := (movement ->> 'movement_date')::date;
    v_time := (movement ->> 'movement_time')::time;
    v_account_id := (movement ->> 'account_id')::uuid;
    v_creditor_id := (movement ->> 'creditor_contact_id')::uuid;
    v_counterparty := nullif(btrim(movement ->> 'counterparty'), '');

    if v_kind not in ('expense', 'income', 'transfer')
      or (movement ->> 'amount_cents')::numeric <> v_amount
      or v_amount not between 1 and 100000000000
      or length(v_counterparty) > 200
      or (v_creditor_id is not null and v_kind <> 'expense')
    then
      raise exception 'invalid_movement';
    end if;

    if v_kind = 'transfer' then
      if jsonb_typeof(movement -> 'to_account_id') is distinct from 'string'
        or jsonb_typeof(movement -> 'pair_id') is distinct from 'string'
        or v_account_id is null
        or coalesce(jsonb_typeof(movement -> 'paid_by_member_id'), 'null') <> 'null'
        or coalesce(jsonb_typeof(movement -> 'category_id'), 'null') <> 'null'
        or coalesce(jsonb_typeof(movement -> 'shares'), 'null') <> 'null'
        or coalesce(jsonb_typeof(movement -> 'tag_ids'), 'null') <> 'null'
        or v_counterparty is not null
      then
        raise exception 'invalid_movement';
      end if;
      v_to_id := (movement ->> 'to_account_id')::uuid;
      v_pair_id := (movement ->> 'pair_id')::uuid;
      if v_pair_id = v_id then
        raise exception 'invalid_movement';
      end if;
    else
      if coalesce(jsonb_typeof(movement -> 'to_account_id'), 'null') <> 'null'
        or coalesce(jsonb_typeof(movement -> 'pair_id'), 'null') <> 'null'
        or coalesce(jsonb_typeof(movement -> 'paid_by_member_id'), 'null') not in ('string', 'null')
        or coalesce(jsonb_typeof(movement -> 'category_id'), 'null') not in ('string', 'null')
        or jsonb_typeof(movement -> 'tag_ids') is distinct from 'array'
        or exists (
          select 1 from jsonb_array_elements(movement -> 'tag_ids') as t (value)
          where jsonb_typeof(t.value) is distinct from 'string'
        )
      then
        raise exception 'invalid_movement';
      end if;
      v_payer_id := (movement ->> 'paid_by_member_id')::uuid;
      perform (movement ->> 'category_id')::uuid,
        (select array_agg(t.value::uuid) from jsonb_array_elements_text(movement -> 'tag_ids') as t (value));
      perform public.classification_weights(movement -> 'shares', null, null);
    end if;
  exception
    when data_exception or raise_exception then
      raise exception 'invalid_movement';
  end;

  <<op>>
  begin
    select m.* into v_me from public.members m where m.id = (select public.current_member_id());
    v_status := 'error';
    if v_me.id is null then
      v_error := 'member_not_eligible';
      exit op;
    end if;

    v_payer_id := coalesce(v_payer_id, v_me.id);

    if v_date > current_date + 1 then
      v_error := 'movement_in_future';
      exit op;
    end if;

    if v_kind = 'transfer' then
      select a.* into v_account
      from public.accounts a
      where a.id = v_account_id and public.is_account_owner(a.id) and a.archived_at is null;
      select a.* into v_to
      from public.accounts a
      where a.id = v_to_id and public.is_account_owner(a.id) and a.archived_at is null;
      if v_account.id is null or v_to.id is null
        or v_account.id = v_to.id
        or v_account.currency <> v_to.currency
        or (v_account.kind not in ('cash', 'manual') and v_to.kind not in ('cash', 'manual'))
      then
        v_error := 'account_not_allowed';
        exit op;
      end if;

      -- A withdrawal already arrived from the bank and recognised by its
      -- code (an automatic transfer towards this cash, same amount, within
      -- 3 days): not a second time.
      if (v_account.kind in ('cash', 'manual')) <> (v_to.kind in ('cash', 'manual'))
        and exists (
          select 1
          from public.transfers tr
          join public.transactions bt
            on bt.id = case when v_account.kind in ('cash', 'manual')
                            then tr.in_transaction_id else tr.out_transaction_id end
          where tr.deleted_at is null
            and tr.origin = 'auto'
            and tr.from_account_id = v_account.id
            and tr.to_account_id = v_to.id
            and bt.source = 'bank'
            and abs(bt.amount_cents) = v_amount
            and abs(bt.movement_date - v_date) <= 3
        )
      then
        v_error := 'transfer_already_recorded';
        exit op;
      end if;

      if v_account.kind in ('cash', 'manual') then
        v_out_id := v_id;
        insert into public.transactions (
          id, household_id, account_id, source, paid_by_member_id, entered_by_member_id,
          movement_date, movement_time, amount_cents, currency
        )
        values (
          v_out_id, v_me.household_id, v_account.id, 'manual', v_me.id, v_me.id,
          v_date, v_time, -v_amount, v_account.currency
        );
      end if;

      if v_to.kind in ('cash', 'manual') then
        v_in_id := case when v_out_id is null then v_id else v_pair_id end;
        insert into public.transactions (
          id, household_id, account_id, source, paid_by_member_id, entered_by_member_id,
          movement_date, movement_time, amount_cents, currency
        )
        values (
          v_in_id, v_me.household_id, v_to.id, 'manual', v_me.id, v_me.id,
          v_date, v_time, v_amount, v_to.currency
        );
      end if;

      insert into public.transfers (
        household_id, from_account_id, to_account_id, out_transaction_id, in_transaction_id,
        origin
      )
      values (v_me.household_id, v_account.id, v_to.id, v_out_id, v_in_id, 'manual')
      returning id into v_transfer_id;

      update public.transaction_lines l
      set kind = 'transfer',
          transfer_id = v_transfer_id
      where l.transaction_id in (v_out_id, v_in_id);
    else
      if v_creditor_id is not null then
        -- Paid by a person outside the household: no account, and it is the
        -- caller who owes the money.
        if v_payer_id <> v_me.id or v_account_id is not null then
          v_error := 'payer_not_allowed';
          exit op;
        end if;
      elsif v_payer_id <> v_me.id then
        if v_kind <> 'expense' or v_account_id is not null then
          v_error := 'payer_not_allowed';
          exit op;
        end if;
        if not exists (
          select 1 from public.members m
          where m.id = v_payer_id
            and m.household_id = v_me.household_id
            and m.left_at is null
        ) then
          v_error := 'member_not_eligible';
          exit op;
        end if;
      else
        select a.* into v_account
        from public.accounts a
        where a.id = v_account_id
          and public.is_account_owner(a.id)
          and a.kind in ('cash', 'manual')
          and a.archived_at is null;
        if v_account.id is null then
          v_error := 'account_not_allowed';
          exit op;
        end if;
      end if;

      if v_creditor_id is not null then
        perform public.add_debt_movement(
          v_id, v_creditor_id, v_amount, v_date, v_time, v_counterparty
        );
      else
        insert into public.transactions (
          id, household_id, account_id, source, paid_by_member_id, entered_by_member_id,
          movement_date, movement_time, amount_cents, currency, counterparty
        )
        values (
          v_id, v_me.household_id, v_account.id, 'manual', v_payer_id, v_me.id, v_date,
          v_time,
          case when v_kind = 'expense' then -v_amount else v_amount end,
          coalesce(v_account.currency, 'EUR'), v_counterparty
        );
      end if;

      select l.id into v_line_id from public.transaction_lines l where l.transaction_id = v_id;

      v_result := public.classify_lines(jsonb_build_array(jsonb_build_object(
        'line_id', v_line_id,
        'version', 1,
        'kind', v_kind,
        'category_id', movement -> 'category_id',
        'shares', movement -> 'shares',
        'tag_ids', movement -> 'tag_ids',
        'deductible_730', null,
        'excluded_from_budget', false
      ))) -> 0;

      if v_result ->> 'status' <> 'ok' then
        raise exception '%', coalesce(v_result ->> 'error', 'invalid_movement');
      end if;
    end if;

    set constraints all immediate;
    set constraints all deferred;

    v_status := 'ok';
  exception
    when unique_violation then
      v_status := 'unchanged';
      v_error := null;
    when others then
      get stacked diagnostics v_message = message_text;
      if v_message !~ '^[a-z][a-z0-9_]*$' then
        raise;
      end if;
      v_status := 'error';
      v_error := v_message;
  end;

  return jsonb_build_object(
    'status', v_status, 'error', v_error, 'version',
    (select t.version from public.transactions t where t.id = v_id)
  );
end;
$$;

-- As before, but a debt is never merged into a movement of the bank.
create or replace function public.apply_manual_matches(member_id uuid, since date)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_member public.members%rowtype;
  v_cash public.accounts%rowtype;
  v_pair record;
  v_line record;
  v_first boolean;
  v_new_line_id uuid;
  v_cash_tx_id uuid;
  v_transfer_id uuid;
  v_linked int := 0;
  v_merged int := 0;
  v_withdrawals int := 0;
begin
  select m.* into v_member
  from public.members m
  where m.id = apply_manual_matches.member_id
    and m.left_at is null;
  if v_member.id is null then
    raise exception 'member_not_eligible';
  end if;
  if apply_manual_matches.since is null then
    raise exception 'invalid_since';
  end if;

  perform pg_advisory_xact_lock(hashtextextended('matches:' || v_member.id::text, 0));

  -- 1. The bank side of the manual transfers waiting for it.
  for v_pair in
    with waiting as (
      select tr.id as transfer_id,
             tr.out_transaction_id is null as bank_out,
             case when tr.out_transaction_id is null then tr.from_account_id
                  else tr.to_account_id end as bank_account_id,
             mt.amount_cents, mt.currency, mt.movement_date
      from public.transfers tr
      join public.transactions mt
        on mt.id = coalesce(tr.out_transaction_id, tr.in_transaction_id)
      where tr.deleted_at is null
        and tr.origin = 'manual'
        and (tr.out_transaction_id is null) <> (tr.in_transaction_id is null)
        and mt.source = 'manual'
        and mt.deleted_at is null
    ),
    bank as (
      select t.id, t.account_id, t.amount_cents, t.currency, t.movement_date,
             r.movement_date as bank_date
      from public.transactions t
      join public.accounts a on a.id = t.account_id
      left join public.bank_raw_transactions r on r.id = t.raw_id
      where a.owner_member_id = v_member.id
        and a.connection_id is not null
        and a.archived_at is null
        and t.source = 'bank'
        and t.movement_date >= apply_manual_matches.since
        and public.manual_match_free(t.id)
    ),
    pairs as (
      select w.transfer_id, w.bank_out, b.id as bank_id,
             count(*) over (partition by w.transfer_id) as per_transfer,
             count(*) over (partition by b.id) as per_movement
      from waiting w
      join bank b
        on b.account_id = w.bank_account_id
       and b.currency = w.currency
       and b.amount_cents = -w.amount_cents
       and (
         b.movement_date - w.movement_date between 0 and 3
         -- The day in the text may be the one before the day written by
         -- hand: a withdrawal at midnight.
         or b.bank_date - w.movement_date between 0 and 3
       )
    )
    select p.* from pairs p
    where p.per_transfer = 1 and p.per_movement = 1
    order by p.transfer_id
  loop
    begin
      -- The rows again, locked: the app may have changed them meanwhile.
      perform 1 from public.transactions t where t.id = v_pair.bank_id for update;
      perform 1 from public.transaction_lines l
      where l.transaction_id = v_pair.bank_id order by l.id for update;
      if not public.manual_match_free(v_pair.bank_id) then
        raise exception 'skip';
      end if;
      if v_pair.bank_out then
        update public.transfers tr set out_transaction_id = v_pair.bank_id
        where tr.id = v_pair.transfer_id and tr.out_transaction_id is null
          and tr.deleted_at is null;
      else
        update public.transfers tr set in_transaction_id = v_pair.bank_id
        where tr.id = v_pair.transfer_id and tr.in_transaction_id is null
          and tr.deleted_at is null;
      end if;
      if not found then
        raise exception 'skip';
      end if;
      perform public.set_transfer_line(v_pair.bank_id, v_pair.transfer_id);
      set constraints all immediate;
      set constraints all deferred;
      v_linked := v_linked + 1;
    exception
      when others then
        null;
    end;
  end loop;

  -- 2. The manual movements without account paid by the member.
  for v_pair in
    with manual as (
      select t.id, t.amount_cents, t.currency, t.movement_date
      from public.transactions t
      where t.source = 'manual'
        and t.account_id is null
        and t.paid_by_member_id = v_member.id
        and t.deleted_at is null
        and t.merged_into_id is null
        and t.amount_cents < 0
        and t.movement_date >= apply_manual_matches.since - 3
        -- Paid by a person outside the household: no bank has it.
        and not exists (select 1 from public.debts d where d.transaction_id = t.id)
        and not exists (
          select 1 from public.transaction_lines l
          where l.transaction_id = t.id
            and l.deleted_at is null
            and (
              l.kind is null
              or l.kind not in ('expense', 'advance')
              or l.transfer_id is not null
              or l.settlement_id is not null
              or exists (select 1 from public.advance_repayments r where r.line_id = l.id)
            )
        )
    ),
    bank as (
      select t.id, t.amount_cents, t.currency, t.movement_date
      from public.transactions t
      join public.accounts a on a.id = t.account_id
      where a.owner_member_id = v_member.id
        and a.connection_id is not null
        and a.archived_at is null
        and t.source = 'bank'
        and t.movement_date >= apply_manual_matches.since
        -- A withdrawal is for step 3, never an expense.
        and not ('CWDL' = any (string_to_array(upper(coalesce(t.bank_code, '')), '/')))
        and public.manual_match_free(t.id)
    ),
    pairs as (
      select m.id as manual_id, b.id as bank_id,
             count(*) over (partition by m.id) as per_manual,
             count(*) over (partition by b.id) as per_movement
      from manual m
      join bank b
        on b.currency = m.currency
       and b.amount_cents = m.amount_cents
       and abs(b.movement_date - m.movement_date) <= 3
    )
    select p.* from pairs p
    where p.per_manual = 1 and p.per_movement = 1
    order by p.manual_id
  loop
    begin
      -- The rows again, locked: the app may have changed them meanwhile.
      perform 1 from public.transactions t
      where t.id in (v_pair.manual_id, v_pair.bank_id) order by t.id for update;
      perform 1 from public.transaction_lines l
      where l.transaction_id in (v_pair.manual_id, v_pair.bank_id) order by l.id for update;
      if not public.manual_match_free(v_pair.bank_id) or not exists (
        select 1 from public.transactions t
        where t.id = v_pair.manual_id
          and t.deleted_at is null
          and t.account_id is null
          and t.merged_into_id is null
          and t.paid_by_member_id = v_member.id
      ) then
        raise exception 'skip';
      end if;

      v_first := true;
      for v_line in
        select l.*
        from public.transaction_lines l
        where l.transaction_id = v_pair.manual_id
          and l.deleted_at is null
        order by l.position, l.id
      loop
        if v_first then
          select l.id into v_new_line_id
          from public.transaction_lines l
          where l.transaction_id = v_pair.bank_id
            and l.deleted_at is null;
          update public.transaction_lines l
          set amount_cents = v_line.amount_cents
          where l.id = v_new_line_id;
          v_first := false;
        else
          insert into public.transaction_lines (transaction_id, household_id, position, amount_cents)
          values (v_pair.bank_id, v_line.household_id, v_line.position, v_line.amount_cents)
          returning id into v_new_line_id;
        end if;

        update public.transaction_lines l
        set kind = v_line.kind,
            category_id = v_line.category_id,
            deductible_730 = v_line.deductible_730,
            excluded_from_budget = v_line.excluded_from_budget
        where l.id = v_new_line_id;

        delete from public.line_tags lt where lt.line_id = v_new_line_id;
        insert into public.line_tags (line_id, tag_id)
        select v_new_line_id, lt.tag_id
        from public.line_tags lt
        where lt.line_id = v_line.id;

        delete from public.line_shares s where s.line_id = v_new_line_id;
        insert into public.line_shares (line_id, member_id, household_id, weight, amount_cents)
        select v_new_line_id, c.member_id, v_line.household_id, s.weight, c.amount_cents
        from public.line_shares s
        join public.split_cents(
          v_line.amount_cents,
          (select jsonb_agg(jsonb_build_object('member_id', x.member_id, 'weight', x.weight))
           from public.line_shares x where x.line_id = v_line.id),
          v_member.id
        ) c on c.member_id = s.member_id
        where s.line_id = v_line.id;

        -- The advance, open or closed, goes with its refunds to the line of
        -- the bank; the manual line would come back as an expense, or to be
        -- classified without a category.
        update public.advances a set line_id = v_new_line_id where a.line_id = v_line.id;
        update public.transaction_lines l
        set kind = case when l.category_id is null then null else 'expense' end
        where l.id = v_line.id and l.kind = 'advance';
      end loop;

      update public.transactions t
      set merged_into_id = v_pair.bank_id,
          deleted_at = now()
      where t.id = v_pair.manual_id;

      -- The version of the imported movement goes up: the app sees the
      -- merge, and a call with the version read before it is a conflict.
      update public.transactions t
      set updated_at = now()
      where t.id = v_pair.bank_id;

      set constraints all immediate;
      set constraints all deferred;
      v_merged := v_merged + 1;
    exception
      when others then
        null;
    end;
  end loop;

  -- 3. The cash withdrawals recognised by the bank code.
  select a.* into v_cash
  from public.accounts a
  where a.owner_member_id = v_member.id
    and a.kind = 'cash'
    and a.archived_at is null;

  if v_cash.id is not null then
    for v_pair in
      select t.id, t.account_id, t.amount_cents, t.movement_date, t.movement_time
      from public.transactions t
      join public.accounts a on a.id = t.account_id
      where a.owner_member_id = v_member.id
        and a.kind in ('bank', 'card')
        and a.connection_id is not null
        and a.archived_at is null
        and t.source = 'bank'
        and t.amount_cents < 0
        and t.currency = v_cash.currency
        and t.movement_date >= greatest(apply_manual_matches.since, v_member.start_date)
        and 'CWDL' = any (string_to_array(upper(coalesce(t.bank_code, '')), '/'))
        and public.manual_match_free(t.id)
        -- Not with a withdrawal entered by hand that step 1 did not link
        -- (outside its window, or two candidates): E5 links it.
        and not exists (
          select 1
          from public.transfers tr
          join public.transactions mt on mt.id = tr.in_transaction_id
          where tr.deleted_at is null
            and tr.origin = 'manual'
            and tr.from_account_id = t.account_id
            and tr.out_transaction_id is null
            and mt.deleted_at is null
            and mt.amount_cents = -t.amount_cents
            and abs(mt.movement_date - t.movement_date) <= 7
        )
      order by t.movement_date, t.id
    loop
      begin
        perform 1 from public.transactions x where x.id = v_pair.id for update;
        perform 1 from public.transaction_lines l
        where l.transaction_id = v_pair.id order by l.id for update;
        if not public.manual_match_free(v_pair.id) then
          raise exception 'skip';
        end if;

        v_cash_tx_id := gen_random_uuid();
        insert into public.transactions (
          id, household_id, account_id, source, paid_by_member_id, entered_by_member_id,
          movement_date, movement_time, amount_cents, currency
        )
        values (
          v_cash_tx_id, v_member.household_id, v_cash.id, 'manual', v_member.id, v_member.id,
          v_pair.movement_date, v_pair.movement_time, -v_pair.amount_cents, v_cash.currency
        );

        insert into public.transfers (
          household_id, from_account_id, to_account_id, out_transaction_id, in_transaction_id,
          origin
        )
        values (
          v_member.household_id, v_pair.account_id, v_cash.id, v_pair.id, v_cash_tx_id, 'auto'
        )
        returning id into v_transfer_id;

        perform public.set_transfer_line(v_pair.id, v_transfer_id);
        perform public.set_transfer_line(v_cash_tx_id, v_transfer_id);

        set constraints all immediate;
        set constraints all deferred;
        v_withdrawals := v_withdrawals + 1;
      exception
        when others then
          null;
      end;
    end loop;
  end if;

  return jsonb_build_object(
    'linked', v_linked, 'merged', v_merged, 'withdrawals', v_withdrawals
  );
end;
$$;

-- E1: another person paid it. Only without repayments. Returns
-- {status, error, version}, with the version of the debt. Errors:
-- not_found, contact_not_valid, debt_has_repayments. Security definer: only
-- who owes the debt.
create function public.set_debt_contact(debt_id uuid, version int, contact_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_debt public.debts%rowtype;
  v_status text := 'error';
  v_error text;
begin
  <<op>>
  begin
    select d.* into v_debt
    from public.debts d
    join public.transactions t on t.id = d.transaction_id
    where d.id = set_debt_contact.debt_id
      and t.paid_by_member_id = (select public.current_member_id())
      and t.deleted_at is null
    for update of d;
    if v_debt.id is null then
      v_error := 'not_found';
      exit op;
    end if;
    if v_debt.contact_id = set_debt_contact.contact_id then
      v_status := 'unchanged';
      exit op;
    end if;
    if v_debt.version is distinct from set_debt_contact.version then
      v_status := 'conflict';
      exit op;
    end if;
    if exists (select 1 from public.debt_repayments r where r.debt_id = v_debt.id) then
      v_error := 'debt_has_repayments';
      exit op;
    end if;
    if not exists (
      select 1 from public.contacts c
      where c.id = set_debt_contact.contact_id
        and c.owner_member_id = (select public.current_member_id())
        and c.archived_at is null
    ) then
      v_error := 'contact_not_valid';
      exit op;
    end if;
    update public.debts d
    set contact_id = set_debt_contact.contact_id
    where d.id = v_debt.id;
    v_status := 'ok';
  end;

  return jsonb_build_object(
    'status', v_status, 'error', v_error, 'version',
    (select d.version from public.debts d where d.id = v_debt.id)
  );
end;
$$;

comment on function public.set_debt_contact(uuid, int, uuid) is
  'Changes the person who paid an expense of the caller, without repayments. Returns {status, error, version}.';

revoke all on function public.set_debt_contact(uuid, int, uuid) from public, anon;
grant execute on function public.set_debt_contact(uuid, int, uuid) to authenticated;

-- C3 "Non devo più restituirli": what is left was not spent, so it leaves
-- the budget and the shares of the other members. Nothing given back: the
-- movement is deleted. Otherwise its amount becomes what was given back,
-- taken from the lines in proportion (the sum is exact). Closed already:
-- unchanged. Returns {status, error, version}, with the version of the
-- debt. Errors: not_found, and those of the lines (line_linked,
-- invalid_advance, invalid_amount: a line would stay at zero). Security
-- definer: only who owes the debt.
create function public.waive_debt(debt_id uuid, version int)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_debt public.debts%rowtype;
  v_transaction public.transactions%rowtype;
  v_repaid bigint;
  v_lines jsonb;
  v_status text;
  v_error text;
  v_message text;
begin
  <<op>>
  begin
    v_status := 'error';
    select t.* into v_transaction
    from public.transactions t
    where t.id = (select d.transaction_id from public.debts d where d.id = waive_debt.debt_id)
      and t.paid_by_member_id = (select public.current_member_id())
      and t.deleted_at is null
    for update;
    select d.* into v_debt
    from public.debts d
    where d.transaction_id = v_transaction.id
    for update;
    if v_debt.id is null then
      v_error := 'not_found';
      exit op;
    end if;

    select coalesce(sum(r.amount_cents), 0) into v_repaid
    from public.debt_repayments r
    where r.debt_id = v_debt.id;
    if v_repaid = -v_transaction.amount_cents then
      v_status := 'unchanged';
      exit op;
    end if;
    if v_debt.version is distinct from waive_debt.version then
      v_status := 'conflict';
      exit op;
    end if;

    if v_repaid = 0 then
      if exists (
        select 1 from public.transaction_lines l
        where l.transaction_id = v_transaction.id
          and l.deleted_at is null
          and public.is_line_linked(l.id)
      ) then
        v_error := 'line_linked';
        exit op;
      end if;
      update public.transactions t set deleted_at = now() where t.id = v_transaction.id;
    else
      select jsonb_agg(
        jsonb_build_object('id', l.id, 'cents', l.amount_cents) order by l.position, l.id
      )
      into v_lines
      from public.transaction_lines l
      where l.transaction_id = v_transaction.id
        and l.deleted_at is null;

      update public.transactions t set amount_cents = -v_repaid where t.id = v_transaction.id;

      -- With one line the update above already did it.
      if jsonb_array_length(v_lines) > 1 then
        update public.transaction_lines l
        set amount_cents = p.cents
        from (
          select r.id,
                 round(r.upto * -v_repaid / r.total)::bigint
                   - round((r.upto - r.cents) * -v_repaid / r.total)::bigint as cents
          from (
            select (e.value ->> 'id')::uuid as id,
                   (e.value ->> 'cents')::numeric as cents,
                   sum((e.value ->> 'cents')::numeric) over (order by e.ord) as upto,
                   sum((e.value ->> 'cents')::numeric) over () as total
            from jsonb_array_elements(v_lines) with ordinality as e (value, ord)
          ) r
        ) p
        where l.id = p.id;
        if exists (
          select 1 from public.transaction_lines l
          where l.transaction_id = v_transaction.id
            and l.deleted_at is null
            and l.amount_cents = 0
        ) then
          raise exception 'invalid_amount';
        end if;
      end if;
      update public.debts d set updated_at = now() where d.id = v_debt.id;
    end if;

    set constraints all immediate;
    set constraints all deferred;

    v_status := 'ok';
  exception
    when others then
      get stacked diagnostics v_message = message_text;
      if v_message !~ '^[a-z][a-z0-9_]*$' then
        raise;
      end if;
      v_status := 'error';
      v_error := v_message;
  end;

  return jsonb_build_object(
    'status', v_status, 'error', v_error, 'version',
    (select d.version from public.debts d where d.id = v_debt.id)
  );
end;
$$;

comment on function public.waive_debt(uuid, int) is
  'C3 "Non devo più restituirli": what is left of a debt leaves the expense. Returns {status, error, version}.';

revoke all on function public.waive_debt(uuid, int) from public, anon;
grant execute on function public.waive_debt(uuid, int) to authenticated;

-- E5.3 "Restituzione" and C3 "Segna come restituito": a line of an outflow
-- of the caller (bank, PayPal, cash) gives money back for a debt, only
-- theirs and out of the budget. amount_cents is how much of the line, not
-- over what is left. Smaller than the line, the line is split: the
-- repayment is a new line, repayment_line_id (uuid generated on the device,
-- null for the whole line), and the rest stays as it was or, with rest =
-- {category_id, shares, tag_ids}, becomes an expense (classify_lines).
-- Returns {status, error, version}, with the version of the line of the
-- repayment. unchanged: that line is already a repayment of that debt.
-- Errors: not_found, line_linked, kind_not_allowed (an inflow, an
-- installment or a debt itself), currency_not_supported, invalid_amount,
-- debt_not_found, debt_not_open, repayment_exceeds_residual, and those of
-- classify_lines for the rest.
create function public.link_repayment(
  line_id uuid,
  version int,
  debt_id uuid,
  amount_cents bigint,
  repayment_line_id uuid default null,
  rest jsonb default null
)
returns jsonb
language plpgsql
set search_path = ''
as $$
declare
  v_line public.transaction_lines%rowtype;
  v_transaction public.transactions%rowtype;
  v_debt public.debts%rowtype;
  v_target_id uuid := coalesce(link_repayment.repayment_line_id, link_repayment.line_id);
  v_result jsonb;
  v_status text;
  v_error text;
  v_message text;
begin
  <<op>>
  begin
    select l.* into v_line
    from public.transaction_lines l
    where l.id = link_repayment.line_id
      and public.can_edit_line(l.id)
    for update;

    select t.* into v_transaction
    from public.transactions t
    where t.id = v_line.transaction_id
      and t.deleted_at is null
      and t.paid_by_member_id = (select public.current_member_id());

    v_status := 'error';
    if v_line.id is null or v_line.deleted_at is not null or v_transaction.id is null then
      v_target_id := null;
      v_error := 'not_found';
      exit op;
    end if;

    if exists (
      select 1
      from public.debt_repayments r
      join public.transaction_lines l on l.id = r.line_id
      where r.line_id = v_target_id
        and r.debt_id = link_repayment.debt_id
        and r.amount_cents = link_repayment.amount_cents
        and l.transaction_id = v_line.transaction_id
    ) then
      v_status := 'unchanged';
      exit op;
    end if;

    v_target_id := v_line.id;
    if v_line.version is distinct from link_repayment.version then
      v_status := 'conflict';
      exit op;
    end if;

    if public.is_line_linked(v_line.id) then
      v_error := 'line_linked';
      exit op;
    end if;

    if v_line.amount_cents >= 0
      or v_line.installment_plan_id is not null
      or v_transaction.account_id is null
    then
      v_error := 'kind_not_allowed';
      exit op;
    end if;

    if v_transaction.currency <> 'EUR' then
      v_error := 'currency_not_supported';
      exit op;
    end if;

    if link_repayment.amount_cents is null
      or link_repayment.amount_cents not between 1 and -v_line.amount_cents
      or (link_repayment.amount_cents < -v_line.amount_cents)
        <> (link_repayment.repayment_line_id is not null)
      or (link_repayment.rest is not null and link_repayment.repayment_line_id is null)
    then
      v_error := 'invalid_amount';
      exit op;
    end if;

    select d.* into v_debt
    from public.debts d
    where d.id = link_repayment.debt_id;
    if v_debt.id is null then
      v_error := 'debt_not_found';
      exit op;
    end if;
    if public.debt_residual(v_debt.id) = 0 then
      v_error := 'debt_not_open';
      exit op;
    end if;
    if link_repayment.amount_cents > public.debt_residual(v_debt.id) then
      v_error := 'repayment_exceeds_residual';
      exit op;
    end if;

    if link_repayment.repayment_line_id is not null then
      v_target_id := link_repayment.repayment_line_id;
      perform public.split_line(
        v_line.id,
        jsonb_build_array(jsonb_build_object(
          'id', link_repayment.repayment_line_id, 'amount_cents', -link_repayment.amount_cents
        ))
      );
    end if;

    update public.transaction_lines l
    set kind = 'repayment',
        category_id = null,
        deductible_730 = false,
        excluded_from_budget = false
    where l.id = v_target_id;

    delete from public.line_tags lt where lt.line_id = v_target_id;

    perform public.set_line_shares(
      v_target_id,
      jsonb_build_array(jsonb_build_object('member_id', v_line.paid_by_member_id, 'weight', 1))
    );

    insert into public.debt_repayments (debt_id, line_id, amount_cents)
    values (v_debt.id, v_target_id, link_repayment.amount_cents);

    if link_repayment.rest is not null then
      v_result := public.classify_lines(jsonb_build_array(jsonb_build_object(
        'line_id', v_line.id,
        'version', (select l.version from public.transaction_lines l where l.id = v_line.id),
        'kind', 'expense',
        'category_id', rest -> 'category_id',
        'shares', rest -> 'shares',
        'tag_ids', coalesce(rest -> 'tag_ids', '[]'::jsonb),
        'deductible_730', null,
        'excluded_from_budget', false
      ))) -> 0;
      if v_result ->> 'status' not in ('ok', 'unchanged') then
        raise exception '%', coalesce(v_result ->> 'error', 'invalid_ops');
      end if;
    end if;

    set constraints all immediate;
    set constraints all deferred;

    v_status := 'ok';
  exception
    when others then
      get stacked diagnostics v_message = message_text;
      if v_message !~ '^[a-z][a-z0-9_]*$' then
        raise;
      end if;
      v_status := 'error';
      v_error := v_message;
      v_target_id := v_line.id;
  end;

  return jsonb_build_object(
    'status', v_status, 'error', v_error, 'version',
    (select l.version from public.transaction_lines l where l.id = v_target_id)
  );
end;
$$;

comment on function public.link_repayment(uuid, int, uuid, bigint, uuid, jsonb) is
  'E5.3 and C3: a line of the caller, or a part of it, gives money back for a debt. Returns {status, error, version}.';

revoke all on function public.link_repayment(uuid, int, uuid, bigint, uuid, jsonb) from public, anon;
grant execute on function public.link_repayment(uuid, int, uuid, bigint, uuid, jsonb) to authenticated;

-- E1.11 "Annulla la restituzione": the line goes back as just arrived and
-- the debt is open again for that amount. Not in a repayment: unchanged. A
-- line of an offset only with cancel_person_settlement (offset_linked).
-- Errors: not_found, offset_linked.
create function public.cancel_repayment(line_id uuid, version int)
returns jsonb
language plpgsql
set search_path = ''
as $$
declare
  v_line public.transaction_lines%rowtype;
  v_status text;
  v_error text;
  v_message text;
begin
  <<op>>
  begin
    select l.* into v_line
    from public.transaction_lines l
    where l.id = cancel_repayment.line_id
      and l.paid_by_member_id = (select public.current_member_id())
      and public.can_see_transaction(l.transaction_id)
    for update;

    v_status := 'error';
    if v_line.id is null or v_line.deleted_at is not null then
      v_line := null;
      v_error := 'not_found';
      exit op;
    end if;

    if not exists (select 1 from public.debt_repayments r where r.line_id = v_line.id) then
      v_status := 'unchanged';
      exit op;
    end if;

    if v_line.version is distinct from cancel_repayment.version then
      v_status := 'conflict';
      exit op;
    end if;

    delete from public.debt_repayments r where r.line_id = v_line.id;

    update public.transaction_lines l
    set kind = null,
        category_id = null,
        deductible_730 = false,
        -- An expense made before the start date stays out (cancel_transfer).
        excluded_from_budget = exists (
          select 1 from public.transactions t
          where t.id = l.transaction_id and t.early_payment_on is not null
        )
    where l.id = v_line.id;

    set constraints all immediate;
    set constraints all deferred;

    v_status := 'ok';
  exception
    when others then
      get stacked diagnostics v_message = message_text;
      if v_message !~ '^[a-z][a-z0-9_]*$' then
        raise;
      end if;
      v_status := 'error';
      v_error := v_message;
  end;

  return jsonb_build_object(
    'status', v_status, 'error', v_error, 'version',
    (select l.version from public.transaction_lines l where l.id = v_line.id)
  );
end;
$$;

comment on function public.cancel_repayment(uuid, int) is
  'E1.11: unlinks a repayment from its debt, its line as just arrived. Returns {status, error, version}.';

revoke all on function public.cancel_repayment(uuid, int) from public, anon;
grant execute on function public.cancel_repayment(uuid, int) to authenticated;

-- C3 "Pagato in contanti": a manual movement of kind repayment on the cash
-- of the caller, linked to the debt (link_repayment). id is generated on
-- the device: sent twice, unchanged. Deleted from E1 it opens the debt
-- again. Returns {status, error, version}, with the version of the
-- movement. Errors: member_not_eligible, invalid_amount,
-- movement_in_future, movement_before_start_date, account_not_allowed,
-- invalid_movement_id, and those of link_repayment.
create function public.save_cash_repayment(
  id uuid,
  debt_id uuid,
  amount_cents bigint,
  movement_date date
)
returns jsonb
language plpgsql
set search_path = ''
as $$
declare
  v_me public.members%rowtype;
  v_cash public.accounts%rowtype;
  v_result jsonb;
  v_status text;
  v_error text;
  v_message text;
begin
  <<op>>
  begin
    v_status := 'error';
    select m.* into v_me from public.members m where m.id = (select public.current_member_id());
    if v_me.id is null then
      v_error := 'member_not_eligible';
      exit op;
    end if;

    if exists (
      select 1 from public.transactions t
      join public.transaction_lines l on l.transaction_id = t.id
      join public.debt_repayments r on r.line_id = l.id
      where t.id = save_cash_repayment.id
        and t.entered_by_member_id = v_me.id
        and r.debt_id = save_cash_repayment.debt_id
    ) then
      v_status := 'unchanged';
      exit op;
    end if;

    if save_cash_repayment.id is null
      or save_cash_repayment.amount_cents is null
      or save_cash_repayment.amount_cents not between 1 and 100000000000
    then
      v_error := 'invalid_amount';
      exit op;
    end if;

    if save_cash_repayment.movement_date is null
      or save_cash_repayment.movement_date > current_date + 1
    then
      v_error := 'movement_in_future';
      exit op;
    end if;

    select a.* into v_cash
    from public.accounts a
    where a.owner_member_id = v_me.id
      and a.kind = 'cash'
      and a.currency = 'EUR'
      and a.archived_at is null;
    if v_cash.id is null then
      v_error := 'account_not_allowed';
      exit op;
    end if;

    insert into public.transactions (
      id, household_id, account_id, source, paid_by_member_id, entered_by_member_id,
      movement_date, amount_cents, currency, counterparty
    )
    values (
      save_cash_repayment.id, v_me.household_id, v_cash.id, 'manual', v_me.id, v_me.id,
      save_cash_repayment.movement_date, -save_cash_repayment.amount_cents, 'EUR',
      (
        select c.name from public.debts d join public.contacts c on c.id = d.contact_id
        where d.id = save_cash_repayment.debt_id
      )
    );

    v_result := public.link_repayment(
      (select l.id from public.transaction_lines l where l.transaction_id = save_cash_repayment.id),
      1, save_cash_repayment.debt_id, save_cash_repayment.amount_cents
    );
    if v_result ->> 'status' <> 'ok' then
      raise exception '%', coalesce(v_result ->> 'error', 'not_found');
    end if;

    v_status := 'ok';
  exception
    when unique_violation then
      -- The same call, still running a moment ago; or an id already used.
      if exists (
        select 1 from public.transactions t
        join public.transaction_lines l on l.transaction_id = t.id
        join public.debt_repayments r on r.line_id = l.id
        where t.id = save_cash_repayment.id
          and t.entered_by_member_id = v_me.id
          and r.debt_id = save_cash_repayment.debt_id
      ) then
        v_status := 'unchanged';
        v_error := null;
      else
        v_status := 'error';
        v_error := 'invalid_movement_id';
      end if;
    when others then
      get stacked diagnostics v_message = message_text;
      if v_message !~ '^[a-z][a-z0-9_]*$' then
        raise;
      end if;
      v_status := 'error';
      v_error := v_message;
  end;

  return jsonb_build_object(
    'status', v_status, 'error', v_error, 'version',
    (select t.version from public.transactions t where t.id = save_cash_repayment.id)
  );
end;
$$;

comment on function public.save_cash_repayment(uuid, uuid, bigint, date) is
  'C3 "Pagato in contanti": a movement on the cash of the caller that gives money back for a debt. Returns {status, error, version}.';

revoke all on function public.save_cash_repayment(uuid, uuid, bigint, date) from public, anon;
grant execute on function public.save_cash_repayment(uuid, uuid, bigint, date) to authenticated;

-- One offset, inside settle_person: amount_cents of an advance against the
-- same amount of a debt of the caller. The refund has the shares of the
-- advance (copy_advance_shares), so the balances between the members follow
-- as with a real refund. Raises: not_found, advance_not_open,
-- refund_exceeds_residual, debt_not_open,
-- repayment_exceeds_residual, invalid_amount. Security definer (the app
-- does not write offsets): the caller changes the line of the advance and
-- owes the debt.
create function public.offset_items(
  settlement_id uuid,
  advance_id uuid,
  debt_id uuid,
  amount_cents bigint,
  offset_date date
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me public.members%rowtype;
  v_advance public.advances%rowtype;
  v_debt public.debts%rowtype;
  v_contact public.contacts%rowtype;
  v_refund_id uuid := gen_random_uuid();
  v_repayment_id uuid := gen_random_uuid();
  v_line_id uuid;
begin
  select m.* into v_me from public.members m where m.id = (select public.current_member_id());

  select a.* into v_advance
  from public.advances a
  where a.id = offset_items.advance_id
    and public.can_edit_line(a.line_id)
  for update;
  select d.* into v_debt
  from public.debts d
  join public.transactions t on t.id = d.transaction_id
  where d.id = offset_items.debt_id
    and t.paid_by_member_id = v_me.id
    and t.deleted_at is null
  for update of d;
  select c.* into v_contact
  from public.person_settlements p
  join public.contacts c on c.id = p.contact_id
  where p.id = offset_items.settlement_id
    and p.member_id = v_me.id;
  if v_me.id is null or v_advance.id is null or v_debt.id is null or v_contact.id is null then
    raise exception 'not_found';
  end if;

  if offset_items.amount_cents is null or offset_items.amount_cents < 1 then
    raise exception 'invalid_amount';
  end if;
  if public.advance_residual(v_advance.id) = 0 then
    raise exception 'advance_not_open';
  end if;
  if offset_items.amount_cents > public.advance_residual(v_advance.id) then
    raise exception 'refund_exceeds_residual';
  end if;
  if public.debt_residual(v_debt.id) = 0 then
    raise exception 'debt_not_open';
  end if;
  if offset_items.amount_cents > public.debt_residual(v_debt.id) then
    raise exception 'repayment_exceeds_residual';
  end if;

  insert into public.transactions (
    id, household_id, source, paid_by_member_id, entered_by_member_id,
    movement_date, amount_cents, currency, counterparty
  )
  values
    (v_refund_id, v_me.household_id, 'offset', v_me.id, v_me.id,
     offset_items.offset_date, offset_items.amount_cents, 'EUR', v_contact.name),
    (v_repayment_id, v_me.household_id, 'offset', v_me.id, v_me.id,
     offset_items.offset_date, -offset_items.amount_cents, 'EUR', v_contact.name);

  update public.transaction_lines l
  set kind = 'refund'
  where l.transaction_id = v_refund_id
  returning l.id into v_line_id;
  insert into public.advance_repayments (advance_id, line_id, amount_cents)
  values (v_advance.id, v_line_id, offset_items.amount_cents);

  update public.transaction_lines l
  set kind = 'repayment'
  where l.transaction_id = v_repayment_id
  returning l.id into v_line_id;
  insert into public.debt_repayments (debt_id, line_id, amount_cents)
  values (v_debt.id, v_line_id, offset_items.amount_cents);

  insert into public.debt_offsets (settlement_id, refund_transaction_id, repayment_transaction_id)
  values (offset_items.settlement_id, v_refund_id, v_repayment_id);
end;
$$;

comment on function public.offset_items(uuid, uuid, uuid, bigint, date) is
  'Sets a part of an advance against a part of a debt with the same person; for settle_person.';

revoke all on function public.offset_items(uuid, uuid, uuid, bigint, date) from public, anon;
grant execute on function public.offset_items(uuid, uuid, uuid, bigint, date) to authenticated;

-- "Pareggia" with a person: closes advances and debts together, all or
-- nothing. settlement = {
--   id: uuid generated on the device,
--   contact_id: the person, of the caller's address book,
--   movement_date: the day of the offsets, 'YYYY-MM-DD',
--   advances: [{id, amount_cents}], debts: [{id, amount_cents}]: how much
--     of each is closed, each once,
--   line_id, version: the movement that paid the difference; null when the
--     two sides are equal,
--   rest (optional): {category_id, shares, tag_ids} of what the movement
--     has over the difference: an income (inflow) or an expense (outflow);
--     without it the rest stays as it was
-- }.
-- The advances are offset with the debts in the order given; what is left
-- on one side is paid by the movement, split in one line for each item
-- (link_refund, link_repayment). Returns {status, error, version}, with the
-- version of the line, null without. unchanged: a settlement with that id
-- is already saved. Errors: contact_mismatch (an item of another person; an
-- advance marked by another member has a person of their address book, and
-- the caller says it is the same), movement_in_future, movement_before_start_date,
-- not_balanced (the sides are not equal and the movement does not pay the
-- difference, or there is one and they are), and those of offset_items,
-- link_refund and link_repayment. Errors raised: invalid_settlement.
create function public.settle_person(settlement jsonb)
returns jsonb
language plpgsql
set search_path = ''
as $$
declare
  v_id uuid;
  v_contact_id uuid;
  v_date date;
  v_line_id uuid;
  v_version int;
  v_rest jsonb;
  v_line public.transaction_lines%rowtype;
  v_advances uuid[];
  v_advance_cents bigint[];
  v_debts uuid[];
  v_debt_cents bigint[];
  v_net numeric;
  v_left bigint;
  v_part bigint;
  v_new_id uuid;
  v_last boolean;
  v_a int := 1;
  v_d int := 1;
  v_result jsonb;
  v_status text;
  v_error text;
  v_message text;
begin
  -- Shape and types, before writing anything.
  begin
    if jsonb_typeof(settle_person.settlement) is distinct from 'object'
      or exists (
        select 1 from jsonb_object_keys(settle_person.settlement) as k (key)
        where k.key not in (
          'id', 'contact_id', 'movement_date', 'advances', 'debts', 'line_id', 'version', 'rest'
        )
      )
      or jsonb_typeof(settlement -> 'id') is distinct from 'string'
      or jsonb_typeof(settlement -> 'contact_id') is distinct from 'string'
      or jsonb_typeof(settlement -> 'movement_date') is distinct from 'string'
      or jsonb_typeof(settlement -> 'advances') is distinct from 'array'
      or jsonb_typeof(settlement -> 'debts') is distinct from 'array'
      or jsonb_array_length(settlement -> 'advances') + jsonb_array_length(settlement -> 'debts')
        not between 1 and 100
      or coalesce(jsonb_typeof(settlement -> 'line_id'), 'null') not in ('string', 'null')
      or coalesce(jsonb_typeof(settlement -> 'version'), 'null') not in ('number', 'null')
      or (coalesce(jsonb_typeof(settlement -> 'line_id'), 'null') = 'null')
        <> (coalesce(jsonb_typeof(settlement -> 'version'), 'null') = 'null')
      or coalesce(jsonb_typeof(settlement -> 'rest'), 'null') not in ('object', 'null')
      or exists (
        select 1
        from jsonb_array_elements((settlement -> 'advances') || (settlement -> 'debts')) as e (value)
        where jsonb_typeof(e.value) is distinct from 'object'
          or jsonb_typeof(e.value -> 'id') is distinct from 'string'
          or jsonb_typeof(e.value -> 'amount_cents') is distinct from 'number'
          or (e.value ->> 'amount_cents')::numeric <> trunc((e.value ->> 'amount_cents')::numeric)
          or (e.value ->> 'amount_cents')::numeric not between 1 and 100000000000
      )
    then
      raise exception 'invalid_settlement';
    end if;
    v_id := (settlement ->> 'id')::uuid;
    v_contact_id := (settlement ->> 'contact_id')::uuid;
    v_date := (settlement ->> 'movement_date')::date;
    v_line_id := (settlement ->> 'line_id')::uuid;
    v_version := (settlement ->> 'version')::int;
    v_rest := nullif(settlement -> 'rest', 'null'::jsonb);
    select coalesce(array_agg((e.value ->> 'id')::uuid order by e.ord), '{}'),
           coalesce(array_agg((e.value ->> 'amount_cents')::bigint order by e.ord), '{}')
    into v_advances, v_advance_cents
    from jsonb_array_elements(settlement -> 'advances') with ordinality as e (value, ord);
    select coalesce(array_agg((e.value ->> 'id')::uuid order by e.ord), '{}'),
           coalesce(array_agg((e.value ->> 'amount_cents')::bigint order by e.ord), '{}')
    into v_debts, v_debt_cents
    from jsonb_array_elements(settlement -> 'debts') with ordinality as e (value, ord);
    if (select count(distinct x) from unnest(v_advances || v_debts) as x)
      <> cardinality(v_advances) + cardinality(v_debts)
    then
      raise exception 'invalid_settlement';
    end if;
  exception
    when data_exception or raise_exception then
      raise exception 'invalid_settlement';
  end;

  <<op>>
  begin
    v_status := 'error';

    if exists (select 1 from public.person_settlements p where p.id = v_id) then
      v_status := 'unchanged';
      exit op;
    end if;

    if not exists (select 1 from public.contacts c where c.id = v_contact_id)
      or exists (
        select 1 from public.debts d
        where d.id = any (v_debts) and d.contact_id <> v_contact_id
      )
      -- Under the policies: only the persons of the caller.
      or exists (
        select 1
        from public.advances a
        join public.contacts c on c.id = a.contact_id
        where a.id = any (v_advances) and c.id <> v_contact_id
      )
    then
      v_error := 'contact_mismatch';
      exit op;
    end if;

    if v_date > current_date + 1 then
      v_error := 'movement_in_future';
      exit op;
    end if;

    v_net := (select coalesce(sum(x), 0) from unnest(v_advance_cents) as x)
      - (select coalesce(sum(x), 0) from unnest(v_debt_cents) as x);

    if v_line_id is not null then
      select l.* into v_line
      from public.transaction_lines l
      where l.id = v_line_id
        and l.paid_by_member_id = (select public.current_member_id())
        and public.can_edit_line(l.id)
      for update;
      if v_line.id is null or v_line.deleted_at is not null then
        v_line := null;
        v_error := 'not_found';
        exit op;
      end if;
      if v_line.version <> v_version then
        v_status := 'conflict';
        exit op;
      end if;
    end if;

    if (v_net = 0) <> (v_line_id is null)
      or (v_line_id is not null
          and (sign(v_net) <> sign(v_line.amount_cents) or abs(v_net) > abs(v_line.amount_cents)))
      or (v_rest is not null
          and (v_line_id is null or abs(v_net) = abs(v_line.amount_cents)))
    then
      v_error := 'not_balanced';
      exit op;
    end if;

    -- The same call still running: waits for it, then unique_violation.
    insert into public.person_settlements (id, member_id, contact_id)
    values (v_id, (select public.current_member_id()), v_contact_id);

    -- The two sides against each other, in order.
    while v_a <= cardinality(v_advances) and v_d <= cardinality(v_debts) loop
      v_part := least(v_advance_cents[v_a], v_debt_cents[v_d]);
      perform public.offset_items(
        v_id, v_advances[v_a], v_debts[v_d], v_part, v_date
      );
      v_advance_cents[v_a] := v_advance_cents[v_a] - v_part;
      v_debt_cents[v_d] := v_debt_cents[v_d] - v_part;
      if v_advance_cents[v_a] = 0 then
        v_a := v_a + 1;
      end if;
      if v_debt_cents[v_d] = 0 then
        v_d := v_d + 1;
      end if;
    end loop;

    -- What is left on one side, paid by the movement.
    v_left := abs(v_line.amount_cents);
    while v_a <= cardinality(v_advances) or v_d <= cardinality(v_debts) loop
      if v_net > 0 then
        v_part := v_advance_cents[v_a];
        v_last := v_a = cardinality(v_advances);
      else
        v_part := v_debt_cents[v_d];
        v_last := v_d = cardinality(v_debts);
      end if;
      v_new_id := case when v_part < v_left then gen_random_uuid() end;
      select l.version into v_version from public.transaction_lines l where l.id = v_line_id;
      if v_net > 0 then
        v_result := public.link_refund(
          v_line_id, v_version, v_advances[v_a], v_part, v_new_id,
          case when v_last then v_rest end
        );
        v_a := v_a + 1;
      else
        v_result := public.link_repayment(
          v_line_id, v_version, v_debts[v_d], v_part, v_new_id,
          case when v_last then v_rest end
        );
        v_d := v_d + 1;
      end if;
      if v_result ->> 'status' <> 'ok' then
        raise exception '%', coalesce(v_result ->> 'error', 'not_found');
      end if;
      insert into public.person_settlement_lines (line_id, settlement_id)
      values (coalesce(v_new_id, v_line_id), v_id);
      v_left := v_left - v_part;
    end loop;

    set constraints all immediate;
    set constraints all deferred;

    v_status := 'ok';
  exception
    when unique_violation then
      if exists (select 1 from public.person_settlements p where p.id = v_id) then
        v_status := 'unchanged';
        v_error := null;
      else
        v_status := 'error';
        v_error := 'not_found';
      end if;
    when others then
      get stacked diagnostics v_message = message_text;
      if v_message !~ '^[a-z][a-z0-9_]*$' then
        raise;
      end if;
      v_status := 'error';
      v_error := v_message;
  end;

  return jsonb_build_object(
    'status', v_status, 'error', v_error, 'version',
    (select l.version from public.transaction_lines l where l.id = v_line.id)
  );
end;
$$;

comment on function public.settle_person(jsonb) is
  'Closes advances and debts with a person together, with the movement that pays the difference. Returns {status, error, version}. Errors: invalid_settlement.';

revoke all on function public.settle_person(jsonb) from public, anon;
grant execute on function public.settle_person(jsonb) to authenticated;

-- "Annulla il pareggio": the offsets made together are deleted and every
-- item is open again for that amount; the lines of the movement that paid
-- the difference go back as just arrived (its rest, and what else is linked
-- to it, stay as they are). Undone already: unchanged. Returns {status, error, version}, version always
-- null. Errors: those of the refunds. Security definer: only who made it.
create function public.cancel_person_settlement(settlement_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_member_id uuid := public.current_member_id();
  v_offset public.debt_offsets%rowtype;
  v_line public.transaction_lines%rowtype;
  v_result jsonb;
  v_status text := 'unchanged';
  v_error text;
  v_message text;
begin
  begin
    perform 1
    from public.person_settlements p
    where p.id = cancel_person_settlement.settlement_id
      and p.member_id = v_member_id
    for update;
    if found then
      v_status := 'ok';

      for v_offset in
        select o.*
        from public.debt_offsets o
        where o.settlement_id = cancel_person_settlement.settlement_id
        order by o.id
      loop
        delete from public.advance_repayments r
        using public.transaction_lines l
        where l.id = r.line_id and l.transaction_id = v_offset.refund_transaction_id;
        update public.transactions t
        set deleted_at = now()
        where t.id in (v_offset.refund_transaction_id, v_offset.repayment_transaction_id);
      end loop;

      for v_line in
        select l.*
        from public.person_settlement_lines p
        join public.transaction_lines l on l.id = p.line_id
        where p.settlement_id = cancel_person_settlement.settlement_id
        order by l.id
      loop
        v_result := case when v_line.kind = 'refund'
          then public.cancel_refund(v_line.id, v_line.version)
          else public.cancel_repayment(v_line.id, v_line.version) end;
        if v_result ->> 'status' not in ('ok', 'unchanged') then
          raise exception '%', coalesce(v_result ->> 'error', 'not_found');
        end if;
      end loop;

      delete from public.person_settlements p
      where p.id = cancel_person_settlement.settlement_id;
    end if;

    set constraints all immediate;
    set constraints all deferred;
  exception
    when others then
      get stacked diagnostics v_message = message_text;
      if v_message !~ '^[a-z][a-z0-9_]*$' then
        raise;
      end if;
      v_status := 'error';
      v_error := v_message;
  end;

  return jsonb_build_object('status', v_status, 'error', v_error, 'version', null);
end;
$$;

comment on function public.cancel_person_settlement(uuid) is
  'Undoes a settlement with a person: its offsets, and the lines of its movement. Returns {status, error, version}.';

revoke all on function public.cancel_person_settlement(uuid) from public, anon;
grant execute on function public.cancel_person_settlement(uuid) to authenticated;
