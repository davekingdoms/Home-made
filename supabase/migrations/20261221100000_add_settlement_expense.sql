-- The expense a settlement refers to (it6-8; docs/spec/schema.md, 10):
-- optional and only informative, for example an expense paid for another
-- member and paid back at once. The balances do not change: they come from
-- the shares and the settlements.
--
-- The line is an expense of the household, not deleted, paid by one of the
-- two members of the settlement and with a share of the other one: so both
-- of them see it (can_see_line). Otherwise expense_not_valid. The line can
-- change later (deleted, classified again): the reference stays, and the
-- app shows it only while the line is visible and an expense.

alter table public.settlements
  add column expense_line_id uuid
    references public.transaction_lines (id) on delete set null;

comment on column public.settlements.expense_line_id is
  'Optional expense the settlement refers to; informative only.';

create index settlements_expense_line_id on public.settlements (expense_line_id);

-- Checked when it is written. Security definer: it reads the shares of the
-- line, which the caller may not see all of.
create function public.check_settlement_expense()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_line public.transaction_lines%rowtype;
begin
  if new.expense_line_id is null then
    return new;
  end if;
  if tg_op = 'UPDATE'
    and new.expense_line_id is not distinct from old.expense_line_id
    and (new.payer_member_id, new.payee_member_id)
      is not distinct from (old.payer_member_id, old.payee_member_id)
  then
    return new;
  end if;

  select l.* into v_line
  from public.transaction_lines l
  where l.id = new.expense_line_id;

  if v_line.id is null
    or v_line.deleted_at is not null
    or v_line.kind is distinct from 'expense'
    or v_line.household_id <> new.household_id
    or v_line.paid_by_member_id not in (new.payer_member_id, new.payee_member_id)
    or not exists (
      select 1
      from public.line_shares s
      where s.line_id = v_line.id
        and s.member_id = case
          when v_line.paid_by_member_id = new.payer_member_id then new.payee_member_id
          else new.payer_member_id
        end
    )
  then
    raise exception 'expense_not_valid';
  end if;
  return new;
end;
$$;

revoke all on function public.check_settlement_expense() from public, anon, authenticated;

create trigger settlements_check_expense
  before insert or update of expense_line_id, payer_member_id, payee_member_id
  on public.settlements
  for each row execute function public.check_settlement_expense();

-- The app writes it with the other columns of a settlement by hand, and
-- changes it also once a side is linked (only amount and date are locked).
grant insert (expense_line_id) on table public.settlements to authenticated;
grant update (expense_line_id) on table public.settlements to authenticated;
