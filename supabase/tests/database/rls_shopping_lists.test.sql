-- JAF-27 : tests pgTAP du schéma et de la RLS des listes de courses.
-- Lancés en CI par `supabase test db`. Tout est fait dans une transaction annulée à la fin.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select plan(31);

-- ---------------------------------------------------------------------------
-- Structure
-- ---------------------------------------------------------------------------
select has_table('public', 'shopping_lists', 'la table shopping_lists existe');
select columns_are('public', 'shopping_lists',
  array['id', 'user_id', 'shopping_date', 'days', 'items', 'updated_at', 'created_at'],
  'colonnes attendues, sans nom ni e-mail');
select col_type_is('public', 'shopping_lists', 'items', 'jsonb', 'items est un jsonb');
select col_type_is('public', 'shopping_lists', 'shopping_date', 'date', 'shopping_date est une date');
select ok((select relrowsecurity from pg_class where oid = 'public.shopping_lists'::regclass), 'RLS activée sur shopping_lists');
select is(
  (select count(*)::int from pg_policies where schemaname = 'public' and tablename = 'shopping_lists'),
  4, 'quatre politiques (lecture, ajout, modification, suppression)');
select has_index('public', 'shopping_lists', 'shopping_lists_user_updated_idx', 'index (user_id, updated_at desc)');

-- ---------------------------------------------------------------------------
-- Données de test (en tant que postgres, la RLS ne s'applique pas)
-- ---------------------------------------------------------------------------
insert into auth.users (id, aud, role) values
  ('11111111-1111-1111-1111-111111111111', 'authenticated', 'authenticated'),
  ('22222222-2222-2222-2222-222222222222', 'authenticated', 'authenticated');

insert into public.shopping_lists (id, user_id, shopping_date, days, items) values
  ('aaaaaaaa-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', '2026-12-21', 7,
   '[{"id": "food-1-mass", "food_id": 1, "name": "Riz", "quantity": 500, "unit": "g", "aisle": "grocery", "checked": false, "manual": false}]'),
  ('bbbbbbbb-0000-0000-0000-000000000002', '22222222-2222-2222-2222-222222222222', '2026-12-22', 3, '[]');

-- ---------------------------------------------------------------------------
-- Contraintes
-- ---------------------------------------------------------------------------
select throws_ok(
  $$ insert into public.shopping_lists (user_id, shopping_date, days) values ('11111111-1111-1111-1111-111111111111', '2026-12-21', 0) $$,
  '23514', null, '0 jour est refusé');
select throws_ok(
  $$ insert into public.shopping_lists (user_id, shopping_date, days) values ('11111111-1111-1111-1111-111111111111', '2026-12-21', 15) $$,
  '23514', null, '15 jours sont refusés');
select lives_ok(
  $$ insert into public.shopping_lists (user_id, shopping_date, days) values ('11111111-1111-1111-1111-111111111111', '2026-12-21', 14) $$,
  '14 jours sont acceptés');
select throws_ok(
  $$ insert into public.shopping_lists (user_id, shopping_date, days, items) values ('11111111-1111-1111-1111-111111111111', '2026-12-21', 7, '{"a": 1}') $$,
  '23514', null, 'items doit être un tableau');
select throws_ok(
  $$ insert into public.shopping_lists (user_id, shopping_date, days, items)
     values ('11111111-1111-1111-1111-111111111111', '2026-12-21', 7,
             (select jsonb_agg(jsonb_build_object('id', i)) from generate_series(1, 301) i)) $$,
  '23514', null, 'plus de 300 articles sont refusés');
delete from public.shopping_lists where days = 14;

-- ---------------------------------------------------------------------------
-- Utilisateur B connecté : ne voit et ne touche rien de A
-- ---------------------------------------------------------------------------
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}', true);

select results_eq('select id from public.shopping_lists',
  $$ values ('bbbbbbbb-0000-0000-0000-000000000002'::uuid) $$, 'B ne voit que sa liste');
select is_empty(
  $$ update public.shopping_lists set items = '[]' where id = 'aaaaaaaa-0000-0000-0000-000000000001' returning id $$,
  'B ne peut pas modifier la liste de A');
select is_empty(
  $$ delete from public.shopping_lists where id = 'aaaaaaaa-0000-0000-0000-000000000001' returning id $$,
  'B ne peut pas supprimer la liste de A');
select throws_ok(
  $$ insert into public.shopping_lists (user_id, shopping_date, days) values ('11111111-1111-1111-1111-111111111111', '2026-12-21', 7) $$,
  '42501', null, 'B ne peut pas créer une liste au nom de A');
select throws_ok(
  $$ insert into public.shopping_lists (id, shopping_date, days) values ('aaaaaaaa-0000-0000-0000-000000000001', '2026-12-21', 7) $$,
  '23505', null, 'B ne peut pas réutiliser l''identifiant de la liste de A');
select throws_ok(
  $$ update public.shopping_lists set user_id = '11111111-1111-1111-1111-111111111111' where id = 'bbbbbbbb-0000-0000-0000-000000000002' $$,
  '42501', null, 'B ne peut pas donner sa liste à A (colonne user_id non modifiable)');
select throws_ok(
  $$ update public.shopping_lists set id = gen_random_uuid() where id = 'bbbbbbbb-0000-0000-0000-000000000002' $$,
  '42501', null, 'B ne peut pas changer l''identifiant de sa liste');

-- Écritures sur ses propres données : autorisées.
select lives_ok(
  $$ update public.shopping_lists
     set items = '[{"id": "manual-1", "name": "Pain", "aisle": "grocery", "checked": true, "manual": true}]',
         updated_at = '2026-12-22 08:00:00+00'
     where id = 'bbbbbbbb-0000-0000-0000-000000000002' $$,
  'B peut cocher un article de sa liste');
select is(
  (select (items -> 0 ->> 'checked')::boolean from public.shopping_lists where id = 'bbbbbbbb-0000-0000-0000-000000000002'),
  true, 'la case cochée de B est enregistrée');
select lives_ok(
  $$ insert into public.shopping_lists (id, shopping_date, days, updated_at)
     values ('bbbbbbbb-0000-0000-0000-000000000003', '2026-12-29', 5, '2026-12-23 08:00:00+00') $$,
  'B peut créer une liste (user_id par défaut = auth.uid())');
select is(
  (select user_id from public.shopping_lists where id = 'bbbbbbbb-0000-0000-0000-000000000003'),
  '22222222-2222-2222-2222-222222222222'::uuid, 'la nouvelle liste appartient à B');
select results_eq(
  'select id from public.shopping_lists order by updated_at desc limit 1',
  $$ values ('bbbbbbbb-0000-0000-0000-000000000003'::uuid) $$, 'la dernière liste modifiée vient en premier');
select lives_ok(
  $$ delete from public.shopping_lists where id = 'bbbbbbbb-0000-0000-0000-000000000003' $$,
  'B peut supprimer sa liste');

-- ---------------------------------------------------------------------------
-- Utilisateur A connecté : sa liste est intacte
-- ---------------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);

select results_eq('select id from public.shopping_lists',
  $$ values ('aaaaaaaa-0000-0000-0000-000000000001'::uuid) $$, 'A ne voit que sa liste');
select is(
  (select jsonb_array_length(items) from public.shopping_lists where id = 'aaaaaaaa-0000-0000-0000-000000000001'),
  1, 'la liste de A n''a pas été modifiée par B');

-- ---------------------------------------------------------------------------
-- Visiteur non connecté (anon) : aucun accès
-- ---------------------------------------------------------------------------
reset role;
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);

select throws_ok('select * from public.shopping_lists', '42501', null, 'anon ne peut pas lire shopping_lists');
select throws_ok(
  $$ insert into public.shopping_lists (shopping_date, days) values ('2026-12-21', 7) $$,
  '42501', null, 'anon ne peut pas créer de liste');

-- ---------------------------------------------------------------------------
-- Suppression du compte : cascade sur les listes
-- ---------------------------------------------------------------------------
reset role;
delete from auth.users where id = '11111111-1111-1111-1111-111111111111';
select is(
  (select count(*)::int from public.shopping_lists where user_id = '11111111-1111-1111-1111-111111111111'),
  0, 'supprimer le compte de A supprime ses listes de courses');
select is(
  (select count(*)::int from public.shopping_lists where user_id = '22222222-2222-2222-2222-222222222222'),
  1, 'la liste de B est conservée');

select * from finish();
rollback;
