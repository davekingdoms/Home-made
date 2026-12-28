-- The bank code of the movements in transfer_candidates
-- (docs/spec/sincronizzazione.md, 7.1): eb-sync tells a card purchase, which
-- is never a side of a transfer between two accounts, by the code too.

-- As before, with bank_code.
create or replace function public.transfer_candidates(member_id uuid, since date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not exists (
    select 1 from public.members m
    where m.id = transfer_candidates.member_id
      and m.left_at is null
  ) then
    raise exception 'member_not_eligible';
  end if;
  if transfer_candidates.since is null then
    raise exception 'invalid_since';
  end if;

  return jsonb_build_object(
    'accounts', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'id', a.id,
          'kind', a.kind,
          'connection_id', a.connection_id,
          'aspsp_name', c.aspsp_name,
          'cash_account_type', a.cash_account_type,
          'funding_account_id', case when a.kind = 'paypal' then a.funding_account_id end
        )
        order by a.id
      )
      from public.accounts a
      join public.bank_connections c on c.id = a.connection_id
      where a.owner_member_id = transfer_candidates.member_id
        and a.archived_at is null
    ), '[]'::jsonb),
    'movements', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'transaction_id', t.id,
          'account_id', t.account_id,
          'amount_cents', t.amount_cents,
          'currency', t.currency,
          'movement_date', t.movement_date,
          'counterparty', t.counterparty,
          'description', t.description,
          'bank_code', t.bank_code,
          'free', s.free,
          'in_transfer', s.in_transfer,
          'cancelled', s.cancelled,
          'convertible', public.is_payment_convertible(t.id)
        )
        order by t.movement_date, t.id
      )
      from public.transactions t
      join public.accounts a on a.id = t.account_id
      cross join lateral public.transfer_movement_state(t.id) s
      where a.owner_member_id = transfer_candidates.member_id
        and a.connection_id is not null
        and a.archived_at is null
        and t.source = 'bank'
        and t.movement_date >= transfer_candidates.since
    ), '[]'::jsonb)
  );
end;
$$;
