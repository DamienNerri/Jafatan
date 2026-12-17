-- JAF-21 : tests pgTAP de public.replace_meal (remplacement d'un repas prévu en une transaction).
-- Lancés en CI par `supabase test db`. Tout est fait dans une transaction annulée à la fin.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select plan(18);

-- ---------------------------------------------------------------------------
-- Structure et droits
-- ---------------------------------------------------------------------------
select has_function('public', 'replace_meal', array['bigint', 'jsonb', 'numeric'],
  'la fonction replace_meal existe');
select ok(
  (select not prosecdef from pg_proc where oid = 'public.replace_meal(bigint, jsonb, numeric)'::regprocedure),
  'replace_meal est SECURITY INVOKER (la RLS de l''appelant s''applique)');
select ok(
  not has_function_privilege('anon', 'public.replace_meal(bigint, jsonb, numeric)', 'execute'),
  'anon ne peut pas exécuter replace_meal');
select ok(
  has_function_privilege('authenticated', 'public.replace_meal(bigint, jsonb, numeric)', 'execute'),
  'authenticated peut exécuter replace_meal');

-- ---------------------------------------------------------------------------
-- Données de test (en tant que postgres, la RLS ne s'applique pas)
-- ---------------------------------------------------------------------------
insert into auth.users (id, aud, role) values
  ('11111111-1111-1111-1111-111111111111', 'authenticated', 'authenticated'),
  ('22222222-2222-2222-2222-222222222222', 'authenticated', 'authenticated');

insert into public.foods (id, name, aisle, kcal_per_100g, protein_g_per_100g, carbs_g_per_100g, fat_g_per_100g) values
  (990201, 'Aliment de test pâtes', 'grocery', 336, 11.5, 65.8, 1.8),
  (990202, 'Aliment de test thon', 'grocery', 111, 26.8, 0, 0.4);

-- ---------------------------------------------------------------------------
-- Utilisateur A : un plan de 2 repas, puis remplacement du déjeuner
-- ---------------------------------------------------------------------------
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);

select set_config('test.plan_a', public.create_meal_plan(
  '2026-12-21', 1,
  '[{"key":"r1","title":"Pâtes nature","servings":1,"duration_minutes":15,"steps":[{"text":"Cuis."}],
     "ingredients":[{"food_id":990201,"quantity":150,"unit":"g"}]}]'::jsonb,
  '[{"date":"2026-12-21","meal_type":"lunch","recipe_key":"r1","servings":1},
    {"date":"2026-12-21","meal_type":"dinner","recipe_key":"r1","servings":1}]'::jsonb
)::text, true);
select set_config('test.lunch_a',
  (select id::text from public.meals
    where plan_id = current_setting('test.plan_a')::bigint and meal_type = 'lunch'), true);
select set_config('test.dinner_a',
  (select id::text from public.meals
    where plan_id = current_setting('test.plan_a')::bigint and meal_type = 'dinner'), true);

select lives_ok(
  $$ select set_config('test.new_a', public.replace_meal(
       current_setting('test.lunch_a')::bigint,
       '{"title":"Pâtes au thon","servings":2,"duration_minutes":20,
         "steps":[{"text":"Cuis les pâtes.","timer_seconds":600},{"text":"Ajoute le thon."}],
         "ingredients":[{"food_id":990201,"quantity":200,"unit":"g"},{"food_id":990202,"quantity":150,"unit":"g"}]}'::jsonb,
       1.25)::text, true) $$,
  'A remplace son déjeuner');

select is((select status from public.meals where id = current_setting('test.lunch_a')::bigint), 'replaced',
  'l''ancien repas passe au statut « remplacé »');
select is(
  (select row(plan_id, date, meal_type, servings, status)::text from public.meals
    where id = current_setting('test.new_a')::bigint),
  row(current_setting('test.plan_a')::bigint, '2026-12-21'::date, 'lunch'::text, 1.25::numeric(4,2), 'planned'::text)::text,
  'le nouveau repas est prévu : même plan, même date, même type, portions demandées');
select is(
  (select r.title from public.meals m join public.recipes r on r.id = m.recipe_id
    where m.id = current_setting('test.new_a')::bigint),
  'Pâtes au thon', 'le nouveau repas pointe vers la nouvelle recette');
select is(
  (select count(*)::int from public.recipe_ingredients ri
    join public.meals m on m.recipe_id = ri.recipe_id
    where m.id = current_setting('test.new_a')::bigint),
  2, 'la nouvelle recette a ses 2 ingrédients');
select is((select count(*)::int from public.meals where plan_id = current_setting('test.plan_a')::bigint), 3,
  'le plan garde l''historique : 3 repas (dont 1 remplacé)');
select is((select status from public.meals where id = current_setting('test.dinner_a')::bigint), 'planned',
  'les autres repas ne changent pas');

-- Un repas déjà remplacé ne peut pas l'être une seconde fois.
select throws_ok(
  $$ select public.replace_meal(current_setting('test.lunch_a')::bigint,
       '{"title":"Encore","servings":1,"duration_minutes":10,"steps":[],
         "ingredients":[{"food_id":990201,"quantity":100,"unit":"g"}]}'::jsonb, 1) $$,
  '55000', null, 'un repas non prévu (déjà remplacé) est refusé');

-- Recette invalide : tout est annulé (le dîner reste prévu, aucune recette ajoutée).
select throws_ok(
  $$ select public.replace_meal(current_setting('test.dinner_a')::bigint,
       '{"title":"Mauvaise","servings":1,"duration_minutes":10,"steps":[],
         "ingredients":[{"food_id":990201,"quantity":100,"unit":"cup"}]}'::jsonb, 1) $$,
  '23514', null, 'une unité invalide fait échouer l''appel');
select throws_ok(
  $$ select public.replace_meal(current_setting('test.dinner_a')::bigint,
       '{"title":"Vide","servings":1,"duration_minutes":10,"steps":[],"ingredients":[]}'::jsonb, 1) $$,
  '22023', null, 'une recette sans ingrédient fait échouer l''appel');
select is(
  (select status from public.meals where id = current_setting('test.dinner_a')::bigint)
    || '/' || (select count(*)::text from public.recipes),
  'planned/2', 'après les échecs : dîner toujours prévu, toujours 2 recettes (rollback complet)');

-- ---------------------------------------------------------------------------
-- Utilisateur B : ne peut pas remplacer le repas de A
-- ---------------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}', true);

select throws_ok(
  $$ select public.replace_meal(current_setting('test.dinner_a')::bigint,
       '{"title":"Intrus","servings":1,"duration_minutes":10,"steps":[],
         "ingredients":[{"food_id":990201,"quantity":100,"unit":"g"}]}'::jsonb, 1) $$,
  'P0002', null, 'B ne peut pas remplacer le repas de A (introuvable pour lui)');

-- Vérification en tant que postgres (RLS ignorée) : le dîner de A est intact.
reset role;
select is((select status from public.meals where id = current_setting('test.dinner_a')::bigint), 'planned',
  'le dîner de A est toujours prévu après la tentative de B');

-- ---------------------------------------------------------------------------
-- anon : exécution refusée
-- ---------------------------------------------------------------------------
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);

select throws_ok(
  $$ select public.replace_meal(1,
       '{"title":"Anon","servings":1,"duration_minutes":10,"steps":[],
         "ingredients":[{"food_id":990201,"quantity":100,"unit":"g"}]}'::jsonb, 1) $$,
  '42501', null, 'anon ne peut pas exécuter replace_meal');

reset role;

select * from finish();
rollback;
