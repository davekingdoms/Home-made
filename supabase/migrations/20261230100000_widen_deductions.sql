-- The expenses for the 730 also count the ones out of the budget and the
-- ones a third person gives back (docs/spec/analisi.md, G2.2): of these what
-- has not come back yet. An advance therefore keeps the 730 flag, as an
-- expense does: from its category, changed by hand in E1.

-- As before, with the 730 flag: "deductible_730" (optional) of the argument;
-- without it the one of the line, or of the category when it changes.
create or replace function public.save_advance(advance jsonb)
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
  v_deductible boolean;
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
          'category_id', 'shares', 'tag_ids', 'deductible_730'
        )
      )
      or jsonb_typeof(advance -> 'line_id') is distinct from 'string'
      or jsonb_typeof(advance -> 'version') is distinct from 'number'
      or jsonb_typeof(advance -> 'contact_id') is distinct from 'string'
      or jsonb_typeof(advance -> 'expected_cents') is distinct from 'number'
      or coalesce(jsonb_typeof(advance -> 'advance_line_id'), 'null') not in ('string', 'null')
      or coalesce(jsonb_typeof(advance -> 'category_id'), 'null') not in ('string', 'null')
      or coalesce(jsonb_typeof(advance -> 'deductible_730'), 'null') not in ('boolean', 'null')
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

    v_deductible := v_category_id is not null and coalesce(
      (advance ->> 'deductible_730')::boolean,
      case when v_line.category_id = v_category_id then v_line.deductible_730 end,
      (select c.deductible_730_default from public.categories c where c.id = v_category_id),
      false
    );

    select a.* into v_existing from public.advances a where a.line_id = v_line.id for update;

    if v_line.kind = 'advance'
      and v_existing.contact_id = v_contact_id
      and v_existing.expected_cents = v_expected
      and v_line.category_id is not distinct from v_category_id
      and v_line.deductible_730 = v_deductible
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
        deductible_730 = v_deductible,
        excluded_from_budget = false
    where l.id = v_target.id;

    -- A new category brings its own 730 flag (check_app_line_update).
    update public.transaction_lines l
    set deductible_730 = v_deductible
    where l.id = v_target.id and l.deductible_730 <> v_deductible;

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

-- As before, but the 730 flag stays as it is.
create or replace function public.clear_advance(line_id uuid, version int)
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
    set kind = case when l.category_id is null then null else 'expense' end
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

-- As before, but the 730 flag stays as it is when the category does.
create or replace function public.write_off_advance(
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
      and c.id is distinct from v_line.category_id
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

-- As before, also out of the budget and with the advances, less their
-- refunds.
create or replace function public.my_deductions(year integer)
returns table (
  paid_by_member_id uuid,
  category_id uuid,
  category text,
  parent text,
  macro_id uuid,
  expenses integer,
  cents bigint
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_member_id uuid := public.current_member_id();
begin
  if my_deductions.year is null or my_deductions.year not between 2000 and 2100 then
    raise exception 'invalid_year';
  end if;
  return query
  select l.paid_by_member_id, c.id, c.name, case when c.id <> l.macro_id then m.name end, l.macro_id,
         count(*)::integer, sum(l.cents)::bigint
  from (
    select x.paid_by_member_id, x.category_id, coalesce(k.parent_id, k.id) as macro_id,
           -x.amount_cents - case when x.kind = 'advance' then coalesce((
             select sum(r.amount_cents)
             from public.advances a
             join public.advance_repayments r on r.advance_id = a.id
             where a.line_id = x.id
           ), 0) else 0 end as cents
    from public.members me
    join public.transaction_lines x on x.household_id = me.household_id
    join public.transactions t on t.id = x.transaction_id
    left join public.categories k on k.id = x.category_id
    where me.id = v_member_id
      and x.deductible_730
      and x.kind in ('expense', 'advance')
      and x.deleted_at is null
      and x.movement_date between greatest(make_date(my_deductions.year, 1, 1), me.start_date)
        and make_date(my_deductions.year, 12, 31)
      and t.deleted_at is null
      and t.currency = 'EUR'
      and (
        x.paid_by_member_id = me.id
        or exists (
          select 1 from public.line_shares s where s.line_id = x.id and s.member_id = me.id
        )
      )
  ) l
  left join public.categories m on m.id = l.macro_id
  left join public.categories c
    on c.id = case when m.deductible_730_default then l.macro_id else l.category_id end
  left join public.members p on p.id = l.paid_by_member_id
  -- Not the ones a third person has given back in full.
  where l.cents <> 0
  group by l.paid_by_member_id, p.joined_at, c.id, c.name, m.name, l.macro_id
  order by l.paid_by_member_id <> v_member_id, p.joined_at, l.paid_by_member_id,
           sum(l.cents) desc, c.name;
end;
$$;

comment on function public.my_deductions(integer) is
  'Expenses with the 730 flag of a year by payer and category, whole amounts less what third persons gave back; also out of the budget. Errors: invalid_year.';

-- The advances already there had lost the flag of their category.
update public.transaction_lines l
set deductible_730 = true
from public.categories c
where l.kind = 'advance'
  and l.deleted_at is null
  and not l.deductible_730
  and c.id = l.category_id
  and c.deductible_730_default;
