-- JAF-32 : tests pgTAP de public.apply_workout_adjustment (journal + remplacement des exercices
-- des séances restantes, en une transaction). Lancés en CI par `supabase test db`.
-- Tout est fait dans une transaction annulée à la fin.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select plan(24);

-- ---------------------------------------------------------------------------
-- Structure et droits (4 tests)
-- ---------------------------------------------------------------------------
select has_function('public', 'apply_workout_adjustment', array['bigint', 'text', 'text', 'jsonb'],
  'la fonction apply_workout_adjustment existe');
select ok(
  (select not prosecdef from pg_proc
   where oid = 'public.apply_workout_adjustment(bigint, text, text, jsonb)'::regprocedure),
  'apply_workout_adjustment est SECURITY INVOKER (la RLS de l''appelant s''applique)');
select ok(
  not has_function_privilege('anon', 'public.apply_workout_adjustment(bigint, text, text, jsonb)', 'execute'),
  'anon ne peut pas exécuter apply_workout_adjustment');
select ok(
  has_function_privilege('authenticated', 'public.apply_workout_adjustment(bigint, text, text, jsonb)', 'execute'),
  'authenticated peut exécuter apply_workout_adjustment');

-- ---------------------------------------------------------------------------
-- Données de test (en tant que postgres, la RLS ne s'applique pas)
-- ---------------------------------------------------------------------------
insert into auth.users (id, aud, role) values
  ('11111111-1111-1111-1111-111111111111', 'authenticated', 'authenticated'),
  ('22222222-2222-2222-2222-222222222222', 'authenticated', 'authenticated');

insert into public.workout_plans (id, user_id, week_start) overriding system value values
  (301, '11111111-1111-1111-1111-111111111111', '2026-12-21'),
  (401, '22222222-2222-2222-2222-222222222222', '2026-12-21');

-- A : lundi prévu (avant la source), mardi fait (source), mercredi prévu, jeudi activité fixe,
-- vendredi commencé (une série faite), samedi prévu, dimanche fait.
insert into public.workouts (id, plan_id, scheduled_on, kind, duration_minutes, status) overriding system value values
  (310, 301, '2026-12-21', 'strength', 45, 'planned'),
  (311, 301, '2026-12-22', 'strength', 45, 'done'),
  (312, 301, '2026-12-23', 'strength', 45, 'planned'),
  (314, 301, '2026-12-25', 'strength', 45, 'planned'),
  (315, 301, '2026-12-26', 'mobility', 30, 'planned'),
  (316, 301, '2026-12-27', 'strength', 45, 'done'),
  (411, 401, '2026-12-22', 'strength', 45, 'done'),
  (412, 401, '2026-12-23', 'strength', 45, 'planned');
insert into public.workouts (id, plan_id, scheduled_on, kind, is_fixed_activity, fixed_activity_name, duration_minutes)
  overriding system value values (313, 301, '2026-12-24', 'fixed_activity', true, 'Foot', 90);

insert into public.workout_exercises (id, workout_id, position, exercise_name, sets, reps, planned_load_kg, rest_seconds)
  overriding system value values
  (320, 310, 1, 'Squat', 3, 10, 40.0, 90),
  (321, 311, 1, 'Squat', 3, 10, 40.0, 90),
  (322, 311, 2, 'Pompes', 3, 12, null, 60),
  (323, 312, 1, 'Squat', 3, 10, 40.0, 90),
  (324, 312, 2, 'Fentes', 3, 10, null, 60),
  (325, 314, 1, 'Rowing', 3, 10, 20.0, 60),
  (326, 315, 1, 'Gainage 30 s', 3, 1, null, 30),
  (421, 412, 1, 'Pompes', 3, 10, null, 60);
insert into public.workout_sets_done (workout_exercise_id, set_number, reps_done, load_kg) values (325, 1, 10, 20.0);

-- ---------------------------------------------------------------------------
-- Utilisateur A : refus, sans rien enregistrer (9 tests)
-- ---------------------------------------------------------------------------
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);

select throws_ok(
  $$ select public.apply_workout_adjustment(311, 'down', null,
       '[{"workout_id":310,"exercises":[{"name":"Squat","sets":2,"reps":10,"rest_seconds":90}]}]'::jsonb) $$,
  '22023', null, 'une séance datée avant la séance source n''est pas modifiable');
select throws_ok(
  $$ select public.apply_workout_adjustment(311, 'down', null, '[{"workout_id":313,"exercises":[]}]'::jsonb) $$,
  '22023', null, 'une activité fixe n''est pas modifiable');
select throws_ok(
  $$ select public.apply_workout_adjustment(311, 'down', null,
       '[{"workout_id":314,"exercises":[{"name":"Rowing","sets":2,"reps":10,"rest_seconds":60}]}]'::jsonb) $$,
  '22023', null, 'une séance déjà commencée (série faite) n''est pas modifiable');
select throws_ok(
  $$ select public.apply_workout_adjustment(311, 'down', null, '[{"workout_id":316,"exercises":[]}]'::jsonb) $$,
  '22023', null, 'une séance déjà faite n''est pas modifiable');
select throws_ok(
  $$ select public.apply_workout_adjustment(311, 'down', null,
       '[{"workout_id":412,"exercises":[{"name":"Pompes","sets":2,"reps":10,"rest_seconds":60}]}]'::jsonb) $$,
  '22023', null, 'une séance de B n''est pas modifiable par A');
select throws_ok(
  $$ select public.apply_workout_adjustment(312, 'down', null, '[]'::jsonb) $$,
  '22023', null, 'une séance source non terminée est refusée');
select throws_ok(
  $$ select public.apply_workout_adjustment(316, 'down', null,
       '[{"workout_id":312,"exercises":[]},{"workout_id":312,"exercises":[]}]'::jsonb) $$,
  '22023', null, 'une séance visée deux fois est refusée');
select throws_ok(
  $$ select public.apply_workout_adjustment(311, 'down', null,
       '[{"workout_id":312,"exercises":[{"name":"Squat","sets":21,"reps":10,"rest_seconds":90}]}]'::jsonb) $$,
  '23514', null, '21 séries : la contrainte de la table fait échouer l''appel');
select is(
  (select count(*)::int from public.workout_adjustments)
  + (select count(*)::int from public.workout_exercises where workout_id = 312),
  2, 'après les refus : aucun ajustement journalisé, exercices du mercredi intacts (rollback)');

-- ---------------------------------------------------------------------------
-- Utilisateur A : ajustement appliqué (6 tests)
-- ---------------------------------------------------------------------------
select lives_ok(
  $$ select public.apply_workout_adjustment(311, 'pain', 'adjust-workouts.v1',
       '[{"workout_id":312,"exercises":[{"name":" Squat ","sets":3,"reps":8,"rest_seconds":90,"load_kg":36}]},
         {"workout_id":315,"exercises":[]}]'::jsonb) $$,
  'A applique un ajustement sur mercredi et samedi');
select results_eq(
  $$ select exercise_name, sets::int, reps::int, planned_load_kg, position::int
     from public.workout_exercises where workout_id = 312 $$,
  $$ values ('Squat'::text, 3, 8, 36.0::numeric, 1) $$,
  'mercredi : exercices remplacés (Fentes retirées, squat allégé)');
select is((select status from public.workouts where id = 312), 'planned', 'mercredi reste prévu');
select is(
  (select status || ':' || (select count(*) from public.workout_exercises where workout_id = 315)
   from public.workouts where id = 315),
  'skipped:0', 'samedi vidé : séance passée, sans exercice');
select results_eq(
  $$ select plan_id, source_workout_id, direction, prompt_version from public.workout_adjustments $$,
  $$ values (301::bigint, 311::bigint, 'pain'::text, 'adjust-workouts.v1'::text) $$,
  'ajustement journalisé (plan, séance source, direction, version du prompt)');
select is(
  (select count(*)::int from public.workout_exercises where workout_id in (310, 314))
  + (select count(*)::int from public.workout_sets_done),
  3, 'séances avant la source et séance commencée intactes');

-- ---------------------------------------------------------------------------
-- Un seul ajustement par séance source ; journal « none » sans séance (3 tests)
-- ---------------------------------------------------------------------------
select throws_ok(
  $$ select public.apply_workout_adjustment(311, 'down', null, '[]'::jsonb) $$,
  '23505', null, 'un second ajustement pour la même séance source est refusé');
select lives_ok(
  $$ select public.apply_workout_adjustment(316, 'none', null, '[]'::jsonb) $$,
  'aucun ajustement à faire : seul le journal est écrit');
select is((select count(*)::int from public.workout_adjustments), 2, 'A voit ses deux ajustements');

-- ---------------------------------------------------------------------------
-- Utilisateur B : ne voit ni ne touche rien de A (2 tests)
-- ---------------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}', true);

select is_empty('select id from public.workout_adjustments', 'B ne voit aucun ajustement de A');
select throws_ok(
  $$ select public.apply_workout_adjustment(311, 'down', null, '[]'::jsonb) $$,
  'P0002', null, 'B ne peut pas ajuster depuis une séance de A (introuvable)');

select * from finish();
rollback;
