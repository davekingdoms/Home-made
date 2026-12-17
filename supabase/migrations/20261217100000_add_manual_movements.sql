-- Manual movements (docs/spec/schema.md, 5 and 9; docs/spec/sincronizzazione.md,
-- 7.4): save a manual expense, income or transfer in one call, idempotent
-- for the id generated on the device; delete it; move an expense paid by
-- the caller without account onto their cash; separate a manual movement
-- merged into an imported one. On the server side, after every sync: the
-- bank side of the manual transfers waiting for it, the manual movements
-- without account merged into the imported ones, the cash withdrawals
-- recognised by their bank code. The transfers by hand of E5 accept cash
-- and the manual accounts, and undoing a transfer deletes its manual sides.
--
-- One new column, transactions.merged_into_id: on a manual movement merged
-- into an imported one (deleted_at set) or separated from it (deleted_at
-- null again: the match is not made again). A separated movement deleted
-- later loses it, so "merged" is always merged_into_id with deleted_at.

alter table public.transactions
  add column merged_into_id uuid references public.transactions (id),
  add constraint transactions_merged_for_manual
    check (merged_into_id is null or source = 'manual');

comment on column public.transactions.merged_into_id is
  'Manual movement merged into this imported one (deleted) or separated from it (not deleted).';

-- One manual movement at most for each imported one.
create unique index transactions_merged_into_id
  on public.transactions (merged_into_id)
  where merged_into_id is not null;

-- From the app a manual movement is inserted without merge and not deleted,
-- and the merge never changes: only separate_manual_movement undoes it.
alter policy transactions_insert_manual on public.transactions
  with check (
    source = 'manual'
    and household_id = (select public.current_household_id())
    and entered_by_member_id = (select public.current_member_id())
    and merged_into_id is null
    and deleted_at is null
    and (
      -- On an own cash or manual account, paid by the caller.
      (
        account_id is not null
        and paid_by_member_id = (select public.current_member_id())
        and exists (
          select 1 from public.accounts a
          where a.id = account_id
            and a.kind in ('cash', 'manual')
            and public.is_account_owner(a.id)
        )
      )
      -- Without account: an expense paid by another member.
      or (
        account_id is null
        and paid_by_member_id <> (select public.current_member_id())
        and amount_cents < 0
      )
    )
  );

-- Not security definer: current_user is the role of the caller.
create function public.restrict_transaction_merge()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user = 'authenticated' then
    if new.merged_into_id is distinct from old.merged_into_id
      or (old.merged_into_id is not null and old.deleted_at is not null
          and new.deleted_at is null)
    then
      raise exception 'the merge of a movement does not change from the app'
        using errcode = 'insufficient_privilege';
    end if;
    -- A separated movement deleted by the user is no longer "merged".
    if old.merged_into_id is not null and old.deleted_at is null
      and new.deleted_at is not null
    then
      new.merged_into_id := null;
    end if;
  end if;
  return new;
end;
$$;

revoke all on function public.restrict_transaction_merge() from public, anon, authenticated;

create trigger transactions_restrict_merge
  before update on public.transactions
  for each row execute function public.restrict_transaction_merge();

-- F2 (docs/spec/inserimento.md). movement = {
--   id: uuid generated on the device (the outgoing movement of a transfer),
--   kind: expense | income | transfer,
--   amount_cents: integer > 0, the sign comes from the kind,
--   movement_date: 'YYYY-MM-DD',
--   account_id: own cash or manual account; null for an expense paid by
--     another member; for a transfer the account From,
--   expense and income: paid_by_member_id (null: the caller; another
--     member only for an expense without account), category_id, shares
--     (as classify_lines), tag_ids, counterparty (null or text);
--   transfer: to_account_id (the account To), pair_id (uuid of the
--     incoming movement, used when both accounts are cash or manual)
-- }.
-- Expense and income: one transaction, its line classified with
-- classify_lines (same rules and keys). Transfer: between two own accounts,
-- not archived, in the same currency, at least one cash or manual; a
-- movement on each cash or manual side, the transfer manual with the side
-- of a bank account empty (eb-sync links it, or E5). Returns
-- {status, error, version}: ok, unchanged (a transaction with that id is
-- already saved: the offline queue sent it twice) or error with a key:
-- member_not_eligible, payer_not_allowed, account_not_allowed,
-- movement_in_future, movement_before_start_date, and those of
-- classify_lines. Errors raised: invalid_movement. Security invoker.
create function public.save_manual_movement(movement jsonb)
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
  v_account_id uuid;
  v_to_id uuid;
  v_payer_id uuid;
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
          'pair_id', 'paid_by_member_id', 'category_id', 'shares', 'tag_ids', 'counterparty'
        )
      )
      or jsonb_typeof(movement -> 'id') is distinct from 'string'
      or jsonb_typeof(movement -> 'kind') is distinct from 'string'
      or jsonb_typeof(movement -> 'amount_cents') is distinct from 'number'
      or jsonb_typeof(movement -> 'movement_date') is distinct from 'string'
      or coalesce(jsonb_typeof(movement -> 'account_id'), 'null') not in ('string', 'null')
      or coalesce(jsonb_typeof(movement -> 'counterparty'), 'null') not in ('string', 'null')
    then
      raise exception 'invalid_movement';
    end if;

    v_id := (movement ->> 'id')::uuid;
    v_kind := movement ->> 'kind';
    v_amount := (movement ->> 'amount_cents')::bigint;
    v_date := (movement ->> 'movement_date')::date;
    v_account_id := (movement ->> 'account_id')::uuid;
    v_counterparty := nullif(btrim(movement ->> 'counterparty'), '');

    if v_kind not in ('expense', 'income', 'transfer')
      or (movement ->> 'amount_cents')::numeric <> v_amount
      or v_amount not between 1 and 100000000000
      or length(v_counterparty) > 200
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
          movement_date, amount_cents, currency
        )
        values (
          v_out_id, v_me.household_id, v_account.id, 'manual', v_me.id, v_me.id,
          v_date, -v_amount, v_account.currency
        );
      end if;

      if v_to.kind in ('cash', 'manual') then
        v_in_id := case when v_out_id is null then v_id else v_pair_id end;
        insert into public.transactions (
          id, household_id, account_id, source, paid_by_member_id, entered_by_member_id,
          movement_date, amount_cents, currency
        )
        values (
          v_in_id, v_me.household_id, v_to.id, 'manual', v_me.id, v_me.id,
          v_date, v_amount, v_to.currency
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
      if v_payer_id <> v_me.id then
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

      insert into public.transactions (
        id, household_id, account_id, source, paid_by_member_id, entered_by_member_id,
        movement_date, amount_cents, currency, counterparty
      )
      values (
        v_id, v_me.household_id, v_account.id, 'manual', v_payer_id, v_me.id, v_date,
        case when v_kind = 'expense' then -v_amount else v_amount end,
        coalesce(v_account.currency, 'EUR'), v_counterparty
      );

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

comment on function public.save_manual_movement(jsonb) is
  'F2: saves a manual expense, income or transfer, idempotent for its id; returns {status, error, version}. Errors: invalid_movement.';

revoke all on function public.save_manual_movement(jsonb) from public, anon;
grant execute on function public.save_manual_movement(jsonb) to authenticated;

-- E1.11 (and the deletion of a manual movement in a transfer): undoes a
-- transfer, auto or manual. The movements of the banks go back as just
-- arrived; the manual movements of the transfer (entered in F2, made by E5
-- or for a withdrawal) are deleted, so the balance of the cash goes back.
-- Otherwise as before.
create or replace function public.cancel_transfer(transfer_id uuid, version int)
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

    update public.transactions t
    set deleted_at = now()
    where t.id in (v_transfer.out_transaction_id, v_transfer.in_transaction_id)
      and t.source = 'manual'
      and t.deleted_at is null;

    for v_line in
      select l.*
      from public.transaction_lines l
      join public.transactions t on t.id = l.transaction_id
      where l.transfer_id = v_transfer.id
        and l.transaction_id in (v_transfer.out_transaction_id, v_transfer.in_transaction_id)
        and t.source = 'bank'
      order by l.id
      for update of l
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

-- E1.10: deletes a manual movement (deleted_at). One in a transfer undoes
-- the transfer (cancel_transfer: also its other manual side is deleted).
-- Only who sees it (the owner of the account; without account who entered
-- or paid it). Already deleted: unchanged. Errors: not_found, line_linked
-- (a settlement, an advance or a refund: first undo it). Security invoker.
create function public.delete_manual_movement(transaction_id uuid, version int)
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
          or exists (select 1 from public.advances a where a.line_id = l.id)
          or exists (select 1 from public.advance_repayments r where r.line_id = l.id)
        )
    ) then
      v_error := 'line_linked';
      exit op;
    end if;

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

comment on function public.delete_manual_movement(uuid, int) is
  'E1.10: deletes a manual movement, undoing its transfer; returns {status, error, version}.';

revoke all on function public.delete_manual_movement(uuid, int) from public, anon;
grant execute on function public.delete_manual_movement(uuid, int) to authenticated;

-- "Sposta sui miei Contanti" (F-6): an expense without account paid by the
-- caller, not deleted, goes on the cash of the caller. Already there:
-- unchanged. Errors: not_found (also for who only entered it),
-- account_not_allowed (no cash account, or archived). Security invoker.
create function public.move_manual_to_cash(transaction_id uuid, version int)
returns jsonb
language plpgsql
set search_path = ''
as $$
declare
  v_transaction public.transactions%rowtype;
  v_cash_id uuid;
  v_status text;
  v_error text;
  v_message text;
begin
  <<op>>
  begin
    select t.* into v_transaction
    from public.transactions t
    where t.id = move_manual_to_cash.transaction_id
      and t.source = 'manual'
      and t.deleted_at is null
      and t.paid_by_member_id = (select public.current_member_id())
      and public.can_see_transaction(t.id)
    for update;

    v_status := 'error';
    if v_transaction.id is null then
      v_error := 'not_found';
      exit op;
    end if;

    select a.id into v_cash_id
    from public.accounts a
    where a.owner_member_id = v_transaction.paid_by_member_id
      and a.kind = 'cash'
      and a.archived_at is null;

    if v_transaction.account_id is not null then
      if v_transaction.account_id = v_cash_id then
        v_status := 'unchanged';
      else
        v_error := 'not_found';
      end if;
      exit op;
    end if;

    if v_transaction.version <> move_manual_to_cash.version then
      v_status := 'conflict';
      exit op;
    end if;

    if v_cash_id is null then
      v_error := 'account_not_allowed';
      exit op;
    end if;

    update public.transactions t
    set account_id = v_cash_id
    where t.id = v_transaction.id;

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

comment on function public.move_manual_to_cash(uuid, int) is
  'F-6: moves an expense without account paid by the caller onto their cash; returns {status, error, version}.';

revoke all on function public.move_manual_to_cash(uuid, int) from public, anon;
grant execute on function public.move_manual_to_cash(uuid, int) to authenticated;

-- "Non è la stessa spesa" (F-7): transaction_id is the imported movement,
-- of an account of the caller. The manual movement merged into it comes
-- back as it was (not deleted, merged_into_id kept: the match is not made
-- again); the imported one goes back to one line as just arrived. Already
-- separated: unchanged. Errors: not_found, line_linked (a line of the
-- imported movement in a transfer, a settlement, an advance or a refund).
-- Security definer: the manual movement may have been entered by another
-- member; the caller is checked with is_account_owner().
create function public.separate_manual_movement(transaction_id uuid, version int)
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
          or exists (select 1 from public.advances a where a.line_id = l.id)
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

comment on function public.separate_manual_movement(uuid, int) is
  'F-7 "Non è la stessa spesa": undoes the merge of a manual movement into this imported one; returns {status, error, version}.';

revoke all on function public.separate_manual_movement(uuid, int) from public, anon;
grant execute on function public.separate_manual_movement(uuid, int) to authenticated;

-- A bank movement on an account of a member that a manual match can take:
-- imported, one line without kind or link, not in an installment plan, in
-- no transfer or settlement now or in the past (an undone match is not made
-- again), never the target of a merge.
create function public.manual_match_free(transaction_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select s.free and not s.cancelled
      and not exists (
        select 1 from public.transactions x
        where x.merged_into_id = manual_match_free.transaction_id
      )
    from public.transfer_movement_state(manual_match_free.transaction_id) s
  ), false)
$$;

revoke all on function public.manual_match_free(uuid) from public, anon, authenticated;

-- Makes a line of a bank movement a side of a transfer: kind transfer, no
-- category, flags false, no tag, the payer alone.
create function public.set_transfer_line(transaction_id uuid, transfer_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_line_id uuid;
begin
  for v_line_id in
    select l.id from public.transaction_lines l
    where l.transaction_id = set_transfer_line.transaction_id
      and l.deleted_at is null
    order by l.id
  loop
    update public.transaction_lines l
    set kind = 'transfer',
        transfer_id = set_transfer_line.transfer_id,
        category_id = null,
        settlement_id = null,
        deductible_730 = false,
        excluded_from_budget = false
    where l.id = v_line_id;

    delete from public.line_tags lt where lt.line_id = v_line_id;
    delete from public.line_shares s where s.line_id = v_line_id;
    insert into public.line_shares (line_id, member_id, household_id, weight, amount_cents)
    select l.id, l.paid_by_member_id, l.household_id, 1, l.amount_cents
    from public.transaction_lines l
    where l.id = v_line_id;
  end loop;
end;
$$;

revoke all on function public.set_transfer_line(uuid, uuid) from public, anon, authenticated;

-- After every sync (eb-sync, sincronizzazione.md 7.4), for the bank
-- movements of a member from `since`, under the lock of the member:
--   1. the bank side of the manual transfers waiting for it (F-3): a
--      movement of the account of the empty side, opposite to the manual
--      side, same amount and currency, 0 to 3 days after it; only a pair
--      unique on both sides;
--   2. the manual movements without account paid by the member (F-7): same
--      amount and currency, within 3 days either way, a pair unique on both
--      sides; the imported movement takes the lines of the manual one (kind,
--      category, flags, tags, weights; the date stays the bank's), the
--      manual one is deleted with merged_into_id;
--   3. the cash withdrawals (it52-5, level 1): an outgoing movement of a
--      bank or card account whose bank code has the part CWDL becomes an
--      automatic transfer towards the cash of the member, with the cash
--      side created as a manual movement.
-- A pair that fails a check is skipped (the others go on). Returns
-- {linked, merged, withdrawals}. Only the server.
create function public.apply_manual_matches(member_id uuid, since date)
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
              l.kind is distinct from 'expense'
              or l.transfer_id is not null
              or l.settlement_id is not null
              or exists (select 1 from public.advances a where a.line_id = l.id)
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

comment on function public.apply_manual_matches(uuid, date) is
  'eb-sync: bank sides of the manual transfers, merges of the manual movements without account, cash withdrawals by bank code; returns {linked, merged, withdrawals}.';

revoke all on function public.apply_manual_matches(uuid, date) from public, anon, authenticated;
grant execute on function public.apply_manual_matches(uuid, date) to service_role;

-- E5.3 completed (F-3): the other account of a transfer by hand may also
-- be the cash or a manual account of the same owner. Then
-- other_transaction_id (optional) is the manual side of a manual transfer
-- waiting for this account (the side of this account empty, opposite to
-- the line, same amount and currency, within 7 days): the transfer gets
-- this line; without it, the manual side is created on the other account
-- (opposite amount, same date) and the transfer has both sides. No funded
-- payment with these accounts. Undone with cancel_transfer, which deletes
-- the manual side. The rest unchanged.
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
