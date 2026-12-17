-- JAF-19 : tests pgTAP de public.create_meal_plan (enregistrement d'un plan en une transaction).
-- Lancés en CI par `supabase test db`. Tout est fait dans une transaction annulée à la fin.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select plan(21);

-- ---------------------------------------------------------------------------
-- Structure et droits
-- ---------------------------------------------------------------------------
select has_function('public', 'create_meal_plan', array['date', 'integer', 'jsonb', 'jsonb'],
  'la fonction create_meal_plan existe');
select ok(
  (select not prosecdef from pg_proc where oid = 'public.create_meal_plan(date, integer, jsonb, jsonb)'::regprocedure),
  'create_meal_plan est SECURITY INVOKER (la RLS de l''appelant s''applique)');
select ok(
  not has_function_privilege('anon', 'public.create_meal_plan(date, integer, jsonb, jsonb)', 'execute'),
  'anon ne peut pas exécuter create_meal_plan');
select ok(
  has_function_privilege('authenticated', 'public.create_meal_plan(date, integer, jsonb, jsonb)', 'execute'),
  'authenticated peut exécuter create_meal_plan');

-- ---------------------------------------------------------------------------
-- Données de test (en tant que postgres, la RLS ne s'applique pas)
-- ---------------------------------------------------------------------------
insert into auth.users (id, aud, role) values
  ('11111111-1111-1111-1111-111111111111', 'authenticated', 'authenticated'),
  ('22222222-2222-2222-2222-222222222222', 'authenticated', 'authenticated');

insert into public.foods (id, name, aisle, kcal_per_100g, protein_g_per_100g, carbs_g_per_100g, fat_g_per_100g) values
  (990101, 'Aliment de test riz', 'grocery', 352, 7, 78, 1),
  (990102, 'Aliment de test poulet', 'meatFish', 110, 23, 0, 1.5);

-- ---------------------------------------------------------------------------
-- Utilisateur A : enregistrement complet
-- ---------------------------------------------------------------------------
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);

select lives_ok(
  $$ select set_config('test.plan_a', public.create_meal_plan(
       '2026-12-21', 2,
       '[{"key":"r1","title":"Riz au poulet","servings":2,"duration_minutes":25,
          "steps":[{"text":"Cuis le riz.","timer_seconds":720},{"text":"Sers."}],
          "ingredients":[{"food_id":990101,"quantity":150,"unit":"g"},{"food_id":990102,"quantity":250.5,"unit":"g"}]},
         {"key":"r2","title":"Poulet nature","servings":1,"duration_minutes":10,"steps":[{"text":"Poêle."}],
          "ingredients":[{"food_id":990102,"quantity":180,"unit":"g"}]}]'::jsonb,
       '[{"date":"2026-12-21","meal_type":"lunch","recipe_key":"r1","servings":1},
         {"date":"2026-12-21","meal_type":"dinner","recipe_key":"r2","servings":1.25},
         {"date":"2026-12-22","meal_type":"lunch","recipe_key":"r1","servings":1}]'::jsonb
     )::text, true) $$,
  'A enregistre un plan complet');

select is((select count(*)::int from public.meal_plans), 1, 'A voit 1 plan');
select is((select days::int from public.meal_plans where id = current_setting('test.plan_a')::bigint), 2,
  'le plan couvre 2 jours');
select is((select count(*)::int from public.recipes), 2, 'A voit 2 recettes');
select is((select count(*)::int from public.recipe_ingredients), 3, 'A voit 3 ingrédients');
select is((select count(*)::int from public.meals where plan_id = current_setting('test.plan_a')::bigint), 3,
  'le plan a 3 repas');
select is(
  (select count(*)::int from public.recipes where author_id <> '11111111-1111-1111-1111-111111111111'),
  0, 'les recettes appartiennent à A');
select is(
  (select count(distinct recipe_id)::int from public.meals where plan_id = current_setting('test.plan_a')::bigint),
  2, 'une même recette peut servir plusieurs repas (batch cooking)');

-- ---------------------------------------------------------------------------
-- Rollback complet si une ligne est invalide
-- ---------------------------------------------------------------------------
select throws_ok(
  $$ select public.create_meal_plan('2026-12-23', 1,
       '[{"key":"ok","title":"Bonne","servings":1,"duration_minutes":10,"steps":[],
          "ingredients":[{"food_id":990101,"quantity":100,"unit":"g"}]},
         {"key":"ko","title":"Mauvaise","servings":1,"duration_minutes":10,"steps":[],
          "ingredients":[{"food_id":990101,"quantity":100,"unit":"cup"}]}]'::jsonb,
       '[{"date":"2026-12-23","meal_type":"lunch","recipe_key":"ok","servings":1}]'::jsonb) $$,
  '23514', null, 'une unité invalide fait échouer l''appel');
select throws_ok(
  $$ select public.create_meal_plan('2026-12-23', 1,
       '[{"key":"ok","title":"Bonne","servings":1,"duration_minutes":10,"steps":[],
          "ingredients":[{"food_id":123456789,"quantity":100,"unit":"g"}]}]'::jsonb,
       '[{"date":"2026-12-23","meal_type":"lunch","recipe_key":"ok","servings":1}]'::jsonb) $$,
  '23503', null, 'un aliment inexistant fait échouer l''appel');
select throws_ok(
  $$ select public.create_meal_plan('2026-12-23', 1,
       '[{"key":"ok","title":"Bonne","servings":1,"duration_minutes":10,"steps":[],
          "ingredients":[{"food_id":990101,"quantity":100,"unit":"g"}]}]'::jsonb,
       '[{"date":"2026-12-23","meal_type":"lunch","recipe_key":"inconnue","servings":1}]'::jsonb) $$,
  '22023', null, 'un repas lié à une recette inconnue fait échouer l''appel');
select throws_ok(
  $$ select public.create_meal_plan('2026-12-23', 1,
       '[{"key":"ok","title":"Bonne","servings":1,"duration_minutes":10,"steps":[],
          "ingredients":[{"food_id":990101,"quantity":100,"unit":"g"}]}]'::jsonb,
       '[{"date":"2026-12-25","meal_type":"lunch","recipe_key":"ok","servings":1}]'::jsonb) $$,
  '22023', null, 'un repas hors de la période fait échouer l''appel');
select throws_ok(
  $$ select public.create_meal_plan('2026-12-23', 1,
       '[{"key":"ok","title":"Bonne","servings":1,"duration_minutes":10,"steps":[],
          "ingredients":[{"food_id":990101,"quantity":100,"unit":"g"}]}]'::jsonb,
       '[{"date":"2026-12-23","meal_type":"brunch","recipe_key":"ok","servings":1}]'::jsonb) $$,
  '23514', null, 'un type de repas inconnu fait échouer l''appel');

select is((select count(*)::int from public.recipes), 2, 'après les échecs : toujours 2 recettes (rollback complet)');
select is((select count(*)::int from public.meal_plans), 1, 'après les échecs : toujours 1 plan (rollback complet)');

-- ---------------------------------------------------------------------------
-- Utilisateur B : ne voit rien du plan de A
-- ---------------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}', true);

select is(
  (select count(*)::int from public.meal_plans where id = current_setting('test.plan_a')::bigint)
  + (select count(*)::int from public.meals where plan_id = current_setting('test.plan_a')::bigint)
  + (select count(*)::int from public.recipes)
  + (select count(*)::int from public.recipe_ingredients),
  0, 'B ne voit ni le plan, ni les repas, ni les recettes de A');

-- ---------------------------------------------------------------------------
-- anon : exécution refusée
-- ---------------------------------------------------------------------------
reset role;
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);

select throws_ok(
  $$ select public.create_meal_plan('2026-12-23', 1,
       '[{"key":"ok","title":"Bonne","servings":1,"duration_minutes":10,"steps":[],
          "ingredients":[{"food_id":990101,"quantity":100,"unit":"g"}]}]'::jsonb,
       '[{"date":"2026-12-23","meal_type":"lunch","recipe_key":"ok","servings":1}]'::jsonb) $$,
  '42501', null, 'anon ne peut pas exécuter create_meal_plan');

reset role;

select * from finish();
rollback;
