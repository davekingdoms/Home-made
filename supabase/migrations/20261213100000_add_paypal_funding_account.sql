-- The funding account of a PayPal account, the payment split between the
-- PayPal balance and the bank, and the default name "PayPal"
-- (docs/spec/schema.md, 4, 5 and 9; docs/spec/sincronizzazione.md, 6.4 and
-- 7.1).
--
-- accounts.funding_account_id: the bank or card account that funds a
-- PayPal account. The charges of that account to PayPal become transfers
-- to this PayPal account, also with more PayPal accounts, and may fund a
-- PayPal payment of a greater amount (the rest from the PayPal balance).
-- No new table.

alter table public.accounts
  add column funding_account_id uuid references public.accounts (id) on delete set null;

comment on column public.accounts.funding_account_id is
  'PayPal only: the bank or card account of the same owner that funds it, or null.';

create index accounts_funding_account_id on public.accounts (funding_account_id);

-- Only on a PayPal account; the account named is of the same owner, a bank
-- or a card, not archived when it is written. Checked only when the
-- column (or the kind) changes: archiving the funding account later keeps
-- the value. Security definer: it reads the other account whatever the
-- caller sees. Error: funding_account_not_valid.
create function public.check_account_funding()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.funding_account_id is null then
    return new;
  end if;
  if tg_op = 'UPDATE'
    and new.funding_account_id is not distinct from old.funding_account_id
    and new.kind is not distinct from old.kind
    and new.owner_member_id is not distinct from old.owner_member_id
  then
    return new;
  end if;
  if new.kind <> 'paypal' or not exists (
    select 1
    from public.accounts a
    where a.id = new.funding_account_id
      and a.owner_member_id = new.owner_member_id
      and a.kind in ('bank', 'card')
      and a.archived_at is null
  ) then
    raise exception 'funding_account_not_valid';
  end if;
  return new;
end;
$$;

comment on function public.check_account_funding() is
  'Trigger: the funding account is a bank or card account of the same owner, not archived, on a PayPal account. Error: funding_account_not_valid.';

revoke all on function public.check_account_funding() from public, anon, authenticated;

create trigger accounts_check_funding
  before insert or update of funding_account_id, kind, owner_member_id on public.accounts
  for each row execute function public.check_account_funding();

-- The owner sets it, like the name (RLS unchanged: only the owner).
grant update (funding_account_id) on table public.accounts to authenticated;

-- The default name of the PayPal accounts is "PayPal" (no longer the
-- email); the accounts never renamed (name = identifier) take it. The app
-- shows "PayPal (email)" when the owner has more than one PayPal account.
-- A function only so that pgTAP can test what this migration does; internal,
-- nobody else executes it. Returns the number of accounts renamed.
create function public.rename_default_paypal_accounts()
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_count int;
begin
  update public.accounts a
  set display_name = 'PayPal'
  where a.kind = 'paypal'
    and a.display_name = a.identifier;
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

comment on function public.rename_default_paypal_accounts() is
  'Internal, for the migration of the default name: PayPal accounts never renamed take the name PayPal.';

revoke all on function public.rename_default_paypal_accounts() from public, anon, authenticated;

select public.rename_default_paypal_accounts();

-- The candidates of the automatic transfers: the accounts carry the
-- funding account (PayPal only; null otherwise). Signature unchanged.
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
          'cancelled', s.cancelled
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

-- The funded payment: the same amount as before, or a greater one (same
-- currency and sign) only when the funding account of the PayPal account
-- is the account of the charge. The rest unchanged.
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
        and t.currency = v_out.currency
        and (
          t.amount_cents = v_out.amount_cents
          -- Split between the PayPal balance and the funding account: a
          -- greater payment, only from the funding account of the PayPal
          -- account.
          or (t.amount_cents < v_out.amount_cents and v_to.funding_account_id = v_from.id)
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

-- By hand the funded payment may have the same or a greater amount (same
-- currency): the choice is of the user, without the funding account. The
-- rest unchanged.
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
        and t.amount_cents <= v_line.amount_cents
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
