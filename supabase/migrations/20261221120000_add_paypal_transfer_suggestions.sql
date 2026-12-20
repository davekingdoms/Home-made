-- Suggested transfers to PayPal (sincronizzazione.md, 7.5): a charge of a
-- bank or card to PayPal that its owner already classified by hand as an
-- expense or a saving is never changed by the automatic rules (7.1). The
-- app suggests the transfer instead, and the owner confirms it with
-- set_manual_transfer (E1) or dismisses it once for all.
--
-- transactions.transfer_suggestion_dismissed_at: when the owner answered
-- "No, è una spesa"; the movement is never suggested again.

alter table public.transactions
  add column transfer_suggestion_dismissed_at timestamptz;

comment on column public.transactions.transfer_suggestion_dismissed_at is
  'When the owner dismissed the suggested transfer to PayPal (7.5); null otherwise.';

-- A bank or card movement with PayPal on the other side, as
-- isPaypalMovement of _shared/match/transfers.ts: the counterparty holds
-- PayPal; without one, the description holds the word PayPal. Internal.
create function public.is_paypal_movement(counterparty text, description text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select case
    when is_paypal_movement.counterparty is not null
      then is_paypal_movement.counterparty ilike '%paypal%'
    else coalesce(is_paypal_movement.description ~* '(^|[^a-z])paypal($|[^a-z])', false)
  end
$$;

comment on function public.is_paypal_movement(text, text) is
  'PayPal on the other side of a bank or card movement: counterparty, else the word in the description.';

revoke all on function public.is_paypal_movement(text, text) from public, anon, authenticated;

-- The suggestions of the signed-in member, newest charge first: one per
-- charge, with the line to classify and the payment it funds.
--
-- The charge: an outflow imported (source bank) on a bank or card account
-- of the member with a connection, not archived, with movement_date in
-- the last 45 days (today included), with PayPal (is_paypal_movement),
-- not deleted, not dismissed, not an installment, with one line only of
-- kind expense or saving and without links (is_line_linked), in no
-- transfer and no settlement, deleted or not.
--
-- The PayPal account: as 7.1, the only one funded by the account of the
-- charge; when none is, the only one without a funding account; when the
-- member has one PayPal account only, that one; otherwise none.
--
-- The payment: an outflow imported on that PayPal account, same amount
-- and currency, from 7 days before to the day of the charge, not deleted,
-- in no transfer (deleted or not), not cancelled, not a withdrawal (an
-- inflow of the same amount at most 3 days away on a bank or card of the
-- member with PayPal). Only a unique pair: a charge with more payments,
-- or a payment for more charges, has no suggestion.
create function public.paypal_transfer_suggestions(today date)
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
  if paypal_transfer_suggestions.today is null then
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
             l.id as line_id, l.version as line_version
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
        and t.movement_date between paypal_transfer_suggestions.today - 45
          and paypal_transfer_suggestions.today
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
    pairs as (
      select c.id as charge_id, c.line_id, c.line_version, c.paypal_account_id,
             c.movement_date as charge_date, p.id as payment_id
      from targets c
      join public.transactions p
        on p.account_id = c.paypal_account_id
       and p.source = 'bank'
       and p.deleted_at is null
       and p.currency = c.currency
       and p.amount_cents = c.amount_cents
       and p.movement_date between c.movement_date - 7 and c.movement_date
      cross join lateral public.transfer_movement_state(p.id) s
      where c.paypal_account_id is not null
        and not s.in_transfer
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
        'transaction_id', u.charge_id,
        'line_id', u.line_id,
        'line_version', u.line_version,
        'paypal_account_id', u.paypal_account_id,
        'funded_transaction_id', u.payment_id,
        'funded_counterparty', p.counterparty,
        'funded_date', p.movement_date,
        'funded_amount_cents', p.amount_cents,
        'currency', p.currency
      )
      order by u.charge_date desc, u.charge_id
    )
    from unique_pairs u
    join public.transactions p on p.id = u.payment_id
  ), '[]'::jsonb);
end;
$$;

comment on function public.paypal_transfer_suggestions(date) is
  'Charges to PayPal classified by hand that look like a transfer, with the payment they fund (7.5).';

revoke all on function public.paypal_transfer_suggestions(date) from public, anon;
grant execute on function public.paypal_transfer_suggestions(date) to authenticated;

-- "No, è una spesa": the owner of the account of the movement dismisses
-- its suggestion for good. Errors: not_found (no movement of the caller's
-- own accounts). Idempotent: a second call keeps the first time.
create function public.dismiss_transfer_suggestion(transaction_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  update public.transactions t
  set transfer_suggestion_dismissed_at = coalesce(t.transfer_suggestion_dismissed_at, now())
  where t.id = dismiss_transfer_suggestion.transaction_id
    and t.deleted_at is null
    and t.account_id is not null
    and public.is_account_owner(t.account_id)
  returning t.id into v_id;

  if v_id is null then
    return jsonb_build_object('status', 'error', 'error', 'not_found');
  end if;
  return jsonb_build_object('status', 'ok');
end;
$$;

comment on function public.dismiss_transfer_suggestion(uuid) is
  'The owner dismisses the suggested transfer to PayPal of a movement (7.5). Error: not_found.';

revoke all on function public.dismiss_transfer_suggestion(uuid) from public, anon;
grant execute on function public.dismiss_transfer_suggestion(uuid) to authenticated;
