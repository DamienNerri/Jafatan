-- JAF-28 : tests pgTAP de public.create_workout_plan (enregistrement d'un programme en une transaction).
-- Lancés en CI par `supabase test db`. Tout est fait dans une transaction annulée à la fin.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select plan(22);

-- ---------------------------------------------------------------------------
-- Structure et droits
-- ---------------------------------------------------------------------------
select has_function('public', 'create_workout_plan', array['date', 'jsonb'],
  'la fonction create_workout_plan existe');
select ok(
  (select not prosecdef from pg_proc where oid = 'public.create_workout_plan(date, jsonb)'::regprocedure),
  'create_workout_plan est SECURITY INVOKER (la RLS de l''appelant s''applique)');
select ok(
  not has_function_privilege('anon', 'public.create_workout_plan(date, jsonb)', 'execute'),
  'anon ne peut pas exécuter create_workout_plan');
select ok(
  has_function_privilege('authenticated', 'public.create_workout_plan(date, jsonb)', 'execute'),
  'authenticated peut exécuter create_workout_plan');

-- ---------------------------------------------------------------------------
-- Données de test (en tant que postgres, la RLS ne s'applique pas)
-- ---------------------------------------------------------------------------
insert into auth.users (id, aud, role) values
  ('11111111-1111-1111-1111-111111111111', 'authenticated', 'authenticated'),
  ('22222222-2222-2222-2222-222222222222', 'authenticated', 'authenticated');

-- ---------------------------------------------------------------------------
-- Utilisateur A : enregistrement complet
-- ---------------------------------------------------------------------------
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);

select lives_ok(
  $$ select set_config('test.plan_a', public.create_workout_plan(
       '2026-12-21',
       '[{"date":"2026-12-21","kind":"strength","duration_minutes":45,
          "exercises":[{"name":"Montées de genoux 5 min","sets":1,"reps":1,"rest_seconds":0},
                       {"name":"Squats goblet","sets":3,"reps":10,"rest_seconds":60,"load_kg":12.5},
                       {"name":"Pompes","sets":3,"reps":8,"rest_seconds":60}]},
         {"date":"2026-12-22","kind":"fixed_activity","duration_minutes":60,
          "fixed_activity_name":" Piscine ","exercises":[]},
         {"date":"2026-12-24","kind":"cardio","duration_minutes":30,
          "exercises":[{"name":"Vélo d''appartement 25 min","sets":1,"reps":1,"rest_seconds":0}]}]'::jsonb
     )::text, true) $$,
  'A enregistre un programme complet');

select is((select count(*)::int from public.workout_plans), 1, 'A voit 1 programme');
select is(
  (select week_start from public.workout_plans where id = current_setting('test.plan_a')::bigint),
  '2026-12-21'::date, 'le programme couvre la semaine du lundi 21/12');
select is(
  (select count(*)::int from public.workouts where plan_id = current_setting('test.plan_a')::bigint),
  3, 'le programme a 3 séances');
select is(
  (select count(*)::int from public.workout_exercises), 4, 'A voit 4 exercices');
select is(
  (select fixed_activity_name from public.workouts
   where plan_id = current_setting('test.plan_a')::bigint and kind = 'fixed_activity'),
  'Piscine', 'activité fixe enregistrée avec son nom (espaces retirés), sans exercice');
select is(
  (select array_agg(e.exercise_name order by e.position) from public.workout_exercises e
   join public.workouts w on w.id = e.workout_id
   where w.plan_id = current_setting('test.plan_a')::bigint and w.scheduled_on = '2026-12-21'),
  array['Montées de genoux 5 min', 'Squats goblet', 'Pompes'], 'exercices dans l''ordre (position 1, 2, 3)');
select is(
  (select planned_load_kg from public.workout_exercises where exercise_name = 'Squats goblet'),
  12.5::numeric, 'charge indicative enregistrée');

-- ---------------------------------------------------------------------------
-- Refus et rollback complet si une ligne est invalide
-- ---------------------------------------------------------------------------
select throws_ok(
  $$ select public.create_workout_plan('2026-12-21',
       '[{"date":"2026-12-21","kind":"strength","duration_minutes":45,
          "exercises":[{"name":"Squats","sets":3,"reps":10,"rest_seconds":60}]}]'::jsonb) $$,
  '23505', null, 'un second programme pour la même semaine est refusé');
select throws_ok(
  $$ select public.create_workout_plan('2026-12-28',
       '[{"date":"2026-12-28","kind":"strength","duration_minutes":45,
          "exercises":[{"name":"Squats","sets":3,"reps":10,"rest_seconds":60}]},
         {"date":"2026-12-29","kind":"strength","duration_minutes":45,
          "exercises":[{"name":"Squats","sets":21,"reps":10,"rest_seconds":60}]}]'::jsonb) $$,
  '23514', null, '21 séries : la contrainte de la table fait échouer l''appel');
select throws_ok(
  $$ select public.create_workout_plan('2026-12-28',
       '[{"date":"2026-12-28","kind":"strength","duration_minutes":45,"exercises":[]}]'::jsonb) $$,
  '22023', null, 'une séance générée sans exercice fait échouer l''appel');
select throws_ok(
  $$ select public.create_workout_plan('2026-12-28',
       '[{"date":"2027-01-04","kind":"strength","duration_minutes":45,
          "exercises":[{"name":"Squats","sets":3,"reps":10,"rest_seconds":60}]}]'::jsonb) $$,
  '22023', null, 'une séance hors de la semaine fait échouer l''appel');
select throws_ok(
  $$ select public.create_workout_plan('2026-12-28',
       '[{"date":"2026-12-28","kind":"fixed_activity","duration_minutes":60,"exercises":[]}]'::jsonb) $$,
  '23514', null, 'une activité fixe sans nom fait échouer l''appel');
select throws_ok(
  $$ select public.create_workout_plan('2026-12-29',
       '[{"date":"2026-12-29","kind":"strength","duration_minutes":45,
          "exercises":[{"name":"Squats","sets":3,"reps":10,"rest_seconds":60}]}]'::jsonb) $$,
  '23514', null, 'une semaine qui ne commence pas un lundi est refusée');
select throws_ok(
  $$ select public.create_workout_plan('2026-12-28', '[]'::jsonb) $$,
  '22023', null, 'un programme vide est refusé');

select is((select count(*)::int from public.workout_plans), 1,
  'après les échecs : toujours 1 programme (rollback complet)');
select is((select count(*)::int from public.workouts), 3,
  'après les échecs : toujours 3 séances (rollback complet)');

-- ---------------------------------------------------------------------------
-- Utilisateur B : ne voit rien du programme de A
-- ---------------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}', true);

select is(
  (select count(*)::int from public.workout_plans)
  + (select count(*)::int from public.workouts)
  + (select count(*)::int from public.workout_exercises),
  0, 'B ne voit ni le programme, ni les séances, ni les exercices de A');

select * from finish();
rollback;
