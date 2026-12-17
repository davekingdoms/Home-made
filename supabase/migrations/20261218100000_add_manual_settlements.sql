-- Settlements by hand from E5 (docs/spec/dettaglio.md, E5.3; iteration 6):
-- a movement of the caller becomes the side of a settlement with another
-- member, linked to a settlement marked by hand or new.
--
-- A movement of a settlement undone ("Non è un conguaglio") keeps its id
-- in the deleted settlement, so the server never makes it again: the sides
-- are unique only among the settlements not deleted, and a movement undone
-- can be linked by hand to another settlement.

alter table public.settlements
  drop constraint settlements_payer_transaction_id_key,
  drop constraint settlements_payee_transaction_id_key;

create unique index settlements_payer_transaction_id_active
  on public.settlements (payer_transaction_id)
  where deleted_at is null;

create unique index settlements_payee_transaction_id_active
  on public.settlements (payee_transaction_id)
  where deleted_at is null;

-- E5.3 Conguaglio: line_id is the only line of a movement of the caller, on
-- an own account; the sign says the direction (an outflow: the caller pays
-- other_member_id; an inflow: the caller receives). With settlement_id the
-- movement becomes the free side of that settlement (not deleted, same pair
-- and direction, same amount and currency); without it a new settlement
-- with the date of the movement. The origin of a new one follows the
-- account: paypal, bank_transfer for a bank or a card, manual for the cash
-- and the manual accounts. The line becomes kind settlement, without
-- category, tags or flags, with the whole share of the payer (the lines of
-- one member do not move a balance).
-- Returns {status, error, version} with the version of the line, as the
-- other functions of the classification. unchanged: the line is already in
-- a settlement not deleted with that member in that direction (and, when
-- given, that settlement). Errors: not_found (a line the caller cannot
-- change, deleted, or of a movement paid by someone else), conflict,
-- line_linked, kind_not_allowed (more lines, an installment, amount zero),
-- currency_not_supported (only EUR for now), account_not_allowed,
-- member_not_eligible, settlement_side_not_valid. Security definer: it
-- writes the settlement with its sides and the locks of the automatic
-- matches of both members; the caller is checked here with
-- current_member_id().
create function public.set_manual_settlement(
  line_id uuid,
  version int,
  other_member_id uuid,
  settlement_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_member_id uuid := public.current_member_id();
  v_line public.transaction_lines%rowtype;
  v_transaction public.transactions%rowtype;
  v_account public.accounts%rowtype;
  v_existing public.settlements%rowtype;
  v_settlement public.settlements%rowtype;
  v_payer_id uuid;
  v_payee_id uuid;
  v_amount bigint;
  v_settlement_id uuid;
  v_lock_id uuid;
  v_status text;
  v_error text;
  v_message text;
begin
  <<op>>
  begin
    select l.* into v_line
    from public.transaction_lines l
    where l.id = set_manual_settlement.line_id
    for update;

    select t.* into v_transaction from public.transactions t where t.id = v_line.transaction_id;

    if v_line.id is null
      or v_member_id is null
      or v_line.deleted_at is not null
      or v_transaction.deleted_at is not null
      or v_transaction.paid_by_member_id is distinct from v_member_id
      or not public.can_edit_line(v_line.id)
    then
      v_line := null;
      v_status := 'error';
      v_error := 'not_found';
      exit op;
    end if;

    v_amount := abs(v_line.amount_cents);
    if v_line.amount_cents < 0 then
      v_payer_id := v_member_id;
      v_payee_id := set_manual_settlement.other_member_id;
    else
      v_payer_id := set_manual_settlement.other_member_id;
      v_payee_id := v_member_id;
    end if;

    if v_line.settlement_id is not null then
      select s.* into v_existing from public.settlements s where s.id = v_line.settlement_id;
      if v_existing.deleted_at is null
        and v_existing.payer_member_id = v_payer_id
        and v_existing.payee_member_id = v_payee_id
        and (set_manual_settlement.settlement_id is null
          or v_existing.id = set_manual_settlement.settlement_id)
      then
        v_status := 'unchanged';
        exit op;
      end if;
    end if;

    v_status := 'error';
    if v_line.version <> set_manual_settlement.version then
      v_status := 'conflict';
      exit op;
    end if;

    if public.is_line_linked(v_line.id) then
      v_error := 'line_linked';
      exit op;
    end if;

    -- The whole movement is the side: one line, no installment plan.
    if v_line.amount_cents = 0
      or v_line.installment_plan_id is not null
      or v_transaction.installment_plan_id is not null
      or (
        select count(*) from public.transaction_lines l
        where l.transaction_id = v_transaction.id and l.deleted_at is null
      ) <> 1
    then
      v_error := 'kind_not_allowed';
      exit op;
    end if;

    if v_transaction.currency <> 'EUR' then
      v_error := 'currency_not_supported';
      exit op;
    end if;

    select a.* into v_account
    from public.accounts a
    where a.id = v_transaction.account_id
      and a.owner_member_id = v_member_id;
    if v_account.id is null then
      v_error := 'account_not_allowed';
      exit op;
    end if;

    if set_manual_settlement.other_member_id is null
      or set_manual_settlement.other_member_id = v_member_id
      or not exists (
        select 1 from public.members m
        where m.id = set_manual_settlement.other_member_id
          and m.household_id = v_line.household_id
          and m.left_at is null
      )
    then
      v_error := 'member_not_eligible';
      exit op;
    end if;

    -- The locks of the automatic matches of the two members, in the order
    -- of their ids (as apply_settlements and cancel_settlement).
    for v_lock_id in
      select x.id from (values (v_payer_id), (v_payee_id)) as x (id) order by x.id
    loop
      perform pg_advisory_xact_lock(hashtextextended('matches:' || v_lock_id::text, 0));
    end loop;

    -- Not already a side of a settlement or of a transfer not deleted.
    if exists (
      select 1 from public.settlements s
      where s.deleted_at is null
        and v_transaction.id in (s.payer_transaction_id, s.payee_transaction_id)
    ) or exists (
      select 1 from public.transfers tr
      where tr.deleted_at is null
        and v_transaction.id in (tr.out_transaction_id, tr.in_transaction_id)
    ) then
      v_error := 'settlement_side_not_valid';
      exit op;
    end if;

    if set_manual_settlement.settlement_id is not null then
      select s.* into v_settlement
      from public.settlements s
      where s.id = set_manual_settlement.settlement_id
        and s.household_id = v_line.household_id
        and s.deleted_at is null
        and s.payer_member_id = v_payer_id
        and s.payee_member_id = v_payee_id
        and s.amount_cents = v_amount
        and s.currency = v_transaction.currency
        and (case when v_line.amount_cents < 0 then s.payer_transaction_id
                  else s.payee_transaction_id end) is null
      for update;
      if v_settlement.id is null then
        v_error := 'settlement_side_not_valid';
        exit op;
      end if;

      if v_line.amount_cents < 0 then
        update public.settlements s set payer_transaction_id = v_transaction.id
        where s.id = v_settlement.id;
      else
        update public.settlements s set payee_transaction_id = v_transaction.id
        where s.id = v_settlement.id;
      end if;
      v_settlement_id := v_settlement.id;
    else
      insert into public.settlements (
        household_id, payer_member_id, payee_member_id, amount_cents, currency, settled_on,
        origin, payer_transaction_id, payee_transaction_id, created_by_member_id
      )
      values (
        v_line.household_id, v_payer_id, v_payee_id, v_amount, v_transaction.currency,
        v_transaction.movement_date,
        case v_account.kind
          when 'paypal' then 'paypal'
          when 'bank' then 'bank_transfer'
          when 'card' then 'bank_transfer'
          else 'manual'
        end,
        case when v_line.amount_cents < 0 then v_transaction.id end,
        case when v_line.amount_cents > 0 then v_transaction.id end,
        v_member_id
      )
      returning id into v_settlement_id;
    end if;

    update public.transaction_lines l
    set kind = 'settlement',
        settlement_id = v_settlement_id,
        category_id = null,
        transfer_id = null,
        deductible_730 = false,
        excluded_from_budget = false
    where l.id = v_line.id;

    delete from public.line_tags lt where lt.line_id = v_line.id;

    delete from public.line_shares s where s.line_id = v_line.id;
    insert into public.line_shares (line_id, member_id, household_id, weight, amount_cents)
    values (v_line.id, v_line.paid_by_member_id, v_line.household_id, 1, v_line.amount_cents);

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

comment on function public.set_manual_settlement(uuid, int, uuid, uuid) is
  'E5.3: makes a movement of the caller the side of a settlement with another member, linked to one marked by hand or new. Returns {status, error, version}.';

revoke all on function public.set_manual_settlement(uuid, int, uuid, uuid) from public, anon;
grant execute on function public.set_manual_settlement(uuid, int, uuid, uuid) to authenticated;
