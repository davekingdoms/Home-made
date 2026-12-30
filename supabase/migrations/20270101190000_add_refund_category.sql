-- "Rimborsi" among the income categories (docs/spec/categorie.md, 8): a refund
-- that is not linked to a movement of the app is an income like the others.
-- The refund of an advance stays a kind of movement of its own.

-- As in 20261118140200_create_categories_and_tags.sql, with "Rimborsi" before
-- "Varie".
create or replace function public.seed_categories()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_macro record;
  v_parent_id uuid;
begin
  for v_macro in
    select *
    from (values
      ('expense', 1, 'Casa', false, array[
        'Mutuo', 'Assicurazioni casa e mutuo', 'Luce', 'Gas', 'Acqua', 'Condominio',
        'Internet', 'Manutenzione e riparazioni', 'Arredo ed elettrodomestici',
        'Pulizia e detersivi', 'Tasse casa', 'Giardinaggio']),
      ('expense', 2, 'Cibo', false, array['Spesa', 'Ristoranti', 'Delivery']),
      ('expense', 3, 'Trasporti', false, array[
        'Rata auto', 'Carburante', 'Assicurazione e bollo', 'Manutenzione auto',
        'Pedaggi e parcheggi', 'Mezzi pubblici', 'Bici e altro', 'Multe']),
      ('expense', 4, 'Salute', true, array['Farmaci', 'Visite ed esami', 'Ottico']),
      ('expense', 5, 'Persona', false, array[
        'Abbigliamento', 'Parrucchiere', 'Estetista', 'Cosmetici', 'Cellulare', 'Tecnologia']),
      ('expense', 6, 'Animali', false, array[
        'Alimentazione', 'Veterinario', 'Accessori e giochi', 'Toelettatura']),
      ('expense', 7, 'Tempo libero', false, array[
        'Abbonamenti', 'Libri e media', 'Cinema, concerti, musei', 'Sport', 'Hobby']),
      ('expense', 8, 'Viaggi', false, array['Trasporto', 'Alloggio']),
      ('expense', 9, 'Regali e donazioni', false, array['Regali', 'Donazioni']),
      ('expense', 10, 'Formazione', false, array['Corsi', 'Materiale', 'Tasse universitarie']),
      ('expense', 11, 'Finanza', false, array[
        'Commissioni bancarie', 'Bolli e tasse', 'Altre assicurazioni', 'Tasse personali']),
      ('expense', 12, 'Varie', false, array['Varie', 'Differenza di cassa']),
      ('income', 1, 'Stipendio', false, array[]::text[]),
      ('income', 2, 'Rendimenti', false, array[]::text[]),
      ('income', 3, 'Vendite usato', false, array[]::text[]),
      ('income', 4, 'Regali ricevuti', false, array[]::text[]),
      ('income', 5, 'Rimborsi', false, array[]::text[]),
      ('income', 6, 'Varie', false, array['Differenza di cassa'])
    ) as t (kind, position, name, deductible, subcategories)
  loop
    insert into public.categories (household_id, kind, scope, name, position, deductible_730_default)
    values (new.id, v_macro.kind, 'shared', v_macro.name, v_macro.position, v_macro.deductible)
    returning id into v_parent_id;

    insert into public.categories (
      household_id, parent_id, kind, scope, name, position, deductible_730_default, system_key
    )
    select
      new.id,
      v_parent_id,
      v_macro.kind,
      'shared',
      s.name,
      s.position,
      v_macro.deductible or s.name in ('Veterinario', 'Tasse universitarie'),
      case when s.name = 'Differenza di cassa' then 'cash_difference' end
    from unnest(v_macro.subcategories) with ordinality as s (name, position);
  end loop;

  return null;
end;
$$;

-- The households that already exist: "Rimborsi" goes before "Varie", which
-- moves down. One that already has a shared income category with this name,
-- also archived, keeps its own.
with added as (
  insert into public.categories (household_id, kind, scope, name, position)
  select h.id, 'income', 'shared', 'Rimborsi', 5
  from public.households h
  where not exists (
    select 1 from public.categories c
    where c.household_id = h.id
      and c.kind = 'income'
      and c.scope = 'shared'
      and lower(btrim(c.name)) = 'rimborsi'
  )
  returning household_id
)
update public.categories v
set position = 6
from added a, public.categories d
where v.household_id = a.household_id
  and v.position = 5
  and d.parent_id = v.id
  and d.kind = 'income'
  and d.system_key = 'cash_difference';
