-- "Unisci doppioni" of the address book (docs/spec/impostazioni.md, I8;
-- docs/spec/debiti.md): the debts to a person, and the settlements made with
-- them, go to another person of the same address book. Unlike
-- set_debt_contact also the debts already given back, in part or whole: it is
-- the same person written twice. Security definer: the app does not write
-- the debts.
create function public.move_debts(from_id uuid, to_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_member_id uuid := public.current_member_id();
begin
  if (
    select count(*)
    from public.contacts c
    where c.id in (move_debts.from_id, move_debts.to_id)
      and c.owner_member_id = v_member_id
  ) <> 2 then
    raise exception 'contact_not_valid';
  end if;

  update public.debts d
  set contact_id = move_debts.to_id
  where d.contact_id = move_debts.from_id;

  update public.person_settlements p
  set contact_id = move_debts.to_id
  where p.contact_id = move_debts.from_id
    and p.member_id = v_member_id;
end;
$$;

comment on function public.move_debts(uuid, uuid) is
  'I8 "Unisci doppioni": the debts and the settlements with a person of the caller go to another one.';

revoke all on function public.move_debts(uuid, uuid) from public, anon;
grant execute on function public.move_debts(uuid, uuid) to authenticated;
