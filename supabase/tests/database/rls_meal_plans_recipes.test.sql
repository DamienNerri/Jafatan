-- JAF-10 : tests pgTAP du schéma et de la RLS des recettes, plans de repas, repas, journal et favoris.
-- Lancés en CI par `supabase test db`. Tout est fait dans une transaction annulée à la fin.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select plan(77);

-- ---------------------------------------------------------------------------
-- Structure
-- ---------------------------------------------------------------------------
select has_table('public', 'recipes', 'la table recipes existe');
select has_table('public', 'recipe_ingredients', 'la table recipe_ingredients existe');
select has_table('public', 'meal_plans', 'la table meal_plans existe');
select has_table('public', 'meals', 'la table meals existe');
select has_table('public', 'meal_logs', 'la table meal_logs existe');
select has_table('public', 'favorite_recipes', 'la table favorite_recipes existe');

select ok((select relrowsecurity from pg_class where oid = 'public.recipes'::regclass), 'RLS activée sur recipes');
select ok((select relrowsecurity from pg_class where oid = 'public.recipe_ingredients'::regclass), 'RLS activée sur recipe_ingredients');
select ok((select relrowsecurity from pg_class where oid = 'public.meal_plans'::regclass), 'RLS activée sur meal_plans');
select ok((select relrowsecurity from pg_class where oid = 'public.meals'::regclass), 'RLS activée sur meals');
select ok((select relrowsecurity from pg_class where oid = 'public.meal_logs'::regclass), 'RLS activée sur meal_logs');
select ok((select relrowsecurity from pg_class where oid = 'public.favorite_recipes'::regclass), 'RLS activée sur favorite_recipes');

select is(
  (select count(*)::int from information_schema.columns
   where table_schema = 'public'
     and table_name in ('recipes', 'recipe_ingredients', 'meal_plans', 'meals', 'meal_logs', 'favorite_recipes')
     and (column_name in ('name', 'first_name', 'last_name', 'full_name', 'username')
          or column_name like '%email%')),
  0, 'aucune colonne nom ou e-mail dans les nouvelles tables');

-- ---------------------------------------------------------------------------
-- Données de test (en tant que postgres, la RLS ne s'applique pas)
-- ---------------------------------------------------------------------------
insert into auth.users (id, aud, role) values
  ('11111111-1111-1111-1111-111111111111', 'authenticated', 'authenticated'),
  ('22222222-2222-2222-2222-222222222222', 'authenticated', 'authenticated');

insert into public.foods (id, name, aisle, kcal_per_100g, protein_g_per_100g, carbs_g_per_100g, fat_g_per_100g) values
  (990001, 'Aliment de test 1', 'grocery', 350, 12, 70, 2),
  (990002, 'Aliment de test 2', 'dairyEggs', 140, 12, 1, 10);

insert into public.recipes (id, author_id, title, servings, duration_minutes, steps)
overriding system value values
  (9001, '11111111-1111-1111-1111-111111111111', 'Recette de A', 2, 20,
   '[{"text": "Cuire", "timer_seconds": 600}, {"text": "Servir"}]'),
  (9002, '22222222-2222-2222-2222-222222222222', 'Recette de B', 1, 10, '[]');

insert into public.recipe_ingredients (recipe_id, food_id, quantity, unit) values
  (9001, 990001, 150, 'g'),
  (9001, 990002, 2, 'piece'),
  (9002, 990001, 80, 'g');

insert into public.meal_plans (id, user_id, start_date, days)
overriding system value values
  (8001, '11111111-1111-1111-1111-111111111111', '2026-12-14', 7),
  (8002, '22222222-2222-2222-2222-222222222222', '2026-12-14', 3);

insert into public.meals (id, plan_id, date, meal_type, recipe_id, servings)
overriding system value values
  (7001, 8001, '2026-12-14', 'lunch', 9001, 1),
  (7002, 8002, '2026-12-14', 'dinner', 9002, 1);

insert into public.meal_logs (user_id, meal_id, recipe_id, servings, kcal, protein_g, carbs_g, fat_g) values
  ('11111111-1111-1111-1111-111111111111', 7001, 9001, 1, 520, 30, 60, 15),
  ('22222222-2222-2222-2222-222222222222', 7002, 9002, 1, 280, 10, 56, 2);

insert into public.favorite_recipes (user_id, recipe_id) values
  ('11111111-1111-1111-1111-111111111111', 9001),
  ('22222222-2222-2222-2222-222222222222', 9002);

-- ---------------------------------------------------------------------------
-- Contraintes
-- ---------------------------------------------------------------------------
select throws_ok(
  $$ insert into public.recipe_ingredients (recipe_id, food_id, quantity, unit) values (9001, 990001, 100, 'cup') $$,
  '23514', null, 'une unité inconnue est refusée');
select throws_ok(
  $$ insert into public.recipe_ingredients (recipe_id, food_id, quantity, unit) values (9001, 990001, 0, 'g') $$,
  '23514', null, 'une quantité nulle est refusée');
select throws_ok(
  $$ insert into public.recipe_ingredients (recipe_id, food_id, quantity, unit) values (9001, 990001, -5, 'g') $$,
  '23514', null, 'une quantité négative est refusée');
select throws_ok(
  $$ insert into public.recipe_ingredients (recipe_id, food_id, quantity, unit) values (9001, 123456789, 100, 'g') $$,
  '23503', null, 'un aliment inexistant est refusé');
select throws_ok(
  $$ insert into public.recipes (author_id, title, servings, duration_minutes, steps)
     values ('11111111-1111-1111-1111-111111111111', 'Étapes en objet', 1, 5, '{"text": "x"}') $$,
  '23514', null, 'des étapes qui ne sont pas un tableau sont refusées');
select throws_ok(
  $$ insert into public.recipes (author_id, title, servings, duration_minutes)
     values ('11111111-1111-1111-1111-111111111111', '   ', 1, 5) $$,
  '23514', null, 'un titre vide est refusé');
select throws_ok(
  $$ insert into public.recipes (author_id, title, servings, duration_minutes)
     values ('11111111-1111-1111-1111-111111111111', 'Sans portion', 0, 5) $$,
  '23514', null, 'zéro portion est refusé');
select throws_ok(
  $$ insert into public.meal_plans (user_id, start_date, days) values ('11111111-1111-1111-1111-111111111111', '2026-12-14', 0) $$,
  '23514', null, 'un plan de 0 jour est refusé');
select throws_ok(
  $$ insert into public.meal_plans (user_id, start_date, days) values ('11111111-1111-1111-1111-111111111111', '2026-12-14', 15) $$,
  '23514', null, 'un plan de plus de 14 jours est refusé');
select throws_ok(
  $$ insert into public.meals (plan_id, date, meal_type, recipe_id, servings) values (8001, '2026-12-15', 'brunch', 9001, 1) $$,
  '23514', null, 'un type de repas inconnu est refusé');
select throws_ok(
  $$ insert into public.meals (plan_id, date, meal_type, recipe_id, servings, status) values (8001, '2026-12-15', 'lunch', 9001, 1, 'cancelled') $$,
  '23514', null, 'un statut de repas inconnu est refusé');
select throws_ok(
  $$ insert into public.meals (plan_id, date, meal_type, recipe_id, servings) values (8001, '2026-12-15', 'lunch', 9001, 0) $$,
  '23514', null, 'un repas à 0 portion est refusé');
select throws_ok(
  $$ insert into public.meal_logs (user_id, kcal, protein_g, carbs_g, fat_g) values ('11111111-1111-1111-1111-111111111111', 100, 1, 1, 1) $$,
  '23514', null, 'une entrée du journal sans recette ni aliment est refusée');
select throws_ok(
  $$ insert into public.meal_logs (user_id, food_id, quantity, unit, kcal, protein_g, carbs_g, fat_g)
     values ('11111111-1111-1111-1111-111111111111', 990001, 100, 'g', -1, 1, 1, 1) $$,
  '23514', null, 'des calories négatives sont refusées');
select throws_ok(
  $$ insert into public.meal_logs (user_id, food_id, quantity, kcal, protein_g, carbs_g, fat_g)
     values ('11111111-1111-1111-1111-111111111111', 990001, 100, 350, 12, 70, 2) $$,
  '23514', null, 'une quantité sans unité est refusée');
select is(
  (select status from public.meals where id = 7001), 'planned', 'un repas est « prévu » par défaut');

-- Une recette utilisée par un repas ou par le journal ne peut pas être supprimée
-- (contrôle normalement fait en fin de transaction, forcé ici en immédiat).
set constraints public.meals_recipe_id_fkey, public.meal_logs_recipe_id_fkey immediate;
select throws_matching(
  $$ delete from public.recipes where id = 9002 $$,
  'meals_recipe_id_fkey', 'une recette planifiée ne peut pas être supprimée');
select throws_matching(
  $$ with m as (delete from public.meals where id = 7002) delete from public.recipes where id = 9002 $$,
  'meal_logs_recipe_id_fkey', 'une recette présente dans le journal ne peut pas être supprimée');
set constraints public.meals_recipe_id_fkey, public.meal_logs_recipe_id_fkey deferred;

-- ---------------------------------------------------------------------------
-- Utilisateur B connecté : ne voit et ne touche rien de A
-- ---------------------------------------------------------------------------
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}', true);

select results_eq('select id from public.recipes', $$ values (9002::bigint) $$, 'B ne voit que sa recette');
select is((select count(*)::int from public.recipe_ingredients), 1, 'B ne voit que les ingrédients de sa recette');
select results_eq('select id from public.meal_plans', $$ values (8002::bigint) $$, 'B ne voit que son plan');
select results_eq('select id from public.meals', $$ values (7002::bigint) $$, 'B ne voit que son repas');
select is((select count(*)::int from public.meal_logs), 1, 'B ne voit que son entrée du journal');
select is(
  (select count(*)::int from public.favorite_recipes where user_id = '11111111-1111-1111-1111-111111111111'),
  0, 'B ne voit aucun favori de A');

-- Écritures sur les lignes de A : aucune ligne touchée (la RLS les rend invisibles).
select is_empty($$ update public.recipes set title = 'Piratée' where id = 9001 returning id $$, 'B ne peut pas modifier la recette de A');
select is_empty($$ delete from public.recipes where id = 9001 returning id $$, 'B ne peut pas supprimer la recette de A');
select is_empty($$ update public.recipe_ingredients set quantity = 999 where recipe_id = 9001 returning id $$, 'B ne peut pas modifier les ingrédients de A');
select is_empty($$ delete from public.recipe_ingredients where recipe_id = 9001 returning id $$, 'B ne peut pas supprimer les ingrédients de A');
select is_empty($$ update public.meal_plans set days = 14 where id = 8001 returning id $$, 'B ne peut pas modifier le plan de A');
select is_empty($$ delete from public.meal_plans where id = 8001 returning id $$, 'B ne peut pas supprimer le plan de A');
select is_empty($$ update public.meals set status = 'eaten' where id = 7001 returning id $$, 'B ne peut pas modifier le repas de A');
select is_empty($$ delete from public.meals where id = 7001 returning id $$, 'B ne peut pas supprimer le repas de A');
select is_empty(
  $$ update public.meal_logs set kcal = 0 where user_id = '11111111-1111-1111-1111-111111111111' returning id $$,
  'B ne peut pas modifier le journal de A');
select is_empty(
  $$ delete from public.meal_logs where user_id = '11111111-1111-1111-1111-111111111111' returning id $$,
  'B ne peut pas supprimer le journal de A');
select is_empty(
  $$ delete from public.favorite_recipes where user_id = '11111111-1111-1111-1111-111111111111' returning recipe_id $$,
  'B ne peut pas supprimer les favoris de A');

-- Insertions rattachées aux données de A : refusées.
select throws_ok(
  $$ insert into public.recipe_ingredients (recipe_id, food_id, quantity, unit) values (9001, 990002, 50, 'g') $$,
  '42501', null, 'B ne peut pas ajouter un ingrédient à la recette de A');
select throws_ok(
  $$ insert into public.meals (plan_id, date, meal_type, recipe_id, servings) values (8001, '2026-12-15', 'lunch', 9002, 1) $$,
  '42501', null, 'B ne peut pas ajouter un repas au plan de A');
select throws_ok(
  $$ insert into public.meals (plan_id, date, meal_type, recipe_id, servings) values (8002, '2026-12-15', 'lunch', 9001, 1) $$,
  '42501', null, 'B ne peut pas planifier la recette de A');
select throws_ok(
  $$ insert into public.recipes (author_id, title, servings, duration_minutes) values ('11111111-1111-1111-1111-111111111111', 'Au nom de A', 1, 5) $$,
  '42501', null, 'B ne peut pas créer une recette au nom de A');
select throws_ok(
  $$ insert into public.meal_plans (user_id, start_date, days) values ('11111111-1111-1111-1111-111111111111', '2026-12-21', 7) $$,
  '42501', null, 'B ne peut pas créer un plan au nom de A');
select throws_ok(
  $$ insert into public.meal_logs (user_id, food_id, quantity, unit, kcal, protein_g, carbs_g, fat_g)
     values ('11111111-1111-1111-1111-111111111111', 990001, 100, 'g', 350, 12, 70, 2) $$,
  '42501', null, 'B ne peut pas écrire dans le journal de A');
select throws_ok(
  $$ insert into public.meal_logs (meal_id, recipe_id, servings, kcal, protein_g, carbs_g, fat_g) values (7001, 9002, 1, 280, 10, 56, 2) $$,
  '42501', null, 'B ne peut pas rattacher son journal au repas de A');
select throws_ok(
  $$ insert into public.favorite_recipes (user_id, recipe_id) values ('11111111-1111-1111-1111-111111111111', 9002) $$,
  '42501', null, 'B ne peut pas ajouter un favori au nom de A');
select throws_ok(
  $$ insert into public.favorite_recipes (recipe_id) values (9001) $$,
  '42501', null, 'B ne peut pas mettre en favori la recette de A');
select throws_ok(
  $$ update public.meals set recipe_id = 9001 where id = 7002 $$,
  '42501', null, 'B ne peut pas remplacer son repas par la recette de A');

-- Écritures sur ses propres données : autorisées.
select lives_ok(
  $$ insert into public.meal_logs (food_id, quantity, unit, kcal, protein_g, carbs_g, fat_g) values (990002, 125, 'g', 175, 15, 1.25, 12.5) $$,
  'B peut ajouter un aliment à son journal (user_id par défaut = auth.uid())');
select lives_ok(
  $$ update public.meals set status = 'eaten' where id = 7002 $$,
  'B peut marquer son repas comme mangé');

-- ---------------------------------------------------------------------------
-- Utilisateur A connecté : ses données sont intactes
-- ---------------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);

select is((select title from public.recipes where id = 9001), 'Recette de A', 'la recette de A n''a pas été modifiée par B');
select is((select count(*)::int from public.recipe_ingredients), 2, 'les ingrédients de A sont intacts');
select is((select quantity from public.recipe_ingredients where unit = 'g'), 150.00::numeric(8,2), 'les quantités de A sont intactes');
select is((select days from public.meal_plans where id = 8001), 7::smallint, 'le plan de A est intact');
select is((select status from public.meals where id = 7001), 'planned', 'le repas de A est intact');
select is((select kcal from public.meal_logs), 520.0::numeric(7,1), 'le journal de A est intact');
select is((select count(*)::int from public.favorite_recipes), 1, 'le favori de A est intact');

-- ---------------------------------------------------------------------------
-- Visiteur non connecté (anon) : aucun accès
-- ---------------------------------------------------------------------------
reset role;
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);

select throws_ok('select * from public.recipes', '42501', null, 'anon ne peut pas lire recipes');
select throws_ok('select * from public.recipe_ingredients', '42501', null, 'anon ne peut pas lire recipe_ingredients');
select throws_ok('select * from public.meal_plans', '42501', null, 'anon ne peut pas lire meal_plans');
select throws_ok('select * from public.meals', '42501', null, 'anon ne peut pas lire meals');
select throws_ok('select * from public.meal_logs', '42501', null, 'anon ne peut pas lire meal_logs');
select throws_ok('select * from public.favorite_recipes', '42501', null, 'anon ne peut pas lire favorite_recipes');

-- ---------------------------------------------------------------------------
-- Suppression du compte : cascade sur les données
-- ---------------------------------------------------------------------------
reset role;
-- Précondition : A a planifié et noté une de ses propres recettes (plan 8001, repas 7001,
-- journal → recette 9001). C'est le cas qui sollicite les FK différées vers recipes.
select ok(
  exists(
    select 1
    from public.meal_logs l
    join public.meals m on m.id = l.meal_id
    join public.meal_plans p on p.id = m.plan_id
    join public.recipes r on r.id = l.recipe_id
    where l.user_id = '11111111-1111-1111-1111-111111111111'
      and p.user_id = '11111111-1111-1111-1111-111111111111'
      and r.author_id = '11111111-1111-1111-1111-111111111111'
      and m.recipe_id = r.id),
  'A a planifié et noté une de ses propres recettes');
delete from auth.users where id = '11111111-1111-1111-1111-111111111111';
-- meals.recipe_id et meal_logs.recipe_id sont « deferrable initially deferred » : leur contrôle
-- n'a lieu qu'au commit, jamais atteint ici puisque le test finit par rollback. On le force tout
-- de suite pour que la CI détecte une migration qui casserait la suppression du compte.
-- lives_ok rapporte une éventuelle violation comme un test en échec sans avorter le fichier.
select lives_ok(
  $$ set constraints all immediate $$,
  'les contraintes différées sont respectées après la suppression du compte');
select is(
  (select count(*)::int from public.recipes where author_id = '11111111-1111-1111-1111-111111111111')
  + (select count(*)::int from public.recipe_ingredients where recipe_id = 9001)
  + (select count(*)::int from public.meal_plans where user_id = '11111111-1111-1111-1111-111111111111')
  + (select count(*)::int from public.meals where plan_id = 8001)
  + (select count(*)::int from public.meal_logs where user_id = '11111111-1111-1111-1111-111111111111')
  + (select count(*)::int from public.favorite_recipes where user_id = '11111111-1111-1111-1111-111111111111'),
  0, 'supprimer le compte de A supprime ses recettes, ingrédients, plans, repas, journal et favoris');
select is((select count(*)::int from public.meal_logs where user_id = '22222222-2222-2222-2222-222222222222'), 2, 'le journal de B est conservé');

select * from finish();
rollback;
