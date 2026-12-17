-- JAF-30 : tests pgTAP du bilan hebdomadaire (weekly_reviews, profiles.calorie_adjustment_kcal,
-- apply_weekly_review). Lancés en CI par `supabase test db`, dans une transaction annulée à la fin.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select plan(35);

-- ---------------------------------------------------------------------------
-- Structure et droits
-- ---------------------------------------------------------------------------
select has_table('public', 'weekly_reviews', 'la table weekly_reviews existe');
select has_column('public', 'profiles', 'calorie_adjustment_kcal', 'profiles a une colonne calorie_adjustment_kcal');
select col_default_is('public', 'profiles', 'calorie_adjustment_kcal', '0', 'ajustement à 0 par défaut');
select ok((select relrowsecurity from pg_class where oid = 'public.weekly_reviews'::regclass),
  'RLS activée sur weekly_reviews');
select hasnt_column('public', 'weekly_reviews', 'email', 'aucun e-mail dans weekly_reviews');
select ok(has_table_privilege('authenticated', 'public.weekly_reviews', 'select'),
  'authenticated peut lire weekly_reviews (filtré par la RLS)');
select ok(not has_table_privilege('authenticated', 'public.weekly_reviews', 'insert')
  and not has_table_privilege('authenticated', 'public.weekly_reviews', 'update')
  and not has_table_privilege('authenticated', 'public.weekly_reviews', 'delete'),
  'authenticated ne peut ni insérer, ni modifier, ni supprimer un bilan');
select ok(not has_table_privilege('anon', 'public.weekly_reviews', 'select'), 'anon ne peut pas lire weekly_reviews');
select ok(not has_column_privilege('authenticated', 'public.profiles', 'calorie_adjustment_kcal', 'update'),
  'authenticated ne peut pas modifier l''ajustement');
select ok(not has_column_privilege('authenticated', 'public.profiles', 'calorie_adjustment_kcal', 'insert'),
  'authenticated ne peut pas choisir l''ajustement à la création du profil');
select ok(has_column_privilege('authenticated', 'public.profiles', 'food_preferences', 'insert')
  and has_column_privilege('authenticated', 'public.profiles', 'pace', 'insert'),
  'authenticated peut toujours créer son profil avec les colonnes métier');
select ok(
  (select prosecdef from pg_proc
    where oid = 'public.apply_weekly_review(uuid, date, text, numeric, numeric, numeric, text, integer, integer, integer, numeric, text)'::regprocedure),
  'apply_weekly_review est SECURITY DEFINER');
select ok(
  not has_function_privilege('authenticated',
    'public.apply_weekly_review(uuid, date, text, numeric, numeric, numeric, text, integer, integer, integer, numeric, text)', 'execute')
  and not has_function_privilege('anon',
    'public.apply_weekly_review(uuid, date, text, numeric, numeric, numeric, text, integer, integer, integer, numeric, text)', 'execute'),
  'ni authenticated ni anon ne peuvent exécuter apply_weekly_review');
select ok(
  has_function_privilege('service_role',
    'public.apply_weekly_review(uuid, date, text, numeric, numeric, numeric, text, integer, integer, integer, numeric, text)', 'execute'),
  'service_role peut exécuter apply_weekly_review');

-- ---------------------------------------------------------------------------
-- Données de test (en tant que postgres)
-- ---------------------------------------------------------------------------
insert into auth.users (id, aud, role) values
  ('11111111-1111-1111-1111-111111111111', 'authenticated', 'authenticated'),
  ('22222222-2222-2222-2222-222222222222', 'authenticated', 'authenticated');

insert into public.profiles (id, weight_kg, height_cm, age_years, sex, activity, goal, pace) values
  ('11111111-1111-1111-1111-111111111111', 80, 180, 30, 'male', 'moderate', 'loseWeight', 'moderate'),
  ('22222222-2222-2222-2222-222222222222', 60, 165, 30, 'female', 'light', 'gainMass', 'slow');

select throws_ok(
  $$ update public.profiles set calorie_adjustment_kcal = 400 where id = '11111111-1111-1111-1111-111111111111' $$,
  '23514', null, 'ajustement au-delà de +300 refusé');
select throws_ok(
  $$ update public.profiles set calorie_adjustment_kcal = -301 where id = '11111111-1111-1111-1111-111111111111' $$,
  '23514', null, 'ajustement en dessous de −300 refusé');

-- ---------------------------------------------------------------------------
-- apply_weekly_review (en tant que service_role, comme la fonction serveur)
-- ---------------------------------------------------------------------------
set local role service_role;

select lives_ok(
  $$ select public.apply_weekly_review('11111111-1111-1111-1111-111111111111', '2026-12-10', 'loseWeight',
       79.9, 81, -1.1, 'tooFast', 100, 100, 2444, 79.9, 'Tu avances vite : on remonte un peu tes calories.') $$,
  'service_role enregistre un bilan « trop rapide »');
select is(
  (select calorie_adjustment_kcal from public.profiles where id = '11111111-1111-1111-1111-111111111111'),
  100, 'l''ajustement du profil passe à +100');
select is(
  (select weight_kg from public.profiles where id = '11111111-1111-1111-1111-111111111111'),
  79.90::numeric(5,2), 'le poids du profil prend la moyenne des 7 derniers jours');
select throws_ok(
  $$ select public.apply_weekly_review('11111111-1111-1111-1111-111111111111', '2026-12-16', 'loseWeight',
       79.9, 79.9, 0, 'none', 0, 100, 2444, 79.9, 'Encore trop tôt.') $$,
  '55000', null, 'un second bilan moins de 7 jours après est refusé');
select throws_ok(
  $$ select public.apply_weekly_review('11111111-1111-1111-1111-111111111111', '2026-12-17', 'loseWeight',
       79, 79.9, -0.9, 'tooFast', 100, 300, 2644, 79, 'Pas trop grand.') $$,
  '22023', null, 'un ajustement qui ne suit pas le pas de ±100 est refusé');
select throws_ok(
  $$ select public.apply_weekly_review('11111111-1111-1111-1111-111111111111', '2026-12-17', 'loseWeight',
       79, 79.9, -0.9, 'tooFast', 200, 300, 2644, 79, 'Pas trop grand.') $$,
  '22023', null, 'un pas de 200 kcal est refusé');
select throws_ok(
  $$ select public.apply_weekly_review('11111111-1111-1111-1111-111111111111', '2026-12-17', 'gainMass',
       79, 79.9, -0.9, 'none', 0, 100, 2644, 79, 'Objectif changé.') $$,
  '40001', null, 'un bilan calculé pour un autre objectif est refusé');
select lives_ok(
  $$ select public.apply_weekly_review('11111111-1111-1111-1111-111111111111', '2026-12-17', 'loseWeight',
       79.5, 79.9, -0.4, 'none', 0, 100, 2440, 79.5, 'Dans le rythme, bravo !') $$,
  'un bilan 7 jours après le précédent est accepté');
select is(
  (select count(*)::int from public.weekly_reviews where user_id = '11111111-1111-1111-1111-111111111111'),
  2, 'A a 2 bilans enregistrés');

reset role;

-- ---------------------------------------------------------------------------
-- RLS : chacun ne lit que ses bilans, aucune écriture directe
-- ---------------------------------------------------------------------------
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);

select is((select count(*)::int from public.weekly_reviews), 2, 'A voit ses 2 bilans');
select throws_ok(
  $$ insert into public.weekly_reviews (user_id, reviewed_on, goal, trend_kg, previous_trend_kg, change_kg,
       decision, delta_kcal, adjustment_after_kcal, calories_kcal, message)
     values ('11111111-1111-1111-1111-111111111111', '2026-12-31', 'loseWeight', 79, 79, 0, 'none', 0, 0, 2400, 'x') $$,
  '42501', null, 'A ne peut pas insérer un bilan lui-même');
select throws_ok(
  $$ update public.weekly_reviews set delta_kcal = -100 $$,
  '42501', null, 'A ne peut pas modifier un bilan');
select throws_ok(
  $$ update public.profiles set calorie_adjustment_kcal = -300 where id = '11111111-1111-1111-1111-111111111111' $$,
  '42501', null, 'A ne peut pas modifier son ajustement');
select throws_ok(
  $$ select public.apply_weekly_review('11111111-1111-1111-1111-111111111111', '2026-12-31', 'loseWeight',
       79, 79.5, -0.5, 'tooFast', 100, 200, 2540, 79, 'Triche.') $$,
  '42501', null, 'A ne peut pas exécuter apply_weekly_review');

-- Objectif ou allure inchangés : l'ajustement reste.
update public.profiles set pace = 'moderate', weight_kg = 79.4 where id = '11111111-1111-1111-1111-111111111111';
select is(
  (select calorie_adjustment_kcal from public.profiles where id = '11111111-1111-1111-1111-111111111111'),
  100, 'ajustement gardé quand ni l''objectif ni l''allure ne changent');
-- Allure modifiée : remise à 0.
update public.profiles set pace = 'fast' where id = '11111111-1111-1111-1111-111111111111';
select is(
  (select calorie_adjustment_kcal from public.profiles where id = '11111111-1111-1111-1111-111111111111'),
  0, 'ajustement remis à 0 quand l''allure change');

select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}', true);
select is((select count(*)::int from public.weekly_reviews), 0, 'B ne voit aucun bilan de A');

reset role;

-- Objectif modifié : remise à 0 (en tant que postgres, pour préparer l'ajustement de B).
update public.profiles set calorie_adjustment_kcal = 200 where id = '22222222-2222-2222-2222-222222222222';
update public.profiles set goal = 'loseWeight' where id = '22222222-2222-2222-2222-222222222222';
select is(
  (select calorie_adjustment_kcal from public.profiles where id = '22222222-2222-2222-2222-222222222222'),
  0, 'ajustement remis à 0 quand l''objectif change');

-- Suppression du compte : les bilans partent avec lui.
delete from auth.users where id = '11111111-1111-1111-1111-111111111111';
select is(
  (select count(*)::int from public.weekly_reviews where user_id = '11111111-1111-1111-1111-111111111111'),
  0, 'les bilans sont supprimés avec le compte');

select * from finish();
rollback;
