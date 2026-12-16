-- Credentials from the app and the link of a bank (docs/spec/sincronizzazione.md,
-- sections 2, 3 and 9; iteration 7, PR 7.1):
--
-- - my_eb_credentials(): what the app may know of its own Enable Banking
--   application, the id and the date; never the key.
-- - eb_save_credentials(): eb_set_credentials and, when the application
--   changes, the connections of the old one stopped (consent_revoked), in
--   one transaction.
-- - eb_credential_sessions() and eb_delete_credentials(): the sessions to
--   revoke, then the credentials deleted (the trigger takes the key out of
--   Vault) and the connections stopped (credentials_deleted).
-- - finish_link_request() takes the new code link_no_accounts.
-- - complete_bank_link() archives the accounts of the connection that a
--   renewal no longer returns.
--
-- Errors are only keys, never a value.

-- Own credentials, for the app

-- The Enable Banking application of the caller: its id and when it was
-- set; no row without credentials. The key never leaves Vault.
create function public.my_eb_credentials()
returns table (app_id text, updated_at timestamptz)
language sql
stable
security definer
set search_path = ''
as $$
  select c.app_id, c.updated_at
  from public.eb_credentials c
  where c.user_id = auth.uid()
$$;

comment on function public.my_eb_credentials() is
  'Id and date of the Enable Banking application of the caller; never the key. No row without credentials.';

-- Connections of a person on her own application

-- Stops the connections of the members of a person that use her own
-- application and are not stopped yet: status revoked, last_error = code.
-- The connections on the global application stay as they are. Returns how
-- many. Only for the functions below.
create function public.stop_own_app_connections(user_id uuid, code text)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_count int;
begin
  if stop_own_app_connections.code is null
    or stop_own_app_connections.code not in ('consent_revoked', 'credentials_deleted')
  then
    raise exception 'invalid_code';
  end if;

  update public.bank_connections c
  set status = 'revoked',
      last_error = stop_own_app_connections.code
  where c.uses_global_app = false
    and c.status <> 'revoked'
    and c.member_id in (
      select m.id from public.members m where m.user_id = stop_own_app_connections.user_id
    );
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

comment on function public.stop_own_app_connections(uuid, text) is
  'Stops the connections of a person on her own Enable Banking application. Errors: invalid_code.';

-- Saves the application of a person (eb_set_credentials); when it replaces
-- another application, the connections of the old one cannot sync any more
-- and are stopped as revoked consents, to renew. The same application with
-- a new key keeps them. Returns how many connections were stopped.
create function public.eb_save_credentials(user_id uuid, app_id text, private_key text)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_old_app_id text;
begin
  select c.app_id into v_old_app_id
  from public.eb_credentials c
  where c.user_id = eb_save_credentials.user_id;

  perform public.eb_set_credentials(
    eb_save_credentials.user_id, eb_save_credentials.app_id, eb_save_credentials.private_key
  );

  if v_old_app_id is not null and v_old_app_id <> eb_save_credentials.app_id then
    return public.stop_own_app_connections(eb_save_credentials.user_id, 'consent_revoked');
  end if;
  return 0;
end;
$$;

comment on function public.eb_save_credentials(uuid, text, text) is
  'Saves the Enable Banking application of a person; a different application stops the connections of the old one. Errors: invalid_credentials.';

-- Sessions of Enable Banking of the connections of a person on her own
-- application, not stopped yet: the ones to revoke before her credentials
-- change or go.
create function public.eb_credential_sessions(user_id uuid)
returns table (session_id text)
language sql
stable
security definer
set search_path = ''
as $$
  select c.session_id
  from public.bank_connections c
  join public.members m on m.id = c.member_id
  where m.user_id = eb_credential_sessions.user_id
    and c.uses_global_app = false
    and c.status <> 'revoked'
    and c.session_id is not null
  order by c.created_at, c.id
$$;

comment on function public.eb_credential_sessions(uuid) is
  'Sessions of the connections of a person on her own Enable Banking application that are not stopped.';

-- Deletes the application of a person (the trigger deletes the key from
-- Vault) and stops her connections on it, in one transaction. Returns
-- whether there were credentials.
create function public.eb_delete_credentials(user_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_found boolean;
begin
  perform pg_advisory_xact_lock(
    hashtextextended('eb_private_key:' || eb_delete_credentials.user_id::text, 0)
  );
  delete from public.eb_credentials c where c.user_id = eb_delete_credentials.user_id;
  v_found := found;
  perform public.stop_own_app_connections(eb_delete_credentials.user_id, 'credentials_deleted');
  return v_found;
end;
$$;

comment on function public.eb_delete_credentials(uuid) is
  'Deletes the Enable Banking application of a person and stops her connections on it.';

-- Outcome of a link that did not complete: also no account returned

create or replace function public.finish_link_request(request_id uuid, result text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if finish_link_request.result is null
    or finish_link_request.result not in (
      'link_cancelled', 'link_rejected', 'link_failed', 'link_no_accounts'
    )
  then
    raise exception 'invalid_result';
  end if;

  update public.bank_link_requests r
  set result = finish_link_request.result
  where r.id = finish_link_request.request_id
    and r.used_at is not null
    and r.result is null;
  if not found then
    raise exception 'link_not_claimable';
  end if;
end;
$$;

comment on function public.finish_link_request(uuid, text) is
  'Writes the outcome of a link that did not complete on a claimed request. Errors: invalid_result, link_not_claimable.';

-- Completion of a link: the accounts no longer returned are archived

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
            identifier = coalesce(v_identifier, a.identifier)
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
    -- for them (H-2). An account archived before stays as it is.
    update public.accounts a
    set archived_at = now()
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
  'Completes a claimed link in one transaction: connection, accounts, balances, PayPal email, accounts no longer returned archived, outcome ok. Errors: link_not_claimable, member_not_eligible, invalid_link.';

-- Grants: my_eb_credentials to the app; the rest only to the service role,
-- and stop_own_app_connections to nobody.

revoke all on function public.my_eb_credentials() from public, anon;
revoke all on function public.stop_own_app_connections(uuid, text) from public, anon, authenticated, service_role;
revoke all on function public.eb_save_credentials(uuid, text, text) from public, anon, authenticated;
revoke all on function public.eb_credential_sessions(uuid) from public, anon, authenticated;
revoke all on function public.eb_delete_credentials(uuid) from public, anon, authenticated;

grant execute on function public.my_eb_credentials() to authenticated;
grant execute on function public.eb_save_credentials(uuid, text, text) to service_role;
grant execute on function public.eb_credential_sessions(uuid) to service_role;
grant execute on function public.eb_delete_credentials(uuid) to service_role;
