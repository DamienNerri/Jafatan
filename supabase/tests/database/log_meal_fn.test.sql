-- JAF-23 : tests pgTAP de public.log_meal (repas noté + ajustement des repas restants du jour,
-- en une transaction). Lancés en CI par `supabase test db`. Tout est fait dans une transaction
-- annulée à la fin.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select plan(27);

-- ---------------------------------------------------------------------------
-- Structure et droits
-- ---------------------------------------------------------------------------
select has_function('public', 'log_meal', array['bigint', 'text', 'jsonb', 'jsonb'],
  'la fonction log_meal existe');
select ok(
  (select not prosecdef from pg_proc where oid = 'public.log_meal(bigint, text, jsonb, jsonb)'::regprocedure),
  'log_meal est SECURITY INVOKER (la RLS de l''appelant s''applique)');
select ok(
  not has_function_privilege('anon', 'public.log_meal(bigint, text, jsonb, jsonb)', 'execute'),
  'anon ne peut pas exécuter log_meal');
select ok(
  has_function_privilege('authenticated', 'public.log_meal(bigint, text, jsonb, jsonb)', 'execute'),
  'authenticated peut exécuter log_meal');
select has_column('public', 'meals', 'planned_servings', 'la colonne meals.planned_servings existe');

-- ---------------------------------------------------------------------------
-- Données de test (en tant que postgres, la RLS ne s'applique pas)
-- ---------------------------------------------------------------------------
insert into auth.users (id, aud, role) values
  ('11111111-1111-1111-1111-111111111111', 'authenticated', 'authenticated'),
  ('22222222-2222-2222-2222-222222222222', 'authenticated', 'authenticated');

insert into public.foods (id, name, aisle, kcal_per_100g, protein_g_per_100g, carbs_g_per_100g, fat_g_per_100g) values
  (990401, 'Aliment de test pâtes', 'grocery', 336, 11.5, 65.8, 1.8);

-- ---------------------------------------------------------------------------
-- Utilisateur A : un plan de 2 jours (3 repas le lundi, 1 le mardi)
-- ---------------------------------------------------------------------------
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);

select set_config('test.plan_a', public.create_meal_plan(
  '2026-12-21', 2,
  '[{"key":"r1","title":"Pâtes nature","servings":1,"duration_minutes":15,"steps":[{"text":"Cuis."}],
     "ingredients":[{"food_id":990401,"quantity":150,"unit":"g"}]}]'::jsonb,
  '[{"date":"2026-12-21","meal_type":"breakfast","recipe_key":"r1","servings":1},
    {"date":"2026-12-21","meal_type":"lunch","recipe_key":"r1","servings":1},
    {"date":"2026-12-21","meal_type":"dinner","recipe_key":"r1","servings":1},
    {"date":"2026-12-22","meal_type":"lunch","recipe_key":"r1","servings":1}]'::jsonb
)::text, true);
select set_config('test.breakfast',
  (select id::text from public.meals
    where plan_id = current_setting('test.plan_a')::bigint and date = '2026-12-21' and meal_type = 'breakfast'), true);
select set_config('test.lunch',
  (select id::text from public.meals
    where plan_id = current_setting('test.plan_a')::bigint and date = '2026-12-21' and meal_type = 'lunch'), true);
select set_config('test.dinner',
  (select id::text from public.meals
    where plan_id = current_setting('test.plan_a')::bigint and date = '2026-12-21' and meal_type = 'dinner'), true);
select set_config('test.tuesday',
  (select id::text from public.meals
    where plan_id = current_setting('test.plan_a')::bigint and date = '2026-12-22'), true);

-- Entrée « autre chose » : 150 g de pâtes → 504 kcal (calculées par l'app).
select set_config('test.entry',
  '{"food_id":990401,"quantity":150,"unit":"g","kcal":504,"protein_g":17.25,"carbs_g":98.7,"fat_g":2.7}', true);

-- ---------------------------------------------------------------------------
-- Refus : rien n'est modifié
-- ---------------------------------------------------------------------------
select throws_ok(
  format($$ select public.log_meal(%s, 'other', %L::jsonb, %L::jsonb) $$,
    current_setting('test.breakfast'), current_setting('test.entry'),
    format('[{"meal_id":%s,"servings":0.75}]', current_setting('test.tuesday'))),
  '22023', null, 'ajuster un repas d''un autre jour est refusé');
select throws_ok(
  format($$ select public.log_meal(%s, 'other', %L::jsonb, %L::jsonb) $$,
    current_setting('test.breakfast'), current_setting('test.entry'),
    format('[{"meal_id":%s,"servings":0.5}]', current_setting('test.lunch'))),
  '22023', null, 'baisser un repas de plus de 30 % est refusé');
select throws_ok(
  format($$ select public.log_meal(%s, 'skipped', null, %L::jsonb) $$,
    current_setting('test.breakfast'),
    format('[{"meal_id":%s,"servings":1.5}]', current_setting('test.lunch'))),
  '22023', null, 'monter un repas de plus de 30 % est refusé');
select throws_ok(
  format($$ select public.log_meal(%s, 'eaten', %L::jsonb, '[]'::jsonb) $$,
    current_setting('test.breakfast'), current_setting('test.entry')),
  '22023', null, 'une issue inconnue est refusée');
select throws_ok(
  format($$ select public.log_meal(%s, 'other', null, '[]'::jsonb) $$, current_setting('test.breakfast')),
  '22023', null, '« autre chose » sans entrée du journal est refusé');
select throws_ok(
  format($$ select public.log_meal(%s, 'other', '{"quantity":150,"unit":"g","kcal":504,"protein_g":1,"carbs_g":1,"fat_g":1}'::jsonb, '[]'::jsonb) $$,
    current_setting('test.breakfast')),
  '23514', null, 'une entrée sans aliment ni recette est refusée');
select is(
  (select string_agg(status || ':' || servings::text || ':' || coalesce(planned_servings::text, '-'), ',' order by id)
     from public.meals where plan_id = current_setting('test.plan_a')::bigint)
    || '/' || (select count(*)::text from public.meal_logs),
  'planned:1.00:-,planned:1.00:-,planned:1.00:-,planned:1.00:-/0',
  'après les refus : repas inchangés, journal vide (atomicité)');

-- ---------------------------------------------------------------------------
-- Petit-déjeuner « autre chose » : déjeuner et dîner allégés
-- ---------------------------------------------------------------------------
select lives_ok(
  format($$ select set_config('test.log_id', public.log_meal(%s, 'other', %L::jsonb, %L::jsonb)::text, true) $$,
    current_setting('test.breakfast'), current_setting('test.entry'),
    format('[{"meal_id":%s,"servings":0.75},{"meal_id":%s,"servings":0.75}]',
      current_setting('test.lunch'), current_setting('test.dinner'))),
  'A note son petit-déjeuner et ajuste ses repas restants');
select is((select status from public.meals where id = current_setting('test.breakfast')::bigint), 'eaten',
  'le petit-déjeuner passe au statut « mangé »');
select is(
  (select row(meal_id, food_id, recipe_id, quantity, unit, kcal, user_id)::text from public.meal_logs
    where id = current_setting('test.log_id')::bigint),
  row(current_setting('test.breakfast')::bigint, 990401, null::bigint, 150::numeric(8,2), 'g'::text,
      504::numeric(7,1), '11111111-1111-1111-1111-111111111111'::uuid)::text,
  'l''entrée du journal est liée au repas et à son propriétaire');
select is(
  (select servings::text || '/' || planned_servings::text from public.meals where id = current_setting('test.lunch')::bigint),
  '0.75/1.00', 'le déjeuner passe à 0,75 portion, ses portions d''origine sont gardées');

-- ---------------------------------------------------------------------------
-- Déjeuner sauté : le dîner remonte, borné par ses portions d'ORIGINE (pas les portions ajustées)
-- ---------------------------------------------------------------------------
select lives_ok(
  format($$ select public.log_meal(%s, 'skipped', null, %L::jsonb) $$,
    current_setting('test.lunch'),
    format('[{"meal_id":%s,"servings":1.25}]', current_setting('test.dinner'))),
  'A note son déjeuner comme sauté');
select is(
  (select status from public.meals where id = current_setting('test.lunch')::bigint)
    || '/' || (select count(*)::text from public.meal_logs where meal_id = current_setting('test.lunch')::bigint),
  'skipped/0', 'le déjeuner est « sauté », sans entrée du journal');
select is(
  (select servings::text || '/' || planned_servings::text from public.meals where id = current_setting('test.dinner')::bigint),
  '1.25/1.00', 'le dîner passe à 1,25 portion (+25 % des portions d''origine)');
select is((select servings from public.meals where id = current_setting('test.tuesday')::bigint), 1.00::numeric(4,2),
  'le repas du lendemain n''est pas touché');

select throws_ok(
  format($$ select public.log_meal(%s, 'skipped', null, '[]'::jsonb) $$, current_setting('test.breakfast')),
  '55000', null, 'un repas déjà noté ne peut pas l''être une seconde fois');

-- « Mangé comme prévu » : entrée avec la recette prévue.
select lives_ok(
  format($$ select public.log_meal(%s, 'as_planned', %L::jsonb, '[]'::jsonb) $$,
    current_setting('test.tuesday'),
    format('{"recipe_id":%s,"servings":1,"kcal":504,"protein_g":17.25,"carbs_g":98.7,"fat_g":2.7}',
      (select recipe_id from public.meals where id = current_setting('test.tuesday')::bigint))),
  'A note son repas du mardi « comme prévu »');
select is(
  (select m.status || '/' || (l.recipe_id = m.recipe_id)::text from public.meals m
     join public.meal_logs l on l.meal_id = m.id
    where m.id = current_setting('test.tuesday')::bigint),
  'eaten/true', 'repas « mangé », entrée avec la recette prévue');

-- ---------------------------------------------------------------------------
-- Utilisateur B : ne peut ni noter ni ajuster les repas de A
-- ---------------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}', true);

select throws_ok(
  format($$ select public.log_meal(%s, 'skipped', null, '[]'::jsonb) $$, current_setting('test.dinner')),
  'P0002', null, 'B ne peut pas noter le repas de A (introuvable pour lui)');

select set_config('test.plan_b', public.create_meal_plan(
  '2026-12-21', 1,
  '[{"key":"r1","title":"Pâtes de B","servings":1,"duration_minutes":15,"steps":[{"text":"Cuis."}],
     "ingredients":[{"food_id":990401,"quantity":100,"unit":"g"}]}]'::jsonb,
  '[{"date":"2026-12-21","meal_type":"lunch","recipe_key":"r1","servings":1}]'::jsonb
)::text, true);
select throws_ok(
  format($$ select public.log_meal(%s, 'skipped', null, %L::jsonb) $$,
    (select id from public.meals where plan_id = current_setting('test.plan_b')::bigint),
    format('[{"meal_id":%s,"servings":0.75}]', current_setting('test.dinner'))),
  'P0002', null, 'B ne peut pas ajuster un repas de A');

-- Vérification en tant que postgres (RLS ignorée) : le dîner de A est intact, le repas de B aussi.
reset role;
select is(
  (select status || '/' || servings::text from public.meals where id = current_setting('test.dinner')::bigint)
    || '/' || (select status from public.meals where plan_id = current_setting('test.plan_b')::bigint),
  'planned/1.25/planned', 'après les tentatives de B : dîner de A intact, repas de B toujours prévu');

-- ---------------------------------------------------------------------------
-- anon : exécution refusée
-- ---------------------------------------------------------------------------
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);

select throws_ok(
  $$ select public.log_meal(1, 'skipped', null, '[]'::jsonb) $$,
  '42501', null, 'anon ne peut pas exécuter log_meal');

reset role;

select * from finish();
rollback;
