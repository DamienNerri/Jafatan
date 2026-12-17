-- JAF-22 : placer une recette favorite sur un repas prévu du plan, en UNE transaction.
--
-- Appelée par la fonction serveur place-favorite avec le jeton de l'utilisateur (jamais avec la
-- clé service role) : la fonction est SECURITY INVOKER, donc la RLS des tables meals,
-- favorite_recipes et recipes s'applique comme pour des requêtes directes. Le repas ou la recette
-- d'un autre utilisateur sont invisibles : ils sont « introuvables ».
--
-- Paramètres :
--   p_meal_id   : repas à remplacer (doit être au statut 'planned') ;
--   p_recipe_id : recette EXISTANTE, dans les favoris de l'appelant (aucune copie) ;
--   p_servings  : portions mangées, calculées EN CODE par la fonction serveur (0,25 à 4).
-- Effet : ancien repas → 'replaced', nouveau repas 'planned' (même plan, même date, même type)
-- avec la recette favorite. Renvoie l'identifiant du nouveau repas.
-- Erreurs : P0002 repas introuvable, 55000 repas pas « prévu », 23503 recette pas dans les
-- favoris de l'appelant, 22023 portions hors bornes.
-- Les contrôles nutritionnels et de sécurité (allergènes, aliments refusés, ± 10 %, plancher
-- calorique…) sont faits en code AVANT l'appel ; les contraintes des tables restent la dernière
-- barrière.

create function public.place_favorite_meal(
  p_meal_id   bigint,
  p_recipe_id bigint,
  p_servings  numeric
) returns bigint
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_meal   public.meals%rowtype;
  v_new_id bigint;
begin
  if auth.uid() is null then
    raise exception 'place_favorite_meal : utilisateur non authentifié' using errcode = '42501';
  end if;

  -- Verrou sur le repas (RLS : seulement un repas de l'appelant) : deux remplacements simultanés
  -- du même repas ne peuvent pas aboutir tous les deux.
  select * into v_meal from public.meals where id = p_meal_id for update;
  if not found then
    raise exception 'place_favorite_meal : repas introuvable' using errcode = 'P0002';
  end if;
  if v_meal.status <> 'planned' then
    raise exception 'place_favorite_meal : seul un repas prévu peut être remplacé'
      using errcode = '55000';
  end if;

  if not exists (
    select 1
    from public.favorite_recipes f
    join public.recipes r on r.id = f.recipe_id
    where f.recipe_id = p_recipe_id
      and f.user_id = auth.uid()
      and r.author_id = auth.uid()
  ) then
    raise exception 'place_favorite_meal : recette absente des favoris' using errcode = '23503';
  end if;

  if p_servings is null or p_servings < 0.25 or p_servings > 4 then
    raise exception 'place_favorite_meal : portions hors bornes (0,25 à 4)' using errcode = '22023';
  end if;

  update public.meals set status = 'replaced' where id = v_meal.id;

  insert into public.meals (plan_id, date, meal_type, recipe_id, servings, status)
  values (v_meal.plan_id, v_meal.date, v_meal.meal_type, p_recipe_id, p_servings, 'planned')
  returning id into v_new_id;

  return v_new_id;
end;
$$;

comment on function public.place_favorite_meal(bigint, bigint, numeric) is
  'Place une recette favorite (existante) sur un repas prévu (ancien repas « remplacé »), en une transaction, avec la RLS de l''appelant.';

revoke all on function public.place_favorite_meal(bigint, bigint, numeric) from public, anon;
grant execute on function public.place_favorite_meal(bigint, bigint, numeric) to authenticated;
