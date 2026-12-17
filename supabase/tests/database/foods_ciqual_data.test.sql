-- JAF-41 : tests pgTAP des données Ciqual de la table foods
-- (migration générée 20261217000000_foods_ciqual_data.sql).
-- Lancés en CI par `supabase test db`. Tout est fait dans une transaction annulée à la fin.
-- Les valeurs attendues sont recopiées de la migration générée (valeurs du fichier Ciqual 2020).
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select plan(9);

select cmp_ok(
  (select count(*)::int from public.foods where source like 'Ciqual%'), '>=', 150,
  'au moins 150 aliments Ciqual');
select is(
  (select count(*)::int from public.foods where source = 'Ciqual 2020 (ANSES)'), 290,
  'les 290 aliments retenus de la sélection sont importés');

-- Trois aliments connus : valeurs pour 100 g du fichier Ciqual 2020.
select results_eq(
  $$ select name, aisle, kcal_per_100g, protein_g_per_100g, carbs_g_per_100g, fat_g_per_100g
     from public.foods where id = 22000 $$,
  $$ values ('Oeuf, cru'::text, 'dairyEggs'::text, 140.0::numeric(6,1), 12.70::numeric(5,2), 0.27::numeric(5,2), 9.83::numeric(5,2)) $$,
  'oeuf cru (22000)');
select results_eq(
  $$ select name, aisle, kcal_per_100g, protein_g_per_100g, carbs_g_per_100g, fat_g_per_100g
     from public.foods where id = 36017 $$,
  $$ values ('Poulet, filet, sans peau, cru'::text, 'meatFish'::text, 110.0::numeric(6,1), 23.40::numeric(5,2), 0.00::numeric(5,2), 1.50::numeric(5,2)) $$,
  'filet de poulet cru (36017)');
select results_eq(
  $$ select name, aisle, kcal_per_100g, protein_g_per_100g, carbs_g_per_100g, fat_g_per_100g
     from public.foods where id = 9810 $$,
  $$ values ('Pâtes sèches standard, crues'::text, 'grocery'::text, 336.0::numeric(6,1), 11.50::numeric(5,2), 65.80::numeric(5,2), 1.79::numeric(5,2)) $$,
  'pâtes sèches crues (9810)');

-- Aliment écarté (énergie hors des bornes de la table) : absent.
select is((select count(*)::int from public.foods where id = 17440), 0, 'l''huile de tournesol (901 kcal) est écartée');

-- Aucun poids unitaire ni densité sans source documentée.
select is(
  (select count(*)::int from public.foods where source like 'Ciqual 2020%' and (unit_weight_g is not null or density_g_per_ml is not null)),
  0, 'aucun poids unitaire ni densité renseigné');

-- Idempotence : rejouer l'insert ne change ni le nombre de lignes ni les valeurs.
insert into public.foods (id, name, aisle, kcal_per_100g, protein_g_per_100g, carbs_g_per_100g,
                          fat_g_per_100g, unit_weight_g, density_g_per_ml, source)
values (22000, 'Oeuf, cru', 'dairyEggs', 1.0, 0, 0, 0, null, null, 'Ciqual 2020 (ANSES)')
on conflict (id) do nothing;
select is(
  (select count(*)::int from public.foods where source = 'Ciqual 2020 (ANSES)'), 290,
  'rejouer l''insert n''ajoute aucune ligne');
select is(
  (select kcal_per_100g from public.foods where id = 22000), 140.0::numeric(6,1),
  'rejouer l''insert ne modifie pas un aliment existant');

select * from finish();
rollback;
