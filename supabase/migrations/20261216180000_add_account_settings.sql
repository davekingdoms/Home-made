-- Accounts of the app (docs/spec/conti.md; iteration 7, PR 7.3):
--
-- - accounts.archived_by_server: an account archived by complete_bank_link
--   because a renewal no longer returned it (H2 "Non più autorizzato"). A
--   later renewal that returns it again takes it back; the owner cannot
--   restore it, since the sync would ask the bank for an account the
--   consent no longer covers.
-- - cash_account_type of a manual account (CACC, CARD, OTHR) written by the
--   app on insert (H5).
-- - my_accounts(): the balance shown of each own account, with the rule of
--   the total; my_accounts_total() now sums it, so a row and the total
--   never differ.

alter table public.accounts
  add column archived_by_server boolean not null default false,
  add constraint accounts_archived_by_server_archived
    check (not archived_by_server or archived_at is not null),
  add constraint accounts_manual_cash_account_type
    check (kind <> 'manual' or cash_account_type is null
           or cash_account_type in ('CACC', 'CARD', 'OTHR'));

comment on column public.accounts.archived_by_server is
  'True when a renewal no longer returned the account and the server archived it.';

grant insert (cash_account_type) on table public.accounts to authenticated;

-- The balance shown of each own account, archived ones too: for a bank,
-- card or PayPal account the balance in EUR of the preferred type, else
-- the first of ITAV, CLAV, XPCD, ITBD, CLBD, else any other type in
-- alphabetical order (null without a balance in EUR); for cash and manual
-- accounts in EUR the opening balance plus the movements not deleted in
-- EUR (merged manual movements are deleted).
create function public.my_accounts()
returns table (
  account_id uuid,
  balance_cents bigint,
  balance_type text,
  balance_fetched_at timestamptz
)
language sql
stable
security invoker
set search_path = ''
as $$
  select a.id, s.amount_cents, s.balance_type, s.fetched_at
  from public.accounts a
  cross join lateral (
    select b.amount_cents, b.balance_type, b.fetched_at
    from public.account_balances b
    where a.kind in ('bank', 'card', 'paypal')
      and b.account_id = a.id
      and b.currency = 'EUR'
    order by b.balance_type is not distinct from a.preferred_balance_type desc,
             array_position(array['ITAV', 'CLAV', 'XPCD', 'ITBD', 'CLBD'], b.balance_type) nulls last,
             b.balance_type
    limit 1
  ) s
  where a.owner_member_id = (select public.current_member_id())
  union all
  select a.id,
         coalesce(a.opening_balance_cents, 0) + coalesce((
           select sum(t.amount_cents)
           from public.transactions t
           where t.account_id = a.id
             and t.deleted_at is null
             and t.currency = 'EUR'
         ), 0),
         null, null
  from public.accounts a
  where a.owner_member_id = (select public.current_member_id())
    and a.kind in ('cash', 'manual')
    and a.currency = 'EUR'
$$;

comment on function public.my_accounts() is
  'Balance shown in EUR cents of each account of the caller; no row for an account without a balance in EUR.';

create or replace function public.my_accounts_total()
returns bigint
language sql
stable
security invoker
set search_path = ''
as $$
  select coalesce(sum(m.balance_cents), 0)::bigint
  from public.my_accounts() m
  join public.accounts a on a.id = m.account_id
  where a.archived_at is null
    and not a.excluded_from_total
$$;

comment on function public.my_accounts_total() is
  'Total in EUR cents of the accounts of the caller, not archived and not excluded from the total: the sum of my_accounts().';

revoke all on function public.my_accounts() from public, anon;
grant execute on function public.my_accounts() to authenticated;

-- complete_bank_link: the accounts no longer returned are marked as
-- archived by the server, and those returned again come back.
create or replace function public.complete_bank_link(request_id uuid, link jsonb)
returns table (connection_id uuid, account_count int)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_member_id uuid;
  v_request public.bank_link_requests%rowtype;
  v_member public.eb_member;
  v_connection_id uuid;
  v_account jsonb;
  v_balance jsonb;
  v_account_id uuid;
  v_identifier text;
  v_email text;
  v_email_owner uuid;
  v_count int := 0;
  v_account_ids uuid[] := '{}';
begin
  select r.member_id into v_member_id
  from public.bank_link_requests r
  where r.id = complete_bank_link.request_id;
  if not found then
    raise exception 'link_not_claimable';
  end if;

  -- One link at a time for each member: two callbacks of the same bank
  -- would both create the connection, or the same account twice.
  perform pg_advisory_xact_lock(hashtextextended('bank_link:' || v_member_id::text, 0));

  select r.* into v_request
  from public.bank_link_requests r
  where r.id = complete_bank_link.request_id
  for update;
  if v_request.used_at is null or v_request.result is not null then
    raise exception 'link_not_claimable';
  end if;

  -- The member may have left since the request: nothing is written.
  v_member := public.eb_service_member(v_member_id);

  perform public.check_bank_link(complete_bank_link.link);

  begin
    -- The connection: the one of the same member, bank and country, else a
    -- new one.
    select c.id into v_connection_id
    from public.bank_connections c
    where c.member_id = v_member.member_id
      and c.aspsp_name = v_request.aspsp_name
      and c.aspsp_country = v_request.aspsp_country
    order by c.created_at desc, c.id
    limit 1
    for update;

    if v_connection_id is null then
      insert into public.bank_connections (
        member_id, aspsp_name, aspsp_country, session_id, uses_global_app, status, valid_until
      )
      values (
        v_member.member_id, v_request.aspsp_name, v_request.aspsp_country,
        complete_bank_link.link ->> 'session_id', v_request.uses_global_app, 'active',
        (complete_bank_link.link ->> 'valid_until')::timestamptz
      )
      returning id into v_connection_id;
    else
      update public.bank_connections c
      set session_id = complete_bank_link.link ->> 'session_id',
          valid_until = (complete_bank_link.link ->> 'valid_until')::timestamptz,
          uses_global_app = v_request.uses_global_app,
          status = 'active',
          last_error = null
      where c.id = v_connection_id;
    end if;

    for v_account in
      select e.value from jsonb_array_elements(complete_bank_link.link -> 'accounts') as e (value)
    loop
      v_identifier := nullif(btrim(v_account ->> 'identifier'), '');
      v_account_id := null;

      -- A known account: same owner, same kind, same identifier; else the
      -- same account of Enable Banking in this connection; else a new one.
      if v_identifier is not null then
        select a.id into v_account_id
        from public.accounts a
        where a.owner_member_id = v_member.member_id
          and a.kind = v_account ->> 'kind'
          and a.identifier = v_identifier
        order by a.created_at, a.id
        limit 1
        for update;
      end if;

      if v_account_id is null then
        select a.id into v_account_id
        from public.accounts a
        where a.connection_id = v_connection_id
          and a.provider_account_id = v_account ->> 'uid'
        for update;
      end if;

      if v_account_id is null then
        insert into public.accounts (
          household_id, owner_member_id, kind, connection_id, provider_account_id,
          cash_account_type, currency, display_name, identifier
        )
        values (
          v_member.household_id, v_member.member_id, v_account ->> 'kind', v_connection_id,
          v_account ->> 'uid', v_account ->> 'cash_account_type', v_account ->> 'currency',
          btrim(v_account ->> 'display_name'), v_identifier
        )
        returning id into v_account_id;
      else
        -- The name, the preferences and the archive of the owner stay.
        update public.accounts a
        set kind = v_account ->> 'kind',
            connection_id = v_connection_id,
            provider_account_id = v_account ->> 'uid',
            cash_account_type = v_account ->> 'cash_account_type',
            currency = v_account ->> 'currency',
            identifier = coalesce(v_identifier, a.identifier),
            -- Archived by a renewal and returned again: back in use. An
            -- account archived by its owner stays archived.
            archived_at = case when a.archived_by_server then null else a.archived_at end,
            archived_by_server = false
        where a.id = v_account_id;
      end if;

      -- The last value for each currency and type; one statement for each
      -- balance, so a repeated pair keeps the last one.
      for v_balance in select e.value from jsonb_array_elements(v_account -> 'balances') as e (value) loop
        insert into public.account_balances (
          account_id, currency, balance_type, amount_cents, reference_date, fetched_at
        )
        values (
          v_account_id, v_balance ->> 'currency', v_balance ->> 'balance_type',
          ((v_balance -> 'amount_cents')::numeric)::bigint,
          (v_balance ->> 'reference_date')::date, now()
        )
        on conflict (account_id, currency, balance_type) do update
        set amount_cents = excluded.amount_cents,
            reference_date = excluded.reference_date,
            fetched_at = excluded.fetched_at;
      end loop;

      -- The email of a PayPal account, if nobody else has it.
      v_email := lower(nullif(btrim(v_account ->> 'paypal_email'), ''));
      if v_email is not null then
        insert into public.paypal_emails (user_id, email, source)
        values (v_member.user_id, v_email, 'linked_account')
        on conflict (email) do nothing;
        if not found then
          select pe.user_id into v_email_owner
          from public.paypal_emails pe
          where pe.email = v_email;
          if v_email_owner is distinct from v_member.user_id then
            insert into public.sync_runs (connection_id, trigger, status, error_code, finished_at)
            values (v_connection_id, 'link', 'ok', 'paypal_email_taken', now());
          end if;
        end if;
      end if;

      v_account_ids := v_account_ids || v_account_id;
      v_count := v_count + 1;
    end loop;

    -- A renewal with fewer accounts: the accounts of the connection that the
    -- new session does not return are archived, so the syncs stop asking
    -- for them (H-2), marked as archived by the server. An account archived
    -- before stays as it is.
    update public.accounts a
    set archived_at = now(),
        archived_by_server = true
    where a.connection_id = v_connection_id
      and a.archived_at is null
      and not (a.id = any (v_account_ids));

    update public.bank_link_requests r
    set result = 'ok'
    where r.id = v_request.id;
  exception
    when data_exception or check_violation or not_null_violation or unique_violation
      or foreign_key_violation
    then
      raise exception 'invalid_link';
  end;

  complete_bank_link.connection_id := v_connection_id;
  complete_bank_link.account_count := v_count;
  return next;
end;
$$;

comment on function public.complete_bank_link(uuid, jsonb) is
  'Completes a claimed link in one transaction: connection, accounts (those archived by the server and returned again restored), balances, PayPal email, accounts no longer returned archived by the server, outcome ok. Errors: link_not_claimable, member_not_eligible, invalid_link.';
