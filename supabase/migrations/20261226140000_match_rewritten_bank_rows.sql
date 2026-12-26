-- Payments rewritten by the bank (docs/spec/sincronizzazione.md, section 5):
-- some banks send a payment without a reference again with another date and
-- description, in place of the previous row. ingest_bank_rows saved each
-- version as a new movement; now it updates the raw row it replaces.

-- When a row without a reference was first missing from an import of its
-- dates; null while the bank still sends it.
alter table public.bank_raw_transactions add column missing_since timestamptz;

comment on column public.bank_raw_transactions.missing_since is
  'Row without a reference no longer sent by the bank, from this import on.';

-- The words of the description of a bank row from the shop on: lower case,
-- without the opening of a card payment ("PAGAMENTO", "Pagamento POS-") and
-- what follows the shop from " - " and a date on.
create function public.bank_row_shop_words(payload jsonb)
returns text[]
language sql
immutable
set search_path = ''
as $$
  select coalesce(array_agg(w.word order by w.ord), '{}')
  from (
    select string_agg(i.item #>> '{}', ' ' order by i.ord) as description
    from jsonb_path_query(payload, '$.remittance_information[*]') with ordinality as i (item, ord)
  ) d
  cross join lateral regexp_split_to_table(
    regexp_replace(
      regexp_replace(lower(d.description), '^\s*pagamento\s+(pos\s*-\s*)?', ''),
      '\s-\s+\d.*$', ''
    ),
    '[^[:alnum:]]+'
  ) with ordinality as w (word, ord)
  where w.word <> ''
$$;

comment on function public.bank_row_shop_words(jsonb) is
  'Words of the description of a bank row, from the name of the shop on.';

-- How many words two descriptions have in common from the first one, 0 when
-- the shop is not the same. The shop opens the description and an address
-- may follow it: words in common further on (a city, a country) say nothing.
-- One word is enough only when one of the two has no other: a payment
-- service often comes before the shop.
create function public.same_shop_words(a jsonb, b jsonb)
returns int
language sql
immutable
set search_path = ''
as $$
  select case
    when c.common >= 2 or (c.common = 1 and least(cardinality(c.x), cardinality(c.y)) = 1)
      then c.common
    else 0
  end
  from (
    select s.x, s.y,
           (select count(*)::int
            from generate_series(1, least(cardinality(s.x), cardinality(s.y))) as n
            where s.x[1:n] = s.y[1:n]) as common
    from (
      select public.bank_row_shop_words(same_shop_words.a) as x,
             public.bank_row_shop_words(same_shop_words.b) as y
    ) s
  ) c
$$;

comment on function public.same_shop_words(jsonb, jsonb) is
  'Words in common from the first one between two bank rows of the same shop, 0 for another shop.';

-- The versions already saved as separate rows are missing: a later payment
-- must not take their place. A row still sent by the bank is cleared at the
-- next import.
update public.bank_raw_transactions r
set missing_since = now()
where r.entry_reference is null
  and r.status = 'BOOK'
  and exists (
    select 1
    from public.bank_raw_transactions n
    where n.account_id = r.account_id
      and n.entry_reference is null
      and n.status = 'BOOK'
      and n.fetched_at > r.fetched_at
      and n.amount_cents = r.amount_cents
      and n.currency = r.currency
      and abs(n.movement_date - r.movement_date) <= 10
      and public.same_shop_words(n.payload, r.payload) > 0
  );

-- A new parameter: the function is created again, with the same grants.
drop function public.ingest_bank_rows(uuid, jsonb);

-- Imports the rows of an account already normalized by eb-sync (sections 5
-- and 6), all or nothing, one import at a time for each account. rows:
--   [{entry_reference, status, booking_date, value_date, transaction_date,
--     amount_cents (signed), currency, dedup_hash, payload,
--     original_amount_cents, original_currency, exchange_rate, description,
--     counterparty, counterparty_email, bank_code}]
-- 1. With entry_reference: a known reference is ignored, except a saved
--    PDNG row that arrives BOOK, which is updated (status, dates, amount,
--    hash, payload). A row already a movement that arrives CNCL stays as it
--    is and is counted in booked_then_cancelled.
-- 2. Without: the rows are grouped by dedup_hash; with n rows received and
--    m saved, the ordinals m + 1 ... n are inserted; n < m is counted in
--    groups_shrunk. An identical row is never dropped. Before inserting a
--    row, step 2b looks for the row of the same payment that the bank has
--    rewritten, and updates that one.
-- 2b. Some banks send a payment without a reference more than once, with
--    another date and description each time (authorization, provisional row,
--    booked row), and take the previous row away. date_from is the first
--    date downloaded: a saved BOOK row after it, missing from this import
--    and not known as missing before, is the previous row when a new BOOK
--    row has the same amount, currency and shop and a date within 10 days. The raw row takes the new hash, dates and
--    payload; its movement does not change, and none is created. In doubt
--    the new row is inserted: a visible duplicate is better than a payment
--    lost. Without date_from (window unknown or rows refused) no row counts
--    as missing.
-- 3. The new rows (and the PDNG rows now BOOK) become movements only when
--    BOOK, from the start date of the owner of the account and with an
--    amount other than zero (section 6.1); the others are counted as
--    skipped for date or status. The trigger of the transactions creates
--    their line, to classify.
-- Returns the counts of the row of the account in sync_runs. Wrong shapes
-- and types are invalid_rows, without the value that failed.
create function public.ingest_bank_rows(account_id uuid, rows jsonb, date_from date default null)
returns table (
  rows_received int,
  raw_inserted int,
  transactions_created int,
  skipped_before_start int,
  skipped_status int,
  groups_shrunk int,
  booked_then_cancelled int
)
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_account public.accounts%rowtype;
  v_start_date date;
  v_row jsonb;
  v_id uuid;
  v_existing record;
  v_group record;
  v_saved int;
  v_received jsonb;
  v_old_hash text;
  v_old_ordinal int;
  v_new jsonb := '[]';
  v_item jsonb;
  v_raw public.bank_raw_transactions%rowtype;
  v_transaction_id uuid;
begin
  -- Shape and types, one check at a time: the order of the operands of an
  -- or is not fixed. Casts put the value in the message: invalid_rows.
  begin
    if jsonb_typeof(ingest_bank_rows.rows) is distinct from 'array' then
      raise exception 'invalid_rows';
    end if;
    for v_row in select e.value from jsonb_array_elements(ingest_bank_rows.rows) as e (value) loop
      if jsonb_typeof(v_row) is distinct from 'object' then
        raise exception 'invalid_rows';
      end if;
      if exists (
        select 1 from jsonb_object_keys(v_row) as k (key)
        where k.key not in (
          'entry_reference', 'status', 'booking_date', 'value_date', 'transaction_date',
          'amount_cents', 'currency', 'dedup_hash', 'payload', 'original_amount_cents',
          'original_currency', 'exchange_rate', 'description', 'counterparty',
          'counterparty_email', 'bank_code'
        )
      ) then
        raise exception 'invalid_rows';
      end if;
      if jsonb_typeof(v_row -> 'status') is distinct from 'string'
        or (v_row ->> 'status') not in ('BOOK', 'PDNG', 'RJCT', 'CNCL')
        or jsonb_typeof(v_row -> 'amount_cents') is distinct from 'number'
        or jsonb_typeof(v_row -> 'currency') is distinct from 'string'
        or (v_row ->> 'currency') !~ '^[A-Z]{3}$'
        or jsonb_typeof(v_row -> 'dedup_hash') is distinct from 'string'
        or (v_row ->> 'dedup_hash') !~ '^[0-9a-f]{64}$'
        or jsonb_typeof(v_row -> 'payload') is distinct from 'object'
        or coalesce(jsonb_typeof(v_row -> 'entry_reference'), 'null') not in ('string', 'null')
        or coalesce(jsonb_typeof(v_row -> 'booking_date'), 'null') not in ('string', 'null')
        or coalesce(jsonb_typeof(v_row -> 'value_date'), 'null') not in ('string', 'null')
        or coalesce(jsonb_typeof(v_row -> 'transaction_date'), 'null') not in ('string', 'null')
        or coalesce(jsonb_typeof(v_row -> 'original_amount_cents'), 'null') not in ('number', 'null')
        or coalesce(jsonb_typeof(v_row -> 'original_currency'), 'null') not in ('string', 'null')
        or coalesce(jsonb_typeof(v_row -> 'exchange_rate'), 'null') not in ('string', 'null')
        or coalesce(jsonb_typeof(v_row -> 'description'), 'null') not in ('string', 'null')
        or coalesce(jsonb_typeof(v_row -> 'counterparty'), 'null') not in ('string', 'null')
        or coalesce(jsonb_typeof(v_row -> 'counterparty_email'), 'null') not in ('string', 'null')
        or coalesce(jsonb_typeof(v_row -> 'bank_code'), 'null') not in ('string', 'null')
      then
        raise exception 'invalid_rows';
      end if;
      -- A reference is never blank; a movement has a date.
      if btrim(v_row ->> 'entry_reference') = ''
        or coalesce(v_row ->> 'booking_date', v_row ->> 'value_date', v_row ->> 'transaction_date') is null
        or (v_row ->> 'booking_date') !~ '^\d{4}-\d{2}-\d{2}$'
        or (v_row ->> 'value_date') !~ '^\d{4}-\d{2}-\d{2}$'
        or (v_row ->> 'transaction_date') !~ '^\d{4}-\d{2}-\d{2}$'
        or (v_row ->> 'original_currency') !~ '^[A-Z]{3}$'
        or (v_row ->> 'exchange_rate') !~ '^\d{1,15}(\.\d{1,20})?$'
      then
        raise exception 'invalid_rows';
      end if;
      -- Integer cents within bigint, real dates (a cast out of range is a
      -- data_exception).
      if (v_row ->> 'amount_cents')::numeric <> trunc((v_row ->> 'amount_cents')::numeric)
        or (v_row ->> 'original_amount_cents')::numeric
          <> trunc((v_row ->> 'original_amount_cents')::numeric)
      then
        raise exception 'invalid_rows';
      end if;
      perform ((v_row ->> 'amount_cents')::numeric)::bigint,
        ((v_row ->> 'original_amount_cents')::numeric)::bigint,
        (v_row ->> 'booking_date')::date,
        (v_row ->> 'value_date')::date,
        (v_row ->> 'transaction_date')::date,
        (v_row ->> 'exchange_rate')::numeric;
    end loop;
  exception
    when data_exception then
      raise exception 'invalid_rows';
  end;

  select a.* into v_account
  from public.accounts a
  where a.id = ingest_bank_rows.account_id
    and a.connection_id is not null;
  if not found then
    raise exception 'account_not_found';
  end if;

  -- One import at a time for each account: two syncs would both insert the
  -- same ordinals or the same references.
  perform pg_advisory_xact_lock(hashtextextended('bank_rows:' || v_account.id::text, 0));

  -- The owner of the account is an active member: the movements are theirs.
  select m.start_date into v_start_date
  from public.members m
  where m.id = v_account.owner_member_id
    and m.left_at is null;
  if not found then
    raise exception 'member_not_eligible';
  end if;

  rows_received := jsonb_array_length(ingest_bank_rows.rows);
  raw_inserted := 0;
  transactions_created := 0;
  skipped_before_start := 0;
  skipped_status := 0;
  groups_shrunk := 0;
  booked_then_cancelled := 0;

  -- How many rows without a reference arrived for each hash: a saved row with
  -- a higher ordinal is missing from this import.
  select coalesce(jsonb_object_agg(g.dedup_hash, g.received), '{}') into v_received
  from (
    select e.value ->> 'dedup_hash' as dedup_hash, count(*) as received
    from jsonb_array_elements(ingest_bank_rows.rows) as e (value)
    where e.value ->> 'entry_reference' is null
    group by e.value ->> 'dedup_hash'
  ) g;

  begin
    -- 1. Rows with a reference, in the order received.
    for v_row in
      select e.value
      from jsonb_array_elements(ingest_bank_rows.rows) with ordinality as e (value, ord)
      where e.value ->> 'entry_reference' is not null
      order by e.ord
    loop
      v_id := null;
      insert into public.bank_raw_transactions (
        account_id, entry_reference, dedup_hash, dedup_ordinal, status, booking_date, value_date,
        transaction_date, amount_cents, currency, payload
      )
      values (
        v_account.id, v_row ->> 'entry_reference', v_row ->> 'dedup_hash', 1, v_row ->> 'status',
        (v_row ->> 'booking_date')::date, (v_row ->> 'value_date')::date,
        (v_row ->> 'transaction_date')::date, ((v_row ->> 'amount_cents')::numeric)::bigint,
        v_row ->> 'currency', v_row -> 'payload'
      )
      on conflict (account_id, entry_reference) where entry_reference is not null do nothing
      returning id into v_id;

      if v_id is not null then
        raw_inserted := raw_inserted + 1;
        v_new := v_new || jsonb_build_array(jsonb_build_object('id', v_id, 'row', v_row));
      else
        select r.id, r.status, r.transaction_id into v_existing
        from public.bank_raw_transactions r
        where r.account_id = v_account.id
          and r.entry_reference = v_row ->> 'entry_reference'
        for update;

        if v_existing.status = 'PDNG' and v_row ->> 'status' = 'BOOK' then
          update public.bank_raw_transactions r
          set status = 'BOOK',
              booking_date = (v_row ->> 'booking_date')::date,
              value_date = (v_row ->> 'value_date')::date,
              transaction_date = (v_row ->> 'transaction_date')::date,
              amount_cents = ((v_row ->> 'amount_cents')::numeric)::bigint,
              currency = v_row ->> 'currency',
              dedup_hash = v_row ->> 'dedup_hash',
              payload = v_row -> 'payload',
              fetched_at = now()
          where r.id = v_existing.id;
          v_new := v_new || jsonb_build_array(jsonb_build_object('id', v_existing.id, 'row', v_row));
        elsif v_row ->> 'status' = 'CNCL' and v_existing.transaction_id is not null then
          booked_then_cancelled := booked_then_cancelled + 1;
        end if;
      end if;
    end loop;

    -- 2. Rows without a reference, by group of identical rows: the groups
    -- are complete because the hash holds the dates and an account is
    -- imported only with all its pages.
    for v_group in
      select e.value ->> 'dedup_hash' as dedup_hash,
             jsonb_agg(e.value order by e.ord) as group_rows,
             count(*)::int as received
      from jsonb_array_elements(ingest_bank_rows.rows) with ordinality as e (value, ord)
      where e.value ->> 'entry_reference' is null
      group by e.value ->> 'dedup_hash'
      order by min(e.ord)
    loop
      select count(*)::int into v_saved
      from public.bank_raw_transactions r
      where r.account_id = v_account.id
        and r.entry_reference is null
        and r.dedup_hash = v_group.dedup_hash;

      if v_group.received > v_saved then
        for v_ordinal in v_saved + 1 .. v_group.received loop
          v_row := v_group.group_rows -> (v_ordinal - 1);

          -- 2b. The previous version of the same payment, if the bank has
          -- just taken it away.
          v_id := null;
          if ingest_bank_rows.date_from is not null and v_row ->> 'status' = 'BOOK' then
            select r.id, r.dedup_hash, r.dedup_ordinal into v_id, v_old_hash, v_old_ordinal
            from public.bank_raw_transactions r
            cross join lateral (
              select public.same_shop_words(r.payload, v_row -> 'payload') as words,
                     abs(r.movement_date - coalesce(
                       v_row ->> 'value_date', v_row ->> 'transaction_date', v_row ->> 'booking_date'
                     )::date) as days
            ) c
            where r.account_id = v_account.id
              and r.entry_reference is null
              and r.status = 'BOOK'
              and r.missing_since is null
              and least(r.booking_date, r.value_date, r.transaction_date)
                > ingest_bank_rows.date_from
              and r.dedup_ordinal > coalesce((v_received ->> r.dedup_hash)::int, 0)
              and r.amount_cents = ((v_row ->> 'amount_cents')::numeric)::bigint
              and r.currency = v_row ->> 'currency'
              and c.days <= 10
              and c.words > 0
            order by c.words desc, c.days, r.dedup_ordinal desc, r.id
            limit 1;
          end if;
          if v_id is not null then
            update public.bank_raw_transactions r
            set dedup_hash = v_row ->> 'dedup_hash',
                dedup_ordinal = v_ordinal,
                booking_date = (v_row ->> 'booking_date')::date,
                value_date = (v_row ->> 'value_date')::date,
                transaction_date = (v_row ->> 'transaction_date')::date,
                payload = v_row -> 'payload',
                fetched_at = now()
            where r.id = v_id;
            -- The last of the identical rows left takes the free ordinal:
            -- the ordinals of a group have no gaps.
            update public.bank_raw_transactions r
            set dedup_ordinal = v_old_ordinal
            where r.id = (
              select x.id
              from public.bank_raw_transactions x
              where x.account_id = v_account.id
                and x.entry_reference is null
                and x.dedup_hash = v_old_hash
                and x.dedup_ordinal > v_old_ordinal
              order by x.dedup_ordinal desc
              limit 1
            );
            continue;
          end if;

          insert into public.bank_raw_transactions (
            account_id, entry_reference, dedup_hash, dedup_ordinal, status, booking_date,
            value_date, transaction_date, amount_cents, currency, payload
          )
          values (
            v_account.id, null, v_row ->> 'dedup_hash', v_ordinal, v_row ->> 'status',
            (v_row ->> 'booking_date')::date, (v_row ->> 'value_date')::date,
            (v_row ->> 'transaction_date')::date, ((v_row ->> 'amount_cents')::numeric)::bigint,
            v_row ->> 'currency', v_row -> 'payload'
          )
          returning id into v_id;
          raw_inserted := raw_inserted + 1;
          v_new := v_new || jsonb_build_array(jsonb_build_object('id', v_id, 'row', v_row));
        end loop;
      elsif v_group.received < v_saved then
        groups_shrunk := groups_shrunk + 1;
      end if;
    end loop;

    -- The rows without a reference missing from this import, and those that
    -- came back: only a row missing for the first time can be a payment
    -- rewritten by the bank.
    if ingest_bank_rows.date_from is not null then
      update public.bank_raw_transactions r
      set missing_since = case when m.missing then now() end
      from (
        select x.id,
               x.dedup_ordinal > coalesce((v_received ->> x.dedup_hash)::int, 0) as missing
        from public.bank_raw_transactions x
        where x.account_id = v_account.id
          and x.entry_reference is null
          and least(x.booking_date, x.value_date, x.transaction_date)
            > ingest_bank_rows.date_from
      ) m
      where r.id = m.id
        and m.missing <> (r.missing_since is not null);
    end if;

    -- 3. Movements of the new rows (section 6.1).
    for v_item in select e.value from jsonb_array_elements(v_new) as e (value) loop
      select r.* into v_raw
      from public.bank_raw_transactions r
      where r.id = (v_item ->> 'id')::uuid;
      v_row := v_item -> 'row';

      if v_raw.status <> 'BOOK' then
        skipped_status := skipped_status + 1;
      elsif v_raw.movement_date < v_start_date then
        skipped_before_start := skipped_before_start + 1;
      elsif v_raw.amount_cents = 0 then
        -- A movement is never zero: the row stays only here.
        skipped_status := skipped_status + 1;
      else
        insert into public.transactions (
          household_id, account_id, source, raw_id, paid_by_member_id, movement_date,
          booking_date, booking_status, amount_cents, currency, original_amount_cents,
          original_currency, exchange_rate, description, counterparty, counterparty_email,
          bank_code
        )
        values (
          v_account.household_id, v_account.id, 'bank', v_raw.id, v_account.owner_member_id,
          v_raw.movement_date, v_raw.booking_date, 'booked', v_raw.amount_cents, v_raw.currency,
          ((v_row ->> 'original_amount_cents')::numeric)::bigint, v_row ->> 'original_currency',
          (v_row ->> 'exchange_rate')::numeric, v_row ->> 'description', v_row ->> 'counterparty',
          v_row ->> 'counterparty_email', v_row ->> 'bank_code'
        )
        returning id into v_transaction_id;

        update public.bank_raw_transactions r
        set transaction_id = v_transaction_id
        where r.id = v_raw.id;
        transactions_created := transactions_created + 1;
      end if;
    end loop;
  exception
    when data_exception or check_violation or not_null_violation or unique_violation
      or foreign_key_violation
    then
      raise exception 'invalid_rows';
  end;

  return next;
end;
$$;

comment on function public.ingest_bank_rows(uuid, jsonb, date) is
  'Imports the normalized rows of an account and their movements in one transaction, updating the rows rewritten by the bank from date_from on; returns the counts. Errors: invalid_rows, account_not_found, member_not_eligible.';

-- Only the service role.

revoke all on function public.bank_row_shop_words(jsonb) from public, anon, authenticated;
revoke all on function public.same_shop_words(jsonb, jsonb) from public, anon, authenticated;
revoke all on function public.ingest_bank_rows(uuid, jsonb, date) from public, anon, authenticated;

grant execute on function public.bank_row_shop_words(jsonb) to service_role;
grant execute on function public.same_shop_words(jsonb, jsonb) to service_role;
grant execute on function public.ingest_bank_rows(uuid, jsonb, date) to service_role;
