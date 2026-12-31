-- The lines the cache of the app keeps (docs/spec/movimenti.md). Deleting a
-- movement (delete_manual_movement, waive_debt, cancel_person_settlement, a
-- manual movement merged into the one of the bank) marks only the
-- transaction, and who is just involved in a line never reads it: this
-- function says which lines still count. Security definer for that; the
-- lines are the ones of the policies (can_see_line).
create function public.visible_line_ids(from_date date)
returns table (id uuid)
language sql
stable
security definer
set search_path = ''
as $$
  select l.id
  from public.transaction_lines l
  join public.transactions t on t.id = l.transaction_id
  where l.household_id = (select public.current_household_id())
    and l.movement_date >= visible_line_ids.from_date
    and l.deleted_at is null
    and t.deleted_at is null
    and public.can_see_line(l.id)
$$;

comment on function public.visible_line_ids(date) is
  'The ids of the lines the caller sees from a date on, without the ones deleted, alone or with their movement.';

revoke all on function public.visible_line_ids(date) from public, anon;
grant execute on function public.visible_line_ids(date) to authenticated;
