-- JAF-4 : tests pgTAP de la RLS sur profiles et weigh_ins.
-- Lancés en CI par `supabase test db`. Tout est fait dans une transaction annulée à la fin.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select plan(29);

-- ---------------------------------------------------------------------------
-- Structure
-- ---------------------------------------------------------------------------
select has_table('public', 'profiles', 'la table profiles existe');
select has_table('public', 'weigh_ins', 'la table weigh_ins existe');
select ok((select relrowsecurity from pg_class where oid = 'public.profiles'::regclass), 'RLS activée sur profiles');
select ok((select relrowsecurity from pg_class where oid = 'public.weigh_ins'::regclass), 'RLS activée sur weigh_ins');
select hasnt_column('public', 'profiles', 'email', 'aucun e-mail dans profiles');
select hasnt_column('public', 'profiles', 'name', 'aucun nom dans profiles');

-- ---------------------------------------------------------------------------
-- Données de test (en tant que postgres, la RLS ne s'applique pas)
-- ---------------------------------------------------------------------------
insert into auth.users (id, aud, role) values
  ('11111111-1111-1111-1111-111111111111', 'authenticated', 'authenticated'),
  ('22222222-2222-2222-2222-222222222222', 'authenticated', 'authenticated');

insert into public.profiles (id, weight_kg, height_cm, age_years, sex, activity, goal, pace) values
  ('11111111-1111-1111-1111-111111111111', 90, 180, 35, 'male', 'moderate', 'loseWeight', 'moderate'),
  ('22222222-2222-2222-2222-222222222222', 60, 165, 28, 'female', 'light', 'gainMass', 'slow');

-- Jours distincts : une seule pesée par jour et par utilisateur (JAF-18).
insert into public.weigh_ins (user_id, weight_kg, measured_on) values
  ('11111111-1111-1111-1111-111111111111', 90, '2020-01-01'),
  ('11111111-1111-1111-1111-111111111111', 89.5, '2020-01-02'),
  ('22222222-2222-2222-2222-222222222222', 60, '2020-01-01');

-- ---------------------------------------------------------------------------
-- Contraintes (garde-fous alignés sur JafatanCore)
-- ---------------------------------------------------------------------------
select throws_ok(
  $$ insert into public.weigh_ins (user_id, weight_kg) values ('11111111-1111-1111-1111-111111111111', 20) $$,
  '23514', null, 'un poids sous 30 kg est refusé');
select throws_ok(
  $$ update public.profiles set age_years = 16 where id = '11111111-1111-1111-1111-111111111111' $$,
  '23514', null, 'un âge sous 18 ans est refusé');
select throws_ok(
  $$ update public.profiles set pace = 'extreme' where id = '11111111-1111-1111-1111-111111111111' $$,
  '23514', null, 'une vitesse inconnue est refusée');

-- ---------------------------------------------------------------------------
-- Utilisateur A connecté
-- ---------------------------------------------------------------------------
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);

select results_eq(
  'select id from public.profiles',
  $$ values ('11111111-1111-1111-1111-111111111111'::uuid) $$,
  'A ne voit que son propre profil');
select is((select count(*)::int from public.weigh_ins), 2, 'A ne voit que ses 2 pesées');
select is(
  (select count(*)::int from public.weigh_ins where user_id = '22222222-2222-2222-2222-222222222222'),
  0, 'A ne voit aucune pesée de B');

select lives_ok(
  $$ update public.profiles set weight_kg = 88 where id = '11111111-1111-1111-1111-111111111111' $$,
  'A peut modifier son profil');
select is((select weight_kg from public.profiles), 88.00::numeric(5,2), 'la modification de A est enregistrée');

select lives_ok(
  $$ insert into public.weigh_ins (weight_kg) values (88) $$,
  'A peut ajouter une pesée (user_id par défaut = auth.uid())');
select is((select count(*)::int from public.weigh_ins), 3, 'A voit sa nouvelle pesée');

select throws_ok(
  $$ insert into public.weigh_ins (user_id, weight_kg) values ('22222222-2222-2222-2222-222222222222', 70) $$,
  '42501', null, 'A ne peut pas ajouter une pesée au nom de B');
select throws_ok(
  $$ insert into public.profiles (id, weight_kg, height_cm, age_years, sex, activity, goal, pace)
     values ('22222222-2222-2222-2222-222222222222', 70, 170, 30, 'male', 'light', 'loseWeight', 'slow') $$,
  '42501', null, 'A ne peut pas créer un profil pour B');
select throws_ok(
  $$ update public.weigh_ins set user_id = '22222222-2222-2222-2222-222222222222' $$,
  '42501', null, 'A ne peut pas transférer ses pesées à B');

-- Tentatives sur les lignes de B : aucune ligne touchée (la RLS les rend invisibles).
update public.profiles set weight_kg = 200 where id = '22222222-2222-2222-2222-222222222222';
delete from public.profiles where id = '22222222-2222-2222-2222-222222222222';
update public.weigh_ins set weight_kg = 200 where user_id = '22222222-2222-2222-2222-222222222222';
delete from public.weigh_ins where user_id = '22222222-2222-2222-2222-222222222222';

-- ---------------------------------------------------------------------------
-- Utilisateur B connecté : ses données sont intactes
-- ---------------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}', true);

select results_eq(
  'select id from public.profiles',
  $$ values ('22222222-2222-2222-2222-222222222222'::uuid) $$,
  'B ne voit que son propre profil');
select is((select weight_kg from public.profiles), 60.00::numeric(5,2), 'le profil de B n''a pas été modifié par A');
select is((select count(*)::int from public.weigh_ins), 1, 'la pesée de B n''a pas été supprimée par A');
select is((select weight_kg from public.weigh_ins), 60.00::numeric(5,2), 'la pesée de B n''a pas été modifiée par A');

-- ---------------------------------------------------------------------------
-- Visiteur non connecté (anon) : aucun accès
-- ---------------------------------------------------------------------------
reset role;
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);

select throws_ok('select * from public.profiles', '42501', null, 'anon ne peut pas lire profiles');
select throws_ok('select * from public.weigh_ins', '42501', null, 'anon ne peut pas lire weigh_ins');
select throws_ok(
  $$ insert into public.weigh_ins (user_id, weight_kg) values ('11111111-1111-1111-1111-111111111111', 80) $$,
  '42501', null, 'anon ne peut pas ajouter de pesée');

-- ---------------------------------------------------------------------------
-- Suppression du compte : cascade sur les données
-- ---------------------------------------------------------------------------
reset role;
delete from auth.users where id = '22222222-2222-2222-2222-222222222222';
select is(
  (select count(*)::int from public.profiles where id = '22222222-2222-2222-2222-222222222222'),
  0, 'supprimer le compte supprime le profil');
select is(
  (select count(*)::int from public.weigh_ins where user_id = '22222222-2222-2222-2222-222222222222'),
  0, 'supprimer le compte supprime les pesées');
select is(
  (select count(*)::int from public.weigh_ins where user_id = '11111111-1111-1111-1111-111111111111'),
  3, 'les pesées de A sont conservées');

select * from finish();
rollback;
