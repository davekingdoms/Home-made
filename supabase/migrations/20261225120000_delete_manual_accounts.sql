-- Deletion of a manual account (docs/spec/conti.md, H2; docs/spec/schema.md, 5):
--
-- - accounts.deleted_at: a manual account deleted by its owner. It is also
--   archived, so everything that skips the archived accounts skips it, and
--   the app no longer reads it.
-- - delete_manual_account(): the account with its movements. The accounts of
--   the banks and the cash are never deleted.
-- - check_deleted_account(): no movement is left on a deleted account.

alter table public.accounts
  add column deleted_at timestamptz,
  add constraint accounts_deleted_manual_archived
    check (deleted_at is null or (kind = 'manual' and archived_at is not null));

comment on column public.accounts.deleted_at is
  'Set when the owner deleted the manual account with its movements; never read by the app.';

-- is_account_owner stays true for a deleted account: the owner still reads
-- its movements deleted, so the caches of the devices drop them.
drop policy accounts_select_own on public.accounts;
create policy accounts_select_own on public.accounts
  for select to authenticated
  using (deleted_at is null and public.is_account_owner(id));

drop policy accounts_update_own on public.accounts;
create policy accounts_update_own on public.accounts
  for update to authenticated
  using (deleted_at is null and public.is_account_owner(id))
  with check (deleted_at is null and public.is_account_owner(id));

-- A movement saved while its account is being deleted: the lock waits for
-- delete_manual_account (for update), then the movement is refused instead
-- of counting on an account nobody sees.
create function public.check_deleted_account()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_deleted_at timestamptz;
begin
  select a.deleted_at into v_deleted_at
  from public.accounts a
  where a.id = new.account_id
  for key share;
  if v_deleted_at is not null then
    raise exception 'account_not_allowed';
  end if;
  return new;
end;
$$;

revoke all on function public.check_deleted_account() from public, anon, authenticated;

create trigger transactions_check_deleted_account
  before insert or update of account_id, deleted_at on public.transactions
  for each row when (new.account_id is not null and new.deleted_at is null)
  execute function public.check_deleted_account();

-- H2 "Elimina": a manual account of the caller, archived or not, with all
-- its movements (deleted_at). Its transfers are undone (cancel_transfer: a
-- movement of a bank on the other side goes back to classify, a manual one
-- is deleted); its settlements stay without the movement linked; the
-- advances repaid by its movements are open again for that amount; its
-- savings plans are closed. Already deleted: unchanged. Errors: not_found
-- (also for a bank account and the cash), account_has_advances (an advance
-- not written off on one of its movements, repaid or not, as for
-- delete_manual_movement: first undo its refunds and remove it). Security
-- definer: the app has no grant on deleted_at and on the sides of the
-- settlements; the caller is checked here with current_member_id().
create function public.delete_manual_account(account_id uuid, version int)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_member_id uuid := public.current_member_id();
  v_account public.accounts%rowtype;
  v_transfer public.transfers%rowtype;
  v_lock_id uuid;
  v_result jsonb;
  v_status text;
  v_error text;
  v_message text;
begin
  <<op>>
  begin
    -- The locks of the automatic matches of the caller and of the other
    -- members of the settlements, in the order of their ids and before the
    -- rows (as apply_settlements).
    for v_lock_id in
      select v_member_id
      where v_member_id is not null
      union
      select x.id
      from public.transactions t
      join public.settlements s on t.id in (s.payer_transaction_id, s.payee_transaction_id)
      cross join lateral (values (s.payer_member_id), (s.payee_member_id)) as x (id)
      where t.account_id = delete_manual_account.account_id
        and t.paid_by_member_id = v_member_id
        and s.deleted_at is null
      order by 1
    loop
      perform pg_advisory_xact_lock(hashtextextended('matches:' || v_lock_id::text, 0));
    end loop;

    select a.* into v_account
    from public.accounts a
    where a.id = delete_manual_account.account_id
      and a.kind = 'manual'
      and a.owner_member_id = v_member_id
    for update;

    if v_account.id is null then
      v_status := 'error';
      v_error := 'not_found';
      exit op;
    end if;

    if v_account.deleted_at is not null then
      v_status := 'unchanged';
      exit op;
    end if;

    if v_account.version is distinct from delete_manual_account.version then
      v_status := 'conflict';
      exit op;
    end if;

    if exists (
      select 1
      from public.transactions t
      join public.transaction_lines l on l.transaction_id = t.id
      join public.advances d on d.line_id = l.id
      where t.account_id = v_account.id
        and t.deleted_at is null
        and l.deleted_at is null
        and d.written_off_at is null
    ) then
      v_status := 'error';
      v_error := 'account_has_advances';
      exit op;
    end if;

    for v_transfer in
      select tr.*
      from public.transfers tr
      where v_account.id in (tr.from_account_id, tr.to_account_id)
        and tr.deleted_at is null
      order by tr.id
    loop
      v_result := public.cancel_transfer(v_transfer.id, v_transfer.version);
      if v_result ->> 'status' <> 'ok' then
        raise exception '%', coalesce(v_result ->> 'error', 'not_found');
      end if;
    end loop;

    update public.settlements s
    set payer_transaction_id = case
          when p.account_id = v_account.id then null else s.payer_transaction_id
        end,
        payee_transaction_id = case
          when r.account_id = v_account.id then null else s.payee_transaction_id
        end
    from public.settlements x
    left join public.transactions p on p.id = x.payer_transaction_id
    left join public.transactions r on r.id = x.payee_transaction_id
    where x.id = s.id
      and s.deleted_at is null
      and (p.account_id = v_account.id or r.account_id = v_account.id);

    delete from public.advance_repayments r
    using public.transaction_lines l, public.transactions t
    where r.line_id = l.id
      and t.id = l.transaction_id
      and t.account_id = v_account.id;

    -- A plan replaced by another one still waits for its payments: neither
    -- the ones paid from this account nor the ones before a plan closed here
    -- do (as delete_investment_plan).
    update public.investment_plans p
    set replaced_by_id = null
    where p.replaced_by_id is not null
      and (
        p.account_id = v_account.id
        or p.investment_id in (
          select x.investment_id
          from public.investment_plans x
          where x.account_id = v_account.id
            and x.closed_at is null
        )
      );
    update public.investment_plans p
    set closed_at = now()
    where p.account_id = v_account.id
      and p.closed_at is null;

    update public.transactions t
    set deleted_at = now()
    where t.account_id = v_account.id
      and t.deleted_at is null;

    update public.accounts a
    set deleted_at = now(),
        archived_at = coalesce(a.archived_at, now())
    where a.id = v_account.id;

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
    (select a.version from public.accounts a where a.id = v_account.id)
  );
end;
$$;

comment on function public.delete_manual_account(uuid, int) is
  'H2: deletes a manual account of the caller with its movements; returns {status, error, version}.';

revoke all on function public.delete_manual_account(uuid, int) from public, anon;
grant execute on function public.delete_manual_account(uuid, int) to authenticated;
