-- The actions of an installment plan (E6.3, docs/spec/dettaglio.md): the
-- classification of a plan also on the installments already classified, the
-- cancellation of a plan and its way back. What the server recognizes by
-- itself can always be undone and done again by hand.

-- Gives the category and the weights of a plan to its installments: always
-- to the ones arrived and free (not deleted, without kind, transfer,
-- settlement, advance or refund) and, with include_classified, also to the
-- ones already classified without those links that differ from the plan.
-- Only where installment_plan_classifies holds. An installment that keeps
-- its category keeps its 730 flag. Returns the free ones classified, the
-- free ones that stay to classify, the classified ones changed and the
-- classified ones that could not take the plan. Internal: the caller
-- checks the owner and holds the lock of the matches.
create function public.classify_plan_lines(plan_id uuid, include_classified boolean)
returns table (classified int, not_classified int, updated int, not_updated int)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_plan public.installment_plans%rowtype;
  v_default_730 boolean;
  v_weights jsonb;
  v_line public.transaction_lines%rowtype;
begin
  classified := 0;
  not_classified := 0;
  updated := 0;
  not_updated := 0;

  select p.* into v_plan from public.installment_plans p where p.id = classify_plan_lines.plan_id;
  select c.deductible_730_default into v_default_730
  from public.categories c where c.id = v_plan.category_id;
  select jsonb_agg(jsonb_build_object('member_id', w.member_id, 'weight', w.weight))
  into v_weights
  from public.installment_plan_shares w
  where w.plan_id = v_plan.id;

  for v_line in
    select l.*
    from public.transaction_lines l
    where l.installment_plan_id = v_plan.id
      and l.deleted_at is null
      and (
        l.kind is null
        or (
          classify_plan_lines.include_classified
          and (
            l.kind <> 'expense'
            or l.category_id is distinct from v_plan.category_id
            or not public.weights_equivalent(
              (select jsonb_agg(jsonb_build_object('member_id', s.member_id, 'weight', s.weight))
               from public.line_shares s where s.line_id = l.id),
              v_weights
            )
          )
        )
      )
      and l.transfer_id is null
      and l.settlement_id is null
      and not exists (select 1 from public.advances a where a.line_id = l.id)
      and not exists (select 1 from public.advance_repayments r where r.line_id = l.id)
    order by l.movement_date, l.id
    for update
  loop
    if not public.installment_plan_classifies(v_plan.id, v_line.id) then
      if v_line.kind is null then
        not_classified := not_classified + 1;
      else
        not_updated := not_updated + 1;
      end if;
      continue;
    end if;

    update public.transaction_lines l
    set kind = 'expense',
        category_id = v_plan.category_id,
        deductible_730 = case
          when v_line.category_id is not distinct from v_plan.category_id then v_line.deductible_730
          else v_default_730
        end
    where l.id = v_line.id;

    delete from public.line_shares s where s.line_id = v_line.id;
    insert into public.line_shares (line_id, member_id, household_id, weight, amount_cents)
    select v_line.id, c.member_id, v_line.household_id, w.weight, c.amount_cents
    from public.installment_plan_shares w
    join public.split_cents(v_line.amount_cents, v_weights, v_line.paid_by_member_id) c
      on c.member_id = w.member_id
    where w.plan_id = v_plan.id;

    if v_line.kind is null then
      classified := classified + 1;
    else
      updated := updated + 1;
    end if;
  end loop;

  return next;
end;
$$;

comment on function public.classify_plan_lines(uuid, boolean) is
  'Gives the category and the weights of a plan to its installments (E6). Internal.';

revoke all on function public.classify_plan_lines(uuid, boolean) from public, anon, authenticated;

-- E6: as before, and with include_classified ("Sì, anche a quelle") the
-- installments already classified take the plan too. The app before this
-- migration calls it without the new parameter.
drop function public.classify_plan(uuid, int, uuid, jsonb);

create function public.classify_plan(
  plan_id uuid,
  version int,
  category_id uuid,
  shares jsonb,
  include_classified boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_member_id uuid := public.current_member_id();
  v_include boolean := coalesce(classify_plan.include_classified, false);
  v_plan public.installment_plans%rowtype;
  v_owner public.members%rowtype;
  v_category public.categories%rowtype;
  v_weights jsonb;
  v_current_weights jsonb;
  v_same boolean;
  v_lines record;
  v_classified int := 0;
  v_not_classified int := 0;
  v_updated int := 0;
  v_not_updated int := 0;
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
      'classified', 0, 'not_classified', 0, 'updated', 0, 'not_updated', 0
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
    v_same := v_plan.category_id is not distinct from classify_plan.category_id
      and public.weights_equivalent(v_current_weights, v_weights);

    -- An older version: only the operation already done, which finds
    -- nothing to write, goes through.
    if v_plan.version <> classify_plan.version and not v_same then
      v_status := 'conflict';
      exit op;
    end if;

    if classify_plan.category_id is null then
      v_error := 'category_required';
      exit op;
    end if;

    if not v_same then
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
    end if;

    -- The lock of the automatic matches of the owner (section 7).
    perform pg_advisory_xact_lock(hashtextextended('matches:' || v_member_id::text, 0));

    if not v_same then
      -- The plan is updated in any case: its version goes up also when only
      -- the weights change.
      update public.installment_plans p
      set category_id = classify_plan.category_id
      where p.id = v_plan.id;

      delete from public.installment_plan_shares w where w.plan_id = v_plan.id;
      insert into public.installment_plan_shares (plan_id, member_id, weight)
      select v_plan.id, (e ->> 'member_id')::uuid, (e ->> 'weight')::numeric
      from jsonb_array_elements(v_weights) as e;
    end if;

    select * into v_lines from public.classify_plan_lines(v_plan.id, v_include);
    v_classified := v_lines.classified;
    v_not_classified := v_lines.not_classified;
    v_updated := v_lines.updated;
    v_not_updated := v_lines.not_updated;

    if v_same then
      if v_classified = 0 and v_updated = 0 then
        v_status := 'unchanged';
        exit op;
      end if;
      -- The same plan with installments written: undone by the handler
      -- below with an older version or an archived category.
      if v_plan.version <> classify_plan.version then
        raise exception 'version_conflict';
      end if;
      if exists (
        select 1 from public.categories c
        where c.id = v_plan.category_id and c.archived_at is not null
      ) then
        raise exception 'category_archived';
      end if;
      update public.installment_plans p
      set category_id = classify_plan.category_id
      where p.id = v_plan.id;
    end if;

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
      v_classified := 0;
      v_not_classified := 0;
      v_updated := 0;
      v_not_updated := 0;
      if v_message = 'version_conflict' then
        v_status := 'conflict';
      else
        v_status := 'error';
        v_error := v_message;
      end if;
  end;

  return jsonb_build_object(
    'status', v_status, 'error', v_error, 'version',
    (select p.version from public.installment_plans p where p.id = v_plan.id),
    'classified', v_classified, 'not_classified', v_not_classified,
    'updated', v_updated, 'not_updated', v_not_updated
  );
end;
$$;

comment on function public.classify_plan(uuid, int, uuid, jsonb, boolean) is
  'Category and weights of an installment plan, then its installments; returns {status, error, version, classified, not_classified, updated, not_updated}. Errors: invalid_ops.';

revoke all on function public.classify_plan(uuid, int, uuid, jsonb, boolean) from public, anon;
grant execute on function public.classify_plan(uuid, int, uuid, jsonb, boolean) to authenticated;

-- "Annulla il piano" (E6.3): the plan is deleted and the automatic rules
-- never make it again nor touch its installments. The installments already
-- classified stay as they are, the others go to classify one by one. Only
-- the owner of the account. Already deleted: unchanged. Error: not_found.
create function public.cancel_plan(plan_id uuid, version int)
returns jsonb
language plpgsql
set search_path = ''
as $$
declare
  v_plan public.installment_plans%rowtype;
  v_status text;
begin
  select p.* into v_plan
  from public.installment_plans p
  where p.id = cancel_plan.plan_id
    and public.is_account_owner(p.account_id)
  for update;

  if v_plan.id is null then
    return jsonb_build_object('status', 'error', 'error', 'not_found', 'version', null);
  end if;

  if v_plan.deleted_at is not null then
    v_status := 'unchanged';
  elsif v_plan.version is distinct from cancel_plan.version then
    v_status := 'conflict';
  else
    -- The lock of the automatic matches of the owner (section 7).
    perform pg_advisory_xact_lock(
      hashtextextended('matches:' || (select public.current_member_id())::text, 0)
    );
    update public.installment_plans p
    set deleted_at = now()
    where p.id = v_plan.id;
    v_status := 'ok';
  end if;

  return jsonb_build_object(
    'status', v_status, 'error', null, 'version',
    (select p.version from public.installment_plans p where p.id = v_plan.id)
  );
end;
$$;

comment on function public.cancel_plan(uuid, int) is
  'The owner undoes an installment plan (E6); the installments stay. Error: not_found.';

revoke all on function public.cancel_plan(uuid, int) from public, anon;
grant execute on function public.cancel_plan(uuid, int) to authenticated;

-- "Ripristina il piano" (E6.3): the way back of cancel_plan. The free
-- installments take the category and the weights of the plan, when it has
-- them; the ones arrived in the meantime are linked by the next sync.
-- Only the owner of the account. Not deleted: unchanged. Error: not_found.
create function public.restore_plan(plan_id uuid, version int)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_plan public.installment_plans%rowtype;
  v_lines record;
  v_status text;
  v_classified int := 0;
  v_not_classified int := 0;
begin
  select p.* into v_plan
  from public.installment_plans p
  where p.id = restore_plan.plan_id
    and public.is_account_owner(p.account_id)
  for update;

  if v_plan.id is null then
    return jsonb_build_object(
      'status', 'error', 'error', 'not_found', 'version', null,
      'classified', 0, 'not_classified', 0
    );
  end if;

  if v_plan.deleted_at is null then
    v_status := 'unchanged';
  elsif v_plan.version is distinct from restore_plan.version then
    v_status := 'conflict';
  else
    -- The lock of the automatic matches of the owner (section 7).
    perform pg_advisory_xact_lock(
      hashtextextended('matches:' || public.current_member_id()::text, 0)
    );
    update public.installment_plans p
    set deleted_at = null
    where p.id = v_plan.id;
    if v_plan.category_id is not null then
      select * into v_lines from public.classify_plan_lines(v_plan.id, false);
      v_classified := v_lines.classified;
      v_not_classified := v_lines.not_classified;
    end if;
    v_status := 'ok';
  end if;

  return jsonb_build_object(
    'status', v_status, 'error', null, 'version',
    (select p.version from public.installment_plans p where p.id = v_plan.id),
    'classified', v_classified, 'not_classified', v_not_classified
  );
end;
$$;

comment on function public.restore_plan(uuid, int) is
  'The owner brings back a deleted installment plan (E6); its free installments take its classification. Error: not_found.';

revoke all on function public.restore_plan(uuid, int) from public, anon;
grant execute on function public.restore_plan(uuid, int) to authenticated;
