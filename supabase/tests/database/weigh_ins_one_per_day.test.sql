-- JAF-18 : tests pgTAP de la règle « une pesée par jour » sur weigh_ins (colonne measured_on).
-- Lancés en CI par `supabase test db`. Tout est fait dans une transaction annulée à la fin.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select plan(22);

-- ---------------------------------------------------------------------------
-- Structure
-- ---------------------------------------------------------------------------
select has_column('public', 'weigh_ins', 'measured_on', 'la colonne measured_on existe');
select col_type_is('public', 'weigh_ins', 'measured_on', 'date', 'measured_on est une date');
select col_not_null('public', 'weigh_ins', 'measured_on', 'measured_on est obligatoire');
select col_is_unique('public', 'weigh_ins', array['user_id', 'measured_on'], 'une seule pesée par utilisateur et par jour');
select columns_are('public', 'weigh_ins',
  array['id', 'user_id', 'weight_kg', 'measured_at', 'created_at', 'measured_on'],
  'colonnes attendues, sans nom ni e-mail');
select ok(
  has_column_privilege('authenticated', 'public.weigh_ins', 'measured_on', 'UPDATE'),
  'authenticated peut mettre à jour measured_on');
select ok(
  not has_column_privilege('authenticated', 'public.weigh_ins', 'user_id', 'UPDATE'),
  'authenticated ne peut toujours pas mettre à jour user_id');
select ok(
  not has_column_privilege('authenticated', 'public.weigh_ins', 'id', 'UPDATE'),
  'authenticated ne peut toujours pas mettre à jour id');

-- ---------------------------------------------------------------------------
-- Données de test (en tant que postgres, la RLS ne s'applique pas)
-- ---------------------------------------------------------------------------
insert into auth.users (id, aud, role) values
  ('11111111-1111-1111-1111-111111111111', 'authenticated', 'authenticated'),
  ('22222222-2222-2222-2222-222222222222', 'authenticated', 'authenticated');

insert into public.weigh_ins (user_id, weight_kg, measured_on, measured_at) values
  ('22222222-2222-2222-2222-222222222222', 60, '2026-12-01', '2026-12-01 07:00+01');

-- ---------------------------------------------------------------------------
-- Utilisateur A connecté
-- ---------------------------------------------------------------------------
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);

-- Même requête que l'upsert PostgREST de l'app (on_conflict=user_id,measured_on) :
-- ni id ni user_id envoyés.
select lives_ok(
  $$ insert into public.weigh_ins (weight_kg, measured_on, measured_at)
     values (80, '2026-12-01', '2026-12-01 07:00+01')
     on conflict (user_id, measured_on) do update
       set weight_kg = excluded.weight_kg, measured_on = excluded.measured_on, measured_at = excluded.measured_at $$,
  'A enregistre sa pesée du jour (upsert sans id ni user_id)');
select is(
  (select user_id from public.weigh_ins where measured_on = '2026-12-01'),
  '11111111-1111-1111-1111-111111111111'::uuid,
  'la pesée appartient à A (user_id = auth.uid())');

select lives_ok(
  $$ insert into public.weigh_ins (weight_kg, measured_on, measured_at)
     values (79.4, '2026-12-01', '2026-12-01 21:00+01')
     on conflict (user_id, measured_on) do update
       set weight_kg = excluded.weight_kg, measured_on = excluded.measured_on, measured_at = excluded.measured_at $$,
  'A ressaisit une pesée le même jour');
select is((select count(*)::int from public.weigh_ins), 1, 'la ressaisie du même jour remplace la précédente');
select is((select weight_kg from public.weigh_ins), 79.40::numeric(5,2), 'la dernière pesée du jour est gardée');

select throws_ok(
  $$ insert into public.weigh_ins (weight_kg, measured_on) values (78, '2026-12-01') $$,
  '23505', null, 'deux pesées le même jour sans upsert sont refusées');

select lives_ok(
  $$ insert into public.weigh_ins (weight_kg, measured_on) values (79, '2026-12-02') $$,
  'A ajoute une pesée un autre jour');
select is((select count(*)::int from public.weigh_ins), 2, 'A voit ses 2 pesées, aucune de B (même jour que B)');

-- Garde-fous santé : mêmes bornes que BodyProfile.weightRangeKg (30 à 300 kg).
select throws_ok(
  $$ insert into public.weigh_ins (weight_kg, measured_on) values (29.9, '2026-12-03')
     on conflict (user_id, measured_on) do update set weight_kg = excluded.weight_kg $$,
  '23514', null, 'un poids de 29,9 kg est refusé');
select throws_ok(
  $$ insert into public.weigh_ins (weight_kg, measured_on) values (300.1, '2026-12-03')
     on conflict (user_id, measured_on) do update set weight_kg = excluded.weight_kg $$,
  '23514', null, 'un poids de 300,1 kg est refusé');
select throws_ok(
  $$ insert into public.weigh_ins (weight_kg, measured_on) values (70, '2026-12-01')
     on conflict (user_id, measured_on) do update set weight_kg = 20 $$,
  '23514', null, 'un upsert ne contourne pas la borne basse');

-- Sans jour envoyé : aujourd'hui vu depuis la France.
select lives_ok(
  $$ insert into public.weigh_ins (weight_kg) values (78.5) $$,
  'une pesée sans jour reçoit le jour par défaut');
select is(
  (select measured_on from public.weigh_ins where weight_kg = 78.5),
  (now() at time zone 'Europe/Paris')::date,
  'le jour par défaut est aujourd''hui (Europe/Paris)');

-- ---------------------------------------------------------------------------
-- Utilisateur B : sa pesée du même jour est intacte
-- ---------------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}', true);
select is(
  (select weight_kg from public.weigh_ins where measured_on = '2026-12-01'),
  60.00::numeric(5,2),
  'la pesée de B du même jour n''est pas touchée par l''upsert de A');

select * from finish();
rollback;
