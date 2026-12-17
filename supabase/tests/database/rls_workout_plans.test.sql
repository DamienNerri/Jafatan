-- JAF-11 : tests pgTAP du schéma et de la RLS des programmes sportifs, séances et ressentis.
-- JAF-32 : zone et exercices douloureux des ressentis, journal des ajustements.
-- Lancés en CI par `supabase test db`. Tout est fait dans une transaction annulée à la fin.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select plan(95);

-- ---------------------------------------------------------------------------
-- Structure (20 tests)
-- ---------------------------------------------------------------------------
select has_table('public', 'workout_plans', 'la table workout_plans existe');
select has_table('public', 'workouts', 'la table workouts existe');
select has_table('public', 'workout_exercises', 'la table workout_exercises existe');
select has_table('public', 'workout_sets_done', 'la table workout_sets_done existe');
select has_table('public', 'workout_feedback', 'la table workout_feedback existe');

select columns_are('public', 'workout_plans',
  array['id', 'user_id', 'week_start', 'created_at'],
  'workout_plans : colonnes attendues, sans nom ni e-mail');
select columns_are('public', 'workouts',
  array['id', 'plan_id', 'scheduled_on', 'kind', 'is_fixed_activity', 'fixed_activity_name',
        'duration_minutes', 'status', 'created_at'],
  'workouts : colonnes attendues, sans nom ni e-mail');
select columns_are('public', 'workout_exercises',
  array['id', 'workout_id', 'position', 'exercise_name', 'sets', 'reps', 'planned_load_kg', 'rest_seconds'],
  'workout_exercises : colonnes attendues');
select columns_are('public', 'workout_sets_done',
  array['id', 'workout_exercise_id', 'set_number', 'reps_done', 'load_kg', 'done_at'],
  'workout_sets_done : colonnes attendues');
select columns_are('public', 'workout_feedback',
  array['workout_id', 'difficulty', 'fatigue', 'enjoyment', 'pain', 'comment', 'created_at',
        'pain_area', 'pain_exercise_ids'],
  'workout_feedback : colonnes attendues, sans nom ni e-mail');

select ok((select relrowsecurity from pg_class where oid = 'public.workout_plans'::regclass), 'RLS activée sur workout_plans');
select ok((select relrowsecurity from pg_class where oid = 'public.workouts'::regclass), 'RLS activée sur workouts');
select ok((select relrowsecurity from pg_class where oid = 'public.workout_exercises'::regclass), 'RLS activée sur workout_exercises');
select ok((select relrowsecurity from pg_class where oid = 'public.workout_sets_done'::regclass), 'RLS activée sur workout_sets_done');
select ok((select relrowsecurity from pg_class where oid = 'public.workout_feedback'::regclass), 'RLS activée sur workout_feedback');

select is((select count(*)::int from pg_policies where schemaname = 'public' and tablename = 'workout_plans'),
  4, 'workout_plans : quatre politiques');
select is((select count(*)::int from pg_policies where schemaname = 'public' and tablename = 'workouts'),
  4, 'workouts : quatre politiques');
select is((select count(*)::int from pg_policies where schemaname = 'public' and tablename = 'workout_exercises'),
  4, 'workout_exercises : quatre politiques');
select is((select count(*)::int from pg_policies where schemaname = 'public' and tablename = 'workout_sets_done'),
  4, 'workout_sets_done : quatre politiques');
select is((select count(*)::int from pg_policies where schemaname = 'public' and tablename = 'workout_feedback'),
  4, 'workout_feedback : quatre politiques');

-- JAF-32 : journal des ajustements (4 tests)
select has_table('public', 'workout_adjustments', 'la table workout_adjustments existe');
select columns_are('public', 'workout_adjustments',
  array['id', 'plan_id', 'source_workout_id', 'direction', 'prompt_version', 'created_at'],
  'workout_adjustments : colonnes attendues, sans nom ni e-mail');
select ok((select relrowsecurity from pg_class where oid = 'public.workout_adjustments'::regclass),
  'RLS activée sur workout_adjustments');
select is((select count(*)::int from pg_policies where schemaname = 'public' and tablename = 'workout_adjustments'),
  2, 'workout_adjustments : deux politiques (lecture et ajout, via le plan)');

-- ---------------------------------------------------------------------------
-- Données de test (en tant que postgres, la RLS ne s'applique pas)
-- ---------------------------------------------------------------------------
insert into auth.users (id, aud, role) values
  ('11111111-1111-1111-1111-111111111111', 'authenticated', 'authenticated'),
  ('22222222-2222-2222-2222-222222222222', 'authenticated', 'authenticated');

-- Identifiants fixes pour les tests (overriding system value : colonnes identity).
insert into public.workout_plans (id, user_id, week_start) overriding system value values
  (101, '11111111-1111-1111-1111-111111111111', '2026-12-21'),
  (201, '22222222-2222-2222-2222-222222222222', '2026-12-21');
insert into public.workouts (id, plan_id, scheduled_on, kind, duration_minutes) overriding system value values
  (102, 101, '2026-12-22', 'strength', 45),
  (202, 201, '2026-12-22', 'strength', 40);
insert into public.workout_exercises (id, workout_id, position, exercise_name, sets, reps, planned_load_kg, rest_seconds)
  overriding system value values
  (103, 102, 1, 'Squat', 4, 8, 60.0, 90),
  (203, 202, 1, 'Pompes', 3, 12, null, 60);
insert into public.workout_sets_done (id, workout_exercise_id, set_number, reps_done, load_kg) overriding system value values
  (104, 103, 1, 8, 60.0),
  (204, 203, 1, 12, null);
insert into public.workout_feedback (workout_id, difficulty, fatigue, enjoyment, pain, comment) values
  (102, 3, 2, 5, false, 'Super séance');
insert into public.workout_adjustments (id, plan_id, source_workout_id, direction) overriding system value values
  (106, 101, 102, 'down'),
  (206, 201, 202, 'none');

-- ---------------------------------------------------------------------------
-- Contraintes (29 tests)
-- ---------------------------------------------------------------------------
select throws_ok(
  $$ insert into public.workout_plans (user_id, week_start) values ('11111111-1111-1111-1111-111111111111', '2026-12-22') $$,
  '23514', null, 'une semaine qui ne commence pas un lundi est refusée');
select throws_ok(
  $$ insert into public.workout_plans (user_id, week_start) values ('11111111-1111-1111-1111-111111111111', '2026-12-21') $$,
  '23505', null, 'deux programmes pour la même semaine sont refusés');
select throws_ok(
  $$ insert into public.workouts (plan_id, scheduled_on, kind, duration_minutes) values (101, '2026-12-23', 'yoga', 30) $$,
  '23514', null, 'un type de séance inconnu est refusé');
select throws_ok(
  $$ insert into public.workouts (plan_id, scheduled_on, kind, duration_minutes) values (101, '2026-12-23', 'cardio', 4) $$,
  '23514', null, 'une séance de moins de 5 minutes est refusée');
select throws_ok(
  $$ insert into public.workouts (plan_id, scheduled_on, kind, is_fixed_activity, duration_minutes)
     values (101, '2026-12-23', 'fixed_activity', true, 60) $$,
  '23514', null, 'une activité fixe sans nom est refusée');
select throws_ok(
  $$ insert into public.workouts (plan_id, scheduled_on, kind, fixed_activity_name, duration_minutes)
     values (101, '2026-12-23', 'cardio', 'Foot', 60) $$,
  '23514', null, 'un nom d''activité fixe sur une séance générée est refusé');
select throws_ok(
  $$ insert into public.workouts (plan_id, scheduled_on, kind, is_fixed_activity, duration_minutes)
     values (101, '2026-12-23', 'fixed_activity', false, 60) $$,
  '23514', null, 'un type activité fixe sans le drapeau is_fixed_activity est refusé');
select throws_ok(
  $$ insert into public.workouts (plan_id, scheduled_on, kind, is_fixed_activity, fixed_activity_name, duration_minutes)
     values (101, '2026-12-23', 'strength', true, 'Foot', 60) $$,
  '23514', null, 'une séance de musculation marquée activité fixe est refusée');
select lives_ok(
  $$ insert into public.workouts (id, plan_id, scheduled_on, kind, is_fixed_activity, fixed_activity_name, duration_minutes)
     overriding system value values (105, 101, '2026-12-24', 'fixed_activity', true, 'Foot au club', 90) $$,
  'une activité fixe avec un nom est acceptée');
select throws_ok(
  $$ insert into public.workout_exercises (workout_id, position, exercise_name, sets, reps) values (102, 2, 'Fentes', 0, 10) $$,
  '23514', null, '0 série est refusée');
select throws_ok(
  $$ insert into public.workout_exercises (workout_id, position, exercise_name, sets, reps, planned_load_kg)
     values (102, 2, 'Fentes', 3, 10, -1) $$,
  '23514', null, 'une charge prévue négative est refusée');
select throws_ok(
  $$ insert into public.workout_exercises (workout_id, position, exercise_name, sets, reps) values (102, 1, 'Fentes', 3, 10) $$,
  '23505', null, 'deux exercices à la même position sont refusés');
select throws_ok(
  $$ insert into public.workout_sets_done (workout_exercise_id, set_number, reps_done, load_kg) values (103, 2, 8, -5) $$,
  '23514', null, 'une charge réalisée négative est refusée');
select throws_ok(
  $$ insert into public.workout_feedback (workout_id, difficulty, fatigue, enjoyment) values (105, 0, 3, 3) $$,
  '23514', null, 'une difficulté de 0 est refusée');
select throws_ok(
  $$ insert into public.workout_feedback (workout_id, difficulty, fatigue, enjoyment) values (105, 6, 3, 3) $$,
  '23514', null, 'une difficulté de 6 est refusée');
select throws_ok(
  $$ insert into public.workout_feedback (workout_id, difficulty, fatigue, enjoyment) values (105, 3, 0, 3) $$,
  '23514', null, 'une fatigue de 0 est refusée');
select throws_ok(
  $$ insert into public.workout_feedback (workout_id, difficulty, fatigue, enjoyment) values (105, 3, 6, 3) $$,
  '23514', null, 'une fatigue de 6 est refusée');
select throws_ok(
  $$ insert into public.workout_feedback (workout_id, difficulty, fatigue, enjoyment) values (105, 3, 3, 0) $$,
  '23514', null, 'un plaisir de 0 est refusé');
select throws_ok(
  $$ insert into public.workout_feedback (workout_id, difficulty, fatigue, enjoyment) values (105, 3, 3, 6) $$,
  '23514', null, 'un plaisir de 6 est refusé');
select throws_ok(
  $$ insert into public.workout_feedback (workout_id, difficulty, fatigue, enjoyment, comment)
     values (105, 3, 3, 3, repeat('a', 501)) $$,
  '23514', null, 'un commentaire de plus de 500 caractères est refusé');
select throws_ok(
  $$ insert into public.workout_feedback (workout_id, difficulty, fatigue, enjoyment, pain) values (105, 1, 5, 1, true) $$,
  '23514', null, 'une douleur sans zone ni exercice est refusée');
select throws_ok(
  $$ insert into public.workout_feedback (workout_id, difficulty, fatigue, enjoyment, pain, pain_area)
     values (105, 3, 3, 3, false, 'Genou') $$,
  '23514', null, 'une zone de douleur sans douleur est refusée');
select throws_ok(
  $$ insert into public.workout_feedback (workout_id, difficulty, fatigue, enjoyment, pain, pain_exercise_ids)
     values (105, 3, 3, 3, false, '{103}') $$,
  '23514', null, 'un exercice douloureux sans douleur est refusé');
select throws_ok(
  $$ insert into public.workout_feedback (workout_id, difficulty, fatigue, enjoyment, pain, pain_area)
     values (105, 3, 3, 3, true, repeat('a', 81)) $$,
  '23514', null, 'une zone de douleur de plus de 80 caractères est refusée');
select throws_ok(
  $$ insert into public.workout_feedback (workout_id, difficulty, fatigue, enjoyment, pain, pain_area)
     values (105, 3, 3, 3, true, '   ') $$,
  '23514', null, 'une zone de douleur vide est refusée');
select lives_ok(
  $$ insert into public.workout_feedback (workout_id, difficulty, fatigue, enjoyment, pain, pain_area, pain_exercise_ids)
     values (105, 1, 5, 1, true, 'Genou droit', '{103}') $$,
  'les bornes 1 et 5 sont acceptées, avec une douleur localisée');
select throws_ok(
  $$ insert into public.workout_adjustments (plan_id, source_workout_id, direction) values (101, 105, 'sideways') $$,
  '23514', null, 'une direction d''ajustement inconnue est refusée');
select throws_ok(
  $$ insert into public.workout_adjustments (plan_id, source_workout_id, direction) values (101, 102, 'up') $$,
  '23505', null, 'un seul ajustement par séance source');
select throws_ok(
  $$ insert into public.workout_feedback (workout_id, difficulty, fatigue, enjoyment) values (105, 3, 3, 3) $$,
  '23505', null, 'un seul ressenti par séance');

-- ---------------------------------------------------------------------------
-- Utilisateur B connecté : ne voit et ne touche rien de A (30 tests)
-- ---------------------------------------------------------------------------
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}', true);

select results_eq('select id from public.workout_plans', $$ values (201::bigint) $$, 'B ne voit que son programme');
select results_eq('select id from public.workouts', $$ values (202::bigint) $$, 'B ne voit que sa séance');
select results_eq('select id from public.workout_exercises', $$ values (203::bigint) $$, 'B ne voit que son exercice');
select results_eq('select id from public.workout_sets_done', $$ values (204::bigint) $$, 'B ne voit que sa série');
select is_empty('select workout_id from public.workout_feedback', 'B ne voit aucun ressenti de A');
select results_eq('select id from public.workout_adjustments', $$ values (206::bigint) $$,
  'B ne voit que son ajustement');
select throws_ok(
  $$ insert into public.workout_adjustments (plan_id, source_workout_id, direction) values (101, 105, 'up') $$,
  '42501', null, 'B ne peut pas journaliser un ajustement dans le programme de A');
select throws_ok(
  $$ insert into public.workout_adjustments (plan_id, source_workout_id, direction) values (201, 105, 'up') $$,
  '42501', null, 'B ne peut pas rattacher une séance de A à son programme');
select throws_ok(
  $$ update public.workout_adjustments set direction = 'up' where id = 206 $$,
  '42501', null, 'le journal des ajustements ne se modifie pas');
select throws_ok(
  $$ delete from public.workout_adjustments where id = 206 $$,
  '42501', null, 'le journal des ajustements ne se supprime pas');

select is_empty($$ update public.workout_plans set week_start = '2026-12-28' where id = 101 returning id $$,
  'B ne peut pas modifier le programme de A');
select is_empty($$ update public.workouts set status = 'done' where id = 102 returning id $$,
  'B ne peut pas modifier la séance de A');
select is_empty($$ update public.workout_exercises set reps = 1 where id = 103 returning id $$,
  'B ne peut pas modifier l''exercice de A');
select is_empty($$ update public.workout_sets_done set reps_done = 0 where id = 104 returning id $$,
  'B ne peut pas modifier la série de A');
select is_empty($$ update public.workout_feedback set difficulty = 1 where workout_id = 102 returning workout_id $$,
  'B ne peut pas modifier le ressenti de A');
select is_empty($$ delete from public.workout_plans where id = 101 returning id $$,
  'B ne peut pas supprimer le programme de A');
select is_empty($$ delete from public.workouts where id = 102 returning id $$,
  'B ne peut pas supprimer la séance de A');
select is_empty($$ delete from public.workout_exercises where id = 103 returning id $$,
  'B ne peut pas supprimer l''exercice de A');
select is_empty($$ delete from public.workout_sets_done where id = 104 returning id $$,
  'B ne peut pas supprimer la série de A');
select is_empty($$ delete from public.workout_feedback where workout_id = 102 returning workout_id $$,
  'B ne peut pas supprimer le ressenti de A');

select throws_ok(
  $$ insert into public.workout_plans (user_id, week_start) values ('11111111-1111-1111-1111-111111111111', '2026-12-28') $$,
  '42501', null, 'B ne peut pas créer un programme au nom de A');
select throws_ok(
  $$ insert into public.workouts (plan_id, scheduled_on, kind, duration_minutes) values (101, '2026-12-23', 'cardio', 30) $$,
  '42501', null, 'B ne peut pas ajouter une séance au programme de A');
select throws_ok(
  $$ insert into public.workout_exercises (workout_id, position, exercise_name, sets, reps) values (102, 9, 'Gainage', 3, 10) $$,
  '42501', null, 'B ne peut pas ajouter un exercice à la séance de A');
select throws_ok(
  $$ insert into public.workout_sets_done (workout_exercise_id, set_number, reps_done) values (103, 9, 5) $$,
  '42501', null, 'B ne peut pas ajouter une série à l''exercice de A');
select throws_ok(
  $$ insert into public.workout_feedback (workout_id, difficulty, fatigue, enjoyment) values (102, 3, 3, 3) $$,
  '42501', null, 'B ne peut pas ajouter un ressenti à la séance de A');
select throws_ok(
  $$ update public.workout_plans set user_id = '11111111-1111-1111-1111-111111111111' where id = 201 $$,
  '42501', null, 'B ne peut pas donner son programme à A (user_id non modifiable)');
select throws_ok(
  $$ update public.workouts set plan_id = 101 where id = 202 $$,
  '42501', null, 'B ne peut pas déplacer sa séance dans le programme de A (plan_id non modifiable)');

-- Écritures sur ses propres données : autorisées.
select lives_ok(
  $$ insert into public.workout_feedback (workout_id, difficulty, fatigue, enjoyment, pain, comment)
     values (202, 4, 3, 4, false, 'Dur mais motivant') $$,
  'B peut noter le ressenti de sa séance');
select lives_ok(
  $$ update public.workouts set status = 'done' where id = 202 $$,
  'B peut marquer sa séance comme faite');
select lives_ok(
  $$ insert into public.workout_exercises (workout_id, position, exercise_name, sets, reps, planned_load_kg)
     values (202, 2, 'Gainage', 3, 10, null) $$,
  'B peut ajouter un exercice à sa séance');

-- ---------------------------------------------------------------------------
-- Utilisateur A connecté : ses données sont intactes (3 tests)
-- ---------------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);

select results_eq('select id from public.workouts order by id', $$ values (102::bigint), (105::bigint) $$,
  'A voit ses deux séances');
select is((select difficulty::int from public.workout_feedback where workout_id = 102), 3,
  'le ressenti de A n''a pas été modifié par B');
select is((select count(*)::int from public.workout_sets_done s
           join public.workout_exercises e on e.id = s.workout_exercise_id
           where e.id = 103 and s.id = 104), 1,
  'l''exercice et la série de A existent toujours');

-- ---------------------------------------------------------------------------
-- Visiteur non connecté (anon) : aucun accès (6 tests)
-- ---------------------------------------------------------------------------
reset role;
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);

select throws_ok('select * from public.workout_plans', '42501', null, 'anon ne peut pas lire workout_plans');
select throws_ok('select * from public.workouts', '42501', null, 'anon ne peut pas lire workouts');
select throws_ok('select * from public.workout_exercises', '42501', null, 'anon ne peut pas lire workout_exercises');
select throws_ok('select * from public.workout_sets_done', '42501', null, 'anon ne peut pas lire workout_sets_done');
select throws_ok('select * from public.workout_feedback', '42501', null, 'anon ne peut pas lire workout_feedback');
select throws_ok('select * from public.workout_adjustments', '42501', null, 'anon ne peut pas lire workout_adjustments');

-- ---------------------------------------------------------------------------
-- Suppression du compte : cascade (3 tests)
-- ---------------------------------------------------------------------------
reset role;
delete from auth.users where id = '11111111-1111-1111-1111-111111111111';
select lives_ok('set constraints all immediate', 'les contraintes différées passent après la suppression');
select is(
  (select (select count(*) from public.workout_plans where id = 101)
        + (select count(*) from public.workouts where id in (102, 105))
        + (select count(*) from public.workout_exercises where id = 103)
        + (select count(*) from public.workout_sets_done where id = 104)
        + (select count(*) from public.workout_feedback where workout_id in (102, 105))
        + (select count(*) from public.workout_adjustments where id = 106))::int,
  0, 'supprimer le compte de A supprime son programme, ses séances, exercices, séries et ressentis');
select is(
  (select (select count(*) from public.workout_plans where id = 201)
        + (select count(*) from public.workouts where id = 202)
        + (select count(*) from public.workout_exercises where id = 203)
        + (select count(*) from public.workout_sets_done where id = 204)
        + (select count(*) from public.workout_feedback where workout_id = 202)
        + (select count(*) from public.workout_adjustments where id = 206))::int,
  6, 'les données de B sont conservées');

select * from finish();
rollback;
