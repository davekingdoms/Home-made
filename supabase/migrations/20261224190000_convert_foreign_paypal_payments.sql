-- PayPal payments in another currency (docs/spec/sincronizzazione.md, 7.1):
-- when a charge in euro of a bank or card funds one, the payment takes the
-- euro of the charge, its real cost, and keeps its own amount and the rate
-- as original_amount_cents, original_currency and exchange_rate. Undoing
-- the transfer gives the payment its amount back.
--
-- transfers.funded_amount_cents and funded_currency: the amount of the
-- payment before the conversion; null when nothing was converted.

alter table public.transfers
  add column funded_amount_cents bigint,
  add column funded_currency text,
  add constraint transfers_funded_original check (
    (funded_amount_cents is null) = (funded_currency is null)
    and (funded_currency is null or funded_transaction_id is not null)
  );

comment on column public.transfers.funded_amount_cents is
  'Amount of the funded payment before it took the euro of the charge; null when not converted.';
comment on column public.transfers.funded_currency is
  'Currency of funded_amount_cents.';

-- A payment that can take the euro of a charge: an outflow imported in
-- another currency, never converted nor with a rate of the bank, with one
-- line only and without a transfer, a settlement, an installment plan, an
-- advance or a refund. Its classification does not matter. Internal.
create function public.is_payment_convertible(transaction_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.transactions t
    where t.id = is_payment_convertible.transaction_id
      and t.source = 'bank'
      and t.deleted_at is null
      and t.currency <> 'EUR'
      and t.amount_cents < 0
      and t.original_currency is null
      and t.original_amount_cents is null
      and t.installment_plan_id is null
      and (
        select count(*) = 1 and bool_and(
          l.transfer_id is null and l.settlement_id is null and l.installment_plan_id is null
          and not exists (select 1 from public.advances a where a.line_id = l.id)
          and not exists (select 1 from public.advance_repayments p where p.line_id = l.id)
        )
        from public.transaction_lines l
        where l.transaction_id = t.id and l.deleted_at is null
      )
  )
$$;

comment on function public.is_payment_convertible(uuid) is
  'A payment in another currency that can take the euro of a charge (7.1). Internal.';

-- The euro paid for one unit of the currency are plausible: wide bounds
-- around the usual rates, with the margin of PayPal. Only the currencies
-- matched by themselves; the same bounds are in
-- _shared/match/transfers.ts. Internal.
create function public.is_plausible_cost(currency text, amount_cents bigint, euro_cents bigint)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select coalesce((
    select is_plausible_cost.euro_cents::numeric / nullif(is_plausible_cost.amount_cents, 0)
      between b.low and b.high
    from (values
      ('USD', 0.75, 1.10),
      ('GBP', 1.00, 1.45),
      ('CHF', 0.85, 1.25)
    ) as b (currency, low, high)
    where b.currency = is_plausible_cost.currency
  ), false)
$$;

comment on function public.is_plausible_cost(text, bigint, bigint) is
  'The euro for a payment in USD, GBP or CHF are within wide bounds (7.1). Internal.';

-- The funded payment of a new transfer takes the euro of the charge, when
-- it is in another currency; the triggers bring its line and its shares
-- along. The payment was checked with is_payment_convertible. Internal.
create function public.convert_funded_payment(transfer_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_transfer public.transfers%rowtype;
  v_charge public.transactions%rowtype;
  v_payment public.transactions%rowtype;
begin
  select tr.* into v_transfer
  from public.transfers tr where tr.id = convert_funded_payment.transfer_id;
  select t.* into v_charge
  from public.transactions t where t.id = v_transfer.out_transaction_id;
  select t.* into v_payment
  from public.transactions t where t.id = v_transfer.funded_transaction_id
  for update;
  if v_payment.id is null or v_payment.currency = v_charge.currency then
    return;
  end if;

  update public.transfers tr
  set funded_amount_cents = v_payment.amount_cents,
      funded_currency = v_payment.currency
  where tr.id = v_transfer.id;

  update public.transactions t
  set amount_cents = v_charge.amount_cents,
      currency = v_charge.currency,
      original_amount_cents = v_payment.amount_cents,
      original_currency = v_payment.currency,
      exchange_rate = round(v_charge.amount_cents::numeric / v_payment.amount_cents, 4)
  where t.id = v_payment.id;
end;
$$;

comment on function public.convert_funded_payment(uuid) is
  'A payment in another currency takes the euro of the charge that funds it (7.1). Internal.';

-- A deleted transfer gives the payment its amount back, whoever deletes it
-- (cancel_transfer). A payment split in lines after the conversion keeps
-- them, in proportion. One linked in the meantime to a settlement, an
-- advance or a refund, which are in euro, stops the undo:
-- funded_payment_linked.
create function public.restore_funded_payment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_lines jsonb;
begin
  -- The app can write transfers by itself: only a payment of the PayPal
  -- account of this transfer, still as the conversion left it.
  perform 1
  from public.transactions t
  where t.id = new.funded_transaction_id
    and t.account_id = new.to_account_id
    and t.original_amount_cents = new.funded_amount_cents
    and t.original_currency = new.funded_currency
  for update;
  if not found then
    return null;
  end if;

  if exists (
    select 1
    from public.transaction_lines l
    where l.transaction_id = new.funded_transaction_id
      and l.deleted_at is null
      and (
        l.settlement_id is not null
        or exists (select 1 from public.advances a where a.line_id = l.id)
        or exists (select 1 from public.advance_repayments p where p.line_id = l.id)
      )
  ) then
    raise exception 'funded_payment_linked';
  end if;

  select jsonb_agg(jsonb_build_object('id', l.id, 'cents', l.amount_cents) order by l.position, l.id)
  into v_lines
  from public.transaction_lines l
  where l.transaction_id = new.funded_transaction_id
    and l.deleted_at is null;

  update public.transactions t
  set amount_cents = new.funded_amount_cents,
      currency = new.funded_currency,
      original_amount_cents = null,
      original_currency = null,
      exchange_rate = null
  where t.id = new.funded_transaction_id;

  -- With one line the update above already did it. With more, each takes
  -- its part, rounded on the running total: the sum is exact.
  if jsonb_array_length(v_lines) > 1 then
    update public.transaction_lines l
    set amount_cents = p.cents
    from (
      select r.id,
             round(r.upto * new.funded_amount_cents / r.total)::bigint
               - round((r.upto - r.cents) * new.funded_amount_cents / r.total)::bigint as cents
      from (
        select (e.value ->> 'id')::uuid as id,
               (e.value ->> 'cents')::numeric as cents,
               sum((e.value ->> 'cents')::numeric) over (order by e.ord) as upto,
               sum((e.value ->> 'cents')::numeric) over () as total
        from jsonb_array_elements(v_lines) with ordinality as e (value, ord)
      ) r
    ) p
    where l.id = p.id;
  end if;
  return null;
end;
$$;

create trigger transfers_restore_funded_payment
  after update of deleted_at on public.transfers
  for each row
  when (old.deleted_at is null and new.deleted_at is not null and new.funded_currency is not null)
  execute function public.restore_funded_payment();

revoke all on function public.is_payment_convertible(uuid) from public, anon, authenticated;
revoke all on function public.is_plausible_cost(text, bigint, bigint) from public, anon, authenticated;
revoke all on function public.convert_funded_payment(uuid) from public, anon, authenticated;
revoke all on function public.restore_funded_payment() from public, anon, authenticated;

-- As before, with whether a movement can take the euro of a charge.
create or replace function public.transfer_candidates(member_id uuid, since date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not exists (
    select 1 from public.members m
    where m.id = transfer_candidates.member_id
      and m.left_at is null
  ) then
    raise exception 'member_not_eligible';
  end if;
  if transfer_candidates.since is null then
    raise exception 'invalid_since';
  end if;

  return jsonb_build_object(
    'accounts', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'id', a.id,
          'kind', a.kind,
          'connection_id', a.connection_id,
          'aspsp_name', c.aspsp_name,
          'cash_account_type', a.cash_account_type,
          'funding_account_id', case when a.kind = 'paypal' then a.funding_account_id end
        )
        order by a.id
      )
      from public.accounts a
      join public.bank_connections c on c.id = a.connection_id
      where a.owner_member_id = transfer_candidates.member_id
        and a.archived_at is null
    ), '[]'::jsonb),
    'movements', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'transaction_id', t.id,
          'account_id', t.account_id,
          'amount_cents', t.amount_cents,
          'currency', t.currency,
          'movement_date', t.movement_date,
          'counterparty', t.counterparty,
          'description', t.description,
          'free', s.free,
          'in_transfer', s.in_transfer,
          'cancelled', s.cancelled,
          'convertible', public.is_payment_convertible(t.id)
        )
        order by t.movement_date, t.id
      )
      from public.transactions t
      join public.accounts a on a.id = t.account_id
      cross join lateral public.transfer_movement_state(t.id) s
      where a.owner_member_id = transfer_candidates.member_id
        and a.connection_id is not null
        and a.archived_at is null
        and t.source = 'bank'
        and t.movement_date >= transfer_candidates.since
    ), '[]'::jsonb)
  );
end;
$$;

-- As before, and the funded payment may be in another currency (USD, GBP
-- or CHF), with a plausible cost, from 7 days before to the day of the
-- charge.
create or replace function public.apply_transfers(member_id uuid, transfers jsonb)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_item jsonb;
  v_member_id uuid;
  v_from public.accounts%rowtype;
  v_to public.accounts%rowtype;
  v_out_id uuid;
  v_in_id uuid;
  v_funded_id uuid;
  v_out public.transactions%rowtype;
  v_in public.transactions%rowtype;
  v_funded public.transactions%rowtype;
  v_state record;
  v_transfer_id uuid;
  v_created int := 0;
begin
  -- Shape and types, one check at a time. Casts put the value in the
  -- message: invalid_transfers.
  begin
    if jsonb_typeof(apply_transfers.transfers) is distinct from 'array' then
      raise exception 'invalid_transfers';
    end if;
    for v_item in select e.value from jsonb_array_elements(apply_transfers.transfers) as e (value) loop
      if jsonb_typeof(v_item) is distinct from 'object' then
        raise exception 'invalid_transfers';
      end if;
      if exists (
        select 1 from jsonb_object_keys(v_item) as k (key)
        where k.key not in (
          'from_account_id', 'to_account_id', 'out_transaction_id', 'in_transaction_id',
          'funded_transaction_id'
        )
      ) then
        raise exception 'invalid_transfers';
      end if;
      if jsonb_typeof(v_item -> 'from_account_id') is distinct from 'string'
        or jsonb_typeof(v_item -> 'to_account_id') is distinct from 'string'
        or coalesce(jsonb_typeof(v_item -> 'out_transaction_id'), 'null') not in ('string', 'null')
        or coalesce(jsonb_typeof(v_item -> 'in_transaction_id'), 'null') not in ('string', 'null')
        or coalesce(jsonb_typeof(v_item -> 'funded_transaction_id'), 'null') not in ('string', 'null')
      then
        raise exception 'invalid_transfers';
      end if;
      if (v_item ->> 'out_transaction_id') is null and (v_item ->> 'in_transaction_id') is null then
        raise exception 'invalid_transfers';
      end if;
      if (v_item ->> 'funded_transaction_id') is not null and (v_item ->> 'out_transaction_id') is null then
        raise exception 'invalid_transfers';
      end if;
      perform (v_item ->> 'from_account_id')::uuid,
        (v_item ->> 'to_account_id')::uuid,
        (v_item ->> 'out_transaction_id')::uuid,
        (v_item ->> 'in_transaction_id')::uuid,
        (v_item ->> 'funded_transaction_id')::uuid;
    end loop;
  exception
    when data_exception then
      raise exception 'invalid_transfers';
  end;

  select m.id into v_member_id
  from public.members m
  where m.id = apply_transfers.member_id
    and m.left_at is null;
  if not found then
    raise exception 'member_not_eligible';
  end if;

  -- One member at a time: two connections of the same member sync
  -- together. The matches of section 7 share this lock.
  perform pg_advisory_xact_lock(hashtextextended('matches:' || v_member_id::text, 0));

  for v_item in
    select e.value
    from jsonb_array_elements(apply_transfers.transfers) with ordinality as e (value, ord)
    order by e.ord
  loop
    v_out_id := (v_item ->> 'out_transaction_id')::uuid;
    v_in_id := (v_item ->> 'in_transaction_id')::uuid;
    v_funded_id := (v_item ->> 'funded_transaction_id')::uuid;

    -- Two different accounts of the member, with a connection.
    select a.* into v_from
    from public.accounts a
    where a.id = (v_item ->> 'from_account_id')::uuid
      and a.owner_member_id = v_member_id
      and a.connection_id is not null
      and a.archived_at is null;
    continue when not found;
    select a.* into v_to
    from public.accounts a
    where a.id = (v_item ->> 'to_account_id')::uuid
      and a.owner_member_id = v_member_id
      and a.connection_id is not null
      and a.archived_at is null;
    continue when not found or v_to.id = v_from.id;

    -- The lines are locked before they are read: the app waits until the
    -- end, and what it changed before is seen here.
    perform 1
    from public.transaction_lines l
    where l.transaction_id in (v_out_id, v_in_id)
    order by l.id
    for update;

    if v_out_id is not null then
      select t.* into v_out
      from public.transactions t
      where t.id = v_out_id
        and t.account_id = v_from.id
        and t.source = 'bank'
        and t.amount_cents < 0;
      continue when not found;
      select * into v_state from public.transfer_movement_state(v_out_id);
      continue when not v_state.free or v_state.cancelled;
    end if;

    if v_in_id is not null then
      select t.* into v_in
      from public.transactions t
      where t.id = v_in_id
        and t.account_id = v_to.id
        and t.source = 'bank'
        and t.amount_cents > 0;
      continue when not found;
      continue when v_out_id is not null
        and (v_in.amount_cents <> -v_out.amount_cents or v_in.currency <> v_out.currency);
      select * into v_state from public.transfer_movement_state(v_in_id);
      continue when not v_state.free or v_state.cancelled;
    end if;

    if v_funded_id is not null then
      continue when v_to.kind <> 'paypal';
      select t.* into v_funded
      from public.transactions t
      where t.id = v_funded_id
        and t.account_id = v_to.id
        and t.source = 'bank'
        and (
          (t.currency = v_out.currency and t.amount_cents = v_out.amount_cents)
          -- Split between the PayPal balance and the funding account: a
          -- greater payment, only from the funding account of the PayPal
          -- account.
          or (t.currency = v_out.currency and t.amount_cents < v_out.amount_cents
            and v_to.funding_account_id = v_from.id)
          -- In another currency: the charge in euro is its cost.
          or (v_out.currency = 'EUR' and public.is_payment_convertible(t.id)
            and public.is_plausible_cost(t.currency, t.amount_cents, v_out.amount_cents)
            and t.movement_date between v_out.movement_date - 7 and v_out.movement_date)
        );
      continue when not found;
      select * into v_state from public.transfer_movement_state(v_funded_id);
      continue when v_state.in_transfer or v_state.cancelled;
    end if;

    insert into public.transfers (
      household_id, from_account_id, to_account_id, out_transaction_id, in_transaction_id,
      funded_transaction_id, origin
    )
    values (
      v_from.household_id, v_from.id, v_to.id, v_out_id, v_in_id, v_funded_id, 'auto'
    )
    returning id into v_transfer_id;
    perform public.convert_funded_payment(v_transfer_id);

    update public.transaction_lines l
    set kind = 'transfer',
        transfer_id = v_transfer_id
    where l.transaction_id in (v_out_id, v_in_id)
      and l.deleted_at is null;

    v_created := v_created + 1;
  end loop;

  return v_created;
end;
$$;

-- As before, and the funded payment may be in any other currency, when the
-- line is in euro: the user chose it.
create or replace function public.set_manual_transfer(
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
  v_waiting public.transfers%rowtype;
  v_waiting_count int;
  v_other_manual boolean;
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

    v_other_manual := exists (
      select 1 from public.accounts a
      where a.id = set_manual_transfer.other_account_id
        and a.kind in ('cash', 'manual')
    );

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
        and v_existing.funded_transaction_id is not distinct from set_manual_transfer.funded_transaction_id
        and (
          (v_existing.out_transaction_id is not distinct from v_out_id
            and v_existing.in_transaction_id is not distinct from v_in_id)
          or (
            v_other_manual
            and set_manual_transfer.other_transaction_id is null
            and v_existing.out_transaction_id is not null
            and v_existing.in_transaction_id is not null
            and v_transaction.id in (v_existing.out_transaction_id, v_existing.in_transaction_id)
          )
        )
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
      and a.kind in ('bank', 'card', 'paypal', 'cash', 'manual')
      and (not v_other_manual or a.currency = v_transaction.currency)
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

    if v_other_manual then
      if set_manual_transfer.funded_transaction_id is not null then
        v_error := 'transfer_side_not_valid';
        exit op;
      end if;

      -- A manual transfer waiting for this account: the one given or,
      -- without it, the only one (with more, the user picks it in E5).
      select count(*) into v_waiting_count
      from public.transfers tr
      join public.transactions t
        on t.id = coalesce(tr.in_transaction_id, tr.out_transaction_id)
      where set_manual_transfer.other_transaction_id is null
        and t.account_id = v_other_account.id
        and t.source = 'manual'
        and t.deleted_at is null
        and t.currency = v_transaction.currency
        and t.amount_cents = -v_line.amount_cents
        and abs(t.movement_date - v_line.movement_date) <= 7
        and tr.deleted_at is null
        and tr.origin = 'manual'
        and (
          (v_line.amount_cents < 0 and tr.out_transaction_id is null
            and tr.from_account_id = v_account.id)
          or (v_line.amount_cents > 0 and tr.in_transaction_id is null
            and tr.to_account_id = v_account.id)
        );
      if v_waiting_count > 1 then
        v_error := 'transfer_side_not_valid';
        exit op;
      end if;

      if set_manual_transfer.other_transaction_id is not null or v_waiting_count = 1 then
        select tr.* into v_waiting
        from public.transfers tr
        join public.transactions t
          on t.id = coalesce(set_manual_transfer.other_transaction_id,
                             tr.in_transaction_id, tr.out_transaction_id)
        where t.account_id = v_other_account.id
          and t.source = 'manual'
          and t.deleted_at is null
          and t.currency = v_transaction.currency
          and t.amount_cents = -v_line.amount_cents
          and abs(t.movement_date - v_line.movement_date) <= 7
          and tr.deleted_at is null
          and tr.origin = 'manual'
          and (
            (v_line.amount_cents < 0
              and tr.in_transaction_id = t.id
              and tr.out_transaction_id is null
              and tr.from_account_id = v_account.id)
            or (v_line.amount_cents > 0
              and tr.out_transaction_id = t.id
              and tr.in_transaction_id is null
              and tr.to_account_id = v_account.id)
          )
        for update of tr;
        if v_waiting.id is null then
          v_error := 'transfer_side_not_valid';
          exit op;
        end if;

        update public.transfers tr
        set out_transaction_id = coalesce(tr.out_transaction_id, v_transaction.id),
            in_transaction_id = coalesce(tr.in_transaction_id, v_transaction.id)
        where tr.id = v_waiting.id;
        v_transfer_id := v_waiting.id;
      else
        -- The manual side, on the other account.
        v_target := gen_random_uuid();
        insert into public.transactions (
          id, household_id, account_id, source, paid_by_member_id, entered_by_member_id,
          movement_date, amount_cents, currency
        )
        values (
          v_target, v_account.household_id, v_other_account.id, 'manual',
          v_account.owner_member_id, v_account.owner_member_id,
          v_line.movement_date, -v_line.amount_cents, v_transaction.currency
        );
        if v_line.amount_cents < 0 then
          v_in_id := v_target;
        else
          v_out_id := v_target;
        end if;

        insert into public.transfers (
          household_id, from_account_id, to_account_id, out_transaction_id, in_transaction_id,
          origin
        )
        values (v_line.household_id, v_from_id, v_to_id, v_out_id, v_in_id, 'manual')
        returning id into v_transfer_id;

        update public.transaction_lines l
        set kind = 'transfer',
            transfer_id = v_transfer_id
        where l.transaction_id = v_target;
      end if;
    else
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
          and (
            (t.currency = v_transaction.currency and t.amount_cents <= v_line.amount_cents)
            -- In another currency: the charge in euro is its cost.
            or (v_transaction.currency = 'EUR' and public.is_payment_convertible(t.id))
          )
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
      perform public.convert_funded_payment(v_transfer_id);
    end if;

    -- The line and the only line of the other movement (of a bank).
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
