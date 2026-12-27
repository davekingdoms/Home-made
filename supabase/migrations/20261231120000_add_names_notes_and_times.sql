-- Name, notes and time of the movements (docs/spec/schema.md, 5;
-- docs/spec/sincronizzazione.md, 6.2; docs/spec/dettaglio.md, E1): the
-- member who paid can give a movement another name; who is involved in a
-- line can write a note on it; a movement can have a time. The banks send
-- no time in a field of its own: it is read, with its day, from their text.

alter table public.transactions
  add column custom_name text
    constraint transactions_custom_name
    check (custom_name = btrim(custom_name) and length(custom_name) between 1 and 100),
  add column movement_time time(0);

comment on column public.transactions.custom_name is
  'Name given by hand, shown in place of the counterparty, which stays; null: the original name.';
comment on column public.transactions.movement_time is
  'Local time of the movement, read from the text of the bank or written by hand; null when unknown.';

alter table public.transaction_lines
  add column custom_name text,
  add column movement_time time(0);

comment on column public.transaction_lines.custom_name is 'Copy of the transaction.';
comment on column public.transaction_lines.movement_time is 'Copy of the transaction.';

-- A row for each line with a note. A table of its own, not a column of the
-- line: the other members may see an income line, never its note.
create table public.line_notes (
  line_id uuid primary key references public.transaction_lines (id) on delete cascade,
  note text not null
    constraint line_notes_note
    check (note = btrim(note, E' \n\t') and length(note) between 1 and 500),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table public.line_notes is
  'Notes of the lines: written and read by who is involved in the line. No note: no row.';

create function public.touch_line_note()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

revoke all on function public.touch_line_note() from public, anon, authenticated;

create trigger line_notes_touch_row
  before update on public.line_notes
  for each row execute function public.touch_line_note();

alter table public.line_notes enable row level security;

revoke all on table public.line_notes from anon, authenticated;
grant select, insert, update, delete on table public.line_notes to authenticated;

create policy line_notes_select_involved on public.line_notes
  for select to authenticated
  using (public.can_edit_line(line_id));

create policy line_notes_insert_involved on public.line_notes
  for insert to authenticated
  with check (public.can_edit_line(line_id));

create policy line_notes_update_involved on public.line_notes
  for update to authenticated
  using (public.can_edit_line(line_id))
  with check (public.can_edit_line(line_id));

create policy line_notes_delete_involved on public.line_notes
  for delete to authenticated
  using (public.can_edit_line(line_id));

-- The copies on the lines: as before, with the name and the time.

create or replace function public.create_initial_line()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_line_id uuid;
  v_category_id uuid;
begin
  select p.category_id into v_category_id
  from public.installment_plans p
  where p.id = new.installment_plan_id;

  insert into public.transaction_lines (
    transaction_id, household_id, position, amount_cents, category_id, deductible_730,
    movement_date, movement_time, counterparty, custom_name, paid_by_member_id,
    installment_plan_id
  )
  values (
    new.id, new.household_id, 1, new.amount_cents, v_category_id,
    coalesce(
      (select c.deductible_730_default from public.categories c where c.id = v_category_id),
      false
    ),
    new.movement_date, new.movement_time, new.counterparty, new.custom_name,
    new.paid_by_member_id, new.installment_plan_id
  )
  returning id into v_line_id;

  insert into public.line_shares (line_id, member_id, household_id, weight, amount_cents)
  values (v_line_id, new.paid_by_member_id, new.household_id, 1, new.amount_cents);

  return null;
end;
$$;

create or replace function public.sync_transaction_lines()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (new.movement_date, new.movement_time, new.counterparty, new.custom_name, new.paid_by_member_id)
    is distinct from
      (old.movement_date, old.movement_time, old.counterparty, old.custom_name, old.paid_by_member_id)
  then
    update public.transaction_lines l
    set movement_date = new.movement_date,
        movement_time = new.movement_time,
        counterparty = new.counterparty,
        custom_name = new.custom_name,
        paid_by_member_id = new.paid_by_member_id
    where l.transaction_id = new.id;
  end if;

  if new.amount_cents <> old.amount_cents and (
    select count(*) from public.transaction_lines l
    where l.transaction_id = new.id and l.deleted_at is null
  ) = 1 then
    update public.transaction_lines l
    set amount_cents = new.amount_cents
    where l.transaction_id = new.id and l.deleted_at is null;
  end if;

  return null;
end;
$$;

create or replace function public.prepare_transaction_line()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_transaction public.transactions%rowtype;
begin
  if tg_op = 'UPDATE' and new.transaction_id <> old.transaction_id then
    raise exception 'a line does not move to another transaction'
      using errcode = 'check_violation';
  end if;

  select t.* into v_transaction from public.transactions t where t.id = new.transaction_id;

  new.household_id := v_transaction.household_id;
  new.movement_date := v_transaction.movement_date;
  new.movement_time := v_transaction.movement_time;
  new.counterparty := v_transaction.counterparty;
  new.custom_name := v_transaction.custom_name;
  new.paid_by_member_id := v_transaction.paid_by_member_id;

  if sign(new.amount_cents) <> sign(v_transaction.amount_cents) then
    raise exception 'a line has the sign of its transaction'
      using errcode = 'check_violation';
  end if;

  return new;
end;
$$;

-- The day and the time a bank writes in the text of a movement: "DEL
-- 05/03/31 ORE 18.45", "05/03/31,ORE 18:45", "- 05/03/31 ORA 18:45",
-- "DEL 05/03/2031 18:45:10". A date without a time says nothing (it may be
-- that of an invoice), and so do a time after a point without "ore" (it may
-- be an amount) and a day after bank_date or more than 10 days before it.
-- The first good one counts; no row without one, a null time for 00:00.
create function public.bank_text_moment(description text, bank_date date)
returns table (moved_on date, moved_at time)
language sql
immutable
set search_path = ''
as $$
  -- Some banks write 00:00 for a time they do not know.
  select d.day, nullif(make_time(p.hours, p.minutes, 0), time '00:00')
  from regexp_matches(
    bank_text_moment.description,
    '(?<![0-9])([0-9]{2})/([0-9]{2})/([0-9]{4}|[0-9]{2})(?:\s*,\s*|\s+)(?:(or[ea])\s+)?([0-9]{2})([.:])([0-9]{2})(?![0-9])',
    'gi'
  ) with ordinality as m (parts, ord)
  cross join lateral (
    select m.parts[1]::int as day_of_month,
           m.parts[2]::int as month,
           case when length(m.parts[3]) = 2 then 2000 else 0 end + m.parts[3]::int as year,
           m.parts[5]::int as hours,
           m.parts[7]::int as minutes
  ) p
  cross join lateral (
    -- Null for a day that does not exist.
    select case
      when p.month between 1 and 12 and p.year >= 2000
        and p.day_of_month between 1 and extract(
          day from make_date(p.year, p.month, 1) + interval '1 month' - interval '1 day'
        )::int
      then make_date(p.year, p.month, p.day_of_month)
    end as day
  ) d
  where (m.parts[4] is not null or m.parts[6] = ':')
    and p.hours <= 23
    and p.minutes <= 59
    and d.day between bank_text_moment.bank_date - 10 and bank_text_moment.bank_date
  order by m.ord
  limit 1
$$;

comment on function public.bank_text_moment(text, date) is
  'Day and time written in the text of a bank movement dated bank_date; no row when it has none.';

-- Gives a saved movement the time in the text of its bank row, if it has
-- none, and the day in it, only while it still has the date of the bank
-- (bank_date) and nobody starts between the two.
create function public.read_movement_moment(transaction_id uuid, description text, bank_date date)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.transactions t
  set movement_time = m.moved_at,
      movement_date = case
        when t.movement_date = read_movement_moment.bank_date
          and not exists (
            select 1
            from public.members p
            where p.start_date > m.moved_on
              and (
                p.id = t.paid_by_member_id
                or p.id in (
                  select s.member_id
                  from public.transaction_lines l
                  join public.line_shares s on s.line_id = l.id
                  where l.transaction_id = t.id
                )
              )
          )
        then m.moved_on
        else t.movement_date
      end
  from public.bank_text_moment(read_movement_moment.description, read_movement_moment.bank_date) m
  where t.id = read_movement_moment.transaction_id
    and t.source = 'bank'
    and t.movement_time is null
$$;

comment on function public.read_movement_moment(uuid, text, date) is
  'Time and day of a bank movement from the text of its bank row, when it has no time yet.';

revoke all on function public.bank_text_moment(text, date) from public, anon, authenticated;
revoke all on function public.read_movement_moment(uuid, text, date) from public, anon, authenticated;
grant execute on function public.bank_text_moment(text, date) to service_role;
grant execute on function public.read_movement_moment(uuid, text, date) to service_role;

-- The import, as before (20261226140000), with the day and the time of the
-- text: the start date of the owner is compared with that day. A row
-- rewritten by the bank gives its movement the time it did not have.
create or replace function public.ingest_bank_rows(account_id uuid, rows jsonb, date_from date default null)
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
  v_old_text_has_time boolean;
  v_old_ordinal int;
  v_date date;
  v_time time;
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
            -- A time that the old text had is on the movement, or its owner
            -- took it away: it does not come back.
            select exists (
              select 1
              from public.bank_raw_transactions r
              cross join lateral public.bank_text_moment((
                select string_agg(e.value, ' ' order by e.ord)
                from jsonb_array_elements_text(
                  case jsonb_typeof(r.payload -> 'remittance_information')
                    when 'array' then r.payload -> 'remittance_information'
                    else '[]'::jsonb
                  end
                ) with ordinality as e (value, ord)
              ), r.movement_date)
              where r.id = v_id
            ) into v_old_text_has_time;
            update public.bank_raw_transactions r
            set dedup_hash = v_row ->> 'dedup_hash',
                dedup_ordinal = v_ordinal,
                booking_date = (v_row ->> 'booking_date')::date,
                value_date = (v_row ->> 'value_date')::date,
                transaction_date = (v_row ->> 'transaction_date')::date,
                payload = v_row -> 'payload',
                fetched_at = now()
            where r.id = v_id;
            -- Its movement stays as it is; a time that the old text did not
            -- have comes now, with its day.
            perform public.read_movement_moment(r.transaction_id, v_row ->> 'description', r.movement_date)
            from public.bank_raw_transactions r
            where r.id = v_id
              and r.transaction_id is not null
              and not v_old_text_has_time;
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

      -- The day and the time in the text of the bank, when it has them.
      select m.moved_on, m.moved_at into v_date, v_time
      from public.bank_text_moment(v_row ->> 'description', v_raw.movement_date) m;
      v_date := coalesce(v_date, v_raw.movement_date);

      if v_raw.status <> 'BOOK' then
        skipped_status := skipped_status + 1;
      elsif v_date < v_start_date then
        skipped_before_start := skipped_before_start + 1;
      elsif v_raw.amount_cents = 0 then
        -- A movement is never zero: the row stays only here.
        skipped_status := skipped_status + 1;
      else
        insert into public.transactions (
          household_id, account_id, source, raw_id, paid_by_member_id, movement_date,
          movement_time, booking_date, booking_status, amount_cents, currency, original_amount_cents,
          original_currency, exchange_rate, description, counterparty, counterparty_email,
          bank_code
        )
        values (
          v_account.household_id, v_account.id, 'bank', v_raw.id, v_account.owner_member_id,
          v_date, v_time, v_raw.booking_date, 'booked', v_raw.amount_cents, v_raw.currency,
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

-- F2, as before, with movement_time: 'HH:MM', null or missing without one.
create or replace function public.save_manual_movement(movement jsonb)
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
  v_time time;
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
          'pair_id', 'paid_by_member_id', 'category_id', 'shares', 'tag_ids', 'counterparty',
          'movement_time'
        )
      )
      or jsonb_typeof(movement -> 'id') is distinct from 'string'
      or jsonb_typeof(movement -> 'kind') is distinct from 'string'
      or jsonb_typeof(movement -> 'amount_cents') is distinct from 'number'
      or jsonb_typeof(movement -> 'movement_date') is distinct from 'string'
      or coalesce(jsonb_typeof(movement -> 'account_id'), 'null') not in ('string', 'null')
      or coalesce(jsonb_typeof(movement -> 'counterparty'), 'null') not in ('string', 'null')
      or coalesce(jsonb_typeof(movement -> 'movement_time'), 'null') not in ('string', 'null')
      or (movement ->> 'movement_time') !~ '^([01]\d|2[0-3]):[0-5]\d$'
    then
      raise exception 'invalid_movement';
    end if;

    v_id := (movement ->> 'id')::uuid;
    v_kind := movement ->> 'kind';
    v_amount := (movement ->> 'amount_cents')::bigint;
    v_date := (movement ->> 'movement_date')::date;
    v_time := (movement ->> 'movement_time')::time;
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
          movement_date, movement_time, amount_cents, currency
        )
        values (
          v_out_id, v_me.household_id, v_account.id, 'manual', v_me.id, v_me.id,
          v_date, v_time, -v_amount, v_account.currency
        );
      end if;

      if v_to.kind in ('cash', 'manual') then
        v_in_id := case when v_out_id is null then v_id else v_pair_id end;
        insert into public.transactions (
          id, household_id, account_id, source, paid_by_member_id, entered_by_member_id,
          movement_date, movement_time, amount_cents, currency
        )
        values (
          v_in_id, v_me.household_id, v_to.id, 'manual', v_me.id, v_me.id,
          v_date, v_time, v_amount, v_to.currency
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
        movement_date, movement_time, amount_cents, currency, counterparty
      )
      values (
        v_id, v_me.household_id, v_account.id, 'manual', v_payer_id, v_me.id, v_date,
        v_time,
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

-- A manual movement merged into an imported one (F-7) brings its name, its
-- time and the notes of its lines, in the order of the lines; separated
-- again, the imported one leaves the name and the notes it took, if nobody
-- has changed them.
create function public.carry_merged_details()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.merged_into_id is null and new.merged_into_id is not null then
    update public.transactions t
    set custom_name = coalesce(t.custom_name, new.custom_name),
        movement_time = coalesce(t.movement_time, new.movement_time)
    where t.id = new.merged_into_id
      and (new.custom_name is not null or new.movement_time is not null);

    insert into public.line_notes (line_id, note)
    select b.id, n.note
    from (
      select l.id, row_number() over (order by l.position, l.id) as ord
      from public.transaction_lines l
      where l.transaction_id = new.id and l.deleted_at is null
    ) a
    join public.line_notes n on n.line_id = a.id
    join (
      select l.id, row_number() over (order by l.position, l.id) as ord
      from public.transaction_lines l
      where l.transaction_id = new.merged_into_id and l.deleted_at is null
    ) b on b.ord = a.ord
    on conflict (line_id) do nothing;
  elsif new.merged_into_id is not null
    and old.deleted_at is not null and new.deleted_at is null
  then
    update public.transactions t
    set custom_name = null
    where t.id = new.merged_into_id
      and t.custom_name = new.custom_name;

    delete from public.line_notes b
    using public.transaction_lines l
    where l.id = b.line_id
      and l.transaction_id = new.merged_into_id
      and b.note in (
        select n.note
        from public.line_notes n
        join public.transaction_lines a on a.id = n.line_id
        where a.transaction_id = new.id
      );
  end if;
  return null;
end;
$$;

revoke all on function public.carry_merged_details() from public, anon, authenticated;

create trigger transactions_carry_merged_details
  after update of merged_into_id, deleted_at on public.transactions
  for each row execute function public.carry_merged_details();

-- The matches of the manual movements, as before (20261223100000): a
-- withdrawal entered by hand is compared also with the date of the bank, and
-- the cash side of one recognised by its code takes the time too.
create or replace function public.apply_manual_matches(member_id uuid, since date)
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
      select t.id, t.account_id, t.amount_cents, t.currency, t.movement_date,
             r.movement_date as bank_date
      from public.transactions t
      join public.accounts a on a.id = t.account_id
      left join public.bank_raw_transactions r on r.id = t.raw_id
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
       and (
         b.movement_date - w.movement_date between 0 and 3
         -- The day in the text may be the one before the day written by
         -- hand: a withdrawal at midnight.
         or b.bank_date - w.movement_date between 0 and 3
       )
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
              l.kind is null
              or l.kind not in ('expense', 'advance')
              or l.transfer_id is not null
              or l.settlement_id is not null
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

        -- The advance, open or closed, goes with its refunds to the line of
        -- the bank; the manual line would come back as an expense, or to be
        -- classified without a category.
        update public.advances a set line_id = v_new_line_id where a.line_id = v_line.id;
        update public.transaction_lines l
        set kind = case when l.category_id is null then null else 'expense' end
        where l.id = v_line.id and l.kind = 'advance';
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
      select t.id, t.account_id, t.amount_cents, t.movement_date, t.movement_time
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
          movement_date, movement_time, amount_cents, currency
        )
        values (
          v_cash_tx_id, v_member.household_id, v_cash.id, 'manual', v_member.id, v_member.id,
          v_pair.movement_date, v_pair.movement_time, -v_pair.amount_cents, v_cash.currency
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

-- G1.6, as before, with the name written by who received the income.
create or replace function public.analysis_income(member_id uuid, from_date date, to_date date)
returns table (
  line_id uuid,
  movement_date date,
  counterparty text,
  category_id uuid,
  share_member_id uuid,
  cents bigint
)
language sql
stable
security definer
set search_path = ''
as $$
  select l.id, l.movement_date, coalesce(l.custom_name, l.counterparty),
         -- A personal category of another member stays theirs.
         case
           when c.scope = 'personal' and c.owner_member_id <> m.id then c.parent_id
           else c.id
         end,
         s.member_id, s.amount_cents
  from public.members m
  join public.transaction_lines l on l.household_id = m.household_id
  join public.transactions t on t.id = l.transaction_id
  join public.line_shares s on s.line_id = l.id
  left join public.categories c on c.id = l.category_id
  where m.id = analysis_income.member_id
    and l.kind = 'income'
    and l.deleted_at is null
    and not l.excluded_from_budget
    and l.movement_date between greatest(analysis_income.from_date, m.start_date) and analysis_income.to_date
    and t.deleted_at is null
    and t.currency = 'EUR'
    and (
      l.paid_by_member_id = m.id
      or exists (
        select 1 from public.line_shares own
        where own.line_id = l.id and own.member_id = m.id
      )
      or coalesce((
        select us.show_income
        from public.members payer
        join public.user_settings us on us.user_id = payer.user_id
        where payer.id = l.paid_by_member_id
      ), true)
    )
$$;

-- The movements already saved: the time and the day of their bank rows.
select public.read_movement_moment(t.id, t.description, r.movement_date)
from public.transactions t
join public.bank_raw_transactions r on r.id = t.raw_id
where t.source = 'bank';

-- The cash side of the withdrawals recognised by their code follows them,
-- while it still has the date of the bank.
update public.transactions c
set movement_date = t.movement_date,
    movement_time = t.movement_time
from public.transfers tr
join public.transactions t on t.id = tr.out_transaction_id
join public.bank_raw_transactions r on r.id = t.raw_id
where tr.in_transaction_id = c.id
  and tr.origin = 'auto'
  and tr.deleted_at is null
  and c.source = 'manual'
  and c.deleted_at is null
  and c.movement_date = r.movement_date
  and t.movement_time is not null;
