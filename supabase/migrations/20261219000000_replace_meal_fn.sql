-- JAF-21 : remplacement d'un repas prévu (« Propose-moi autre chose »), en UNE transaction.
--
-- Appelée par la fonction serveur replace-meal avec le jeton de l'utilisateur (jamais avec la clé
-- service role) : la fonction est SECURITY INVOKER, donc la RLS des tables recipes,
-- recipe_ingredients et meals s'applique comme pour des requêtes directes. Le repas d'un autre
-- utilisateur est invisible : il est « introuvable ».
--
-- Paramètres :
--   p_meal_id  : repas à remplacer (doit être au statut 'planned') ;
--   p_recipe   : { "title", "servings", "duration_minutes", "steps": [...],
--                  "ingredients": [{ "food_id", "quantity", "unit" }] } ;
--   p_servings : portions mangées pour le nouveau repas.
-- Effet : nouvelle recette + ingrédients, ancien repas → 'replaced', nouveau repas 'planned'
-- (même plan, même date, même type). Renvoie l'identifiant du nouveau repas.
-- Erreurs : P0002 repas introuvable, 55000 repas pas « prévu », 22023 recette invalide.
-- Les contrôles nutritionnels et de sécurité (allergènes, ± 10 %, plancher calorique…) sont faits
-- en code AVANT l'appel ; les contraintes des tables restent la dernière barrière.

create function public.replace_meal(
  p_meal_id  bigint,
  p_recipe   jsonb,
  p_servings numeric
) returns bigint
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_meal      public.meals%rowtype;
  v_recipe_id bigint;
  v_new_id    bigint;
  v_item      jsonb;
begin
  if auth.uid() is null then
    raise exception 'replace_meal : utilisateur non authentifié' using errcode = '42501';
  end if;

  -- Verrou sur le repas (RLS : seulement un repas de l'appelant) : deux remplacements simultanés
  -- du même repas ne peuvent pas aboutir tous les deux.
  select * into v_meal from public.meals where id = p_meal_id for update;
  if not found then
    raise exception 'replace_meal : repas introuvable' using errcode = 'P0002';
  end if;
  if v_meal.status <> 'planned' then
    raise exception 'replace_meal : seul un repas prévu peut être remplacé' using errcode = '55000';
  end if;

  if jsonb_typeof(p_recipe) is distinct from 'object' then
    raise exception 'replace_meal : p_recipe doit être un objet' using errcode = '22023';
  end if;
  if jsonb_typeof(p_recipe -> 'ingredients') is distinct from 'array'
     or jsonb_array_length(p_recipe -> 'ingredients') = 0 then
    raise exception 'replace_meal : recette sans ingrédient' using errcode = '22023';
  end if;

  insert into public.recipes (title, servings, duration_minutes, steps)
  values (
    p_recipe ->> 'title',
    (p_recipe ->> 'servings')::smallint,
    (p_recipe ->> 'duration_minutes')::smallint,
    coalesce(p_recipe -> 'steps', '[]'::jsonb)
  )
  returning id into v_recipe_id;

  for v_item in select value from jsonb_array_elements(p_recipe -> 'ingredients') loop
    insert into public.recipe_ingredients (recipe_id, food_id, quantity, unit)
    values (
      v_recipe_id,
      (v_item ->> 'food_id')::integer,
      (v_item ->> 'quantity')::numeric,
      v_item ->> 'unit'
    );
  end loop;

  update public.meals set status = 'replaced' where id = v_meal.id;

  insert into public.meals (plan_id, date, meal_type, recipe_id, servings, status)
  values (v_meal.plan_id, v_meal.date, v_meal.meal_type, v_recipe_id, p_servings, 'planned')
  returning id into v_new_id;

  return v_new_id;
end;
$$;

comment on function public.replace_meal(bigint, jsonb, numeric) is
  'Remplace un repas prévu par une nouvelle recette (ancien repas « remplacé »), en une transaction, avec la RLS de l''appelant.';

revoke all on function public.replace_meal(bigint, jsonb, numeric) from public, anon;
grant execute on function public.replace_meal(bigint, jsonb, numeric) to authenticated;
