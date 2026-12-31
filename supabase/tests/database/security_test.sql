-- Rules that hold for the whole public schema (docs/spec/schema.md, 1):
-- RLS on every table, nothing for anon, functions with an empty search_path,
-- touch_row on every table with a version. The list of the functions the
-- app may call grows with the schema.
begin;

create extension if not exists pgtap with schema extensions;

select plan(6);

select is_empty(
  $$select c.relname from pg_class c
    where c.relnamespace = 'public'::regnamespace
      and c.relkind in ('r', 'p')
      and not c.relrowsecurity$$,
  'RLS is enabled on every table'
);

select is_empty(
  $$select c.relname from pg_class c
    where c.relnamespace = 'public'::regnamespace
      and c.relkind in ('r', 'p', 'v', 'm')
      and (has_table_privilege('anon', c.oid, 'select, insert, update, delete, truncate, references, trigger')
        or has_any_column_privilege('anon', c.oid, 'select, insert, update, references'))$$,
  'anon has no privilege on any table'
);

select is_empty(
  $$select p.proname from pg_proc p
    where p.pronamespace = 'public'::regnamespace
      and has_function_privilege('anon', p.oid, 'execute')$$,
  'anon executes no function'
);

select set_eq(
  $$select p.proname::text from pg_proc p
    where p.pronamespace = 'public'::regnamespace
      and has_function_privilege('authenticated', p.oid, 'execute')$$,
  array[
    'current_member_id', 'current_household_id', 'is_household_member',
    'max_household_members', 'create_household', 'create_invite',
    'invite_preview', 'redeem_invite', 'set_my_start_date',
    'is_account_owner', 'can_see_transaction', 'can_see_line', 'can_edit_line',
    'can_see_installment_plan', 'set_line_shares', 'split_line',
    'default_shares_at', 'set_default_shares', 'merge_categories',
    'archive_category', 'merge_tags', 'set_device_token',
    'set_initial_balances', 'member_balances', 'is_piggy_bank_member',
    'my_piggy_banks', 'save_piggy_bank', 'archive_piggy_bank', 'save_piggy_bank_entry',
    'delete_piggy_bank_entry', 'link_saving',
    'delete_my_demo_account', 'unclassified_count', 'my_spending_by_month',
    'my_accounts', 'my_accounts_total', 'delete_manual_account', 'is_line_linked', 'classification_weights',
    'weights_equivalent', 'classify_lines', 'set_line_amount', 'delete_line',
    'cancel_transfer', 'cancel_settlement', 'classify_plan', 'cancel_plan', 'restore_plan',
    'set_manual_transfer',
    'my_eb_credentials', 'save_manual_movement', 'delete_manual_movement',
    'move_manual_to_cash', 'separate_manual_movement', 'set_manual_settlement',
    'paypal_transfer_suggestions', 'dismiss_transfer_suggestion', 'paypal_charges',
    'convert_paypal_charges', 'advance_residual',
    'save_advance', 'clear_advance', 'link_refund', 'cancel_refund', 'save_cash_refund',
    'write_off_advance', 'expense_category_error',
    'debt_residual', 'add_debt_movement', 'move_debts', 'visible_line_ids', 'set_debt_contact', 'waive_debt', 'link_repayment', 'cancel_repayment',
    'save_cash_repayment', 'offset_items', 'settle_person', 'cancel_person_settlement',
    'is_investment_owner', 'scaled_ratio', 'investment_position', 'my_investments', 'my_investments_total',
    'save_investment', 'save_investment_operation', 'delete_investment_operation',
    'save_investment_prices', 'my_investment_plans', 'my_plan_payments', 'my_open_operations',
    'investment_line_candidates', 'link_investment_operation', 'unlink_investment_operation',
    'save_investment_plan', 'delete_investment_plan', 'skip_plan_payment',
    'my_auto_prices', 'auto_price_request', 'resolve_auto_price', 'stop_auto_price',
    'investment_price_history',
    'my_analysis', 'my_open_installments', 'my_recurring', 'set_recurring',
    'my_tag_spending', 'my_deductions',
    'my_account_history', 'my_investment_history', 'my_wealth_history', 'my_piggy_bank_history',
    'pet_next_due_date', 'complete_pet_reminder', 'undo_pet_event', 'my_pet_next_heats', 'my_pet_summary',
    'pet_medicine_on', 'my_pet_doses', 'my_pet_last_doses', 'my_pet_next_doses', 'give_pet_dose'
  ],
  'the app calls only the support and RPC functions'
);

select is_empty(
  $$select p.proname from pg_proc p
    where p.pronamespace = 'public'::regnamespace
      and (p.proconfig is null or not p.proconfig @> array['search_path=""'])$$,
  'every function has an empty search_path'
);

select is_empty(
  $$select c.table_name from information_schema.columns c
    where c.table_schema = 'public'
      and c.column_name = 'version'
      and not exists (
        select 1 from pg_trigger t
        where t.tgrelid = format('public.%I', c.table_name)::regclass
          and t.tgfoid = 'public.touch_row'::regproc
      )$$,
  'every table with a version has the touch_row trigger'
);

select * from finish();
rollback;
