-- Charges to PayPal already classified (docs/spec/sincronizzazione.md,
-- 7.5): the whole list, for who linked PayPal after classifying them, and
-- their conversion into transfers, one or many at a time. The category,
-- the shares and the tags of the charge pass to the payment it funds.

-- The charges of the signed-in member classified as an expense or a saving,
-- newest first, each with the payment it funds when there is one.
--
-- The charge: an outflow imported (source bank) on a bank or card account
-- of the member with a connection, not archived, up to today and from the
-- first movement of the PayPal account, with PayPal (is_paypal_movement),
-- not deleted, not dismissed, not an installment, with one line only of
-- kind expense or saving and without links (is_line_linked), in no
-- transfer and no settlement, deleted or not.
--
-- The PayPal account: as 7.1, the only one funded by the account of the
-- charge; when none is, the only one without a funding account; when the
-- member has one PayPal account only, that one; otherwise the charge is
-- left out.
--
-- The payment: an outflow imported on that PayPal account, same amount
-- and currency, from 7 days before to the day of the charge, not deleted,
-- in no transfer (deleted or not), not cancelled, not a withdrawal (an
-- inflow of the same amount at most 3 days away on a bank or card of the
-- member with PayPal). Only a unique pair: a charge with more payments, or
-- a payment for more charges, comes without the payment.
create function public.paypal_charges(today date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_member uuid := public.current_member_id();
begin
  if v_member is null then
    return '[]'::jsonb;
  end if;
  if paypal_charges.today is null then
    raise exception 'invalid_today';
  end if;

  return coalesce((
    with paypals as (
      select a.id, a.funding_account_id
      from public.accounts a
      where a.owner_member_id = v_member
        and a.kind = 'paypal'
        and a.connection_id is not null
        and a.archived_at is null
    ),
    charges as (
      select t.id, t.account_id, t.amount_cents, t.currency, t.movement_date,
             t.counterparty, l.id as line_id, l.version as line_version
      from public.transactions t
      join public.accounts a on a.id = t.account_id
      join public.transaction_lines l on l.transaction_id = t.id and l.deleted_at is null
      where a.owner_member_id = v_member
        and a.kind in ('bank', 'card')
        and a.connection_id is not null
        and a.archived_at is null
        and t.source = 'bank'
        and t.deleted_at is null
        and t.transfer_suggestion_dismissed_at is null
        and t.installment_plan_id is null
        and t.amount_cents < 0
        and t.movement_date <= paypal_charges.today
        and public.is_paypal_movement(t.counterparty, t.description)
        and l.kind in ('expense', 'saving')
        and l.transfer_id is null
        and l.settlement_id is null
        and l.installment_plan_id is null
        and not public.is_line_linked(l.id)
        and (
          select count(*) from public.transaction_lines o
          where o.transaction_id = t.id and o.deleted_at is null
        ) = 1
        and not exists (
          select 1 from public.transfers tr
          where t.id in (tr.out_transaction_id, tr.in_transaction_id, tr.funded_transaction_id)
        )
        and not exists (
          select 1 from public.settlements s
          where t.id in (s.payer_transaction_id, s.payee_transaction_id)
        )
    ),
    targets as (
      select c.*,
        coalesce(
          case when (select count(*) from paypals p where p.funding_account_id = c.account_id) = 1
            then (select p.id from paypals p where p.funding_account_id = c.account_id) end,
          case when not exists (select 1 from paypals p where p.funding_account_id = c.account_id)
                 and (select count(*) from paypals p where p.funding_account_id is null) = 1
            then (select p.id from paypals p where p.funding_account_id is null) end,
          case when not exists (select 1 from paypals p where p.funding_account_id = c.account_id)
                 and (select count(*) from paypals p) = 1
            then (select p.id from paypals p) end
        ) as paypal_account_id
      from charges c
    ),
    covered as (
      select c.*
      from targets c
      where c.paypal_account_id is not null
        and c.movement_date >= (
          select min(f.movement_date)
          from public.transactions f
          where f.account_id = c.paypal_account_id
            and f.source = 'bank'
            and f.deleted_at is null
        )
    ),
    pairs as (
      select c.id as charge_id, p.id as payment_id
      from covered c
      join public.transactions p
        on p.account_id = c.paypal_account_id
       and p.source = 'bank'
       and p.deleted_at is null
       and p.currency = c.currency
       and p.amount_cents = c.amount_cents
       and p.movement_date between c.movement_date - 7 and c.movement_date
      cross join lateral public.transfer_movement_state(p.id) s
      where not s.in_transfer
        and not s.cancelled
        and not exists (
          select 1 from public.transfers tr
          where p.id in (tr.out_transaction_id, tr.in_transaction_id, tr.funded_transaction_id)
        )
        and not exists (
          select 1
          from public.transactions w
          join public.accounts wa on wa.id = w.account_id
          where wa.owner_member_id = v_member
            and wa.kind in ('bank', 'card')
            and wa.archived_at is null
            and w.source = 'bank'
            and w.deleted_at is null
            and w.currency = p.currency
            and w.amount_cents = -p.amount_cents
            and abs(w.movement_date - p.movement_date) <= 3
            and public.is_paypal_movement(w.counterparty, w.description)
        )
    ),
    unique_pairs as (
      select pr.*
      from pairs pr
      where (select count(*) from pairs o where o.charge_id = pr.charge_id) = 1
        and (select count(*) from pairs o where o.payment_id = pr.payment_id) = 1
    )
    select jsonb_agg(
      jsonb_build_object(
        'transaction_id', c.id,
        'line_id', c.line_id,
        'line_version', c.line_version,
        'charge_counterparty', c.counterparty,
        'charge_date', c.movement_date,
        'charge_amount_cents', c.amount_cents,
        'currency', c.currency,
        'paypal_account_id', c.paypal_account_id,
        'funded_transaction_id', p.id,
        'funded_counterparty', p.counterparty,
        'funded_date', p.movement_date,
        'funded_amount_cents', p.amount_cents
      )
      order by c.movement_date desc, c.id
    )
    from covered c
    left join unique_pairs u on u.charge_id = c.id
    left join public.transactions p on p.id = u.payment_id
  ), '[]'::jsonb);
end;
$$;

comment on function public.paypal_charges(date) is
  'Charges to PayPal classified as expenses, each with the payment it funds when there is one (7.5).';

revoke all on function public.paypal_charges(date) from public, anon;
grant execute on function public.paypal_charges(date) to authenticated;

-- The suggestions of the app before this migration: the charges of the last
-- 45 days with their payment, as before.
create or replace function public.paypal_transfer_suggestions(today date)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    jsonb_agg(
      e.value - 'charge_counterparty' - 'charge_date' - 'charge_amount_cents'
      order by e.ordinality
    ),
    '[]'::jsonb
  )
  from jsonb_array_elements(public.paypal_charges(paypal_transfer_suggestions.today))
    with ordinality as e (value, ordinality)
  where e.value ->> 'funded_transaction_id' is not null
    and (e.value ->> 'charge_date')::date >= paypal_transfer_suggestions.today - 45
$$;

-- "Trasforma in giroconto" (E1) and "Trasforma N addebiti" (C1): each item
-- of charges, {line_id, version, paypal_account_id, funded_transaction_id},
-- becomes a manual transfer with set_manual_transfer. Before, the kind, the
-- category, the flags, the shares and the tags of the charge are kept and
-- given to the payment, when it is free (transfer_movement_state): one
-- line, not classified, no link. A payment already classified keeps its
-- own; one that cannot take them (a member not yet in the household on its
-- date) stays to classify. Each item on its own: one refused does not stop
-- the others. Only the owner of the account of the charge.
--
-- Returns {converted, moved, failed, error}: the charges now transfers, the
-- payments that took the classification, the charges left as they were and
-- the reason of the first of them. Raises invalid_charges.
create function public.convert_paypal_charges(charges jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_member uuid := public.current_member_id();
  v_item jsonb;
  v_line public.transaction_lines%rowtype;
  v_payment public.transaction_lines%rowtype;
  v_funded uuid;
  v_weights jsonb;
  v_tags uuid[];
  v_result jsonb;
  v_error text;
  v_first_error text;
  v_message text;
  v_converted int := 0;
  v_moved int := 0;
  v_failed int := 0;
begin
  -- Casts put the value in the message: invalid_charges.
  begin
    if jsonb_typeof(convert_paypal_charges.charges) is distinct from 'array'
      or jsonb_array_length(convert_paypal_charges.charges) not between 1 and 500
    then
      raise exception 'invalid_charges';
    end if;
    for v_item in select e.value from jsonb_array_elements(convert_paypal_charges.charges) as e (value) loop
      if jsonb_typeof(v_item) is distinct from 'object'
        or jsonb_typeof(v_item -> 'line_id') is distinct from 'string'
        or jsonb_typeof(v_item -> 'version') is distinct from 'number'
        or jsonb_typeof(v_item -> 'paypal_account_id') is distinct from 'string'
        or coalesce(jsonb_typeof(v_item -> 'funded_transaction_id'), 'null') not in ('string', 'null')
      then
        raise exception 'invalid_charges';
      end if;
      perform (v_item ->> 'line_id')::uuid,
        (v_item ->> 'version')::int,
        (v_item ->> 'paypal_account_id')::uuid,
        (v_item ->> 'funded_transaction_id')::uuid;
    end loop;
  exception
    when data_exception then
      raise exception 'invalid_charges';
  end;

  -- The lines of the charges in order, then the lock of the automatic
  -- matches of the owner (section 7).
  perform 1
  from public.transaction_lines l
  where l.id in (
      select (e.value ->> 'line_id')::uuid
      from jsonb_array_elements(convert_paypal_charges.charges) as e (value)
    )
    and l.paid_by_member_id = v_member
  order by l.id
  for update;
  perform pg_advisory_xact_lock(hashtextextended('matches:' || v_member::text, 0));

  for v_item in
    select e.value
    from jsonb_array_elements(convert_paypal_charges.charges) with ordinality as e (value, ord)
    order by e.ord
  loop
    v_line := null;
    v_payment := null;
    v_weights := null;
    v_tags := null;
    v_funded := (v_item ->> 'funded_transaction_id')::uuid;

    select l.* into v_line
    from public.transaction_lines l
    join public.transactions t on t.id = l.transaction_id
    where l.id = (v_item ->> 'line_id')::uuid
      and l.deleted_at is null
      and public.is_account_owner(t.account_id);

    if v_line.id is null then
      v_failed := v_failed + 1;
      v_first_error := coalesce(v_first_error, 'not_found');
      continue;
    end if;

    if v_line.kind in ('expense', 'saving') and v_funded is not null then
      select l.* into v_payment
      from public.transaction_lines l
      where l.transaction_id = v_funded
        and l.deleted_at is null
        and (select s.free from public.transfer_movement_state(v_funded) as s)
      for update;
      select jsonb_agg(jsonb_build_object('member_id', s.member_id, 'weight', s.weight))
      into v_weights
      from public.line_shares s
      where s.line_id = v_line.id;
      select array_agg(lt.tag_id) into v_tags
      from public.line_tags lt
      where lt.line_id = v_line.id;
    end if;

    v_result := public.set_manual_transfer(
      v_line.id,
      (v_item ->> 'version')::int,
      (v_item ->> 'paypal_account_id')::uuid,
      null,
      v_funded
    );
    if v_result ->> 'status' not in ('ok', 'unchanged') then
      v_error := coalesce(v_result ->> 'error', v_result ->> 'status');
      v_failed := v_failed + 1;
      v_first_error := coalesce(v_first_error, v_error);
      continue;
    end if;
    v_converted := v_converted + 1;
    continue when v_payment.id is null;

    begin
      update public.transaction_lines l
      set kind = v_line.kind,
          category_id = v_line.category_id,
          deductible_730 = v_line.deductible_730,
          excluded_from_budget = v_line.excluded_from_budget
      where l.id = v_payment.id;

      delete from public.line_shares s where s.line_id = v_payment.id;
      insert into public.line_shares (line_id, member_id, household_id, weight, amount_cents)
      select v_payment.id, c.member_id, v_payment.household_id,
             (w.value ->> 'weight')::numeric, c.amount_cents
      from public.split_cents(v_payment.amount_cents, v_weights, v_payment.paid_by_member_id) c
      join jsonb_array_elements(v_weights) as w (value)
        on (w.value ->> 'member_id')::uuid = c.member_id;

      insert into public.line_tags (line_id, tag_id)
      select v_payment.id, u.tag_id
      from unnest(v_tags) as u (tag_id)
      on conflict do nothing;

      set constraints all immediate;
      set constraints all deferred;
      v_moved := v_moved + 1;
    exception
      when others then
        get stacked diagnostics v_message = message_text;
        if v_message !~ '^[a-z][a-z0-9_]*$' then
          raise;
        end if;
    end;
  end loop;

  return jsonb_build_object(
    'converted', v_converted, 'moved', v_moved, 'failed', v_failed, 'error', v_first_error
  );
end;
$$;

comment on function public.convert_paypal_charges(jsonb) is
  'Turns charges to PayPal into transfers and gives their classification to the payments they fund (7.5); returns {converted, moved, failed, error}. Raises invalid_charges.';

revoke all on function public.convert_paypal_charges(jsonb) from public, anon;
grant execute on function public.convert_paypal_charges(jsonb) to authenticated;
