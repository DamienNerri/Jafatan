-- JAF-23 : noter ce qu'on a vraiment mangé et ajuster les repas restants du jour, en UNE transaction.
--
-- 1. Nouveau statut de repas 'skipped' (repas sauté), en plus de planned, eaten et replaced.
-- 2. Colonne meals.planned_servings : portions d'origine d'un repas ajusté (base des ± 30 %),
--    posée au premier ajustement ; NULL tant que le repas n'a jamais été ajusté.
-- 3. Fonction log_meal, SECURITY INVOKER : la RLS de meals et meal_logs s'applique comme pour des
--    requêtes directes. Le repas d'un autre utilisateur est invisible : il est « introuvable ».
--
-- Les valeurs nutritionnelles de l'entrée du journal et les nouvelles portions sont calculées EN
-- CODE par l'app (JafatanCore : MealLogEntry, DayAdjustment), jamais en SQL ni par l'IA. Les
-- bornes vérifiées ici sont la dernière barrière : 0,25 à 4 portions, et 70 % à 130 % des portions
-- d'origine.

alter table public.meals
  drop constraint meals_status_check;

alter table public.meals
  add constraint meals_status_check
  check (status in ('planned', 'eaten', 'replaced', 'skipped'));

alter table public.meals
  add column planned_servings numeric(4, 2) check (planned_servings > 0);

comment on column public.meals.planned_servings is
  'Portions d''origine d''un repas ajusté après un repas noté (base des ± 30 %) ; NULL si jamais ajusté.';
comment on table public.meals is
  'Repas d''un plan : date, type, recette, portions et statut (prévu, mangé, remplacé, sauté).';

grant update (planned_servings) on table public.meals to authenticated;

-- ---------------------------------------------------------------------------
-- log_meal
-- ---------------------------------------------------------------------------
-- Paramètres :
--   p_meal_id     : repas noté (doit être au statut 'planned') ;
--   p_outcome     : 'as_planned' (mangé comme prévu), 'other' (autre chose) ou 'skipped' (sauté) ;
--   p_log         : entrée du journal (ignorée pour 'skipped') :
--                   { "recipe_id" | "food_id", "servings", "quantity", "unit",
--                     "kcal", "protein_g", "carbs_g", "fat_g" } ;
--   p_adjustments : [{ "meal_id", "servings" }] : nouvelles portions de repas prévus du MÊME jour
--                   et du MÊME plan.
-- Effet : entrée meal_logs (sauf 'skipped'), repas → 'eaten' ou 'skipped', portions ajustées.
-- Renvoie l'identifiant de l'entrée du journal (NULL pour un repas sauté).
-- Erreurs : 42501 non authentifié, P0002 repas introuvable, 55000 repas pas « prévu »,
--           22023 paramètre invalide (issue inconnue, entrée absente, autre jour, portions hors bornes).

create function public.log_meal(
  p_meal_id     bigint,
  p_outcome     text,
  p_log         jsonb,
  p_adjustments jsonb
) returns bigint
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_meal     public.meals%rowtype;
  v_target   public.meals%rowtype;
  v_log_id   bigint;
  v_item     jsonb;
  v_servings numeric;
  v_base     numeric;
begin
  if auth.uid() is null then
    raise exception 'log_meal : utilisateur non authentifié' using errcode = '42501';
  end if;

  if p_outcome is null or p_outcome not in ('as_planned', 'other', 'skipped') then
    raise exception 'log_meal : issue inconnue' using errcode = '22023';
  end if;

  -- Verrou sur le repas (RLS : seulement un repas de l'appelant) : un repas ne peut pas être noté
  -- deux fois en parallèle.
  select * into v_meal from public.meals where id = p_meal_id for update;
  if not found then
    raise exception 'log_meal : repas introuvable' using errcode = 'P0002';
  end if;
  if v_meal.status <> 'planned' then
    raise exception 'log_meal : seul un repas prévu peut être noté' using errcode = '55000';
  end if;

  if p_outcome = 'skipped' then
    update public.meals set status = 'skipped' where id = v_meal.id;
  else
    if jsonb_typeof(p_log) is distinct from 'object' then
      raise exception 'log_meal : entrée du journal manquante' using errcode = '22023';
    end if;
    insert into public.meal_logs (
      meal_id, recipe_id, food_id, servings, quantity, unit, kcal, protein_g, carbs_g, fat_g
    ) values (
      v_meal.id,
      (p_log ->> 'recipe_id')::bigint,
      (p_log ->> 'food_id')::integer,
      (p_log ->> 'servings')::numeric,
      (p_log ->> 'quantity')::numeric,
      p_log ->> 'unit',
      (p_log ->> 'kcal')::numeric,
      (p_log ->> 'protein_g')::numeric,
      (p_log ->> 'carbs_g')::numeric,
      (p_log ->> 'fat_g')::numeric
    )
    returning id into v_log_id;
    update public.meals set status = 'eaten' where id = v_meal.id;
  end if;

  if p_adjustments is not null and jsonb_typeof(p_adjustments) <> 'null' then
    if jsonb_typeof(p_adjustments) <> 'array' then
      raise exception 'log_meal : p_adjustments doit être un tableau' using errcode = '22023';
    end if;
    for v_item in select value from jsonb_array_elements(p_adjustments) loop
      select * into v_target from public.meals where id = (v_item ->> 'meal_id')::bigint for update;
      if not found then
        raise exception 'log_meal : repas à ajuster introuvable' using errcode = 'P0002';
      end if;
      if v_target.plan_id <> v_meal.plan_id or v_target.date <> v_meal.date then
        raise exception 'log_meal : seuls les repas du même jour peuvent être ajustés' using errcode = '22023';
      end if;
      if v_target.status <> 'planned' then
        raise exception 'log_meal : seul un repas prévu peut être ajusté' using errcode = '55000';
      end if;
      v_servings := (v_item ->> 'servings')::numeric;
      v_base := coalesce(v_target.planned_servings, v_target.servings);
      if v_servings is null
         or v_servings < 0.25 or v_servings > 4
         or v_servings < v_base * 0.7 or v_servings > v_base * 1.3 then
        raise exception 'log_meal : portions ajustées hors bornes (0,25 à 4, et ± 30 %%)' using errcode = '22023';
      end if;
      update public.meals
        set planned_servings = coalesce(planned_servings, servings),
            servings = v_servings
        where id = v_target.id;
    end loop;
  end if;

  return v_log_id;
end;
$$;

comment on function public.log_meal(bigint, text, jsonb, jsonb) is
  'Note un repas (mangé comme prévu, autre chose ou sauté) et ajuste les repas prévus du même jour, en une transaction, avec la RLS de l''appelant.';

revoke all on function public.log_meal(bigint, text, jsonb, jsonb) from public, anon;
grant execute on function public.log_meal(bigint, text, jsonb, jsonb) to authenticated;
