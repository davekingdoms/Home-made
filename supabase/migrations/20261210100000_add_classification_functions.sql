-- Functions of the classification (docs/spec/schema.md, 5, "Funzioni della
-- classificazione"): classify one or more lines (E1 and the sheet
-- "Classifica N movimenti"), change the amount of a line or delete it, undo
-- a transfer or a settlement, classify an installment plan, make a transfer
-- by hand. No new column or table.
--
-- Every operation carries the version it read and returns
-- {status, error, version}, status ok | unchanged | conflict | error:
--   - version equal: the operation is applied;
--   - version different: unchanged when the row is already in the state
--     asked (the same operation of the offline queue sent twice), otherwise
--     conflict, writing nothing. No function forces: "the last one wins"
--     is up to the app, reading again and calling with the new version;
--   - a row already in the state asked is unchanged also with the version
--     equal, and is not written;
--   - the version goes up whenever an operation changes the row, also when
--     only its shares or tags change (they have no common columns): the
--     row itself is updated.
-- Errors are keys in the result (status error); only a call with a wrong
-- shape raises (invalid_ops). The deferred checks of the lines are run
-- inside the block of each operation (set constraints all immediate), so
-- their keys end in the result of that operation and the others go on.
--
-- A line "as just arrived": no kind, category, transfer or settlement, the
-- flags false, no tag, one share of 100% of the payer (weight 1); the
-- installment plan stays.

-- A line the caller can change that has a transfer, a settlement, an
-- advance or is in a refund. Security definer: the refunds of an advance
-- are seen only with the line of the advance. False for a line the caller
-- cannot change.
create function public.is_line_linked(line_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select l.transfer_id is not null
      or l.settlement_id is not null
      or exists (select 1 from public.advances a where a.line_id = l.id)
      or exists (select 1 from public.advance_repayments r where r.line_id = l.id)
    from public.transaction_lines l
    where l.id = is_line_linked.line_id
      and public.can_edit_line(l.id)
  ), false)
$$;

comment on function public.is_line_linked(uuid) is
  'True for a line the caller can change with a transfer, a settlement, an advance or in a refund.';

-- The weights [{member_id, weight}] of a choice of shares:
--   {mode: 'payer_only'}: the payer alone, weight 1;
--   {mode: 'household_default'}: the default weights of the household at
--     on_date (default_shares_at), empty when nobody can have a share then;
--   {mode: 'custom', weights: [{member_id, weight}]}: those weights.
-- A wrong shape (unknown mode or key, a weight not greater than zero or
-- too large, a member twice, an id that is not a uuid) raises
-- invalid_ops. Security invoker.
create function public.classification_weights(shares jsonb, on_date date, payer uuid)
returns jsonb
language plpgsql
stable
set search_path = ''
as $$
declare
  v_item jsonb;
begin
  begin
    if jsonb_typeof(classification_weights.shares) is distinct from 'object' then
      raise exception 'invalid_ops';
    end if;

    case classification_weights.shares ->> 'mode'
      when 'payer_only' then
        if exists (
          select 1 from jsonb_object_keys(classification_weights.shares) as k (key)
          where k.key <> 'mode'
        ) then
          raise exception 'invalid_ops';
        end if;
        return jsonb_build_array(
          jsonb_build_object('member_id', classification_weights.payer, 'weight', 1)
        );

      when 'household_default' then
        if exists (
          select 1 from jsonb_object_keys(classification_weights.shares) as k (key)
          where k.key <> 'mode'
        ) then
          raise exception 'invalid_ops';
        end if;
        return coalesce((
          select jsonb_agg(jsonb_build_object('member_id', d.member_id, 'weight', d.weight))
          from public.default_shares_at(classification_weights.on_date) as d
        ), '[]'::jsonb);

      when 'custom' then
        if exists (
          select 1 from jsonb_object_keys(classification_weights.shares) as k (key)
          where k.key not in ('mode', 'weights')
        ) or jsonb_typeof(classification_weights.shares -> 'weights') is distinct from 'array'
        then
          raise exception 'invalid_ops';
        end if;
        for v_item in
          select e.value from jsonb_array_elements(classification_weights.shares -> 'weights') as e (value)
        loop
          if jsonb_typeof(v_item) is distinct from 'object'
            or exists (
              select 1 from jsonb_object_keys(v_item) as k (key)
              where k.key not in ('member_id', 'weight')
            )
            or jsonb_typeof(v_item -> 'member_id') is distinct from 'string'
            or jsonb_typeof(v_item -> 'weight') is distinct from 'number'
            or round((v_item ->> 'weight')::numeric, 4) <= 0
            or (v_item ->> 'weight')::numeric >= 100000000
          then
            raise exception 'invalid_ops';
          end if;
          perform (v_item ->> 'member_id')::uuid;
        end loop;
        if (
          select count(distinct (e.value ->> 'member_id')::uuid) <> count(*)
          from jsonb_array_elements(classification_weights.shares -> 'weights') as e (value)
        ) then
          raise exception 'invalid_ops';
        end if;
        return (
          select coalesce(jsonb_agg(jsonb_build_object(
            'member_id', (e.value ->> 'member_id')::uuid,
            'weight', round((e.value ->> 'weight')::numeric, 4)
          )), '[]'::jsonb)
          from jsonb_array_elements(classification_weights.shares -> 'weights') as e (value)
        );

      else
        raise exception 'invalid_ops';
    end case;
  exception
    when data_exception then
      raise exception 'invalid_ops';
  end;
end;
$$;

comment on function public.classification_weights(jsonb, date, uuid) is
  'Weights [{member_id, weight}] of a choice of shares: payer_only, household_default at a date, custom. Errors: invalid_ops.';

-- Two lists of weights give the same proportions: the same members, and
-- weight / sum of the weights equal for each (compared crossing the sums,
-- so exactly). Weights with 4 decimals, as they are saved. Two empty lists
-- are not equivalent.
create function public.weights_equivalent(a jsonb, b jsonb)
returns boolean
language sql
immutable
set search_path = ''
as $$
  with wa as (
    select (e ->> 'member_id')::uuid as member_id, round((e ->> 'weight')::numeric, 4) as weight
    from jsonb_array_elements(coalesce(weights_equivalent.a, '[]'::jsonb)) as e
  ),
  wb as (
    select (e ->> 'member_id')::uuid as member_id, round((e ->> 'weight')::numeric, 4) as weight
    from jsonb_array_elements(coalesce(weights_equivalent.b, '[]'::jsonb)) as e
  ),
  sa as (select sum(weight) as total, count(*) as n from wa),
  sb as (select sum(weight) as total, count(*) as n from wb)
  select sa.n > 0
    and sb.n > 0
    and not exists (
      select 1
      from wa
      full join wb on wb.member_id = wa.member_id
      where wa.member_id is null
        or wb.member_id is null
        or wa.weight * sb.total <> wb.weight * sa.total
    )
  from sa, sb
$$;

comment on function public.weights_equivalent(jsonb, jsonb) is
  'True when two lists of weights give the same proportions to the same members.';

-- E1 and "Classifica N movimenti" (A52-1, A52-2, A52-4). ops = 1 to 500
-- items, each the whole state wanted for a line:
--   {line_id, version, kind: expense | income | saving, category_id,
--    shares: {mode: payer_only | household_default | custom, weights},
--    tag_ids: [...], deductible_730 (null: default of the category),
--    excluded_from_budget}
-- household_default: the default weights at the date of each line.
-- Returns [{line_id, status, error, version}], in the same order. Each
-- item in its own block: a line is saved whole or not at all, the others
-- go on. Rules, in this order:
--   - a line the caller cannot change, or deleted: not_found;
--   - already in the state asked (kind, category, flags resolved, set of
--     tags, proportions of the weights): unchanged; otherwise a version
--     different: conflict;
--   - a transfer, a settlement, an advance or a refund: line_linked;
--   - expense with both signs, income only positive, saving with both
--     signs, saving only for who sees the transaction: kind_not_allowed;
--   - saving: only the payer's share, no category, no tag:
--     saving_not_personal;
--   - expense and income: category_required, category_kind_mismatch,
--     category_archived; a category or a tag the caller does not see:
--     personal_category_not_owned, personal_tag_not_owned;
--   - shares: no_members, member_not_eligible (set_line_shares);
--   - the deferred checks: shared_line_personal_category,
--     personal_category_not_owned, shared_line_personal_tag,
--     personal_tag_not_owned, shared_line_cash_difference,
--     member_not_eligible.
-- An installment is classified too, also unlike its plan: the link to the
-- plan stays. Security invoker: the same permissions as the writes from
-- the app (who is only involved changes kind, category, flags, tags and
-- shares). Errors raised: invalid_ops.
create function public.classify_lines(ops jsonb)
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

      if v_kind in ('expense', 'income', 'saving')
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

      if v_kind not in ('expense', 'income', 'saving')
        or (v_kind = 'income' and v_line.amount_cents < 0)
        or (v_kind = 'saving' and not v_owner)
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

comment on function public.classify_lines(jsonb) is
  'Classifies one or more lines (whole state wanted), atomic for each line; returns [{line_id, status, error, version}]. Errors: invalid_ops.';

-- E1.8: the amount of a line other than the first; the difference goes to
-- the first line, and the shares of both are computed again with the same
-- weights. Only who sees the transaction (otherwise not_found). Errors:
-- not_found, first_line, line_linked (the line or the first line),
-- invalid_amount (zero, a sign other than the transaction's, or the first
-- line at zero or with the other sign). unchanged: the line already has
-- that amount. Security invoker.
create function public.set_line_amount(line_id uuid, version int, amount_cents bigint)
returns jsonb
language plpgsql
set search_path = ''
as $$
declare
  v_line public.transaction_lines%rowtype;
  v_first public.transaction_lines%rowtype;
  v_status text;
  v_error text;
  v_message text;
begin
  <<op>>
  begin
    select l.* into v_line
    from public.transaction_lines l
    where l.id = set_line_amount.line_id
    for update;

    if v_line.id is null
      or v_line.deleted_at is not null
      or not public.can_see_transaction(v_line.transaction_id)
    then
      v_line := null;
      v_status := 'error';
      v_error := 'not_found';
      exit op;
    end if;

    select l.* into v_first
    from public.transaction_lines l
    where l.id = (
      select f.id
      from public.transaction_lines f
      where f.transaction_id = v_line.transaction_id
        and f.deleted_at is null
      order by f.position, f.id
      limit 1
    )
    for update;

    v_status := 'error';
    if v_first.id = v_line.id then
      v_error := 'first_line';
      exit op;
    end if;

    if v_line.amount_cents = set_line_amount.amount_cents then
      v_status := 'unchanged';
      v_error := null;
      exit op;
    end if;

    if v_line.version <> set_line_amount.version then
      v_status := 'conflict';
      exit op;
    end if;

    if public.is_line_linked(v_line.id) or public.is_line_linked(v_first.id) then
      v_error := 'line_linked';
      exit op;
    end if;

    if set_line_amount.amount_cents is null
      or set_line_amount.amount_cents = 0
      or sign(set_line_amount.amount_cents) <> sign(v_line.amount_cents)
      or v_first.amount_cents + v_line.amount_cents - set_line_amount.amount_cents = 0
      or sign(v_first.amount_cents + v_line.amount_cents - set_line_amount.amount_cents)
        <> sign(v_first.amount_cents)
    then
      v_error := 'invalid_amount';
      exit op;
    end if;

    update public.transaction_lines l
    set amount_cents = set_line_amount.amount_cents
    where l.id = v_line.id;

    update public.transaction_lines l
    set amount_cents = l.amount_cents + v_line.amount_cents - set_line_amount.amount_cents
    where l.id = v_first.id;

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

comment on function public.set_line_amount(uuid, int, bigint) is
  'Changes the amount of a line other than the first; the difference goes to the first line. Returns {status, error, version}.';

-- E1.8: deletes a line other than the first (deleted_at); its amount goes
-- back to the first line, whose shares are computed again. Only who sees
-- the transaction (otherwise not_found). A line already deleted:
-- unchanged. Errors: not_found, first_line, line_linked (the line or the
-- first line). Security invoker.
create function public.delete_line(line_id uuid, version int)
returns jsonb
language plpgsql
set search_path = ''
as $$
declare
  v_line public.transaction_lines%rowtype;
  v_first public.transaction_lines%rowtype;
  v_status text;
  v_error text;
  v_message text;
begin
  <<op>>
  begin
    select l.* into v_line
    from public.transaction_lines l
    where l.id = delete_line.line_id
    for update;

    if v_line.id is null or not public.can_see_transaction(v_line.transaction_id) then
      v_line := null;
      v_status := 'error';
      v_error := 'not_found';
      exit op;
    end if;

    if v_line.deleted_at is not null then
      v_status := 'unchanged';
      exit op;
    end if;

    select l.* into v_first
    from public.transaction_lines l
    where l.id = (
      select f.id
      from public.transaction_lines f
      where f.transaction_id = v_line.transaction_id
        and f.deleted_at is null
      order by f.position, f.id
      limit 1
    )
    for update;

    v_status := 'error';
    if v_first.id = v_line.id then
      v_error := 'first_line';
      exit op;
    end if;

    if v_line.version <> delete_line.version then
      v_status := 'conflict';
      exit op;
    end if;

    if public.is_line_linked(v_line.id) or public.is_line_linked(v_first.id) then
      v_error := 'line_linked';
      exit op;
    end if;

    update public.transaction_lines l
    set deleted_at = now()
    where l.id = v_line.id;

    update public.transaction_lines l
    set amount_cents = l.amount_cents + v_line.amount_cents
    where l.id = v_first.id;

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

comment on function public.delete_line(uuid, int) is
  'Deletes a line other than the first; its amount goes back to the first line. Returns {status, error, version}.';

-- E1.11: undoes a transfer, automatic or manual. Only the owner of the
-- accounts (otherwise not_found). The transfer gets deleted_at and keeps
-- the ids of its movements: transfer_movement_state sees them as
-- cancelled, and the server never makes the transfer again. The lines of
-- the outgoing and incoming movements linked to it go back as just
-- arrived; the funded payment is not touched. Already deleted: unchanged.
-- Security invoker: the policies of the transfers and the lines are
-- enough.
create function public.cancel_transfer(transfer_id uuid, version int)
returns jsonb
language plpgsql
set search_path = ''
as $$
declare
  v_transfer public.transfers%rowtype;
  v_line public.transaction_lines%rowtype;
  v_status text;
  v_error text;
  v_message text;
begin
  <<op>>
  begin
    select tr.* into v_transfer
    from public.transfers tr
    where tr.id = cancel_transfer.transfer_id
      and public.is_account_owner(tr.from_account_id)
    for update;

    if v_transfer.id is null then
      v_status := 'error';
      v_error := 'not_found';
      exit op;
    end if;

    if v_transfer.deleted_at is not null then
      v_status := 'unchanged';
      exit op;
    end if;

    if v_transfer.version <> cancel_transfer.version then
      v_status := 'conflict';
      exit op;
    end if;

    -- The lock of the automatic matches of the owner (section 7).
    perform pg_advisory_xact_lock(
      hashtextextended('matches:' || (select public.current_member_id())::text, 0)
    );

    update public.transfers tr
    set deleted_at = now()
    where tr.id = v_transfer.id;

    for v_line in
      select l.*
      from public.transaction_lines l
      where l.transfer_id = v_transfer.id
        and l.transaction_id in (v_transfer.out_transaction_id, v_transfer.in_transaction_id)
      order by l.id
      for update
    loop
      update public.transaction_lines l
      set kind = null,
          category_id = null,
          transfer_id = null,
          settlement_id = null,
          deductible_730 = false,
          excluded_from_budget = false
      where l.id = v_line.id;

      delete from public.line_tags lt where lt.line_id = v_line.id;

      perform public.set_line_shares(
        v_line.id,
        jsonb_build_array(jsonb_build_object('member_id', v_line.paid_by_member_id, 'weight', 1))
      );
    end loop;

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
    (select tr.version from public.transfers tr where tr.id = v_transfer.id)
  );
end;
$$;

comment on function public.cancel_transfer(uuid, int) is
  'Undoes a transfer: deleted, its lines as just arrived, never made again by the server. Returns {status, error, version}.';

-- E1.11: undoes a settlement. Only the payer or the payee (otherwise
-- not_found). The settlement gets deleted_at and keeps the ids of its
-- sides: settlement_movement_state sees them as cancelled, and the server
-- never makes the settlement again. The lines linked to it, on both sides,
-- go back as just arrived, also the line of the other member. Already
-- deleted: unchanged. Security definer: it changes the line of the other
-- member (set_line_shares checks the caller on that line); the caller is
-- checked here with current_member_id().
create function public.cancel_settlement(settlement_id uuid, version int)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_member_id uuid := public.current_member_id();
  v_settlement public.settlements%rowtype;
  v_line public.transaction_lines%rowtype;
  v_lock_id uuid;
  v_status text;
  v_error text;
  v_message text;
begin
  <<op>>
  begin
    select s.* into v_settlement
    from public.settlements s
    where s.id = cancel_settlement.settlement_id
      and v_member_id is not null
      and v_member_id in (s.payer_member_id, s.payee_member_id)
    for update;

    if v_settlement.id is null then
      v_status := 'error';
      v_error := 'not_found';
      exit op;
    end if;

    if v_settlement.deleted_at is not null then
      v_status := 'unchanged';
      exit op;
    end if;

    if v_settlement.version <> cancel_settlement.version then
      v_status := 'conflict';
      exit op;
    end if;

    -- The locks of the automatic matches of the two members, in the order
    -- of their ids (as apply_settlements).
    for v_lock_id in
      select x.id
      from (values (v_settlement.payer_member_id), (v_settlement.payee_member_id)) as x (id)
      order by x.id
    loop
      perform pg_advisory_xact_lock(hashtextextended('matches:' || v_lock_id::text, 0));
    end loop;

    update public.settlements s
    set deleted_at = now()
    where s.id = v_settlement.id;

    for v_line in
      select l.*
      from public.transaction_lines l
      where l.settlement_id = v_settlement.id
      order by l.id
      for update
    loop
      update public.transaction_lines l
      set kind = null,
          category_id = null,
          transfer_id = null,
          settlement_id = null,
          deductible_730 = false,
          excluded_from_budget = false
      where l.id = v_line.id;

      delete from public.line_tags lt where lt.line_id = v_line.id;

      delete from public.line_shares s where s.line_id = v_line.id;
      insert into public.line_shares (line_id, member_id, household_id, weight, amount_cents)
      select v_line.id, c.member_id, v_line.household_id, 1, c.amount_cents
      from public.split_cents(
        v_line.amount_cents,
        jsonb_build_array(jsonb_build_object('member_id', v_line.paid_by_member_id, 'weight', 1)),
        v_line.paid_by_member_id
      ) c;
    end loop;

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
    (select s.version from public.settlements s where s.id = v_settlement.id)
  );
end;
$$;

comment on function public.cancel_settlement(uuid, int) is
  'Undoes a settlement: deleted, the lines of both sides as just arrived, never made again by the server. Returns {status, error, version}.';

-- E6.2 (minimum): the category and the weights of an installment plan,
-- then the installments arrived and free take them. shares as in
-- classify_lines; household_default at the date of the purchase when it is
-- from the start date of the owner, otherwise at that start date. Only the
-- owner of the account of the plan (otherwise not_found); a deleted plan:
-- plan_deleted. Errors: category_required, personal_category_not_owned (a
-- category the caller does not see), category_kind_mismatch (only
-- expense), category_archived, no_members, member_not_eligible.
-- The installments arrived and free: lines not deleted of the plan,
-- without kind, without transfer, settlement, advance or refund. Those for
-- which installment_plan_classifies holds take kind expense, the category,
-- its 730 flag and the weights of the plan (as apply_installments); the
-- others stay to classify and are counted. The installments already
-- classified are not touched. unchanged: same category and proportions,
-- and no free installment that would take them.
-- Returns {status, error, version, classified, not_classified}. Security
-- definer: installment_plan_classifies is internal; the caller is checked
-- here with is_account_owner(). Errors raised: invalid_ops.
create function public.classify_plan(plan_id uuid, version int, category_id uuid, shares jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_member_id uuid := public.current_member_id();
  v_plan public.installment_plans%rowtype;
  v_owner public.members%rowtype;
  v_category public.categories%rowtype;
  v_weights jsonb;
  v_current_weights jsonb;
  v_line public.transaction_lines%rowtype;
  v_classified int := 0;
  v_not_classified int := 0;
  v_status text;
  v_error text;
  v_message text;
begin
  select p.* into v_plan
  from public.installment_plans p
  where p.id = classify_plan.plan_id
    and public.is_account_owner(p.account_id)
  for update;

  if v_plan.id is null then
    return jsonb_build_object(
      'status', 'error', 'error', 'not_found', 'version', null,
      'classified', 0, 'not_classified', 0
    );
  end if;

  select m.* into v_owner from public.members m where m.id = v_member_id;
  v_weights := public.classification_weights(
    classify_plan.shares, greatest(v_plan.purchase_date, v_owner.start_date), v_member_id
  );

  <<op>>
  begin
    v_status := 'error';
    if v_plan.deleted_at is not null then
      v_error := 'plan_deleted';
      exit op;
    end if;

    select jsonb_agg(jsonb_build_object('member_id', w.member_id, 'weight', w.weight))
    into v_current_weights
    from public.installment_plan_shares w
    where w.plan_id = v_plan.id;

    -- The installments arrived and free, locked.
    perform 1
    from public.transaction_lines l
    where l.installment_plan_id = v_plan.id
    order by l.id
    for update;

    if v_plan.category_id is not distinct from classify_plan.category_id
      and public.weights_equivalent(v_current_weights, v_weights)
      and not exists (
        select 1
        from public.transaction_lines l
        where l.installment_plan_id = v_plan.id
          and l.deleted_at is null
          and l.kind is null
          and l.transfer_id is null
          and l.settlement_id is null
          and not exists (select 1 from public.advances a where a.line_id = l.id)
          and not exists (select 1 from public.advance_repayments r where r.line_id = l.id)
          and public.installment_plan_classifies(v_plan.id, l.id)
      )
    then
      v_status := 'unchanged';
      exit op;
    end if;

    if v_plan.version <> classify_plan.version then
      v_status := 'conflict';
      exit op;
    end if;

    if classify_plan.category_id is null then
      v_error := 'category_required';
      exit op;
    end if;

    select c.* into v_category
    from public.categories c
    where c.id = classify_plan.category_id
      and c.household_id = v_plan.household_id
      and (c.scope = 'shared' or c.owner_member_id = v_member_id);
    if v_category.id is null then
      v_error := 'personal_category_not_owned';
      exit op;
    end if;
    if v_category.kind <> 'expense' then
      v_error := 'category_kind_mismatch';
      exit op;
    end if;
    if v_category.archived_at is not null then
      v_error := 'category_archived';
      exit op;
    end if;

    if jsonb_array_length(v_weights) = 0 then
      v_error := 'no_members';
      exit op;
    end if;
    if exists (
      select 1
      from jsonb_array_elements(v_weights) as e
      left join public.members m on m.id = (e ->> 'member_id')::uuid
      where m.id is null
        or m.household_id <> v_plan.household_id
        or m.left_at is not null
    ) then
      v_error := 'member_not_eligible';
      exit op;
    end if;

    -- The lock of the automatic matches of the owner (section 7).
    perform pg_advisory_xact_lock(hashtextextended('matches:' || v_member_id::text, 0));

    -- The plan is updated in any case: its version goes up also when only
    -- the weights change.
    update public.installment_plans p
    set category_id = classify_plan.category_id
    where p.id = v_plan.id;

    delete from public.installment_plan_shares w where w.plan_id = v_plan.id;
    insert into public.installment_plan_shares (plan_id, member_id, weight)
    select v_plan.id, (e ->> 'member_id')::uuid, (e ->> 'weight')::numeric
    from jsonb_array_elements(v_weights) as e;

    for v_line in
      select l.*
      from public.transaction_lines l
      where l.installment_plan_id = v_plan.id
        and l.deleted_at is null
        and l.kind is null
        and l.transfer_id is null
        and l.settlement_id is null
        and not exists (select 1 from public.advances a where a.line_id = l.id)
        and not exists (select 1 from public.advance_repayments r where r.line_id = l.id)
      order by l.movement_date, l.id
    loop
      if public.installment_plan_classifies(v_plan.id, v_line.id) then
        update public.transaction_lines l
        set kind = 'expense',
            category_id = v_category.id,
            deductible_730 = v_category.deductible_730_default
        where l.id = v_line.id;

        delete from public.line_shares s where s.line_id = v_line.id;
        insert into public.line_shares (line_id, member_id, household_id, weight, amount_cents)
        select v_line.id, c.member_id, v_line.household_id, w.weight, c.amount_cents
        from public.installment_plan_shares w
        join public.split_cents(
          v_line.amount_cents,
          (select jsonb_agg(jsonb_build_object('member_id', x.member_id, 'weight', x.weight))
           from public.installment_plan_shares x where x.plan_id = v_plan.id),
          v_line.paid_by_member_id
        ) c on c.member_id = w.member_id
        where w.plan_id = v_plan.id;

        v_classified := v_classified + 1;
      else
        v_not_classified := v_not_classified + 1;
      end if;
    end loop;

    set constraints all immediate;
    set constraints all deferred;

    v_status := 'ok';
    v_error := null;
  exception
    when others then
      get stacked diagnostics v_message = message_text;
      if v_message !~ '^[a-z][a-z0-9_]*$' then
        raise;
      end if;
      v_status := 'error';
      v_error := v_message;
      v_classified := 0;
      v_not_classified := 0;
  end;

  -- unchanged: the free installments that stay to classify.
  if v_status = 'unchanged' then
    select count(*) into v_not_classified
    from public.transaction_lines l
    where l.installment_plan_id = v_plan.id
      and l.deleted_at is null
      and l.kind is null
      and l.transfer_id is null
      and l.settlement_id is null
      and not exists (select 1 from public.advances a where a.line_id = l.id)
      and not exists (select 1 from public.advance_repayments r where r.line_id = l.id);
  end if;

  return jsonb_build_object(
    'status', v_status, 'error', v_error, 'version',
    (select p.version from public.installment_plans p where p.id = v_plan.id),
    'classified', v_classified, 'not_classified', v_not_classified
  );
end;
$$;

comment on function public.classify_plan(uuid, int, uuid, jsonb) is
  'Category and weights of an installment plan, then the installments arrived and free; returns {status, error, version, classified, not_classified}. Errors: invalid_ops.';

-- E5.3 (A52-8): a transfer made by hand from a line, between accounts of
-- the banks, cards and PayPal of the same owner (cash and manual accounts
-- from iteration 7). Only who sees the transaction of the line (otherwise
-- not_found); the line without links (line_linked); the account of the line
-- and other_account_id: two different accounts of the owner, not archived,
-- bank, card or paypal (account_not_allowed). The direction comes from the
-- sign of the line: an outflow goes from its account to the other one, an
-- inflow the other way.
--   - other_transaction_id (optional): a movement not deleted of the other
--     account, in the same currency, with the amount opposite and equal to
--     the line, a date within 7 days of the line, free for
--     transfer_movement_state (a match undone in the past does not block
--     it: only the automatic ones);
--   - funded_transaction_id (optional): as in apply_transfers, only towards
--     a PayPal account, from an outflow: a bank movement not deleted of
--     that account with the same amount and currency as the line, other
--     than other_transaction_id, in no transfer not deleted (not already
--     funded). Its classification, a settlement or a transfer undone in the
--     past do not block it, and it is not touched.
-- Otherwise transfer_side_not_valid. Creates the transfer (origin manual);
-- the line and the only line of the other movement take kind transfer and
-- the transfer, no category, flags false, no tag, the share of 100% of the
-- payer. unchanged: the line already in a manual transfer with the same
-- accounts and the same sides. Undone with cancel_transfer.
-- Security definer: transfer_movement_state is internal; the caller is
-- checked here with can_see_transaction() and is_account_owner().
create function public.set_manual_transfer(
  line_id uuid,
  version int,
  other_account_id uuid,
  other_transaction_id uuid default null,
  funded_transaction_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_line public.transaction_lines%rowtype;
  v_transaction public.transactions%rowtype;
  v_account public.accounts%rowtype;
  v_other_account public.accounts%rowtype;
  v_other public.transactions%rowtype;
  v_funded public.transactions%rowtype;
  v_existing public.transfers%rowtype;
  v_from_id uuid;
  v_to_id uuid;
  v_out_id uuid;
  v_in_id uuid;
  v_transfer_id uuid;
  v_target uuid;
  v_status text;
  v_error text;
  v_message text;
begin
  <<op>>
  begin
    select l.* into v_line
    from public.transaction_lines l
    where l.id = set_manual_transfer.line_id
    for update;

    if v_line.id is null
      or v_line.deleted_at is not null
      or not public.can_see_transaction(v_line.transaction_id)
    then
      v_line := null;
      v_status := 'error';
      v_error := 'not_found';
      exit op;
    end if;

    select t.* into v_transaction from public.transactions t where t.id = v_line.transaction_id;

    if v_line.amount_cents < 0 then
      v_from_id := v_transaction.account_id;
      v_to_id := set_manual_transfer.other_account_id;
      v_out_id := v_transaction.id;
      v_in_id := set_manual_transfer.other_transaction_id;
    else
      v_from_id := set_manual_transfer.other_account_id;
      v_to_id := v_transaction.account_id;
      v_out_id := set_manual_transfer.other_transaction_id;
      v_in_id := v_transaction.id;
    end if;

    if v_line.transfer_id is not null then
      select tr.* into v_existing from public.transfers tr where tr.id = v_line.transfer_id;
      if v_existing.deleted_at is null
        and v_existing.origin = 'manual'
        and v_existing.from_account_id = v_from_id
        and v_existing.to_account_id = v_to_id
        and v_existing.out_transaction_id is not distinct from v_out_id
        and v_existing.in_transaction_id is not distinct from v_in_id
        and v_existing.funded_transaction_id is not distinct from set_manual_transfer.funded_transaction_id
      then
        v_status := 'unchanged';
        exit op;
      end if;
    end if;

    v_status := 'error';
    if v_line.version <> set_manual_transfer.version then
      v_status := 'conflict';
      exit op;
    end if;

    if public.is_line_linked(v_line.id) then
      v_error := 'line_linked';
      exit op;
    end if;

    -- The two accounts.
    select a.* into v_account
    from public.accounts a
    where a.id = v_transaction.account_id
      and a.kind in ('bank', 'card', 'paypal')
      and a.archived_at is null;
    if v_account.id is null then
      v_error := 'account_not_allowed';
      exit op;
    end if;

    select a.* into v_other_account
    from public.accounts a
    where a.id = set_manual_transfer.other_account_id
      and a.id <> v_account.id
      and a.owner_member_id = v_account.owner_member_id
      and a.household_id = v_account.household_id
      and a.kind in ('bank', 'card', 'paypal')
      and a.archived_at is null;
    if v_other_account.id is null then
      v_error := 'account_not_allowed';
      exit op;
    end if;

    -- The lock of the automatic matches of the owner (section 7), then the
    -- lines of the movements.
    perform pg_advisory_xact_lock(
      hashtextextended('matches:' || v_account.owner_member_id::text, 0)
    );
    perform 1
    from public.transaction_lines l
    where l.transaction_id in (
      set_manual_transfer.other_transaction_id, set_manual_transfer.funded_transaction_id
    )
    order by l.id
    for update;

    if set_manual_transfer.other_transaction_id is not null then
      select t.* into v_other
      from public.transactions t
      where t.id = set_manual_transfer.other_transaction_id
        and t.account_id = v_other_account.id
        and t.deleted_at is null
        and t.currency = v_transaction.currency
        and t.amount_cents = -v_line.amount_cents
        and abs(t.movement_date - v_line.movement_date) <= 7;
      if v_other.id is null
        or not (select s.free from public.transfer_movement_state(v_other.id) as s)
      then
        v_error := 'transfer_side_not_valid';
        exit op;
      end if;
    end if;

    if set_manual_transfer.funded_transaction_id is not null then
      select t.* into v_funded
      from public.transactions t
      where t.id = set_manual_transfer.funded_transaction_id
        and v_other_account.kind = 'paypal'
        and v_line.amount_cents < 0
        and t.account_id = v_other_account.id
        and t.deleted_at is null
        and t.source = 'bank'
        and t.amount_cents = v_line.amount_cents
        and t.currency = v_transaction.currency
        and t.id is distinct from set_manual_transfer.other_transaction_id;
      if v_funded.id is null
        or (select s.in_transfer from public.transfer_movement_state(v_funded.id) as s)
      then
        v_error := 'transfer_side_not_valid';
        exit op;
      end if;
    end if;

    insert into public.transfers (
      household_id, from_account_id, to_account_id, out_transaction_id, in_transaction_id,
      funded_transaction_id, origin
    )
    values (
      v_line.household_id, v_from_id, v_to_id, v_out_id, v_in_id,
      set_manual_transfer.funded_transaction_id, 'manual'
    )
    returning id into v_transfer_id;

    -- The line and the only line of the other movement.
    for v_target in
      select l.id
      from public.transaction_lines l
      where l.id = v_line.id
         or (l.transaction_id = v_other.id and l.deleted_at is null)
      order by l.id
    loop
      update public.transaction_lines l
      set kind = 'transfer',
          transfer_id = v_transfer_id,
          category_id = null,
          settlement_id = null,
          deductible_730 = false,
          excluded_from_budget = false
      where l.id = v_target;

      delete from public.line_tags lt where lt.line_id = v_target;

      delete from public.line_shares s where s.line_id = v_target;
      insert into public.line_shares (line_id, member_id, household_id, weight, amount_cents)
      select l.id, l.paid_by_member_id, l.household_id, 1, l.amount_cents
      from public.transaction_lines l
      where l.id = v_target;
    end loop;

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

comment on function public.set_manual_transfer(uuid, int, uuid, uuid, uuid) is
  'Makes a transfer by hand from a line, between accounts of the banks, cards and PayPal of the owner. Returns {status, error, version}.';

-- Permissions: only authenticated. The helpers run with the functions
-- that are security invoker, so authenticated executes them too.

revoke all on function public.is_line_linked(uuid) from public, anon;
revoke all on function public.classification_weights(jsonb, date, uuid) from public, anon;
revoke all on function public.weights_equivalent(jsonb, jsonb) from public, anon;
revoke all on function public.classify_lines(jsonb) from public, anon;
revoke all on function public.set_line_amount(uuid, int, bigint) from public, anon;
revoke all on function public.delete_line(uuid, int) from public, anon;
revoke all on function public.cancel_transfer(uuid, int) from public, anon;
revoke all on function public.cancel_settlement(uuid, int) from public, anon;
revoke all on function public.classify_plan(uuid, int, uuid, jsonb) from public, anon;
revoke all on function public.set_manual_transfer(uuid, int, uuid, uuid, uuid) from public, anon;

grant execute on function public.is_line_linked(uuid) to authenticated;
grant execute on function public.classification_weights(jsonb, date, uuid) to authenticated;
grant execute on function public.weights_equivalent(jsonb, jsonb) to authenticated;
grant execute on function public.classify_lines(jsonb) to authenticated;
grant execute on function public.set_line_amount(uuid, int, bigint) to authenticated;
grant execute on function public.delete_line(uuid, int) to authenticated;
grant execute on function public.cancel_transfer(uuid, int) to authenticated;
grant execute on function public.cancel_settlement(uuid, int) to authenticated;
grant execute on function public.classify_plan(uuid, int, uuid, jsonb) to authenticated;
grant execute on function public.set_manual_transfer(uuid, int, uuid, uuid, uuid) to authenticated;
