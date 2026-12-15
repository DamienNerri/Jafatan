-- JAF-9 : tests pgTAP de la table foods (lecture seule).
-- Lancés en CI par `supabase test db`. Tout est fait dans une transaction annulée à la fin.
-- Les lignes insérées ici sont des aliments fictifs de test, pas des données Ciqual.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select plan(17);

-- ---------------------------------------------------------------------------
-- Structure
-- ---------------------------------------------------------------------------
select has_table('public', 'foods', 'la table foods existe');
select ok((select relrowsecurity from pg_class where oid = 'public.foods'::regclass), 'RLS activée sur foods');
select col_is_pk('public', 'foods', 'id', 'id (alim_code Ciqual) est la clé primaire');
select ok(
  (select obj_description('public.foods'::regclass, 'pg_class') like '%Ciqual%Etalab%'),
  'le commentaire de la table cite la source Ciqual et la licence Etalab');

-- ---------------------------------------------------------------------------
-- Données de test (en tant que postgres, la RLS ne s'applique pas)
-- ---------------------------------------------------------------------------
insert into public.foods (id, name, aisle, kcal_per_100g, protein_g_per_100g, carbs_g_per_100g, fat_g_per_100g, unit_weight_g)
values (900001, 'Aliment de test A', 'grocery', 100, 10, 20, 5, null),
       (900002, 'Aliment de test B', 'dairyEggs', 140, 12, 1, 10, 50);

-- ---------------------------------------------------------------------------
-- Contraintes
-- ---------------------------------------------------------------------------
select throws_ok(
  $$ insert into public.foods (id, name, aisle, kcal_per_100g, protein_g_per_100g, carbs_g_per_100g, fat_g_per_100g)
     values (900003, 'Négatif', 'grocery', 100, -1, 0, 0) $$,
  '23514', null, 'des protéines négatives sont refusées');
select throws_ok(
  $$ insert into public.foods (id, name, aisle, kcal_per_100g, protein_g_per_100g, carbs_g_per_100g, fat_g_per_100g)
     values (900003, 'Trop gras', 'grocery', 100, 0, 0, 101) $$,
  '23514', null, 'plus de 100 g de lipides pour 100 g est refusé');
select throws_ok(
  $$ insert into public.foods (id, name, aisle, kcal_per_100g, protein_g_per_100g, carbs_g_per_100g, fat_g_per_100g)
     values (900003, 'Rayon inconnu', 'garage', 100, 0, 0, 0) $$,
  '23514', null, 'un rayon inconnu est refusé');
select throws_ok(
  $$ insert into public.foods (id, name, aisle, kcal_per_100g, protein_g_per_100g, carbs_g_per_100g, fat_g_per_100g, unit_weight_g)
     values (900003, 'Pièce nulle', 'grocery', 100, 0, 0, 0, 0) $$,
  '23514', null, 'un poids unitaire nul est refusé');
select is(
  (select source from public.foods where id = 900001), 'Ciqual (ANSES)',
  'la source par défaut est Ciqual');

-- ---------------------------------------------------------------------------
-- Utilisateur connecté : lecture seule
-- ---------------------------------------------------------------------------
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);

select is((select count(*)::int from public.foods where id >= 900001), 2, 'authenticated lit les aliments');
select is((select unit_weight_g from public.foods where id = 900002), 50.00::numeric(7,2), 'authenticated lit le poids unitaire');
select throws_ok(
  $$ insert into public.foods (id, name, aisle, kcal_per_100g, protein_g_per_100g, carbs_g_per_100g, fat_g_per_100g)
     values (900004, 'Intrus', 'grocery', 1, 0, 0, 0) $$,
  '42501', null, 'authenticated ne peut pas ajouter d''aliment');
select throws_ok(
  $$ update public.foods set kcal_per_100g = 0 where id = 900001 $$,
  '42501', null, 'authenticated ne peut pas modifier un aliment');
select throws_ok(
  $$ delete from public.foods where id = 900001 $$,
  '42501', null, 'authenticated ne peut pas supprimer un aliment');

-- ---------------------------------------------------------------------------
-- Visiteur non connecté (anon) : aucun accès
-- ---------------------------------------------------------------------------
reset role;
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);

select throws_ok('select * from public.foods', '42501', null, 'anon ne peut pas lire foods');
select throws_ok(
  $$ insert into public.foods (id, name, aisle, kcal_per_100g, protein_g_per_100g, carbs_g_per_100g, fat_g_per_100g)
     values (900005, 'Intrus', 'grocery', 1, 0, 0, 0) $$,
  '42501', null, 'anon ne peut pas ajouter d''aliment');

-- ---------------------------------------------------------------------------
-- Les données de test n'ont pas été modifiées
-- ---------------------------------------------------------------------------
reset role;
select is((select kcal_per_100g from public.foods where id = 900001), 100.0::numeric(6,1), 'l''aliment A est intact');

select * from finish();
rollback;
