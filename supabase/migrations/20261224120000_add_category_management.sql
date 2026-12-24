-- Categorie and Tag of the settings (docs/spec/impostazioni.md, I6 and I7;
-- docs/spec/schema.md, 8): archiving with the subcategories, merging tags,
-- and the rules that the app only showed.

-- As before, and: a new parent is not archived; a system category keeps
-- its name and its macro.
create or replace function public.check_category()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_parent public.categories%rowtype;
begin
  if tg_op = 'UPDATE' then
    if new.scope = 'personal' and old.scope = 'shared' then
      raise exception 'a shared category does not become personal'
        using errcode = 'check_violation';
    end if;
    if new.scope = 'shared' and old.scope = 'personal' then
      new.owner_member_id := null;
    end if;
    if new.household_id <> old.household_id or new.kind <> old.kind then
      raise exception 'household and kind of a category do not change'
        using errcode = 'check_violation';
    end if;
    if old.system_key is not null
      and (new.name <> old.name or new.parent_id is distinct from old.parent_id)
    then
      raise exception 'a system category keeps its name and its macro'
        using errcode = 'check_violation';
    end if;
  end if;

  if new.parent_id is not null then
    select c.* into v_parent from public.categories c where c.id = new.parent_id;
    if v_parent.household_id <> new.household_id
      or v_parent.parent_id is not null
      or v_parent.kind <> new.kind
    then
      raise exception 'the parent is a macro of the same household and kind'
        using errcode = 'check_violation';
    end if;
    if v_parent.archived_at is not null
      and (tg_op = 'INSERT' or new.parent_id is distinct from old.parent_id)
    then
      raise exception 'the parent is not archived'
        using errcode = 'check_violation';
    end if;
    if exists (select 1 from public.categories c where c.parent_id = new.id) then
      raise exception 'a macro with subcategories stays a macro'
        using errcode = 'check_violation';
    end if;
  end if;

  return new;
end;
$$;

-- Archives a category, or brings it back. A macro takes its subcategories
-- with it, also the personal ones of the other members, which the caller
-- does not see; brought back, it takes back the ones archived with it (same
-- archived_at), not the ones archived before or merged. A subcategory
-- brought back brings back its macro, alone. Already so: nothing changes.
-- Errors: not_member; category_not_archivable (not seen by the caller, or a
-- system category, or the macro that holds one); 23505 when a shared one
-- took the name meanwhile.
create function public.archive_category(category_id uuid, archived boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_member_id uuid := public.current_member_id();
  v_household_id uuid := public.current_household_id();
  v_category public.categories%rowtype;
begin
  if v_member_id is null then
    raise exception 'not_member';
  end if;

  select c.* into v_category
  from public.categories c
  where c.id = archive_category.category_id
    and c.household_id = v_household_id
    and (c.scope = 'shared' or c.owner_member_id = v_member_id)
  for update;

  if v_category.id is null
    or archive_category.archived is null
    or exists (
      select 1 from public.categories c
      where (c.id = v_category.id or c.parent_id = v_category.id)
        and c.system_key is not null
    )
  then
    raise exception 'category_not_archivable';
  end if;

  if archive_category.archived = (v_category.archived_at is not null) then
    return;
  end if;

  if archive_category.archived then
    update public.categories c
    set archived_at = now()
    where (c.id = v_category.id or c.parent_id = v_category.id)
      and c.archived_at is null;
    return;
  end if;

  update public.categories c
  set archived_at = null,
      merged_into_id = null
  where c.id = v_category.parent_id
    and c.archived_at is not null;

  update public.categories c
  set archived_at = null,
      merged_into_id = null
  where c.id = v_category.id
    or (
      c.parent_id = v_category.id
      and c.archived_at = v_category.archived_at
      and c.merged_into_id is null
    );
end;
$$;

comment on function public.archive_category(uuid, boolean) is
  'Archives a category with its subcategories, or brings it back with the ones archived with it. Errors: not_member, category_not_archivable.';

revoke all on function public.archive_category(uuid, boolean) from public, anon;
grant execute on function public.archive_category(uuid, boolean) to authenticated;

-- Only the function archives: a direct update would leave the
-- subcategories under an archived macro.
revoke update (archived_at) on table public.categories from authenticated;

-- As before, and: a shared category never goes into a personal one, which
-- the lines of the other members cannot have, and nothing goes into a macro
-- with subcategories, which no line has.
create or replace function public.merge_categories(from_id uuid, into_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_member_id uuid := public.current_member_id();
  v_household_id uuid := public.current_household_id();
  v_from public.categories%rowtype;
  v_into public.categories%rowtype;
begin
  if v_member_id is null then
    raise exception 'not_member';
  end if;

  -- Both locked, always in the same order: two opposite merges at once
  -- would archive both.
  perform 1
  from public.categories c
  where c.id in (merge_categories.from_id, merge_categories.into_id)
    and c.household_id = v_household_id
  order by c.id
  for update;

  -- Only categories the caller sees.
  select c.* into v_from
  from public.categories c
  where c.id = merge_categories.from_id
    and c.household_id = v_household_id
    and (c.scope = 'shared' or c.owner_member_id = v_member_id);

  select c.* into v_into
  from public.categories c
  where c.id = merge_categories.into_id
    and c.household_id = v_household_id
    and (c.scope = 'shared' or c.owner_member_id = v_member_id);

  -- System categories are never merged; a macro with subcategories neither.
  if v_from.id is null
    or v_into.id is null
    or v_from.id = v_into.id
    or v_from.kind <> v_into.kind
    or (v_from.scope = 'shared' and v_into.scope = 'personal')
    or v_from.system_key is not null
    or v_into.system_key is not null
    or v_from.archived_at is not null
    or v_into.archived_at is not null
    or exists (
      select 1 from public.categories c
      where c.parent_id in (v_from.id, v_into.id) and c.archived_at is null
    )
  then
    raise exception 'category_not_mergeable';
  end if;

  update public.transaction_lines l
  set category_id = v_into.id
  where l.category_id = v_from.id;

  update public.installment_plans p
  set category_id = v_into.id
  where p.category_id = v_from.id;

  update public.categories c
  set archived_at = now(),
      merged_into_id = v_into.id
  where c.id = v_from.id;
end;
$$;

-- Merges a tag into another: every line that has it, also the ones the
-- caller does not see, takes the other, once, and the merged tag is
-- archived. The version of those lines goes up, as when their tags change.
create function public.merge_tags(from_id uuid, into_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_member_id uuid := public.current_member_id();
  v_household_id uuid := public.current_household_id();
  v_from public.tags%rowtype;
  v_into public.tags%rowtype;
begin
  if v_member_id is null then
    raise exception 'not_member';
  end if;

  -- Both locked, as in merge_categories.
  perform 1
  from public.tags t
  where t.id in (merge_tags.from_id, merge_tags.into_id)
    and t.household_id = v_household_id
  order by t.id
  for update;

  select t.* into v_from
  from public.tags t
  where t.id = merge_tags.from_id
    and t.household_id = v_household_id
    and (t.scope = 'shared' or t.owner_member_id = v_member_id);

  select t.* into v_into
  from public.tags t
  where t.id = merge_tags.into_id
    and t.household_id = v_household_id
    and (t.scope = 'shared' or t.owner_member_id = v_member_id);

  if v_from.id is null
    or v_into.id is null
    or v_from.id = v_into.id
    or (v_from.scope = 'shared' and v_into.scope = 'personal')
    or v_from.archived_at is not null
    or v_into.archived_at is not null
  then
    raise exception 'tag_not_mergeable';
  end if;

  update public.transaction_lines l
  set position = l.position
  where exists (
    select 1 from public.line_tags lt where lt.line_id = l.id and lt.tag_id = v_from.id
  );

  insert into public.line_tags (line_id, tag_id)
  select lt.line_id, v_into.id
  from public.line_tags lt
  where lt.tag_id = v_from.id
  on conflict (line_id, tag_id) do nothing;

  delete from public.line_tags lt where lt.tag_id = v_from.id;

  update public.tags t
  set archived_at = now()
  where t.id = v_from.id;
end;
$$;

comment on function public.merge_tags(uuid, uuid) is
  'Moves every line of a tag to another and archives the first. Errors: not_member, tag_not_mergeable.';

revoke all on function public.merge_tags(uuid, uuid) from public, anon;
grant execute on function public.merge_tags(uuid, uuid) to authenticated;
