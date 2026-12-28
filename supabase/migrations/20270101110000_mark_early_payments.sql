-- Charges of a PayPal payment made before the start date
-- (docs/spec/sincronizzazione.md, 7.1). The payment is not a movement of the
-- app: only the raw data have it. Its charge, on or after the start date, is
-- an automatic transfer without the funded payment. It now says which payment
-- it is, and its line is out of the budget, also once the transfer is undone.

alter table public.transactions
  add column early_payment_on date,
  add column early_payment_name text,
  add constraint transactions_early_payment
    check (
      (early_payment_on is null or source = 'bank')
      and (early_payment_name is null or early_payment_on is not null)
    );

comment on column public.transactions.early_payment_on is
  'Charge to PayPal: the day of its payment, when it is before the start date of the member.';
comment on column public.transactions.early_payment_name is
  'Charge to PayPal: who took the payment before the start date; null for an installment.';

-- Finds the payment before the start date of a charge to a PayPal account,
-- in the raw data of the account: from 7 days before to the day of the
-- charge, of the same amount or, when there is none, in another currency
-- with a plausible cost. Only when it is the only candidate: a payment on or
-- after the start date, not yet funded, is one too. Internal.
create function public.mark_early_payment(transaction_id uuid, paypal_account_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_charge public.transactions%rowtype;
  v_start date;
  v_count int;
  v_on date;
  v_name text;
begin
  select t.* into v_charge
  from public.transactions t
  where t.id = mark_early_payment.transaction_id
    and t.source = 'bank'
    and t.amount_cents < 0;
  if not found then
    return;
  end if;

  select m.start_date into v_start
  from public.accounts a
  join public.members m on m.id = a.owner_member_id
  where a.id = mark_early_payment.paypal_account_id
    and a.kind = 'paypal'
    and a.owner_member_id = v_charge.paid_by_member_id;
  if not found then
    return;
  end if;

  with payments as (
    select r.movement_date,
           -- An installment has PayPal as creditor: no name.
           case when public.installment_row_role(r.payload) = 'purchase'
             then nullif(btrim(regexp_replace(r.payload -> 'creditor' ->> 'name', '\s+', ' ', 'g')), '')
           end as name,
           r.currency = v_charge.currency and r.amount_cents = v_charge.amount_cents as same_amount
    from public.bank_raw_transactions r
    where r.account_id = mark_early_payment.paypal_account_id
      and r.status = 'BOOK'
      and r.amount_cents < 0
      and r.movement_date between v_charge.movement_date - 7 and v_charge.movement_date
      -- Not a withdrawal to the bank.
      and public.installment_row_role(r.payload) is not null
      and (
        (r.currency = v_charge.currency and r.amount_cents = v_charge.amount_cents)
        or (r.currency <> v_charge.currency and v_charge.currency = 'EUR'
          and public.is_plausible_cost(r.currency, r.amount_cents, v_charge.amount_cents))
      )
      and not exists (
        select 1 from public.transfers tr
        where tr.funded_transaction_id = r.transaction_id
          and tr.deleted_at is null
      )
  ),
  free as (
    -- Without the payments another charge already took: one in another
    -- currency also when the charges have different amounts.
    select p.*
    from payments p
    where not exists (
      select 1 from public.transactions t
      where t.paid_by_member_id = v_charge.paid_by_member_id
        and t.id <> v_charge.id
        and t.early_payment_on = p.movement_date
        and t.early_payment_name is not distinct from p.name
        and (
          not p.same_amount
          or (t.amount_cents = v_charge.amount_cents and t.currency = v_charge.currency)
        )
    )
  )
  select count(*), min(f.movement_date), min(f.name)
  into v_count, v_on, v_name
  from free f
  where f.same_amount
    or not exists (select 1 from free s where s.same_amount);

  if v_count <> 1 or v_on >= v_start then
    return;
  end if;

  update public.transactions t
  set early_payment_on = v_on,
      early_payment_name = v_name
  where t.id = v_charge.id;
  update public.transaction_lines l
  set excluded_from_budget = true
  where l.transaction_id = v_charge.id
    and l.deleted_at is null;
end;
$$;

comment on function public.mark_early_payment(uuid, uuid) is
  'A charge to PayPal of a payment before the start date: its day and name, out of the budget (7.1). Internal.';

create function public.mark_transfer_early_payment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if exists (
    select 1 from public.transactions t
    where t.id = new.out_transaction_id
      and t.account_id = new.from_account_id
  ) then
    perform public.mark_early_payment(new.out_transaction_id, new.to_account_id);
  end if;
  return null;
end;
$$;

create trigger transfers_mark_early_payment
  after insert on public.transfers
  for each row
  when (new.origin = 'auto' and new.out_transaction_id is not null
    and new.in_transaction_id is null and new.funded_transaction_id is null)
  execute function public.mark_transfer_early_payment();

-- A charge linked to its payment, by hand after a wrong mark: the payment
-- before the start date was another one.
create function public.clear_early_payment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.transactions t
  set early_payment_on = null,
      early_payment_name = null
  where t.id = new.out_transaction_id
    and t.early_payment_on is not null;
  return null;
end;
$$;

create trigger transfers_clear_early_payment
  after insert on public.transfers
  for each row
  when (new.out_transaction_id is not null and new.funded_transaction_id is not null)
  execute function public.clear_early_payment();

revoke all on function public.mark_early_payment(uuid, uuid) from public, anon, authenticated;
revoke all on function public.mark_transfer_early_payment() from public, anon, authenticated;
revoke all on function public.clear_early_payment() from public, anon, authenticated;

-- As before, and the app does not change the payment before the start date.
create or replace function public.restrict_transaction_update()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user = 'authenticated' then
    if new.source is distinct from old.source
      or new.household_id is distinct from old.household_id
    then
      raise exception 'source and household of a movement do not change'
        using errcode = 'insufficient_privilege';
    end if;
    if old.source = 'bank'
      and (new.amount_cents, new.currency, new.description, new.account_id, new.raw_id, new.deleted_at,
          new.early_payment_on, new.early_payment_name)
        is distinct from
          (old.amount_cents, old.currency, old.description, old.account_id, old.raw_id, old.deleted_at,
          old.early_payment_on, old.early_payment_name)
    then
      raise exception 'the bank data of a movement do not change from the app'
        using errcode = 'insufficient_privilege';
    end if;
  end if;
  return new;
end;
$$;

-- As before, and the charge of a payment before the start date stays out of
-- the budget.
create or replace function public.cancel_transfer(transfer_id uuid, version int)
returns jsonb
language plpgsql
set search_path = ''
as $$
declare
  v_transfer public.transfers%rowtype;
  v_line public.transaction_lines%rowtype;
  v_status text;
  v_error text;
  v_message text;
begin
  <<op>>
  begin
    select tr.* into v_transfer
    from public.transfers tr
    where tr.id = cancel_transfer.transfer_id
      and public.is_account_owner(tr.from_account_id)
    for update;

    if v_transfer.id is null then
      v_status := 'error';
      v_error := 'not_found';
      exit op;
    end if;

    if v_transfer.deleted_at is not null then
      v_status := 'unchanged';
      exit op;
    end if;

    if v_transfer.version <> cancel_transfer.version then
      v_status := 'conflict';
      exit op;
    end if;

    -- The lock of the automatic matches of the owner (section 7).
    perform pg_advisory_xact_lock(
      hashtextextended('matches:' || (select public.current_member_id())::text, 0)
    );

    update public.transfers tr
    set deleted_at = now()
    where tr.id = v_transfer.id;

    update public.transactions t
    set deleted_at = now()
    where t.id in (v_transfer.out_transaction_id, v_transfer.in_transaction_id)
      and t.source = 'manual'
      and t.deleted_at is null;

    for v_line in
      select l.*
      from public.transaction_lines l
      join public.transactions t on t.id = l.transaction_id
      where l.transfer_id = v_transfer.id
        and l.transaction_id in (v_transfer.out_transaction_id, v_transfer.in_transaction_id)
        and t.source = 'bank'
      order by l.id
      for update of l
    loop
      update public.transaction_lines l
      set kind = null,
          category_id = null,
          transfer_id = null,
          settlement_id = null,
          deductible_730 = false,
          -- A payment made before the start date stays out of the budget.
          excluded_from_budget = exists (
            select 1 from public.transactions t
            where t.id = v_line.transaction_id
              and t.early_payment_on is not null
          )
      where l.id = v_line.id;

      delete from public.line_tags lt where lt.line_id = v_line.id;

      perform public.set_line_shares(
        v_line.id,
        jsonb_build_array(jsonb_build_object('member_id', v_line.paid_by_member_id, 'weight', 1))
      );
    end loop;

    set constraints all immediate;
    set constraints all deferred;

    v_status := 'ok';
  exception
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
    (select tr.version from public.transfers tr where tr.id = v_transfer.id)
  );
end;
$$;

-- The transfers already made.
do $$
declare
  v_transfer record;
begin
  for v_transfer in
    select tr.out_transaction_id, tr.to_account_id
    from public.transfers tr
    join public.transactions t on t.id = tr.out_transaction_id
    join public.accounts a on a.id = tr.to_account_id
    where tr.origin = 'auto'
      and tr.deleted_at is null
      and tr.in_transaction_id is null
      and tr.funded_transaction_id is null
      and a.kind = 'paypal'
    order by t.movement_date, t.id
  loop
    perform public.mark_early_payment(v_transfer.out_transaction_id, v_transfer.to_account_id);
  end loop;
end;
$$;
