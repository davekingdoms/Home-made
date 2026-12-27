-- Automatic prices of the investments (docs/spec/investimenti.md, section
-- 6): once a day fund-prices reads the page of the asset manager and saves
-- the new prices. Off by default, one investment at a time, and only for
-- the accounts enabled by hand on the server.

-- Who can use them. No account is listed here: the rows are added by hand.
create table public.auto_price_access (
  user_id uuid primary key references auth.users (id) on delete cascade,
  created_at timestamptz not null default now()
);

comment on table public.auto_price_access is
  'Accounts that can turn on the automatic prices, added by hand on the server.';

-- The investments with the automatic price on: no row = off.
create table public.investment_auto_prices (
  investment_id uuid primary key references public.investments (id) on delete cascade,
  source text not null
    constraint investment_auto_prices_source check (source in ('euromobiliare')),
  source_ref text not null
    constraint investment_auto_prices_source_ref check (source_ref ~ '^[a-z0-9-]{1,120}$'),
  last_price_date date not null,
  checked_at timestamptz not null default now(),
  error text
    constraint investment_auto_prices_error check (error in ('unavailable', 'fund_missing')),
  version int not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table public.investment_auto_prices is
  'Investments whose price is read by the server once a day; deleting the row turns it off.';
comment on column public.investment_auto_prices.source_ref is
  'The fund on the pages of the source, found from its ISIN.';
comment on column public.investment_auto_prices.last_price_date is
  'Day of the last price read: only newer ones are saved, so that one deleted or refused does not come back.';
comment on column public.investment_auto_prices.checked_at is
  'Last reading that worked.';
comment on column public.investment_auto_prices.error is
  'Why the last reading failed; null when it worked.';

create trigger investment_auto_prices_touch_row
  before update on public.investment_auto_prices
  for each row execute function public.touch_row();

alter table public.auto_price_access enable row level security;
alter table public.investment_auto_prices enable row level security;

revoke all on table public.auto_price_access, public.investment_auto_prices
  from anon, authenticated;
grant select on table public.investment_auto_prices to authenticated;

create policy investment_auto_prices_select_owner on public.investment_auto_prices
  for select to authenticated
  using (public.is_investment_owner(investment_id));

-- With another ISIN it is another fund: the automatic price goes off, and
-- the price that waited for the owner goes away.
create function public.stop_auto_price_of_changed_isin()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.investment_auto_prices a where a.investment_id = new.id;
  delete from public.investment_prices r
  where r.investment_id = new.id and r.confirmed_at is null;
  return null;
end;
$$;

revoke all on function public.stop_auto_price_of_changed_isin() from public, anon, authenticated;

create trigger investments_stop_auto_price
  after update of isin on public.investments
  for each row
  when (old.isin is distinct from new.isin)
  execute function public.stop_auto_price_of_changed_isin();

-- For the app

-- One row for each own investment: whether its price can be automatic, is
-- it, when it was read last, why it is not read, and the price that waits.
-- Two days without a reading are a failure even if nobody wrote it.
create function public.my_auto_prices()
returns table (
  investment_id uuid,
  auto_available boolean,
  auto_enabled boolean,
  auto_checked_at timestamptz,
  auto_error text,
  waiting_price bigint,
  waiting_date date
)
language sql
stable
security definer
set search_path = ''
as $$
  select i.id,
         i.isin is not null
           and exists (
             select 1 from public.auto_price_access x where x.user_id = (select auth.uid())
           ),
         a.investment_id is not null,
         a.checked_at,
         case
           when i.archived_at is not null then null
           when a.error is not null then a.error
           when a.checked_at < now() - interval '2 days' then 'unavailable'
         end,
         w.price,
         w.price_date
  from public.investments i
  left join public.investment_auto_prices a on a.investment_id = i.id
  left join lateral (
    select r.price, r.price_date
    from public.investment_prices r
    where r.investment_id = i.id and r.confirmed_at is null
    order by r.price_date desc
    limit 1
  ) w on true
  where i.owner_member_id = (select public.current_member_id())
$$;

revoke all on function public.my_auto_prices() from public, anon;
grant execute on function public.my_auto_prices() to authenticated;

-- "Conferma" and "Scarta" of a price that waits. A refused one is deleted,
-- and it is not read again.
create function public.resolve_auto_price(investment_id uuid, price_date date, accepted boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_changed int;
begin
  if not public.is_investment_owner(resolve_auto_price.investment_id) then
    return jsonb_build_object('status', 'error', 'error', 'not_found', 'version', null);
  end if;
  perform 1 from public.investments i
  where i.id = resolve_auto_price.investment_id for update;

  if resolve_auto_price.accepted then
    update public.investment_prices r
    set confirmed_at = now()
    where r.investment_id = resolve_auto_price.investment_id
      and r.price_date = resolve_auto_price.price_date
      and r.confirmed_at is null;
  else
    delete from public.investment_prices r
    where r.investment_id = resolve_auto_price.investment_id
      and r.price_date = resolve_auto_price.price_date
      and r.confirmed_at is null;
  end if;
  get diagnostics v_changed = row_count;
  return jsonb_build_object(
    'status', case when v_changed > 0 then 'ok' else 'unchanged' end,
    'error', null, 'version', null
  );
end;
$$;

revoke all on function public.resolve_auto_price(uuid, date, boolean) from public, anon;
grant execute on function public.resolve_auto_price(uuid, date, boolean) to authenticated;

-- Turns it off: the prices already in use stay, the one that waits goes.
create function public.stop_auto_price(investment_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_stopped int;
begin
  if not public.is_investment_owner(stop_auto_price.investment_id) then
    return jsonb_build_object('status', 'error', 'error', 'not_found', 'version', null);
  end if;
  perform 1 from public.investments i
  where i.id = stop_auto_price.investment_id for update;
  delete from public.investment_auto_prices a
  where a.investment_id = stop_auto_price.investment_id;
  get diagnostics v_stopped = row_count;
  delete from public.investment_prices r
  where r.investment_id = stop_auto_price.investment_id and r.confirmed_at is null;
  return jsonb_build_object(
    'status', case when v_stopped > 0 then 'ok' else 'unchanged' end,
    'error', null, 'version', null
  );
end;
$$;

revoke all on function public.stop_auto_price(uuid) from public, anon;
grant execute on function public.stop_auto_price(uuid) to authenticated;

-- What fund-prices needs to turn it on, asked with the JWT of the owner.
-- Raises not_found, auto_price_not_allowed, investment_archived or
-- isin_required.
create function public.auto_price_request(investment_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_investment public.investments;
begin
  if not public.is_investment_owner(auto_price_request.investment_id) then
    raise exception 'not_found';
  end if;
  if not exists (
    select 1 from public.auto_price_access x where x.user_id = (select auth.uid())
  ) then
    raise exception 'auto_price_not_allowed';
  end if;
  select i.* into v_investment
  from public.investments i
  where i.id = auto_price_request.investment_id;
  if v_investment.archived_at is not null then
    raise exception 'investment_archived';
  end if;
  if v_investment.isin is null then
    raise exception 'isin_required';
  end if;
  return jsonb_build_object('name', v_investment.name, 'isin', v_investment.isin);
end;
$$;

revoke all on function public.auto_price_request(uuid) from public, anon;
grant execute on function public.auto_price_request(uuid) to authenticated;

-- For fund-prices, with the service role

-- Saves a price read now. Only one newer than the last read is saved; the
-- one typed for that day stays. More than 10% away from the last price in
-- use, it waits for the owner, and it takes the place of an older one that
-- waited. Returns saved, waiting or unchanged. Internal.
create function public.save_auto_price(investment_id uuid, price_date date, price bigint, last_date date)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_last bigint;
  v_waits boolean;
  v_saved int;
begin
  if save_auto_price.price_date <= save_auto_price.last_date then
    return 'unchanged';
  end if;
  select r.price into v_last
  from public.investment_prices r
  where r.investment_id = save_auto_price.investment_id and r.confirmed_at is not null
  -- The last one up to that day, else the nearest after it.
  order by r.price_date > save_auto_price.price_date,
           abs(r.price_date - save_auto_price.price_date)
  limit 1;
  v_waits := v_last is not null
    and abs(save_auto_price.price - v_last)::numeric * 10 > v_last;

  delete from public.investment_prices r
  where r.investment_id = save_auto_price.investment_id and r.confirmed_at is null;
  insert into public.investment_prices as r (investment_id, price_date, price, source, confirmed_at)
  values (
    save_auto_price.investment_id, save_auto_price.price_date, save_auto_price.price, 'auto',
    case when not v_waits then now() end
  )
  on conflict on constraint investment_prices_pkey do nothing;
  get diagnostics v_saved = row_count;
  return case when v_saved = 0 then 'unchanged' when v_waits then 'waiting' else 'saved' end;
end;
$$;

revoke all on function public.save_auto_price(uuid, date, bigint, date)
  from public, anon, authenticated, service_role;

create function public.is_auto_price_valid(price_date date, price bigint)
returns boolean
language sql
stable
set search_path = ''
as $$
  select coalesce(
    is_auto_price_valid.price between 1 and 10000000000000
      and is_auto_price_valid.price_date between date '2000-01-01' and current_date + 1,
    false
  )
$$;

revoke all on function public.is_auto_price_valid(date, bigint)
  from public, anon, authenticated, service_role;

-- Turns it on, or reads it again on request, with the price just read. The
-- ISIN is the one the fund was found with: if it changed meanwhile, isin_changed.
create function public.start_auto_price(
  investment_id uuid, isin text, source text, source_ref text, price_date date, price bigint
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_last date;
begin
  if not public.is_auto_price_valid(start_auto_price.price_date, start_auto_price.price) then
    raise exception 'invalid_price';
  end if;
  perform 1 from public.investments i
  where i.id = start_auto_price.investment_id
    and i.isin = start_auto_price.isin
    and i.archived_at is null
  for update;
  if not found then
    raise exception 'isin_changed';
  end if;
  select a.last_price_date into v_last
  from public.investment_auto_prices a
  where a.investment_id = start_auto_price.investment_id;

  insert into public.investment_auto_prices as a (investment_id, source, source_ref, last_price_date)
  values (
    start_auto_price.investment_id, start_auto_price.source, start_auto_price.source_ref,
    start_auto_price.price_date
  )
  on conflict on constraint investment_auto_prices_pkey do update
    set source = excluded.source, source_ref = excluded.source_ref,
        last_price_date = greatest(a.last_price_date, excluded.last_price_date),
        checked_at = now(), error = null;
  return public.save_auto_price(
    start_auto_price.investment_id, start_auto_price.price_date, start_auto_price.price, v_last
  );
end;
$$;

revoke all on function public.start_auto_price(uuid, text, text, text, date, bigint)
  from public, anon, authenticated;
grant execute on function public.start_auto_price(uuid, text, text, text, date, bigint)
  to service_role;

-- The investments to read: on, not archived, of accounts still enabled.
create function public.auto_prices_to_read()
returns table (investment_id uuid, source text, source_ref text)
language sql
stable
security definer
set search_path = ''
as $$
  select a.investment_id, a.source, a.source_ref
  from public.investment_auto_prices a
  join public.investments i on i.id = a.investment_id
  join public.members m on m.id = i.owner_member_id
  join public.auto_price_access x on x.user_id = m.user_id
  where i.archived_at is null
  order by a.investment_id
$$;

revoke all on function public.auto_prices_to_read() from public, anon, authenticated;
grant execute on function public.auto_prices_to_read() to service_role;

-- The outcome of the daily reading of one investment: its price, or the
-- error. Off meanwhile, or moved to another fund: nothing changes.
create function public.record_auto_price(
  investment_id uuid, source_ref text, price_date date, price bigint, error text default null
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_last date;
begin
  if record_auto_price.error is null
    and not public.is_auto_price_valid(record_auto_price.price_date, record_auto_price.price)
  then
    raise exception 'invalid_price';
  end if;
  perform 1 from public.investments i
  where i.id = record_auto_price.investment_id for update;
  select a.last_price_date into v_last
  from public.investment_auto_prices a
  where a.investment_id = record_auto_price.investment_id
    and a.source_ref = record_auto_price.source_ref;
  if not found then
    return 'unchanged';
  end if;

  if record_auto_price.error is not null then
    update public.investment_auto_prices a
    set error = record_auto_price.error
    where a.investment_id = record_auto_price.investment_id;
    return 'failed';
  end if;
  update public.investment_auto_prices a
  set last_price_date = greatest(a.last_price_date, record_auto_price.price_date),
      checked_at = now(), error = null
  where a.investment_id = record_auto_price.investment_id;
  return public.save_auto_price(
    record_auto_price.investment_id, record_auto_price.price_date, record_auto_price.price, v_last
  );
end;
$$;

revoke all on function public.record_auto_price(uuid, text, date, bigint, text)
  from public, anon, authenticated;
grant execute on function public.record_auto_price(uuid, text, date, bigint, text) to service_role;

-- Starts fund-prices with an HTTP request of pg_net, as
-- request_notifications. It never raises: the next day asks again.
create function public.request_auto_prices()
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_url text;
  v_secret text;
begin
  select btrim(s.decrypted_secret) into v_url
  from vault.decrypted_secrets s
  where s.name = 'project_url';
  select s.decrypted_secret into v_secret
  from vault.decrypted_secrets s
  where s.name = 'sync_cron_secret';
  if v_url is null or v_url !~ '^https?://[^/[:space:]]+/*$' then
    raise warning 'project_url_missing';
    return false;
  end if;
  if coalesce(v_secret, '') = '' then
    raise warning 'sync_secret_missing';
    return false;
  end if;

  perform net.http_post(
    url := regexp_replace(v_url, '/+$', '') || '/functions/v1/fund-prices',
    body := '{}'::jsonb,
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-sync-secret', v_secret)
  );
  return true;
exception
  when others then
    raise warning 'internal';
    return false;
end;
$$;

comment on function public.request_auto_prices() is
  'Asks fund-prices to read the automatic prices (pg_net, secret from Vault). Never raises.';

revoke all on function public.request_auto_prices() from public, anon, authenticated, service_role;

-- Once a day, in the evening in Italy; no request without prices to read.
select cron.schedule(
  'fund-prices',
  '20 19 * * *',
  'select public.request_auto_prices() where exists (select 1 from public.auto_prices_to_read())'
);
