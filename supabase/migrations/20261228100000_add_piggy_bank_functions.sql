-- Piggy banks in the app (docs/spec/riepilogo-saldi.md, C1.7 and C4;
-- docs/spec/analisi.md, G1.9; docs/spec/schema.md, 11).
--
-- A real entry is one line of kind saving of its member: a movement split
-- in two savings can go to two piggy banks. The entry says what the line
-- says: a new amount or day follows, a line no longer a saving leaves the
-- piggy bank. A virtual entry moves no money.
--
-- The app no longer writes the tables: only these functions do, and the
-- last member of a piggy bank is never removed. Locks: the movement, its line, then
-- the piggy bank.

-- Entries

alter table public.piggy_bank_entries
  add column line_id uuid references public.transaction_lines (id) on delete cascade,
  add constraint piggy_bank_entries_line_by_kind check ((line_id is not null) = (kind = 'real'));

comment on column public.piggy_bank_entries.line_id is
  'The line of kind saving of a real entry; a line is in one piggy bank at most.';

create unique index piggy_bank_entries_line_id
  on public.piggy_bank_entries (line_id)
  where deleted_at is null;
-- For the foreign key: also the entries deleted.
create index piggy_bank_entries_all_line_id on public.piggy_bank_entries (line_id);

-- An entry that goes is not checked: its movement can have another owner by
-- now.
create or replace function public.check_piggy_bank_entry()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.deleted_at is not null then
    return new;
  end if;

  if tg_op = 'INSERT'
    or (new.piggy_bank_id, new.member_id) is distinct from (old.piggy_bank_id, old.member_id)
  then
    perform public.check_active_member(
      new.member_id,
      (select p.household_id from public.piggy_banks p where p.id = new.piggy_bank_id)
    );
    if not exists (
      select 1 from public.piggy_bank_members pm
      where pm.piggy_bank_id = new.piggy_bank_id and pm.member_id = new.member_id
    ) then
      raise exception 'member_not_eligible';
    end if;
  end if;

  if new.account_id is not null and (
    select a.owner_member_id from public.accounts a where a.id = new.account_id
  ) is distinct from new.member_id then
    raise exception 'a deposit is on an account of the member'
      using errcode = 'check_violation';
  end if;

  if new.transaction_id is not null and (
    select t.paid_by_member_id from public.transactions t where t.id = new.transaction_id
  ) is distinct from new.member_id then
    raise exception 'a deposit is a movement of the member'
      using errcode = 'check_violation';
  end if;

  return new;
end;
$$;

-- A linked line that changes: its entry follows it. Reclassified, deleted or
-- of another payer, it leaves the piggy bank.
create function public.follow_saving_line()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.piggy_bank_entries e
  set deleted_at = now()
  where e.line_id = new.id
    and e.deleted_at is null
    and (
      new.deleted_at is not null
      or new.kind is distinct from 'saving'
      or new.paid_by_member_id is distinct from e.member_id
    );
  update public.piggy_bank_entries e
  set amount_cents = -new.amount_cents,
      entry_date = new.movement_date
  where e.line_id = new.id
    and e.deleted_at is null
    and (e.amount_cents, e.entry_date) is distinct from (-new.amount_cents, new.movement_date);
  return null;
end;
$$;

revoke all on function public.follow_saving_line() from public, anon, authenticated;

create trigger transaction_lines_follow_saving
  after update on public.transaction_lines
  for each row
  when (
    old.kind = 'saving'
    and (old.kind, old.amount_cents, old.movement_date, old.paid_by_member_id, old.deleted_at)
      is distinct from
      (new.kind, new.amount_cents, new.movement_date, new.paid_by_member_id, new.deleted_at)
  )
  execute function public.follow_saving_line();

-- The movement deleted, or no longer in EUR.
create function public.drop_saving_entries()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.piggy_bank_entries e
  set deleted_at = now()
  where e.transaction_id = new.id
    and e.deleted_at is null;
  return null;
end;
$$;

revoke all on function public.drop_saving_entries() from public, anon, authenticated;

create trigger transactions_drop_saving_entries
  after update of deleted_at, currency on public.transactions
  for each row
  when (new.deleted_at is not null or new.currency <> 'EUR')
  execute function public.drop_saving_entries();

-- The app writes only with the functions below.

drop policy piggy_banks_insert_member on public.piggy_banks;
drop policy piggy_banks_update_member on public.piggy_banks;
drop policy piggy_bank_members_insert_member on public.piggy_bank_members;
drop policy piggy_bank_members_delete_member on public.piggy_bank_members;
drop policy piggy_bank_entries_insert_own on public.piggy_bank_entries;
drop policy piggy_bank_entries_update_own on public.piggy_bank_entries;

-- The account of an entry only to its member, with my_piggy_banks().
revoke all on table public.piggy_banks from authenticated;
revoke all on table public.piggy_bank_members from authenticated;
revoke all on table public.piggy_bank_entries from authenticated;
grant select on table public.piggy_banks to authenticated;
grant select on table public.piggy_bank_members to authenticated;
grant select (
  id, piggy_bank_id, member_id, kind, amount_cents, entry_date, deleted_at, version,
  created_at, updated_at
) on table public.piggy_bank_entries to authenticated;

-- Reading

-- The piggy banks of the caller, archived ones too, the most recent
-- activity first. today is the day of the device. For each one:
--   members       [member_id], active members of the household
--   total_cents   what is in it
--   by_member     [{member_id, cents}] members of the piggy bank and who
--                 left something in it, the most first
--   entries       [{id, member_id, kind, amount_cents, entry_date, version,
--                 account_id, transaction_id, line_id}] the newest first;
--                 the last three only on the own entries, null on the others
--   months        [{month, cents}] the total at the end of each month, from
--                 the one of the first entry to the current one; empty
--                 without entries
-- Security definer, from the member of the caller: the account and the
-- movement of an entry are only of its member.
create function public.my_piggy_banks(today date)
returns table (
  id uuid,
  name text,
  target_cents bigint,
  archived boolean,
  version int,
  members jsonb,
  total_cents bigint,
  by_member jsonb,
  entries jsonb,
  months jsonb
)
language sql
stable
security definer
set search_path = ''
as $$
  with mine as (
    select p.*
    from public.piggy_banks p
    join public.piggy_bank_members pm on pm.piggy_bank_id = p.id
    where pm.member_id = (select public.current_member_id())
  ),
  entry as (
    select e.*, e.member_id = (select public.current_member_id()) as own
    from public.piggy_bank_entries e
    join mine p on p.id = e.piggy_bank_id
    where e.deleted_at is null
  )
  select p.id, p.name, p.target_cents, p.archived_at is not null, p.version,
         m.members, coalesce(x.total, 0), b.by_member, coalesce(x.entries, '[]'::jsonb),
         coalesce(h.months, '[]'::jsonb)
  from mine p
  left join lateral (
    select sum(e.amount_cents)::bigint as total,
           max(e.updated_at) as last_at,
           min(e.entry_date) as first_day,
           jsonb_agg(jsonb_build_object(
             'id', e.id,
             'member_id', e.member_id,
             'kind', e.kind,
             'amount_cents', e.amount_cents,
             'entry_date', e.entry_date,
             'version', e.version,
             'account_id', case when e.own then e.account_id end,
             'transaction_id', case when e.own then e.transaction_id end,
             'line_id', case when e.own then e.line_id end
           ) order by e.entry_date desc, e.created_at desc, e.id) as entries
    from entry e
    where e.piggy_bank_id = p.id
  ) x on true
  cross join lateral (
    select coalesce(jsonb_agg(pm.member_id order by mb.joined_at, mb.id), '[]'::jsonb) as members
    from public.piggy_bank_members pm
    join public.members mb on mb.id = pm.member_id
    where pm.piggy_bank_id = p.id and mb.left_at is null
  ) m
  cross join lateral (
    select jsonb_agg(
      jsonb_build_object('member_id', s.member_id, 'cents', s.cents)
      order by s.cents desc, mb.joined_at, s.member_id
    ) as by_member
    from (
      select w.member_id, coalesce(sum(e.amount_cents), 0)::bigint as cents,
             bool_or(w.is_member) as is_member
      from (
        select pm.member_id, bool_or(pm.in_bank) as is_member
        from (
          select k.member_id, true as in_bank
          from public.piggy_bank_members k
          join public.members a on a.id = k.member_id and a.left_at is null
          where k.piggy_bank_id = p.id
          union all
          select e.member_id, false from entry e where e.piggy_bank_id = p.id
        ) pm
        group by pm.member_id
      ) w
      left join entry e on e.piggy_bank_id = p.id and e.member_id = w.member_id
      group by w.member_id
    ) s
    join public.members mb on mb.id = s.member_id
    where s.is_member or s.cents <> 0
  ) b
  left join lateral (
    select jsonb_agg(
      jsonb_build_object('month', g.month::date, 'cents', (
        select coalesce(sum(e.amount_cents), 0)
        from entry e
        where e.piggy_bank_id = p.id
          and e.entry_date < (g.month + interval '1 month')::date
      )) order by g.month
    ) as months
    from generate_series(
      date_trunc('month', x.first_day::timestamp),
      -- An entry dated tomorrow, on the last day of a month, is of the next.
      date_trunc('month', greatest(my_piggy_banks.today, x.first_day)::timestamp),
      interval '1 month'
    ) as g (month)
  ) h on true
  order by greatest(p.created_at, x.last_at) desc, p.id
$$;

comment on function public.my_piggy_banks(date) is
  'C4, C1 and G1: the piggy banks of the caller with totals, entries and the history by month.';

revoke all on function public.my_piggy_banks(date) from public, anon;
grant execute on function public.my_piggy_banks(date) to authenticated;

-- Writing
--
-- All answer {status, error, version}: status ok, unchanged, conflict (the
-- row changed since it was read) or error, with its key. Security definer:
-- the caller is checked with is_piggy_bank_member() and current_member_id().

-- What a member put in a piggy bank, less what they took out. Internal.
create function public.piggy_bank_member_cents(piggy_bank_id uuid, member_id uuid)
returns bigint
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(sum(e.amount_cents), 0)::bigint
  from public.piggy_bank_entries e
  where e.piggy_bank_id = piggy_bank_member_cents.piggy_bank_id
    and e.member_id = piggy_bank_member_cents.member_id
    and e.deleted_at is null
$$;

revoke all on function public.piggy_bank_member_cents(uuid, uuid)
  from public, anon, authenticated;

-- C4: a new piggy bank (version null, id of the device: the same id sent
-- again saves the last data) or its new name, target and members, all or
-- nothing. The caller is always a member of a new one, and can leave one
-- with other members. Raised: invalid_piggy_bank. Errors: not_found,
-- member_not_eligible, piggy_bank_last_member.
create function public.save_piggy_bank(
  piggy_bank_id uuid, version int, name text, target_cents bigint, member_ids uuid[]
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_member_id uuid := public.current_member_id();
  v_name text := btrim(save_piggy_bank.name);
  v_members uuid[];
  v_new boolean := false;
  v_row public.piggy_banks%rowtype;
  v_status text := 'error';
  v_error text;
begin
  if save_piggy_bank.piggy_bank_id is null
    or coalesce(char_length(v_name), 0) not between 1 and 40
    or save_piggy_bank.target_cents not between 1 and 100000000000
    or save_piggy_bank.member_ids is null
    or array_position(save_piggy_bank.member_ids, null) is not null
    or cardinality(save_piggy_bank.member_ids) > 100
  then
    raise exception 'invalid_piggy_bank';
  end if;
  v_members := array(select distinct u.id from unnest(save_piggy_bank.member_ids) as u (id));

  <<op>>
  begin
    if v_member_id is null then
      v_error := 'member_not_eligible';
      exit op;
    end if;

    -- Before the insert, that an error would keep. Who left the household stays in the table: nobody added them now.
    if exists (
      select 1
      from unnest(v_members) as u (id)
      left join public.members m on m.id = u.id
      where m.id is null or m.household_id <> public.current_household_id() or m.left_at is not null
    ) then
      v_error := 'member_not_eligible';
      exit op;
    end if;

    if save_piggy_bank.version is null then
      insert into public.piggy_banks (id, household_id, name, target_cents, created_by_member_id)
      values (
        save_piggy_bank.piggy_bank_id, public.current_household_id(), v_name,
        save_piggy_bank.target_cents, v_member_id
      )
      on conflict (id) do nothing;
      v_new := found;
      v_members := array(select distinct u.id from unnest(v_members || v_member_id) as u (id));
    end if;

    select p.* into v_row
    from public.piggy_banks p
    where p.id = save_piggy_bank.piggy_bank_id
      and public.is_piggy_bank_member(p.id)
    for update;
    if v_row.id is null then
      v_error := 'not_found';
      exit op;
    end if;
    if v_row.version <> coalesce(save_piggy_bank.version, v_row.version) then
      v_status := 'conflict';
      exit op;
    end if;

    if cardinality(v_members) = 0 then
      v_error := 'piggy_bank_last_member';
      exit op;
    end if;

    if (v_row.name, v_row.target_cents) is not distinct from (v_name, save_piggy_bank.target_cents)
      and v_members <@ array(
        select pm.member_id from public.piggy_bank_members pm where pm.piggy_bank_id = v_row.id
      )
      and not exists (
        select 1
        from public.piggy_bank_members pm
        join public.members m on m.id = pm.member_id
        where pm.piggy_bank_id = v_row.id and m.left_at is null and pm.member_id <> all (v_members)
      )
    then
      v_status := case when v_new then 'ok' else 'unchanged' end;
      exit op;
    end if;

    delete from public.piggy_bank_members pm
    using public.members m
    where m.id = pm.member_id
      and pm.piggy_bank_id = v_row.id
      and m.left_at is null
      and pm.member_id <> all (v_members);
    insert into public.piggy_bank_members (piggy_bank_id, member_id)
    select v_row.id, u.id from unnest(v_members) as u (id)
    on conflict do nothing;

    update public.piggy_banks p
    set name = v_name, target_cents = save_piggy_bank.target_cents
    where p.id = v_row.id
    returning p.* into v_row;
    v_status := 'ok';
  end;

  return jsonb_build_object('status', v_status, 'error', v_error, 'version', v_row.version);
end;
$$;

comment on function public.save_piggy_bank(uuid, int, text, bigint, uuid[]) is
  'C4: creates a piggy bank or changes its name, target and members; returns {status, error, version}.';

revoke all on function public.save_piggy_bank(uuid, int, text, bigint, uuid[]) from public, anon;
grant execute on function public.save_piggy_bank(uuid, int, text, bigint, uuid[]) to authenticated;

-- C4: "Archivia" and "Ripristina". Archived, it takes no new entries.
-- Errors: not_found.
create function public.archive_piggy_bank(piggy_bank_id uuid, version int, archived boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row public.piggy_banks%rowtype;
  v_status text := 'error';
  v_error text;
begin
  if archive_piggy_bank.archived is null then
    raise exception 'invalid_piggy_bank';
  end if;
  select p.* into v_row
  from public.piggy_banks p
  where p.id = archive_piggy_bank.piggy_bank_id
    and public.is_piggy_bank_member(p.id)
  for update;

  if v_row.id is null then
    v_error := 'not_found';
  elsif (v_row.archived_at is not null) = archive_piggy_bank.archived then
    v_status := 'unchanged';
  elsif v_row.version is distinct from archive_piggy_bank.version then
    v_status := 'conflict';
  else
    update public.piggy_banks p
    set archived_at = case when archive_piggy_bank.archived then now() end
    where p.id = v_row.id
    returning p.* into v_row;
    v_status := 'ok';
  end if;

  return jsonb_build_object('status', v_status, 'error', v_error, 'version', v_row.version);
end;
$$;

revoke all on function public.archive_piggy_bank(uuid, int, boolean) from public, anon;
grant execute on function public.archive_piggy_bank(uuid, int, boolean) to authenticated;

-- C4: "Accantona" (positive) and "Preleva" (negative), a virtual entry of
-- the caller on an own account in EUR; new (version null, id of the device:
-- sent again it saves the last data) or changed. The piggy bank of an entry
-- never changes. Raised: invalid_entry. Errors: not_found,
-- piggy_bank_archived, account_not_allowed, entry_in_future,
-- not_enough_saved (more than the caller put in).
create function public.save_piggy_bank_entry(
  entry_id uuid, version int, piggy_bank_id uuid, account_id uuid,
  amount_cents bigint, entry_date date
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_member_id uuid := public.current_member_id();
  v_bank public.piggy_banks%rowtype;
  v_row public.piggy_bank_entries%rowtype;
  v_before bigint;
  v_after bigint;
  v_status text := 'error';
  v_error text;
begin
  if save_piggy_bank_entry.entry_id is null
    or save_piggy_bank_entry.account_id is null
    or coalesce(save_piggy_bank_entry.entry_date < date '2000-01-01', true)
    or coalesce(save_piggy_bank_entry.amount_cents, 0) = 0
    or abs(save_piggy_bank_entry.amount_cents) > 100000000000
  then
    raise exception 'invalid_entry';
  end if;

  <<op>>
  begin
    select p.* into v_bank
    from public.piggy_banks p
    where p.id = save_piggy_bank_entry.piggy_bank_id
      and public.is_piggy_bank_member(p.id)
    for update;
    if v_bank.id is null then
      v_error := 'not_found';
      exit op;
    end if;

    select e.* into v_row
    from public.piggy_bank_entries e
    where e.id = save_piggy_bank_entry.entry_id
    for update;
    if v_row.id is null and save_piggy_bank_entry.version is not null
      or v_row.id is not null and (
        v_row.piggy_bank_id <> v_bank.id
        or v_row.member_id <> v_member_id
        or v_row.kind <> 'virtual'
        or v_row.deleted_at is not null
      )
    then
      v_row := null;
      v_error := 'not_found';
      exit op;
    end if;

    if (v_row.account_id, v_row.amount_cents, v_row.entry_date) is not distinct from (
      save_piggy_bank_entry.account_id, save_piggy_bank_entry.amount_cents,
      save_piggy_bank_entry.entry_date
    ) then
      v_status := 'unchanged';
      exit op;
    end if;
    if v_row.version <> coalesce(save_piggy_bank_entry.version, v_row.version) then
      v_status := 'conflict';
      exit op;
    end if;
    if v_bank.archived_at is not null then
      v_error := 'piggy_bank_archived';
      exit op;
    end if;
    -- One day more, for the time zones.
    if save_piggy_bank_entry.entry_date > current_date + 1 then
      v_error := 'entry_in_future';
      exit op;
    end if;
    -- The account already there can be archived meanwhile.
    if v_row.account_id is distinct from save_piggy_bank_entry.account_id
      and not exists (
        select 1 from public.accounts a
        where a.id = save_piggy_bank_entry.account_id
          and a.owner_member_id = v_member_id
          and a.currency = 'EUR'
          and a.archived_at is null
          and a.deleted_at is null
      )
    then
      v_error := 'account_not_allowed';
      exit op;
    end if;

    v_before := public.piggy_bank_member_cents(v_bank.id, v_member_id);
    v_after := v_before - coalesce(v_row.amount_cents, 0) + save_piggy_bank_entry.amount_cents;
    if v_after < 0 and v_after < v_before then
      v_error := 'not_enough_saved';
      exit op;
    end if;

    if v_row.id is null then
      insert into public.piggy_bank_entries (
        id, piggy_bank_id, member_id, account_id, kind, amount_cents, entry_date
      ) values (
        save_piggy_bank_entry.entry_id, v_bank.id, v_member_id, save_piggy_bank_entry.account_id,
        'virtual', save_piggy_bank_entry.amount_cents, save_piggy_bank_entry.entry_date
      )
      returning * into v_row;
    else
      update public.piggy_bank_entries e
      set account_id = save_piggy_bank_entry.account_id,
          amount_cents = save_piggy_bank_entry.amount_cents,
          entry_date = save_piggy_bank_entry.entry_date
      where e.id = v_row.id
      returning e.* into v_row;
    end if;
    v_status := 'ok';
  end;

  return jsonb_build_object('status', v_status, 'error', v_error, 'version', v_row.version);
end;
$$;

comment on function public.save_piggy_bank_entry(uuid, int, uuid, uuid, bigint, date) is
  'C4: puts money aside or takes it out, without moving it; returns {status, error, version}.';

revoke all on function public.save_piggy_bank_entry(uuid, int, uuid, uuid, bigint, date)
  from public, anon;
grant execute on function public.save_piggy_bank_entry(uuid, int, uuid, uuid, bigint, date)
  to authenticated;

-- C4: deletes a virtual entry of the caller; a real one is unlinked with
-- link_saving(). Errors: not_found, piggy_bank_archived, not_enough_saved.
create function public.delete_piggy_bank_entry(entry_id uuid, version int)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row public.piggy_bank_entries%rowtype;
  v_archived_at timestamptz;
  v_status text := 'error';
  v_error text;
begin
  <<op>>
  begin
    select e.* into v_row
    from public.piggy_bank_entries e
    where e.id = delete_piggy_bank_entry.entry_id
      and e.kind = 'virtual'
      and e.member_id = (select public.current_member_id())
      and public.is_piggy_bank_member(e.piggy_bank_id);
    if v_row.id is null then
      v_error := 'not_found';
      exit op;
    end if;

    -- The piggy bank first, as in save_piggy_bank_entry; then again the row.
    select p.archived_at into v_archived_at
    from public.piggy_banks p
    where p.id = v_row.piggy_bank_id
    for update;
    select e.* into v_row from public.piggy_bank_entries e where e.id = v_row.id for update;

    if v_row.deleted_at is not null then
      v_status := 'unchanged';
      exit op;
    end if;
    if v_row.version is distinct from delete_piggy_bank_entry.version then
      v_status := 'conflict';
      exit op;
    end if;
    if v_archived_at is not null then
      v_error := 'piggy_bank_archived';
      exit op;
    end if;
    if v_row.amount_cents > 0
      and public.piggy_bank_member_cents(v_row.piggy_bank_id, v_row.member_id) < v_row.amount_cents
    then
      v_error := 'not_enough_saved';
      exit op;
    end if;

    update public.piggy_bank_entries e
    set deleted_at = now()
    where e.id = v_row.id
    returning e.* into v_row;
    v_status := 'ok';
  end;

  return jsonb_build_object('status', v_status, 'error', v_error, 'version', v_row.version);
end;
$$;

revoke all on function public.delete_piggy_bank_entry(uuid, int) from public, anon;
grant execute on function public.delete_piggy_bank_entry(uuid, int) to authenticated;

-- C4 and E1: the piggy bank of a saving of the caller, or none (null). An
-- outflow is put in, an inflow is taken out. It says what must be true at
-- the end, so sent twice it changes nothing. A movement still to classify
-- becomes a saving. version is the one of the line. Errors: not_found,
-- line_not_linkable (classified as something else, in another link, not in
-- EUR), piggy_bank_archived.
create function public.link_saving(line_id uuid, piggy_bank_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_member_id uuid := public.current_member_id();
  v_line public.transaction_lines%rowtype;
  v_entry public.piggy_bank_entries%rowtype;
  v_bank public.piggy_banks%rowtype;
  v_status text := 'error';
  v_error text;
begin
  <<op>>
  begin
    -- The movement first, as who deletes it.
    perform 1
    from public.transactions t
    join public.transaction_lines l on l.transaction_id = t.id
    where l.id = link_saving.line_id
      and l.paid_by_member_id = v_member_id
    for share of t;
    select l.* into v_line
    from public.transaction_lines l
    where l.id = link_saving.line_id
      and l.paid_by_member_id = v_member_id
      and l.deleted_at is null
    for update;
    if v_line.id is null then
      v_error := 'not_found';
      exit op;
    end if;

    select e.* into v_entry
    from public.piggy_bank_entries e
    where e.line_id = v_line.id and e.deleted_at is null
    for update;
    if v_entry.piggy_bank_id is not distinct from link_saving.piggy_bank_id then
      v_status := 'unchanged';
      exit op;
    end if;
    -- The entries of an archived one stay as they are; who is no longer a
    -- member, and cannot restore it, takes the own ones back anyway.
    if exists (
      select 1 from public.piggy_banks p
      where p.id = v_entry.piggy_bank_id
        and p.archived_at is not null
        and public.is_piggy_bank_member(p.id)
    ) then
      v_error := 'piggy_bank_archived';
      exit op;
    end if;

    if link_saving.piggy_bank_id is not null then
      select p.* into v_bank
      from public.piggy_banks p
      where p.id = link_saving.piggy_bank_id
        and public.is_piggy_bank_member(p.id)
      for update;
      if v_bank.id is null then
        v_error := 'not_found';
        exit op;
      end if;
      if v_bank.archived_at is not null then
        v_error := 'piggy_bank_archived';
        exit op;
      end if;
      if v_line.kind <> 'saving' or not exists (
        select 1 from public.transactions t
        where t.id = v_line.transaction_id
          and t.deleted_at is null
          and t.currency = 'EUR'
          and (
            v_line.kind = 'saving'
            or v_line.transfer_id is null
              and v_line.settlement_id is null
              and v_line.installment_plan_id is null
              and t.installment_plan_id is null
          )
      ) then
        v_error := 'line_not_linkable';
        exit op;
      end if;
      if v_line.kind is null then
        perform public.reset_line(v_line.id, 'saving');
        set constraints all immediate;
        set constraints all deferred;
      end if;
    end if;

    update public.piggy_bank_entries e set deleted_at = now() where e.id = v_entry.id;
    if v_bank.id is not null then
      insert into public.piggy_bank_entries (
        piggy_bank_id, member_id, account_id, kind, transaction_id, line_id, amount_cents, entry_date
      )
      select v_bank.id, v_member_id, a.id, 'real', t.id, v_line.id,
             -v_line.amount_cents, v_line.movement_date
      from public.transactions t
      left join public.accounts a on a.id = t.account_id and a.owner_member_id = v_member_id
      where t.id = v_line.transaction_id;
    end if;
    v_status := 'ok';
  end;

  return jsonb_build_object(
    'status', v_status, 'error', v_error, 'version',
    (select l.version from public.transaction_lines l where l.id = v_line.id)
  );
end;
$$;

comment on function public.link_saving(uuid, uuid) is
  'C4 and E1: puts a saving of the caller in a piggy bank, or in none; returns {status, error, version}.';

revoke all on function public.link_saving(uuid, uuid) from public, anon;
grant execute on function public.link_saving(uuid, uuid) to authenticated;
