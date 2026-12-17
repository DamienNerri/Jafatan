-- JAF-22 : tests pgTAP de public.place_favorite_meal (recette favorite placée sur un repas prévu).
-- Lancés en CI par `supabase test db`. Tout est fait dans une transaction annulée à la fin.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select plan(18);

-- ---------------------------------------------------------------------------
-- Structure et droits
-- ---------------------------------------------------------------------------
select has_function('public', 'place_favorite_meal', array['bigint', 'bigint', 'numeric'],
  'la fonction place_favorite_meal existe');
select ok(
  (select not prosecdef from pg_proc
    where oid = 'public.place_favorite_meal(bigint, bigint, numeric)'::regprocedure),
  'place_favorite_meal est SECURITY INVOKER (la RLS de l''appelant s''applique)');
select ok(
  not has_function_privilege('anon', 'public.place_favorite_meal(bigint, bigint, numeric)', 'execute'),
  'anon ne peut pas exécuter place_favorite_meal');
select ok(
  has_function_privilege('authenticated', 'public.place_favorite_meal(bigint, bigint, numeric)', 'execute'),
  'authenticated peut exécuter place_favorite_meal');

-- ---------------------------------------------------------------------------
-- Données de test (en tant que postgres, la RLS ne s'applique pas)
-- ---------------------------------------------------------------------------
insert into auth.users (id, aud, role) values
  ('11111111-1111-1111-1111-111111111111', 'authenticated', 'authenticated'),
  ('22222222-2222-2222-2222-222222222222', 'authenticated', 'authenticated');

insert into public.foods (id, name, aisle, kcal_per_100g, protein_g_per_100g, carbs_g_per_100g, fat_g_per_100g) values
  (990301, 'Aliment de test pâtes', 'grocery', 336, 11.5, 65.8, 1.8),
  (990302, 'Aliment de test thon', 'grocery', 111, 26.8, 0, 0.4);

-- ---------------------------------------------------------------------------
-- Utilisateur A : un plan de 2 repas, une recette favorite et une recette non favorite
-- ---------------------------------------------------------------------------
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);

select set_config('test.plan_a', public.create_meal_plan(
  '2026-12-21', 1,
  '[{"key":"r1","title":"Pâtes nature","servings":1,"duration_minutes":15,"steps":[{"text":"Cuis."}],
     "ingredients":[{"food_id":990301,"quantity":150,"unit":"g"}]}]'::jsonb,
  '[{"date":"2026-12-21","meal_type":"lunch","recipe_key":"r1","servings":1},
    {"date":"2026-12-21","meal_type":"dinner","recipe_key":"r1","servings":1}]'::jsonb
)::text, true);
select set_config('test.lunch_a',
  (select id::text from public.meals
    where plan_id = current_setting('test.plan_a')::bigint and meal_type = 'lunch'), true);
select set_config('test.dinner_a',
  (select id::text from public.meals
    where plan_id = current_setting('test.plan_a')::bigint and meal_type = 'dinner'), true);

with r as (
  insert into public.recipes (title, servings, duration_minutes, steps)
  values ('Pâtes au thon favorites', 2, 20, '[{"text":"Cuis les pâtes."}]'::jsonb)
  returning id
)
select set_config('test.fav_a', (select id::text from r), true);
insert into public.recipe_ingredients (recipe_id, food_id, quantity, unit) values
  (current_setting('test.fav_a')::bigint, 990301, 200, 'g'),
  (current_setting('test.fav_a')::bigint, 990302, 150, 'g');
insert into public.favorite_recipes (recipe_id) values (current_setting('test.fav_a')::bigint);

with r as (
  insert into public.recipes (title, servings, duration_minutes, steps)
  values ('Pas un favori', 1, 10, '[{"text":"Mélange."}]'::jsonb)
  returning id
)
select set_config('test.other_a', (select id::text from r), true);

select set_config('test.recipes_before', (select count(*)::text from public.recipes), true);

select lives_ok(
  $$ select set_config('test.new_a', public.place_favorite_meal(
       current_setting('test.lunch_a')::bigint,
       current_setting('test.fav_a')::bigint,
       1.75)::text, true) $$,
  'A place sa recette favorite sur son déjeuner');

select is((select status from public.meals where id = current_setting('test.lunch_a')::bigint), 'replaced',
  'l''ancien repas passe au statut « remplacé »');
select is(
  (select row(plan_id, date, meal_type, servings, status)::text from public.meals
    where id = current_setting('test.new_a')::bigint),
  row(current_setting('test.plan_a')::bigint, '2026-12-21'::date, 'lunch'::text, 1.75::numeric(4,2), 'planned'::text)::text,
  'le nouveau repas est prévu : même plan, même date, même type, portions demandées');
select is(
  (select recipe_id from public.meals where id = current_setting('test.new_a')::bigint),
  current_setting('test.fav_a')::bigint,
  'le nouveau repas pointe vers la recette favorite existante');
select is((select count(*)::text from public.recipes), current_setting('test.recipes_before'),
  'aucune recette copiée');

-- Un repas déjà remplacé ne peut pas l'être une seconde fois.
select throws_ok(
  $$ select public.place_favorite_meal(current_setting('test.lunch_a')::bigint,
       current_setting('test.fav_a')::bigint, 1) $$,
  '55000', null, 'un repas non prévu (déjà remplacé) est refusé');

-- Une recette qui n'est pas dans les favoris est refusée.
select throws_ok(
  $$ select public.place_favorite_meal(current_setting('test.dinner_a')::bigint,
       current_setting('test.other_a')::bigint, 1) $$,
  '23503', null, 'une recette non favorite est refusée');

-- Portions hors bornes (0,25 à 4).
select throws_ok(
  $$ select public.place_favorite_meal(current_setting('test.dinner_a')::bigint,
       current_setting('test.fav_a')::bigint, 5) $$,
  '22023', null, 'des portions hors bornes sont refusées');
select is((select status from public.meals where id = current_setting('test.dinner_a')::bigint), 'planned',
  'après les échecs, le dîner est toujours prévu');

-- ---------------------------------------------------------------------------
-- Utilisateur B : ni le repas ni la recette favorite de A
-- ---------------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}', true);

select throws_ok(
  $$ select public.place_favorite_meal(current_setting('test.dinner_a')::bigint,
       current_setting('test.fav_a')::bigint, 1) $$,
  'P0002', null, 'B ne peut pas modifier le repas de A (introuvable pour lui)');

select set_config('test.plan_b', public.create_meal_plan(
  '2026-12-21', 1,
  '[{"key":"r1","title":"Riz de B","servings":1,"duration_minutes":15,"steps":[{"text":"Cuis."}],
     "ingredients":[{"food_id":990301,"quantity":100,"unit":"g"}]}]'::jsonb,
  '[{"date":"2026-12-21","meal_type":"lunch","recipe_key":"r1","servings":1}]'::jsonb
)::text, true);
select set_config('test.lunch_b',
  (select id::text from public.meals where plan_id = current_setting('test.plan_b')::bigint), true);

select throws_ok(
  $$ select public.place_favorite_meal(current_setting('test.lunch_b')::bigint,
       current_setting('test.fav_a')::bigint, 1) $$,
  '23503', null, 'B ne peut pas placer la recette favorite de A sur son propre repas');
select is((select status from public.meals where id = current_setting('test.lunch_b')::bigint), 'planned',
  'le repas de B reste prévu');

-- Vérification en tant que postgres (RLS ignorée) : le dîner de A est intact.
reset role;
select is((select status from public.meals where id = current_setting('test.dinner_a')::bigint), 'planned',
  'le dîner de A est toujours prévu après les tentatives de B');

-- ---------------------------------------------------------------------------
-- anon : exécution refusée
-- ---------------------------------------------------------------------------
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);

select throws_ok(
  $$ select public.place_favorite_meal(1, 1, 1) $$,
  '42501', null, 'anon ne peut pas exécuter place_favorite_meal');

reset role;

select * from finish();
rollback;
