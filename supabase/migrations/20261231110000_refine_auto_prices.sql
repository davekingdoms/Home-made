-- Automatic prices of the investments: what the review of the first
-- version found (docs/spec/investimenti.md, section 6).

-- As before, but nothing for an account no longer enabled, and an
-- investment just restored has two days to be read before a failure.
create or replace function public.my_auto_prices()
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
         i.isin is not null and c.allowed,
         a.investment_id is not null,
         a.checked_at,
         case
           when i.archived_at is not null then null
           when a.error is not null then a.error
           when greatest(a.checked_at, i.updated_at) < now() - interval '2 days'
             and a.investment_id is not null then 'unavailable'
         end,
         w.price,
         w.price_date
  from public.investments i
  cross join lateral (
    select exists (
      select 1 from public.auto_price_access x where x.user_id = (select auth.uid())
    ) as allowed
  ) c
  left join public.investment_auto_prices a on a.investment_id = i.id and c.allowed
  left join lateral (
    select r.price, r.price_date
    from public.investment_prices r
    where c.allowed and r.investment_id = i.id and r.confirmed_at is null
    order by r.price_date desc
    limit 1
  ) w on true
  where i.owner_member_id = (select public.current_member_id())
$$;

-- As before, with the fund already found, if it is on: null otherwise.
create or replace function public.auto_price_request(investment_id uuid)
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
  return jsonb_build_object(
    'name', v_investment.name,
    'isin', v_investment.isin,
    'source_ref', (
      select a.source_ref from public.investment_auto_prices a
      where a.investment_id = v_investment.id
    )
  );
end;
$$;

-- A price typed for the same day or a later one answers for the automatic
-- price that waits: it goes away.
create function public.drop_waiting_auto_price()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.investment_prices r
  where r.investment_id = new.investment_id
    and r.confirmed_at is null
    and r.price_date <= new.price_date;
  return null;
end;
$$;

revoke all on function public.drop_waiting_auto_price() from public, anon, authenticated;

create trigger investment_prices_drop_waiting
  after insert or update on public.investment_prices
  for each row
  when (new.source = 'manual')
  execute function public.drop_waiting_auto_price();
