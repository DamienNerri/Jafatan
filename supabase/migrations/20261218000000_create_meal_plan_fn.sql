-- JAF-19 : enregistrement d'un plan de repas généré, en UNE transaction.
--
-- Appelée par la fonction serveur generate-meal-plan avec le jeton de l'utilisateur (jamais avec
-- la clé service role) : la fonction est SECURITY INVOKER, donc la RLS des tables recipes,
-- recipe_ingredients, meal_plans et meals s'applique comme pour un insert direct.
-- Une erreur sur n'importe quelle ligne annule tout (aucun plan à moitié enregistré).
--
-- Paramètres :
--   p_recipes : [{ "key", "title", "servings", "duration_minutes", "steps": [...],
--                  "ingredients": [{ "food_id", "quantity", "unit" }] }]
--   p_meals   : [{ "date", "meal_type", "recipe_key", "servings" }]
-- Les contrôles nutritionnels et de sécurité (allergènes, plancher calorique…) sont faits en code
-- AVANT l'appel ; les contraintes des tables restent la dernière barrière.

create function public.create_meal_plan(
  p_start_date date,
  p_days       integer,
  p_recipes    jsonb,
  p_meals      jsonb
) returns bigint
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_plan_id   bigint;
  v_recipe_id bigint;
  v_keys      jsonb := '{}'::jsonb;
  v_recipe    jsonb;
  v_item      jsonb;
  v_meal      jsonb;
begin
  if auth.uid() is null then
    raise exception 'create_meal_plan : utilisateur non authentifié' using errcode = '42501';
  end if;
  if jsonb_typeof(p_recipes) is distinct from 'array' or jsonb_array_length(p_recipes) = 0 then
    raise exception 'create_meal_plan : p_recipes doit être un tableau non vide' using errcode = '22023';
  end if;
  if jsonb_typeof(p_meals) is distinct from 'array' or jsonb_array_length(p_meals) = 0 then
    raise exception 'create_meal_plan : p_meals doit être un tableau non vide' using errcode = '22023';
  end if;

  for v_recipe in select value from jsonb_array_elements(p_recipes) loop
    if coalesce(v_recipe ->> 'key', '') = '' or v_keys ? (v_recipe ->> 'key') then
      raise exception 'create_meal_plan : clé de recette vide ou en double' using errcode = '22023';
    end if;
    if jsonb_typeof(v_recipe -> 'ingredients') is distinct from 'array'
       or jsonb_array_length(v_recipe -> 'ingredients') = 0 then
      raise exception 'create_meal_plan : recette sans ingrédient' using errcode = '22023';
    end if;

    insert into public.recipes (title, servings, duration_minutes, steps)
    values (
      v_recipe ->> 'title',
      (v_recipe ->> 'servings')::smallint,
      (v_recipe ->> 'duration_minutes')::smallint,
      coalesce(v_recipe -> 'steps', '[]'::jsonb)
    )
    returning id into v_recipe_id;

    v_keys := v_keys || jsonb_build_object(v_recipe ->> 'key', v_recipe_id);

    for v_item in select value from jsonb_array_elements(v_recipe -> 'ingredients') loop
      insert into public.recipe_ingredients (recipe_id, food_id, quantity, unit)
      values (
        v_recipe_id,
        (v_item ->> 'food_id')::integer,
        (v_item ->> 'quantity')::numeric,
        v_item ->> 'unit'
      );
    end loop;
  end loop;

  insert into public.meal_plans (start_date, days)
  values (p_start_date, p_days)
  returning id into v_plan_id;

  for v_meal in select value from jsonb_array_elements(p_meals) loop
    if not v_keys ? coalesce(v_meal ->> 'recipe_key', '') then
      raise exception 'create_meal_plan : repas lié à une recette inconnue' using errcode = '22023';
    end if;
    if (v_meal ->> 'date')::date not between p_start_date and p_start_date + (p_days - 1) then
      raise exception 'create_meal_plan : repas hors de la période du plan' using errcode = '22023';
    end if;
    insert into public.meals (plan_id, date, meal_type, recipe_id, servings)
    values (
      v_plan_id,
      (v_meal ->> 'date')::date,
      v_meal ->> 'meal_type',
      (v_keys ->> (v_meal ->> 'recipe_key'))::bigint,
      (v_meal ->> 'servings')::numeric
    );
  end loop;

  return v_plan_id;
end;
$$;

comment on function public.create_meal_plan(date, integer, jsonb, jsonb) is
  'Enregistre un plan de repas (recettes, ingrédients, plan, repas) en une transaction, avec la RLS de l''appelant.';

revoke all on function public.create_meal_plan(date, integer, jsonb, jsonb) from public, anon;
grant execute on function public.create_meal_plan(date, integer, jsonb, jsonb) to authenticated;
