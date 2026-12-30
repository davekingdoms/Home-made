-- Every change of the prices of the investments (docs/spec/investimenti.md,
-- section 3, docs/spec/schema.md, section 11). investment_prices keeps one
-- price per day, the one in use: a correction takes the place of the old
-- one, a deletion removes it. This table keeps what was there before.

create table public.investment_price_changes (
  id bigint generated always as identity primary key,
  investment_id uuid not null references public.investments (id) on delete cascade,
  price_date date not null,
  old_price bigint,
  old_source text
    constraint investment_price_changes_old_source check (old_source in ('manual', 'auto')),
  new_price bigint,
  new_source text
    constraint investment_price_changes_new_source check (new_source in ('manual', 'auto')),
  changed_at timestamptz not null default now(),
  constraint investment_price_changes_old check ((old_price is null) = (old_source is null)),
  constraint investment_price_changes_new check ((new_price is null) = (new_source is null)),
  constraint investment_price_changes_any check (old_price is not null or new_price is not null)
);

comment on table public.investment_price_changes is
  'Every change of the prices in use of an investment, in millionths of a euro; never updated.';
comment on column public.investment_price_changes.old_price is
  'Null: that day had no price in use.';
comment on column public.investment_price_changes.new_price is
  'Null: the price of that day was deleted.';

create index investment_price_changes_investment_id
  on public.investment_price_changes (investment_id, price_date, id);

alter table public.investment_price_changes enable row level security;

revoke all on table public.investment_price_changes from anon, authenticated;
grant select on table public.investment_price_changes to authenticated;

create policy investment_price_changes_select_owner on public.investment_price_changes
  for select to authenticated
  using (public.is_investment_owner(investment_id));

-- The prices already there start the history. What a price was before this
-- migration is not known.
insert into public.investment_price_changes (investment_id, price_date, new_price, new_source, changed_at)
select r.investment_id, r.price_date, r.price, r.source, r.updated_at
from public.investment_prices r
where r.confirmed_at is not null
order by r.updated_at, r.price_date;

-- Whoever writes a price, the app, the job or the server by hand, leaves a
-- row. An automatic price that waits is not in use: it counts from when it
-- is confirmed.
create function public.record_price_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_old public.investment_prices;
  v_new public.investment_prices;
begin
  -- The price of another day is another price: delete it and write it there.
  if tg_op = 'UPDATE'
    and (old.investment_id, old.price_date) is distinct from (new.investment_id, new.price_date)
  then
    raise exception 'price_day_fixed';
  end if;
  if tg_op <> 'INSERT' and old.confirmed_at is not null then
    v_old := old;
  end if;
  if tg_op <> 'DELETE' and new.confirmed_at is not null then
    v_new := new;
  end if;
  if (v_old.price, v_old.source) is not distinct from (v_new.price, v_new.source) then
    return null;
  end if;
  insert into public.investment_price_changes
    (investment_id, price_date, old_price, old_source, new_price, new_source)
  select i.id, coalesce(v_new.price_date, v_old.price_date),
         v_old.price, v_old.source, v_new.price, v_new.source
  from public.investments i
  -- When the investment itself is deleted its history goes with it.
  where i.id = coalesce(v_new.investment_id, v_old.investment_id);
  return null;
end;
$$;

revoke all on function public.record_price_change() from public, anon, authenticated;

create trigger investment_prices_record_change
  after insert or update or delete on public.investment_prices
  for each row execute function public.record_price_change();

-- "Storico dei prezzi" of H7: an array with every day that has or had a
-- price, the most recent first. price is null for a day whose price was
-- deleted; change and change_bp compare it with the price in use before it,
-- null for the first one; changes are those of that day, the oldest first.
-- One value and not rows: the limit of the rows of the API never cuts it.
create function public.investment_price_history(investment_id uuid)
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
  with prices as (
    select r.price_date, r.price, r.source,
           lag(r.price) over (order by r.price_date) as previous
    from public.investment_prices r
    where r.investment_id = investment_price_history.investment_id
      and r.confirmed_at is not null
  ),
  changes as (
    select c.price_date,
           jsonb_agg(
             jsonb_build_object(
               'old_price', c.old_price, 'old_source', c.old_source,
               'new_price', c.new_price, 'new_source', c.new_source,
               'changed_at', c.changed_at
             ) order by c.id
           ) as list
    from public.investment_price_changes c
    where c.investment_id = investment_price_history.investment_id
    group by c.price_date
  )
  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'price_date', price_date,
        'price', p.price,
        'source', p.source,
        'change', p.price - p.previous,
        'change_bp', round((p.price - p.previous)::numeric * 10000 / p.previous),
        'changes', coalesce(c.list, '[]'::jsonb)
      ) order by price_date desc
    ),
    '[]'::jsonb
  )
  from prices p
  full join changes c using (price_date);
$$;

revoke all on function public.investment_price_history(uuid) from public, anon;
grant execute on function public.investment_price_history(uuid) to authenticated;
