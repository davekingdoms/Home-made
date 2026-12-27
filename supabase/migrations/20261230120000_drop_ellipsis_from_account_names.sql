-- The default name of a bank account or card is "Bank 1234", no longer
-- "Bank …1234" (docs/spec/sincronizzazione.md, 6.4). The accounts never
-- renamed (the name ends with the last four digits of their identifier)
-- take the new one; a name chosen by the owner stays. The archived ones too.
-- A function only so that pgTAP can test what this migration does; internal,
-- nobody else executes it. Returns the number of accounts renamed.
create function public.rename_default_bank_accounts()
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_count int;
begin
  update public.accounts a
  set display_name = regexp_replace(a.display_name, ' …(\d{4})$', ' \1')
  where a.kind in ('bank', 'card')
    and a.display_name ~ '\S …\d{4}$'
    and right(a.display_name, 4)
      = right(regexp_replace(a.identifier, '\D', '', 'g'), 4);
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

comment on function public.rename_default_bank_accounts() is
  'Internal, for the migration of the default name: bank accounts and cards never renamed lose the ellipsis before the last four digits.';

revoke all on function public.rename_default_bank_accounts() from public, anon, authenticated;

select public.rename_default_bank_accounts();
