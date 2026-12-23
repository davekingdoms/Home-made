-- Advances and refunds from a third person (docs/spec/schema.md, 11;
-- docs/spec/dettaglio.md, E4, E5.3 and "Rimborsi"; iteration 8).
--
-- An advance is open while written_off_at is null: its line has kind
-- 'advance' and the expected amount is the whole line (a smaller amount
-- splits the line). A refund is a whole line, of one advance only, never
-- over what is left. "Trasforma in spesa" makes what is left a normal
-- expense: the row stays, with written_off_at, and no longer links the line,
-- which can be classified again or become an advance again.
--
-- No new table or column. New functions, all security invoker (the policies
-- of the lines and of the advances are enough): save_advance, clear_advance,
-- link_refund, cancel_refund, save_cash_refund, write_off_advance. Changed:
-- is_line_linked, classify_lines (kind refund without advance),
-- delete_manual_movement (a refund in cash reopens its advance),
-- separate_manual_movement and apply_manual_matches (the advance follows
-- the movement merged into the imported one).

-- One advance at most for each line of a refund.
drop index public.advance_repayments_line_id;
alter table public.advance_repayments
  add constraint advance_repayments_line_id_key unique (line_id);

-- "Non rimborsabile" deletes the advance; E4 changes the person.
grant delete on table public.advances to authenticated;
grant update (contact_id) on table public.advances to authenticated;

create policy advances_delete_line on public.advances
  for delete to authenticated
  using (public.can_edit_line(line_id));

-- A refund is linked and unlinked by who received it.
alter policy advance_repayments_insert_line on public.advance_repayments
  with check (
    exists (select 1 from public.advances a where a.id = advance_id and public.can_edit_line(a.line_id))
    and exists (
      select 1 from public.transaction_lines l
      where l.id = line_id and l.paid_by_member_id = (select public.current_member_id())
    )
  );

alter policy advance_repayments_delete_line on public.advance_repayments
  using (
    exists (select 1 from public.advances a where a.id = advance_id and public.can_edit_line(a.line_id))
    and exists (
      select 1 from public.transaction_lines l
      where l.id = line_id and l.paid_by_member_id = (select public.current_member_id())
    )
  );

-- A new person of an advance is of the address book of who changes it; the
-- person already there may be of another member. Not security definer:
-- current_user is the role of the caller, and contacts has its policies.
create function public.check_app_advance_contact()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user = 'authenticated'
    and new.contact_id <> old.contact_id
    and not exists (select 1 from public.contacts c where c.id = new.contact_id)
  then
    raise exception 'contact_not_valid';
  end if;
  return new;
end;
$$;

revoke all on function public.check_app_advance_contact() from public, anon, authenticated;

create trigger advances_app_contact
  before update of contact_id on public.advances
  for each row execute function public.check_app_advance_contact();

-- Before a refund: the advance is locked (two refunds at the same time add
-- up one after the other) and still open. After any change of its refunds
-- the advance is updated: its version and updated_at tell the app.
create function public.lock_refunded_advance()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_advance public.advances%rowtype;
begin
  select a.* into v_advance
  from public.advances a
  where a.id = new.advance_id
  for update;
  if v_advance.written_off_at is not null then
    raise exception 'advance_not_open';
  end if;
  return new;
end;
$$;

create trigger advance_repayments_lock_advance
  before insert or update on public.advance_repayments
  for each row execute function public.lock_refunded_advance();

create function public.touch_refunded_advance()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op <> 'INSERT' then
    update public.advances a set updated_at = now() where a.id = old.advance_id;
  end if;
  if tg_op <> 'DELETE' then
    update public.advances a set updated_at = now() where a.id = new.advance_id;
  end if;
  return null;
end;
$$;

create trigger advance_repayments_touch_advance
  after insert or update or delete on public.advance_repayments
  for each row execute function public.touch_refunded_advance();

-- The refunds of an advance have together, for each member, the cents that
-- the line of the advance would have for that amount (split_cents, ties to
-- who paid it): once all is back the shares cancel out and no cent stays in
-- the balances, whatever the number of refunds. The cents that do not
-- divide go to one or more members, as for every line. The refund line_id
-- gets the difference from the other refunds.
create function public.settle_refund_shares(advance_id uuid, line_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_advance_line public.transaction_lines%rowtype;
  v_household_id uuid;
  v_weights jsonb;
  v_refunded bigint;
begin
  select l.* into v_advance_line
  from public.advances a
  join public.transaction_lines l on l.id = a.line_id
  where a.id = settle_refund_shares.advance_id
  for update of a;

  select l.household_id into v_household_id
  from public.transaction_lines l
  where l.id = settle_refund_shares.line_id;

  select jsonb_agg(jsonb_build_object('member_id', s.member_id, 'weight', s.weight))
  into v_weights
  from public.line_shares s
  where s.line_id = v_advance_line.id;

  select sum(r.amount_cents) into v_refunded
  from public.advance_repayments r
  where r.advance_id = settle_refund_shares.advance_id;

  delete from public.line_shares s where s.line_id = settle_refund_shares.line_id;

  insert into public.line_shares (line_id, member_id, household_id, weight, amount_cents)
  select settle_refund_shares.line_id, c.member_id, v_household_id, (w ->> 'weight')::numeric,
         c.amount_cents - coalesce((
           select sum(s.amount_cents)
           from public.advance_repayments r
           join public.line_shares s on s.line_id = r.line_id
           where r.advance_id = settle_refund_shares.advance_id
             and r.line_id <> settle_refund_shares.line_id
             and s.member_id = c.member_id
         ), 0)
  from public.split_cents(v_refunded, v_weights, v_advance_line.paid_by_member_id) c
  join jsonb_array_elements(v_weights) as w on (w ->> 'member_id')::uuid = c.member_id;
end;
$$;

revoke all on function public.settle_refund_shares(uuid, uuid) from public, anon, authenticated;

-- As before, but the cents come from settle_refund_shares.
create or replace function public.copy_advance_shares()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_household_id uuid;
  v_member_id uuid;
begin
  select l.household_id into v_household_id
  from public.transaction_lines l
  where l.id = new.line_id;

  if v_household_id is distinct from (
    select l.household_id
    from public.advances a
    join public.transaction_lines l on l.id = a.line_id
    where a.id = new.advance_id
  ) then
    raise exception 'the refund is of the household of the advance'
      using errcode = 'check_violation';
  end if;

  for v_member_id in
    select s.member_id
    from public.advances a
    join public.line_shares s on s.line_id = a.line_id
    where a.id = new.advance_id
  loop
    perform public.check_active_member(v_member_id, v_household_id);
  end loop;

  perform public.settle_refund_shares(new.advance_id, new.line_id);
  return null;
end;
$$;

-- A refund undone: the largest of the others takes the difference, so they
-- still add up to the shares of their total.
create function public.settle_remaining_refunds()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_line_id uuid;
begin
  select r.line_id into v_line_id
  from public.advance_repayments r
  where r.advance_id = old.advance_id
  order by r.amount_cents desc, r.line_id
  limit 1;
  if v_line_id is not null then
    perform public.settle_refund_shares(old.advance_id, v_line_id);
  end if;
  return null;
end;
$$;

revoke all on function public.settle_remaining_refunds() from public, anon, authenticated;

create trigger advance_repayments_settle_remaining
  after delete on public.advance_repayments
  for each row execute function public.settle_remaining_refunds();

-- At the end of the transaction, for a line not deleted of a movement not
-- deleted:
--   - kind advance if and only if it has an open advance, of the whole
--     line: an outflow in EUR (invalid_advance); an advance made a normal
--     expense (written_off_at) has no refunds;
--   - the refunds of the advance are not over it (refund_exceeds_residual);
--   - in a refund: kind refund, an inflow in EUR, the whole line
--     (invalid_refund).
-- A line in a refund, or with a refunded advance, is not deleted
-- (line_linked).
create function public.check_line_advance(line_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_line public.transaction_lines%rowtype;
  v_transaction public.transactions%rowtype;
  v_advance public.advances%rowtype;
  v_repayment public.advance_repayments%rowtype;
  v_refunded bigint;
begin
  select l.* into v_line
  from public.transaction_lines l
  where l.id = check_line_advance.line_id;
  if v_line.id is null then
    return;
  end if;

  select t.* into v_transaction from public.transactions t where t.id = v_line.transaction_id;
  select a.* into v_advance from public.advances a where a.line_id = v_line.id;
  select r.* into v_repayment from public.advance_repayments r where r.line_id = v_line.id;
  select coalesce(sum(r.amount_cents), 0) into v_refunded
  from public.advance_repayments r
  where r.advance_id = v_advance.id;

  if v_line.deleted_at is not null or v_transaction.deleted_at is not null then
    if v_repayment.line_id is not null or v_refunded > 0 then
      raise exception 'line_linked';
    end if;
    return;
  end if;

  if (v_line.kind is not distinct from 'advance')
    <> (v_advance.id is not null and v_advance.written_off_at is null)
  then
    raise exception 'invalid_advance';
  end if;

  if v_line.kind = 'advance' and (
    v_advance.expected_cents <> -v_line.amount_cents or v_transaction.currency <> 'EUR'
  ) then
    raise exception 'invalid_advance';
  end if;

  -- Closed with written_off_at only without refunds: with them the line is
  -- split (write_off_advance).
  if v_advance.written_off_at is not null and v_refunded > 0 then
    raise exception 'invalid_advance';
  end if;

  if v_refunded > v_advance.expected_cents then
    raise exception 'refund_exceeds_residual';
  end if;

  if v_repayment.line_id is not null and (
    v_line.kind is distinct from 'refund'
    or v_repayment.amount_cents <> v_line.amount_cents
    or v_transaction.currency <> 'EUR'
  ) then
    raise exception 'invalid_refund';
  end if;
end;
$$;

create function public.check_line_advance_trigger()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_table_name = 'transactions' then
    perform public.check_line_advance(l.id)
    from public.transaction_lines l
    where l.transaction_id = new.id;
  elsif tg_table_name = 'transaction_lines' then
    perform public.check_line_advance(new.id);
  elsif tg_table_name = 'advances' then
    if tg_op <> 'INSERT' then
      perform public.check_line_advance(old.line_id);
    end if;
    if tg_op <> 'DELETE' then
      perform public.check_line_advance(new.line_id);
    end if;
  else
    if tg_op <> 'INSERT' then
      perform public.check_line_advance(old.line_id);
    end if;
    if tg_op <> 'DELETE' then
      perform public.check_line_advance(new.line_id);
      perform public.check_line_advance(a.line_id)
      from public.advances a
      where a.id = new.advance_id;
    end if;
  end if;
  return null;
end;
$$;

create constraint trigger transactions_check_advances
  after update of deleted_at, currency on public.transactions
  deferrable initially deferred
  for each row
  when (new.deleted_at is distinct from old.deleted_at or new.currency <> old.currency)
  execute function public.check_line_advance_trigger();

create constraint trigger transaction_lines_check_advance
  after insert or update of kind, amount_cents, deleted_at on public.transaction_lines
  deferrable initially deferred
  for each row execute function public.check_line_advance_trigger();

create constraint trigger advances_check_line
  after insert or update or delete on public.advances
  deferrable initially deferred
  for each row execute function public.check_line_advance_trigger();

create constraint trigger advance_repayments_check_line
  after insert or update or delete on public.advance_repayments
  deferrable initially deferred
  for each row execute function public.check_line_advance_trigger();

revoke all on function public.lock_refunded_advance() from public, anon, authenticated;
revoke all on function public.touch_refunded_advance() from public, anon, authenticated;
revoke all on function public.check_line_advance(uuid) from public, anon, authenticated;
revoke all on function public.check_line_advance_trigger() from public, anon, authenticated;

-- As before, but an advance made a normal expense no longer links its line.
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
    from public.transaction_lines l
    where l.id = is_line_linked.line_id
      and public.can_edit_line(l.id)
  ), false)
$$;

-- What a third person still has to give back for an advance; 0 when closed.
-- Under the policies of the caller.
create function public.advance_residual(advance_id uuid)
returns bigint
language sql
stable
set search_path = ''
as $$
  select case when a.written_off_at is null
    then a.expected_cents - coalesce(
      (select sum(r.amount_cents) from public.advance_repayments r where r.advance_id = a.id), 0
    )::bigint
    else 0 end
  from public.advances a
  where a.id = advance_residual.advance_id
$$;

comment on function public.advance_residual(uuid) is
  'What a third person still has to give back for an advance the caller sees; 0 when closed.';

revoke all on function public.advance_residual(uuid) from public, anon;
grant execute on function public.advance_residual(uuid) to authenticated;

-- Why the caller cannot use a category for an expense, null when they can.
-- An archived one is fine only if it is current_id, already on the line.
create function public.expense_category_error(category_id uuid, current_id uuid)
returns text
language sql
stable
set search_path = ''
as $$
  select case
    when c.id is null then 'personal_category_not_owned'
    when c.kind <> 'expense' then 'category_kind_mismatch'
    when c.archived_at is not null and c.id is distinct from expense_category_error.current_id
      then 'category_archived'
  end
  from (select expense_category_error.category_id as id) asked
  left join public.categories c on c.id = asked.id
$$;

revoke all on function public.expense_category_error(uuid, uuid) from public, anon;
grant execute on function public.expense_category_error(uuid, uuid) to authenticated;

-- E4: a line becomes an advance, or an open advance changes. advance = {
--   line_id, version: of the line the sheet was opened on,
--   contact_id: a person of the caller's address book, not archived (or
--     the one the advance already has),
--   expected_cents: > 0; smaller than the line, the line is split: the
--     advance is a new line and the rest stays as it was,
--   advance_line_id: uuid of that new line, generated on the device; null
--     for the whole line,
--   category_id (optional, of expenses), shares (as classify_lines),
--   tag_ids
-- }.
-- Only an outflow in EUR without other links. Who is only involved: only
-- the whole line; an installment is not split. An open advance keeps its amount (remove it and make it
-- again); after the first refund its shares do not change. Returns
-- {status, error, version}, with the version of the line of the advance.
-- Errors: not_found, line_linked, kind_not_allowed,
-- currency_not_supported, invalid_amount, split_not_allowed,
-- contact_not_valid, advance_has_refunds, and those of classify_lines for
-- category, tags and shares. Errors raised: invalid_advance.
create function public.save_advance(advance jsonb)
returns jsonb
language plpgsql
set search_path = ''
as $$
declare
  v_line public.transaction_lines%rowtype;
  v_target public.transaction_lines%rowtype;
  v_existing public.advances%rowtype;
  v_line_id uuid;
  v_new_id uuid;
  v_contact_id uuid;
  v_category_id uuid;
  v_expected bigint;
  v_version int;
  v_tags uuid[];
  v_current_tags uuid[];
  v_weights jsonb;
  v_current_weights jsonb;
  v_same_shares boolean;
  v_status text;
  v_error text;
  v_message text;
begin
  -- Shape and types, before writing anything.
  begin
    if jsonb_typeof(save_advance.advance) is distinct from 'object'
      or exists (
        select 1 from jsonb_object_keys(save_advance.advance) as k (key)
        where k.key not in (
          'line_id', 'version', 'contact_id', 'expected_cents', 'advance_line_id',
          'category_id', 'shares', 'tag_ids'
        )
      )
      or jsonb_typeof(advance -> 'line_id') is distinct from 'string'
      or jsonb_typeof(advance -> 'version') is distinct from 'number'
      or jsonb_typeof(advance -> 'contact_id') is distinct from 'string'
      or jsonb_typeof(advance -> 'expected_cents') is distinct from 'number'
      or coalesce(jsonb_typeof(advance -> 'advance_line_id'), 'null') not in ('string', 'null')
      or coalesce(jsonb_typeof(advance -> 'category_id'), 'null') not in ('string', 'null')
      or jsonb_typeof(advance -> 'tag_ids') is distinct from 'array'
      or exists (
        select 1 from jsonb_array_elements(advance -> 'tag_ids') as t (value)
        where jsonb_typeof(t.value) is distinct from 'string'
      )
    then
      raise exception 'invalid_advance';
    end if;

    v_line_id := (advance ->> 'line_id')::uuid;
    v_version := (advance ->> 'version')::int;
    v_contact_id := (advance ->> 'contact_id')::uuid;
    v_expected := (advance ->> 'expected_cents')::bigint;
    v_new_id := (advance ->> 'advance_line_id')::uuid;
    v_category_id := (advance ->> 'category_id')::uuid;
    v_tags := array(
      select distinct t.value::uuid
      from jsonb_array_elements_text(advance -> 'tag_ids') as t (value)
      order by 1
    );
    if (advance ->> 'expected_cents')::numeric <> v_expected or v_new_id = v_line_id then
      raise exception 'invalid_advance';
    end if;
    perform public.classification_weights(advance -> 'shares', null, null);
  exception
    when data_exception or raise_exception then
      raise exception 'invalid_advance';
  end;

  <<op>>
  begin
    select l.* into v_line
    from public.transaction_lines l
    where l.id = v_line_id
      and public.can_edit_line(l.id)
    for update;

    v_status := 'error';
    if v_line.id is null
      or v_line.deleted_at is not null
      or exists (
        select 1 from public.transactions t
        where t.id = v_line.transaction_id and t.deleted_at is not null
      )
    then
      v_error := 'not_found';
      exit op;
    end if;
    v_target := v_line;

    -- The same split sent twice: the line of the advance is already there.
    if v_new_id is not null and exists (
      select 1
      from public.transaction_lines l
      join public.advances a on a.line_id = l.id
      where l.id = v_new_id
        and l.transaction_id = v_line.transaction_id
        and a.expected_cents = v_expected
    ) then
      select l.* into v_target from public.transaction_lines l where l.id = v_new_id;
      v_status := 'unchanged';
      exit op;
    end if;

    v_weights := public.classification_weights(
      advance -> 'shares', v_line.movement_date, v_line.paid_by_member_id
    );
    v_current_tags := array(
      select lt.tag_id from public.line_tags lt where lt.line_id = v_line.id order by 1
    );
    select jsonb_agg(jsonb_build_object('member_id', s.member_id, 'weight', s.weight))
    into v_current_weights
    from public.line_shares s
    where s.line_id = v_line.id;
    v_same_shares := public.weights_equivalent(v_current_weights, v_weights);

    select a.* into v_existing from public.advances a where a.line_id = v_line.id for update;

    if v_line.kind = 'advance'
      and v_existing.contact_id = v_contact_id
      and v_existing.expected_cents = v_expected
      and v_line.category_id is not distinct from v_category_id
      and v_current_tags = v_tags
      and v_same_shares
    then
      v_status := 'unchanged';
      exit op;
    end if;

    if v_line.version <> v_version then
      v_status := 'conflict';
      exit op;
    end if;

    if v_line.kind is distinct from 'advance' and public.is_line_linked(v_line.id) then
      v_error := 'line_linked';
      exit op;
    end if;

    if v_line.amount_cents >= 0 then
      v_error := 'kind_not_allowed';
      exit op;
    end if;

    -- The currency is on the transaction, which who is only involved does
    -- not see: for them the deferred check says it (invalid_advance).
    if exists (
      select 1 from public.transactions t
      where t.id = v_line.transaction_id and t.currency <> 'EUR'
    ) then
      v_error := 'currency_not_supported';
      exit op;
    end if;

    if v_expected not between 1 and -v_line.amount_cents
      or (v_expected < -v_line.amount_cents) <> (v_new_id is not null)
      or (v_line.kind = 'advance' and v_expected <> v_existing.expected_cents)
    then
      v_error := 'invalid_amount';
      exit op;
    end if;

    if v_new_id is not null
      and (
        v_line.installment_plan_id is not null
        or not public.can_see_transaction(v_line.transaction_id)
      )
    then
      v_error := 'split_not_allowed';
      exit op;
    end if;

    if v_existing.contact_id is distinct from v_contact_id and not exists (
      select 1 from public.contacts c where c.id = v_contact_id and c.archived_at is null
    ) then
      v_error := 'contact_not_valid';
      exit op;
    end if;

    if v_line.kind = 'advance' and not v_same_shares and exists (
      select 1 from public.advance_repayments r where r.advance_id = v_existing.id
    ) then
      v_error := 'advance_has_refunds';
      exit op;
    end if;

    if v_category_id is not null then
      v_error := public.expense_category_error(v_category_id, v_line.category_id);
      if v_error is not null then
        exit op;
      end if;
    end if;

    if (select count(*) from public.tags t where t.id = any(v_tags)) <> cardinality(v_tags) then
      v_error := 'personal_tag_not_owned';
      exit op;
    end if;

    if jsonb_array_length(v_weights) = 0 then
      v_error := 'no_members';
      exit op;
    end if;

    if v_new_id is not null then
      perform public.split_line(
        v_line.id,
        jsonb_build_array(jsonb_build_object('id', v_new_id, 'amount_cents', -v_expected))
      );
      select l.* into v_target from public.transaction_lines l where l.id = v_new_id;
      v_existing := null;
      v_same_shares := false;
    end if;

    update public.transaction_lines l
    set kind = 'advance',
        category_id = v_category_id,
        deductible_730 = false,
        excluded_from_budget = false
    where l.id = v_target.id;

    -- A new category brings its 730 flag (check_app_line_update).
    update public.transaction_lines l
    set deductible_730 = false
    where l.id = v_target.id and l.deductible_730;

    delete from public.line_tags lt
    where lt.line_id = v_target.id and lt.tag_id <> all(v_tags);
    insert into public.line_tags (line_id, tag_id)
    select v_target.id, t.tag_id from unnest(v_tags) as t (tag_id)
    on conflict do nothing;

    if v_existing.id is null then
      insert into public.advances (line_id, contact_id, expected_cents)
      values (v_target.id, v_contact_id, v_expected);
    else
      -- Also an advance made an expense, open again.
      if v_existing.contact_id <> v_contact_id then
        update public.advances a set contact_id = v_contact_id where a.id = v_existing.id;
      end if;
      update public.advances a
      set expected_cents = v_expected,
          written_off_at = null
      where a.id = v_existing.id;
    end if;

    -- The shares last: who is only involved may leave themselves out, and
    -- then no longer sees the line.
    select l.version into v_version from public.transaction_lines l where l.id = v_target.id;
    if not v_same_shares then
      perform public.set_line_shares(v_target.id, v_weights);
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
      v_target := v_line;
  end;

  if v_status <> 'ok' then
    select l.version into v_version from public.transaction_lines l where l.id = v_target.id;
  end if;

  return jsonb_build_object('status', v_status, 'error', v_error, 'version', v_version);
end;
$$;

comment on function public.save_advance(jsonb) is
  'E4: makes a line (or a part of it) an advance for a person outside the household, or changes an open one; returns {status, error, version}. Errors: invalid_advance.';

revoke all on function public.save_advance(jsonb) from public, anon;
grant execute on function public.save_advance(jsonb) to authenticated;

-- E4 "Non rimborsabile": the advance is deleted and the line goes back to an
-- expense, or to be classified when it has no category. Only without
-- refunds. Without an open advance: unchanged. Errors: not_found,
-- advance_has_refunds.
create function public.clear_advance(line_id uuid, version int)
returns jsonb
language plpgsql
set search_path = ''
as $$
declare
  v_line public.transaction_lines%rowtype;
  v_advance public.advances%rowtype;
  v_status text;
  v_error text;
  v_message text;
begin
  <<op>>
  begin
    select l.* into v_line
    from public.transaction_lines l
    where l.id = clear_advance.line_id
      and public.can_edit_line(l.id)
    for update;

    v_status := 'error';
    if v_line.id is null or v_line.deleted_at is not null then
      v_error := 'not_found';
      exit op;
    end if;

    if v_line.kind is distinct from 'advance' then
      v_status := 'unchanged';
      exit op;
    end if;

    if v_line.version <> clear_advance.version then
      v_status := 'conflict';
      exit op;
    end if;

    select a.* into v_advance from public.advances a where a.line_id = v_line.id for update;
    if exists (select 1 from public.advance_repayments r where r.advance_id = v_advance.id) then
      v_error := 'advance_has_refunds';
      exit op;
    end if;

    delete from public.advances a where a.id = v_advance.id;

    update public.transaction_lines l
    set kind = case when l.category_id is null then null else 'expense' end,
        deductible_730 = coalesce(
          (select c.deductible_730_default from public.categories c where c.id = l.category_id),
          false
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

comment on function public.clear_advance(uuid, int) is
  'E4 "Non rimborsabile": deletes an advance without refunds, its line is an expense again. Returns {status, error, version}.';

revoke all on function public.clear_advance(uuid, int) from public, anon;
grant execute on function public.clear_advance(uuid, int) to authenticated;

-- E5.3 "Abbina a un anticipo" and C3 "Abbina un movimento arrivato": a line
-- of an inflow of the caller becomes the refund of an advance, with the
-- shares of the advance (copy_advance_shares). amount_cents is how much of
-- the line is the refund, not over what is left. Smaller than the line, the
-- line is split: the refund is a new line, refund_line_id (uuid generated
-- on the device, null for the whole line), and the rest stays as it was
-- or, with rest = {category_id, shares, tag_ids}, becomes an income
-- (classify_lines). Returns {status, error, version}, with the version of
-- the line of the refund. unchanged: that line is already a refund of that
-- advance. Errors: not_found, line_linked, kind_not_allowed (an outflow),
-- currency_not_supported, invalid_amount, advance_not_found,
-- advance_not_open, refund_exceeds_residual, member_not_eligible, and those
-- of classify_lines for the rest.
create function public.link_refund(
  line_id uuid,
  version int,
  advance_id uuid,
  amount_cents bigint,
  refund_line_id uuid default null,
  rest jsonb default null
)
returns jsonb
language plpgsql
set search_path = ''
as $$
declare
  v_line public.transaction_lines%rowtype;
  v_transaction public.transactions%rowtype;
  v_advance public.advances%rowtype;
  v_target_id uuid := coalesce(link_refund.refund_line_id, link_refund.line_id);
  v_result jsonb;
  v_status text;
  v_error text;
  v_message text;
begin
  <<op>>
  begin
    select l.* into v_line
    from public.transaction_lines l
    where l.id = link_refund.line_id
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
      from public.advance_repayments r
      join public.transaction_lines l on l.id = r.line_id
      where r.line_id = v_target_id
        and r.advance_id = link_refund.advance_id
        and r.amount_cents = link_refund.amount_cents
        and l.transaction_id = v_line.transaction_id
    ) then
      v_status := 'unchanged';
      exit op;
    end if;

    v_target_id := v_line.id;
    if v_line.version <> link_refund.version then
      v_status := 'conflict';
      exit op;
    end if;

    if public.is_line_linked(v_line.id) then
      v_error := 'line_linked';
      exit op;
    end if;

    if v_line.amount_cents <= 0 then
      v_error := 'kind_not_allowed';
      exit op;
    end if;

    if v_transaction.currency <> 'EUR' then
      v_error := 'currency_not_supported';
      exit op;
    end if;

    if link_refund.amount_cents is null
      or link_refund.amount_cents not between 1 and v_line.amount_cents
      or (link_refund.amount_cents < v_line.amount_cents)
        <> (link_refund.refund_line_id is not null)
      or (link_refund.rest is not null and link_refund.refund_line_id is null)
    then
      v_error := 'invalid_amount';
      exit op;
    end if;

    select a.* into v_advance
    from public.advances a
    where a.id = link_refund.advance_id
      and public.can_edit_line(a.line_id)
    for update;
    if v_advance.id is null then
      v_error := 'advance_not_found';
      exit op;
    end if;
    if public.advance_residual(v_advance.id) = 0 then
      v_error := 'advance_not_open';
      exit op;
    end if;
    if link_refund.amount_cents > public.advance_residual(v_advance.id) then
      v_error := 'refund_exceeds_residual';
      exit op;
    end if;

    if link_refund.refund_line_id is not null then
      v_target_id := link_refund.refund_line_id;
      perform public.split_line(
        v_line.id,
        jsonb_build_array(jsonb_build_object(
          'id', link_refund.refund_line_id, 'amount_cents', link_refund.amount_cents
        ))
      );
    end if;

    update public.transaction_lines l
    set kind = 'refund',
        category_id = null,
        deductible_730 = false,
        excluded_from_budget = false
    where l.id = v_target_id;

    delete from public.line_tags lt where lt.line_id = v_target_id;

    insert into public.advance_repayments (advance_id, line_id, amount_cents)
    values (v_advance.id, v_target_id, link_refund.amount_cents);

    if link_refund.rest is not null then
      v_result := public.classify_lines(jsonb_build_array(jsonb_build_object(
        'line_id', v_line.id,
        'version', (select l.version from public.transaction_lines l where l.id = v_line.id),
        'kind', 'income',
        'category_id', rest -> 'category_id',
        'shares', rest -> 'shares',
        'tag_ids', coalesce(rest -> 'tag_ids', '[]'::jsonb),
        'deductible_730', false,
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

comment on function public.link_refund(uuid, int, uuid, bigint, uuid, jsonb) is
  'E5.3 and C3: makes a line of the caller, or a part of it, the refund of an advance. Returns {status, error, version}.';

revoke all on function public.link_refund(uuid, int, uuid, bigint, uuid, jsonb) from public, anon;
grant execute on function public.link_refund(uuid, int, uuid, bigint, uuid, jsonb) to authenticated;

-- E1.11 "Annulla il rimborso": the line of a refund goes back as just
-- arrived and the advance is open again for that amount. Only who received
-- it. Not in a refund: unchanged. Errors: not_found.
create function public.cancel_refund(line_id uuid, version int)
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
    where l.id = cancel_refund.line_id
      and l.paid_by_member_id = (select public.current_member_id())
      and public.can_see_transaction(l.transaction_id)
    for update;

    v_status := 'error';
    if v_line.id is null or v_line.deleted_at is not null then
      v_line := null;
      v_error := 'not_found';
      exit op;
    end if;

    if not exists (select 1 from public.advance_repayments r where r.line_id = v_line.id) then
      v_status := 'unchanged';
      exit op;
    end if;

    if v_line.version <> cancel_refund.version then
      v_status := 'conflict';
      exit op;
    end if;

    delete from public.advance_repayments r where r.line_id = v_line.id;

    update public.transaction_lines l
    set kind = null,
        category_id = null,
        deductible_730 = false,
        excluded_from_budget = false
    where l.id = v_line.id;

    perform public.set_line_shares(
      v_line.id,
      jsonb_build_array(jsonb_build_object('member_id', v_line.paid_by_member_id, 'weight', 1))
    );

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

comment on function public.cancel_refund(uuid, int) is
  'E1.11: unlinks a refund from its advance, its line as just arrived. Returns {status, error, version}.';

revoke all on function public.cancel_refund(uuid, int) from public, anon;
grant execute on function public.cancel_refund(uuid, int) to authenticated;

-- C3 "Ricevuto in contanti": a manual movement of kind refund on the cash
-- of the caller, linked to the advance (link_refund). id is generated on
-- the device: the same id twice is unchanged. The description is the name
-- of the person. Returns {status, error, version} with the version of the
-- transaction. Errors: member_not_eligible, account_not_allowed (no cash, or
-- archived), movement_in_future, movement_before_start_date, invalid_amount,
-- invalid_movement_id (an id already used for something else) and those of link_refund.
create function public.save_cash_refund(
  id uuid,
  advance_id uuid,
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
      join public.advance_repayments r on r.line_id = l.id
      where t.id = save_cash_refund.id
        and t.entered_by_member_id = v_me.id
        and r.advance_id = save_cash_refund.advance_id
    ) then
      v_status := 'unchanged';
      exit op;
    end if;

    if save_cash_refund.id is null
      or save_cash_refund.amount_cents is null
      or save_cash_refund.amount_cents not between 1 and 100000000000
    then
      v_error := 'invalid_amount';
      exit op;
    end if;

    if save_cash_refund.movement_date is null
      or save_cash_refund.movement_date > current_date + 1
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
      save_cash_refund.id, v_me.household_id, v_cash.id, 'manual', v_me.id, v_me.id,
      save_cash_refund.movement_date, save_cash_refund.amount_cents, 'EUR',
      (select a.contact_name from public.advances a where a.id = save_cash_refund.advance_id)
    );

    v_result := public.link_refund(
      (select l.id from public.transaction_lines l where l.transaction_id = save_cash_refund.id),
      1, save_cash_refund.advance_id, save_cash_refund.amount_cents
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
        join public.advance_repayments r on r.line_id = l.id
        where t.id = save_cash_refund.id
          and t.entered_by_member_id = v_me.id
          and r.advance_id = save_cash_refund.advance_id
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
    (select t.version from public.transactions t where t.id = save_cash_refund.id)
  );
end;
$$;

comment on function public.save_cash_refund(uuid, uuid, bigint, date) is
  'C3 "Ricevuto in contanti": a refund of an advance on the cash of the caller, idempotent for its id. Returns {status, error, version}.';

revoke all on function public.save_cash_refund(uuid, uuid, bigint, date) from public, anon;
grant execute on function public.save_cash_refund(uuid, uuid, bigint, date) to authenticated;

-- C3 "Trasforma in spesa": what is left of an advance becomes a normal
-- expense with category_id, the shares and the tags of the advance. version
-- is of the advance (a refund arrived meanwhile is a conflict). Without
-- refunds the whole line becomes the expense and the advance is closed with
-- written_off_at. With refunds the line is split: the expense is a new
-- line, expense_line_id (uuid generated on the device), and the advance
-- stays closed for what came back; only who paid splits, and never an
-- installment. Returns {status,
-- error, version} with the version of the advance. Already closed:
-- unchanged. Errors: not_found, split_not_allowed, invalid_line_id, and
-- those of classify_lines for the category.
create function public.write_off_advance(
  advance_id uuid,
  version int,
  category_id uuid,
  expense_line_id uuid default null
)
returns jsonb
language plpgsql
set search_path = ''
as $$
declare
  v_advance public.advances%rowtype;
  v_line public.transaction_lines%rowtype;
  v_residual bigint;
  v_target_id uuid;
  v_status text;
  v_error text;
  v_message text;
begin
  <<op>>
  begin
    -- The line first, as the other functions.
    select l.* into v_line
    from public.transaction_lines l
    where l.id = (
      select a.line_id from public.advances a where a.id = write_off_advance.advance_id
    )
      and public.can_edit_line(l.id)
    for update;
    select a.* into v_advance
    from public.advances a
    where a.id = write_off_advance.advance_id and a.line_id = v_line.id
    for update;

    v_status := 'error';
    if v_advance.id is null or v_line.deleted_at is not null then
      v_error := 'not_found';
      exit op;
    end if;

    v_residual := public.advance_residual(v_advance.id);
    if v_residual = 0 then
      v_status := 'unchanged';
      exit op;
    end if;

    if v_advance.version <> write_off_advance.version then
      v_status := 'conflict';
      exit op;
    end if;

    v_error := case when write_off_advance.category_id is null then 'category_required'
      else public.expense_category_error(write_off_advance.category_id, v_line.category_id) end;
    if v_error is not null then
      exit op;
    end if;

    if v_residual = v_advance.expected_cents then
      v_target_id := v_line.id;
      update public.advances a set written_off_at = now() where a.id = v_advance.id;
    else
      if v_line.installment_plan_id is not null
        or not public.can_see_transaction(v_line.transaction_id)
      then
        v_error := 'split_not_allowed';
        exit op;
      end if;
      v_target_id := write_off_advance.expense_line_id;
      if v_target_id is null
        or exists (select 1 from public.transaction_lines l where l.id = v_target_id)
      then
        v_error := 'invalid_line_id';
        exit op;
      end if;
      perform public.split_line(
        v_line.id,
        jsonb_build_array(jsonb_build_object('id', v_target_id, 'amount_cents', -v_residual))
      );
      update public.advances a
      set expected_cents = v_advance.expected_cents - v_residual
      where a.id = v_advance.id;
    end if;

    -- The shares stay as they are, also of a member who left meanwhile.
    update public.transaction_lines l
    set kind = 'expense',
        category_id = write_off_advance.category_id
    where l.id = v_target_id;

    update public.transaction_lines l
    set deductible_730 = c.deductible_730_default
    from public.categories c
    where l.id = v_target_id
      and c.id = l.category_id
      and l.deductible_730 <> c.deductible_730_default;

    if v_target_id <> v_line.id then
      insert into public.line_tags (line_id, tag_id)
      select v_target_id, lt.tag_id from public.line_tags lt where lt.line_id = v_line.id;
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
    (select a.version from public.advances a where a.id = v_advance.id)
  );
end;
$$;

comment on function public.write_off_advance(uuid, int, uuid, uuid) is
  'C3 "Trasforma in spesa": what is left of an advance becomes a normal expense. Returns {status, error, version}.';

revoke all on function public.write_off_advance(uuid, int, uuid, uuid) from public, anon;
grant execute on function public.write_off_advance(uuid, int, uuid, uuid) to authenticated;

-- As before, but the shares of a refund, and of an advance with refunds, do
-- not change (line_linked).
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
  if exists (
    select 1
    from public.advance_repayments r
    join public.advances a on a.id = r.advance_id
    where v_line.id in (r.line_id, a.line_id)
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

-- As before, with the kind refund without advance: "Spesa prima dell'inizio"
-- (E5.3), a third person gives back something paid before the start date.
-- Only an inflow, only who sees the transaction, no category
-- (category_kind_mismatch), always out of the budget, any shares.
create or replace function public.classify_lines(ops jsonb)
returns jsonb
language plpgsql
set search_path = ''
as $$
declare
  v_op jsonb;
  v_result jsonb := '[]'::jsonb;
  v_line_id uuid;
  v_line public.transaction_lines%rowtype;
  v_category public.categories%rowtype;
  v_kind text;
  v_category_id uuid;
  v_deductible boolean;
  v_excluded boolean;
  v_tags uuid[];
  v_current_tags uuid[];
  v_weights jsonb;
  v_current_weights jsonb;
  v_owner boolean;
  v_status text;
  v_error text;
  v_version int;
  v_message text;
begin
  -- Shape and types of every item, before writing anything.
  begin
    if jsonb_typeof(classify_lines.ops) is distinct from 'array'
      or jsonb_array_length(classify_lines.ops) not between 1 and 500
    then
      raise exception 'invalid_ops';
    end if;
    for v_op in select e.value from jsonb_array_elements(classify_lines.ops) as e (value) loop
      if jsonb_typeof(v_op) is distinct from 'object'
        or exists (
          select 1 from jsonb_object_keys(v_op) as k (key)
          where k.key not in (
            'line_id', 'version', 'kind', 'category_id', 'shares', 'tag_ids',
            'deductible_730', 'excluded_from_budget'
          )
        )
        or jsonb_typeof(v_op -> 'line_id') is distinct from 'string'
        or jsonb_typeof(v_op -> 'version') is distinct from 'number'
        or jsonb_typeof(v_op -> 'kind') is distinct from 'string'
        or coalesce(jsonb_typeof(v_op -> 'category_id'), 'null') not in ('string', 'null')
        or jsonb_typeof(v_op -> 'tag_ids') is distinct from 'array'
        or coalesce(jsonb_typeof(v_op -> 'deductible_730'), 'null') not in ('boolean', 'null')
        or jsonb_typeof(v_op -> 'excluded_from_budget') is distinct from 'boolean'
        or exists (
          select 1 from jsonb_array_elements(v_op -> 'tag_ids') as t (value)
          where jsonb_typeof(t.value) is distinct from 'string'
        )
      then
        raise exception 'invalid_ops';
      end if;
      perform (v_op ->> 'line_id')::uuid,
        (v_op ->> 'version')::int,
        (v_op ->> 'category_id')::uuid,
        (select array_agg(t.value::uuid) from jsonb_array_elements_text(v_op -> 'tag_ids') as t (value));
      perform public.classification_weights(v_op -> 'shares', null, null);
    end loop;
  exception
    when data_exception then
      raise exception 'invalid_ops';
  end;

  for v_op in
    select e.value
    from jsonb_array_elements(classify_lines.ops) with ordinality as e (value, ord)
    order by e.ord
  loop
    v_line_id := (v_op ->> 'line_id')::uuid;
    v_line := null;
    v_status := null;
    v_error := null;

    <<op>>
    begin
      -- Under the policies: only a line the caller can change.
      select l.* into v_line
      from public.transaction_lines l
      where l.id = v_line_id
        and public.can_edit_line(l.id)
      for update;

      if v_line.id is null or v_line.deleted_at is not null then
        v_line := null;
        v_status := 'error';
        v_error := 'not_found';
        exit op;
      end if;

      v_owner := public.can_see_transaction(v_line.transaction_id);
      v_kind := v_op ->> 'kind';
      v_category_id := (v_op ->> 'category_id')::uuid;
      v_excluded := (v_op ->> 'excluded_from_budget')::boolean;
      v_tags := array(
        select distinct t.value::uuid
        from jsonb_array_elements_text(v_op -> 'tag_ids') as t (value)
        order by 1
      );
      v_weights := public.classification_weights(
        v_op -> 'shares', v_line.movement_date, v_line.paid_by_member_id
      );

      v_category := null;
      if v_category_id is not null then
        select c.* into v_category from public.categories c where c.id = v_category_id;
      end if;
      v_deductible := coalesce(
        (v_op ->> 'deductible_730')::boolean, v_category.deductible_730_default, false
      );

      v_current_tags := array(
        select lt.tag_id from public.line_tags lt where lt.line_id = v_line.id order by 1
      );
      select jsonb_agg(jsonb_build_object('member_id', s.member_id, 'weight', s.weight))
      into v_current_weights
      from public.line_shares s
      where s.line_id = v_line.id;

      -- Outside the budget by definition: only the shares count.
      if v_kind = 'refund' then
        v_excluded := true;
        v_deductible := false;
      end if;

      if v_kind in ('expense', 'income', 'saving', 'refund')
        and v_line.kind is not distinct from v_kind
        and v_line.category_id is not distinct from v_category_id
        and v_line.deductible_730 = v_deductible
        and v_line.excluded_from_budget = v_excluded
        and v_current_tags = v_tags
        and public.weights_equivalent(v_current_weights, v_weights)
      then
        v_status := 'unchanged';
        exit op;
      end if;

      if v_line.version <> (v_op ->> 'version')::int then
        v_status := 'conflict';
        exit op;
      end if;

      v_status := 'error';

      if public.is_line_linked(v_line.id) then
        v_error := 'line_linked';
        exit op;
      end if;

      if v_kind not in ('expense', 'income', 'saving', 'refund')
        or (v_kind in ('income', 'refund') and v_line.amount_cents < 0)
        or (v_kind in ('saving', 'refund') and not v_owner)
      then
        v_error := 'kind_not_allowed';
        exit op;
      end if;

      if v_kind = 'saving' then
        if v_category_id is not null
          or cardinality(v_tags) > 0
          or not public.weights_equivalent(
            v_weights,
            jsonb_build_array(jsonb_build_object('member_id', v_line.paid_by_member_id, 'weight', 1))
          )
        then
          v_error := 'saving_not_personal';
          exit op;
        end if;
      elsif v_kind = 'refund' then
        if v_category_id is not null then
          v_error := 'category_kind_mismatch';
          exit op;
        end if;
      else
        if v_category_id is null then
          v_error := 'category_required';
          exit op;
        end if;
        if v_category.id is null then
          v_error := 'personal_category_not_owned';
          exit op;
        end if;
        if v_category.kind <> v_kind then
          v_error := 'category_kind_mismatch';
          exit op;
        end if;
        if v_category.archived_at is not null then
          v_error := 'category_archived';
          exit op;
        end if;
      end if;

      if (select count(*) from public.tags t where t.id = any(v_tags)) <> cardinality(v_tags) then
        v_error := 'personal_tag_not_owned';
        exit op;
      end if;

      if jsonb_array_length(v_weights) = 0 then
        v_error := 'no_members';
        exit op;
      end if;

      -- The line is updated in any case: its version goes up also when only
      -- tags or shares change. A new category brings its 730 flag when the
      -- flag stays as it was (check_app_line_update): the flag asked is set
      -- again in that case.
      update public.transaction_lines l
      set kind = v_kind,
          category_id = v_category_id,
          deductible_730 = v_deductible,
          excluded_from_budget = v_excluded
      where l.id = v_line.id;

      update public.transaction_lines l
      set deductible_730 = v_deductible
      where l.id = v_line.id
        and l.deductible_730 <> v_deductible;

      delete from public.line_tags lt
      where lt.line_id = v_line.id
        and lt.tag_id <> all(v_tags);

      insert into public.line_tags (line_id, tag_id)
      select v_line.id, t.tag_id
      from unnest(v_tags) as t (tag_id)
      where t.tag_id <> all(v_current_tags);

      perform public.set_line_shares(v_line.id, v_weights);

      -- The deferred checks now, inside the block.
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

    if v_line.id is not null then
      select l.version into v_version from public.transaction_lines l where l.id = v_line.id;
    else
      v_version := null;
    end if;

    v_result := v_result || jsonb_build_array(
      jsonb_build_object(
        'line_id', v_line_id, 'status', v_status, 'error', v_error, 'version', v_version
      )
    );
  end loop;

  return v_result;
end;
$$;

-- As before, but a refund does not block the deletion: it is unlinked and
-- its advance is open again. An open advance still does (line_linked).
create or replace function public.delete_manual_movement(transaction_id uuid, version int)
returns jsonb
language plpgsql
set search_path = ''
as $$
declare
  v_transaction public.transactions%rowtype;
  v_transfer public.transfers%rowtype;
  v_result jsonb;
  v_status text;
  v_error text;
  v_message text;
begin
  <<op>>
  begin
    select t.* into v_transaction
    from public.transactions t
    where t.id = delete_manual_movement.transaction_id
      and t.source = 'manual'
      and public.can_see_transaction(t.id)
    for update;

    if v_transaction.id is null then
      v_status := 'error';
      v_error := 'not_found';
      exit op;
    end if;

    if v_transaction.deleted_at is not null then
      v_status := 'unchanged';
      exit op;
    end if;

    if v_transaction.version <> delete_manual_movement.version then
      v_status := 'conflict';
      exit op;
    end if;

    v_status := 'error';
    if exists (
      select 1 from public.transaction_lines l
      where l.transaction_id = v_transaction.id
        and l.deleted_at is null
        and (
          l.settlement_id is not null
          or exists (
            select 1 from public.advances a
            where a.line_id = l.id and a.written_off_at is null
          )
        )
    ) then
      v_error := 'line_linked';
      exit op;
    end if;

    -- A refund: its advance is open again for that amount.
    delete from public.advance_repayments r
    where r.line_id in (
      select l.id from public.transaction_lines l where l.transaction_id = v_transaction.id
    );

    for v_transfer in
      select distinct tr.*
      from public.transfers tr
      join public.transaction_lines l on l.transfer_id = tr.id
      where l.transaction_id = v_transaction.id
        and tr.deleted_at is null
    loop
      v_result := public.cancel_transfer(v_transfer.id, v_transfer.version);
      if v_result ->> 'status' <> 'ok' then
        raise exception '%', coalesce(v_result ->> 'error', 'not_found');
      end if;
    end loop;

    update public.transactions t
    set deleted_at = now()
    where t.id = v_transaction.id
      and t.deleted_at is null;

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
    (select t.version from public.transactions t where t.id = v_transaction.id)
  );
end;
$$;

-- As before, but an advance made a normal expense does not block it.
create or replace function public.separate_manual_movement(transaction_id uuid, version int)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_transaction public.transactions%rowtype;
  v_manual public.transactions%rowtype;
  v_first public.transaction_lines%rowtype;
  v_status text;
  v_error text;
  v_message text;
begin
  <<op>>
  begin
    select t.* into v_transaction
    from public.transactions t
    where t.id = separate_manual_movement.transaction_id
      and t.source = 'bank'
      and t.account_id is not null
      and public.is_account_owner(t.account_id)
    for update;

    v_status := 'error';
    if v_transaction.id is null then
      v_error := 'not_found';
      exit op;
    end if;

    select t.* into v_manual
    from public.transactions t
    where t.merged_into_id = v_transaction.id
    for update;

    if v_manual.id is null then
      v_error := 'not_found';
      exit op;
    end if;

    if v_manual.deleted_at is null then
      v_status := 'unchanged';
      v_error := null;
      exit op;
    end if;

    if v_transaction.version <> separate_manual_movement.version then
      v_status := 'conflict';
      exit op;
    end if;

    perform pg_advisory_xact_lock(
      hashtextextended('matches:' || v_transaction.paid_by_member_id::text, 0)
    );

    if exists (
      select 1 from public.transaction_lines l
      where l.transaction_id = v_transaction.id
        and l.deleted_at is null
        and (
          l.transfer_id is not null
          or l.settlement_id is not null
          or exists (
            select 1 from public.advances a
            where a.line_id = l.id and a.written_off_at is null
          )
          or exists (select 1 from public.advance_repayments r where r.line_id = l.id)
        )
    ) then
      v_error := 'line_linked';
      exit op;
    end if;

    select l.* into v_first
    from public.transaction_lines l
    where l.transaction_id = v_transaction.id
      and l.deleted_at is null
    order by l.position, l.id
    limit 1;

    update public.transaction_lines l
    set deleted_at = now()
    where l.transaction_id = v_transaction.id
      and l.deleted_at is null
      and l.id <> v_first.id;

    update public.transaction_lines l
    set amount_cents = v_transaction.amount_cents,
        kind = null,
        category_id = null,
        deductible_730 = false,
        excluded_from_budget = false
    where l.id = v_first.id;

    delete from public.line_tags lt where lt.line_id = v_first.id;
    delete from public.line_shares s where s.line_id = v_first.id;
    insert into public.line_shares (line_id, member_id, household_id, weight, amount_cents)
    values (
      v_first.id, v_transaction.paid_by_member_id, v_transaction.household_id, 1,
      v_transaction.amount_cents
    );

    update public.transactions t
    set deleted_at = null
    where t.id = v_manual.id;

    update public.transactions t
    set updated_at = now()
    where t.id = v_transaction.id;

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
    (select t.version from public.transactions t where t.id = v_transaction.id)
  );
end;
$$;

-- As before, but a manual movement with an advance is merged too: the
-- advance moves to the line of the imported movement.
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
      select t.id, t.account_id, t.amount_cents, t.currency, t.movement_date
      from public.transactions t
      join public.accounts a on a.id = t.account_id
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
       and b.movement_date - w.movement_date between 0 and 3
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
      select t.id, t.account_id, t.amount_cents, t.movement_date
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
          movement_date, amount_cents, currency
        )
        values (
          v_cash_tx_id, v_member.household_id, v_cash.id, 'manual', v_member.id, v_member.id,
          v_pair.movement_date, -v_pair.amount_cents, v_cash.currency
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
