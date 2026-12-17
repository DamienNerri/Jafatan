-- JAF-29 : tests pgTAP des groupes d'amis, des codes d'invitation et des réglages de partage.
-- Lancés en CI par `supabase test db`. Tout est fait dans une transaction annulée à la fin.
--
-- Utilisateurs : A crée le groupe, B le rejoint, C reste dehors puis entre, D arrive trop tard.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select plan(69);

-- ---------------------------------------------------------------------------
-- Structure (16 tests)
-- ---------------------------------------------------------------------------
select has_table('public', 'groups', 'la table groups existe');
select has_table('public', 'group_members', 'la table group_members existe');
select has_table('public', 'group_invites', 'la table group_invites existe');
select has_table('public', 'sharing_settings', 'la table sharing_settings existe');

select columns_are('public', 'groups', array['id', 'name', 'created_by', 'created_at'],
  'groups : colonnes attendues, sans e-mail');
select columns_are('public', 'group_members', array['group_id', 'user_id', 'display_name', 'joined_at'],
  'group_members : pseudo choisi, sans e-mail');
select columns_are('public', 'group_invites',
  array['code', 'group_id', 'created_by', 'created_at', 'expires_at', 'max_uses', 'uses'],
  'group_invites : colonnes attendues');
select columns_are('public', 'sharing_settings',
  array['user_id', 'share_weight_trend', 'share_workout_count', 'updated_at'],
  'sharing_settings : deux réglages seulement (jamais le poids exact)');

select ok((select relrowsecurity from pg_class where oid = 'public.groups'::regclass), 'RLS activée sur groups');
select ok((select relrowsecurity from pg_class where oid = 'public.group_members'::regclass), 'RLS activée sur group_members');
select ok((select relrowsecurity from pg_class where oid = 'public.group_invites'::regclass), 'RLS activée sur group_invites');
select ok((select relrowsecurity from pg_class where oid = 'public.sharing_settings'::regclass), 'RLS activée sur sharing_settings');

select is((select count(*)::int from pg_policies where schemaname = 'public' and tablename = 'group_invites'),
  0, 'group_invites : aucune politique (accès par fonctions seulement)');
select is((select count(*)::int from pg_policies where schemaname = 'public' and tablename = 'sharing_settings'),
  4, 'sharing_settings : quatre politiques');

select is(
  (select array_agg(n order by n) from unnest(
     (select proargnames from pg_proc where oid = 'public.group_members_of(bigint)'::regprocedure)) n
   where n <> 'p_group_id'),
  array['display_name', 'share_weight_trend', 'share_workout_count', 'user_id'],
  'group_members_of ne renvoie que pseudo, identifiant et réglages (aucun e-mail)');
select ok(
  (select bool_and(prosecdef and proconfig @> array['search_path=""'])
   from pg_proc where oid in ('public.create_group(text, text)'::regprocedure,
                              'public.create_group_invite(bigint)'::regprocedure,
                              'public.join_group(text, text)'::regprocedure,
                              'public.leave_group(bigint)'::regprocedure,
                              'public.group_members_of(bigint)'::regprocedure)),
  'fonctions SECURITY DEFINER avec search_path vide');

-- ---------------------------------------------------------------------------
-- Données de test (en tant que postgres, la RLS ne s'applique pas)
-- ---------------------------------------------------------------------------
insert into auth.users (id, aud, role, email) values
  ('11111111-1111-1111-1111-111111111111', 'authenticated', 'authenticated', 'a@exemple.fr'),
  ('22222222-2222-2222-2222-222222222222', 'authenticated', 'authenticated', 'b@exemple.fr'),
  ('33333333-3333-3333-3333-333333333333', 'authenticated', 'authenticated', 'c@exemple.fr'),
  ('44444444-4444-4444-4444-444444444444', 'authenticated', 'authenticated', 'd@exemple.fr');

-- Données privées de A, qui doivent rester invisibles pour les membres de son groupe.
insert into public.weigh_ins (user_id, weight_kg) values ('11111111-1111-1111-1111-111111111111', 82.4);
insert into public.workout_plans (user_id, week_start) values ('11111111-1111-1111-1111-111111111111', '2026-12-21');

set local role authenticated;

-- ---------------------------------------------------------------------------
-- A crée le groupe (14 tests)
-- ---------------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);

select lives_ok(
  $$ select set_config('jaf.group_id', public.create_group('  Les Jaffas ', ' Dam ')::text, true) $$,
  'A crée un groupe');
select results_eq('select name from public.groups', $$ values ('Les Jaffas'::text) $$,
  'A voit son groupe (nom sans espaces aux bords)');
select results_eq('select display_name from public.group_members', $$ values ('Dam'::text) $$,
  'A est membre avec son pseudo nettoyé');
select throws_ok($$ select public.create_group('   ', 'Dam') $$, '23514', null,
  'un nom de groupe vide est refusé');
select throws_ok($$ select public.create_group(repeat('a', 41), 'Dam') $$, '23514', null,
  'un nom de groupe de 41 caractères est refusé');
select throws_ok($$ select public.create_group('Club', 'dam@exemple.fr') $$, '23514', null,
  'un e-mail comme pseudo est refusé');
select throws_ok($$ select public.create_group('Club', 'D') $$, '23514', null,
  'un pseudo d''un caractère est refusé');
select throws_ok(
  $$ insert into public.group_members (group_id, user_id, display_name)
     values (current_setting('jaf.group_id')::bigint, '11111111-1111-1111-1111-111111111111', 'Dam2') $$,
  '42501', null, 'insertion directe dans group_members refusée');
select throws_ok($$ insert into public.groups (name) values ('Pirate') $$, '42501', null,
  'insertion directe dans groups refusée');
select throws_ok('select * from public.group_invites', '42501', null,
  'lecture directe des codes d''invitation refusée');

select lives_ok(
  $$ select set_config('jaf.code', public.create_group_invite(current_setting('jaf.group_id')::bigint), true) $$,
  'A crée un code d''invitation');
select matches(current_setting('jaf.code'), '^[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{8}$',
  'le code fait 8 caractères, sans 0, O, 1 ni I');

select results_eq(
  $$ select share_weight_trend, share_workout_count
     from public.group_members_of(current_setting('jaf.group_id')::bigint) $$,
  $$ values (false, false) $$,
  'par défaut, rien n''est partagé');

-- Upsert de l'app : sans user_id (auth.uid() par défaut), seulement les réglages.
select lives_ok(
  $$ insert into public.sharing_settings (share_weight_trend, share_workout_count) values (true, false)
     on conflict (user_id) do update
       set share_weight_trend = excluded.share_weight_trend,
           share_workout_count = excluded.share_workout_count $$,
  'A active le partage de la tendance du poids');

-- ---------------------------------------------------------------------------
-- C, hors du groupe, ne voit rien (6 tests)
-- ---------------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"33333333-3333-3333-3333-333333333333","role":"authenticated"}', true);

select is_empty('select id from public.groups', 'un non-membre ne voit pas le groupe');
select is_empty($$ select * from public.group_members_of(current_setting('jaf.group_id')::bigint) $$,
  'un non-membre ne voit pas les membres');
select is_empty('select user_id from public.group_members', 'un non-membre ne voit aucune ligne de membre');
select is_empty('select user_id from public.sharing_settings', 'un non-membre ne voit pas les réglages de A');
select throws_ok($$ select public.create_group_invite(current_setting('jaf.group_id')::bigint) $$,
  'P0002', null, 'un non-membre ne peut pas créer de code pour le groupe');
select lives_ok($$ select public.leave_group(current_setting('jaf.group_id')::bigint) $$,
  'quitter un groupe dont on n''est pas membre ne fait rien (vérifié plus bas)');

-- ---------------------------------------------------------------------------
-- B rejoint avec le code (11 tests)
-- ---------------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}', true);

select lives_ok(
  $$ select public.join_group(lower(substr(current_setting('jaf.code'), 1, 4)) || ' '
                              || substr(current_setting('jaf.code'), 5), 'Béa') $$,
  'B rejoint avec le code (minuscules et espace acceptés)');
select results_eq('select name from public.groups', $$ values ('Les Jaffas'::text) $$,
  'B voit le groupe');
select set_eq(
  $$ select display_name, share_weight_trend, share_workout_count
     from public.group_members_of(current_setting('jaf.group_id')::bigint) $$,
  $$ values ('Dam'::text, true, false), ('Béa'::text, false, false) $$,
  'B voit le pseudo de A et ce que A a choisi de partager (ordre d''arrivée non testé : même horloge dans la transaction)');
select results_eq('select user_id from public.group_members',
  $$ values ('22222222-2222-2222-2222-222222222222'::uuid) $$,
  'B ne lit en direct que sa propre ligne de membre');
select is_empty($$ select user_id from public.sharing_settings
                   where user_id = '11111111-1111-1111-1111-111111111111' $$,
  'B ne lit pas en direct la ligne de réglages de A');
select is_empty($$ update public.sharing_settings set share_workout_count = true
                   where user_id = '11111111-1111-1111-1111-111111111111' returning user_id $$,
  'B ne peut pas modifier les réglages de A');
select is_empty($$ select id from public.weigh_ins where user_id = '11111111-1111-1111-1111-111111111111' $$,
  'B ne lit toujours pas les pesées de A');
select is_empty($$ select id from public.workout_plans where user_id = '11111111-1111-1111-1111-111111111111' $$,
  'B ne lit toujours pas les séances de A');
select throws_ok(
  $$ delete from public.group_members where user_id = '11111111-1111-1111-1111-111111111111' $$,
  '42501', null, 'B ne peut pas exclure A en direct');
select is(
  public.join_group(current_setting('jaf.code'), 'Béa'), current_setting('jaf.group_id')::bigint,
  'rejoindre deux fois renvoie le même groupe');
select throws_ok($$ select public.join_group('ZZZZZZZZ', 'Béa') $$, '22023', 'Code invalide ou expiré',
  'un code inconnu est refusé');

-- ---------------------------------------------------------------------------
-- Codes expirés, épuisés, inconnus (8 tests)
-- ---------------------------------------------------------------------------
reset role;
select is((select uses::int from public.group_invites where code = current_setting('jaf.code')), 1,
  'rejoindre deux fois ne consomme qu''un usage');
select is((select count(*)::int from public.group_members where group_id = current_setting('jaf.group_id')::bigint),
  2, 'leave_group d''un non-membre n''a retiré personne');
insert into public.group_invites (code, group_id, expires_at) values
  ('EXPRDAAA', current_setting('jaf.group_id')::bigint, now() - interval '1 minute');
insert into public.group_invites (code, group_id, uses, max_uses) values
  ('FULLAAAA', current_setting('jaf.group_id')::bigint, 5, 5);
update public.group_invites set uses = 4 where code = current_setting('jaf.code');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"33333333-3333-3333-3333-333333333333","role":"authenticated"}', true);
select throws_ok($$ select public.join_group('EXPRDAAA', 'Cécile') $$, '22023', 'Code invalide ou expiré',
  'un code expiré est refusé (même message)');
select throws_ok($$ select public.join_group('FULLAAAA', 'Cécile') $$, '22023', 'Code invalide ou expiré',
  'un code épuisé est refusé (même message)');
select throws_ok($$ select public.join_group(current_setting('jaf.code'), 'cecile@exemple.fr') $$, '23514', null,
  'un e-mail comme pseudo est refusé à l''entrée');
select lives_ok($$ select public.join_group(current_setting('jaf.code'), 'Cécile') $$,
  'C utilise le 5e et dernier usage du code');

select set_config('request.jwt.claims', '{"sub":"44444444-4444-4444-4444-444444444444","role":"authenticated"}', true);
select throws_ok($$ select public.join_group(current_setting('jaf.code'), 'Dédé') $$, '22023', 'Code invalide ou expiré',
  'au-delà de 5 usages, le code est refusé');
select is_empty('select id from public.groups', 'D, refusé, ne voit pas le groupe');

-- ---------------------------------------------------------------------------
-- Quitter (5 tests)
-- ---------------------------------------------------------------------------
select lives_ok($$ select set_config('jaf.solo_id', public.create_group('Solo', 'Dédé')::text, true) $$,
  'D crée un groupe seul');
select lives_ok($$ select public.leave_group(current_setting('jaf.solo_id')::bigint) $$,
  'D quitte son groupe');

select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}', true);
select lives_ok($$ select public.leave_group(current_setting('jaf.group_id')::bigint) $$, 'B quitte le groupe');
select is_empty('select id from public.groups', 'après avoir quitté, B ne voit plus le groupe');
select is_empty($$ select * from public.group_members_of(current_setting('jaf.group_id')::bigint) $$,
  'après avoir quitté, B ne voit plus les membres');

-- ---------------------------------------------------------------------------
-- Visiteur non connecté (anon) : aucun accès (6 tests)
-- ---------------------------------------------------------------------------
reset role;
select is((select count(*)::int from public.groups where id = current_setting('jaf.solo_id')::bigint), 0,
  'le dernier membre parti, le groupe est supprimé');

set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
select throws_ok('select * from public.groups', '42501', null, 'anon ne peut pas lire groups');
select throws_ok('select * from public.sharing_settings', '42501', null, 'anon ne peut pas lire sharing_settings');
select throws_ok($$ select public.create_group('Club', 'Anon') $$, '42501', null, 'anon ne peut pas créer de groupe');
select throws_ok($$ select public.join_group('ZZZZZZZZ', 'Anon') $$, '42501', null, 'anon ne peut pas rejoindre');
select throws_ok($$ select * from public.group_members_of(1) $$, '42501', null, 'anon ne peut pas lister des membres');

-- ---------------------------------------------------------------------------
-- Suppression du compte de A : cascade (3 tests)
-- ---------------------------------------------------------------------------
reset role;
delete from auth.users where id = '11111111-1111-1111-1111-111111111111';
select lives_ok('set constraints all immediate', 'les contraintes différées passent après la suppression');
select is(
  (select (select count(*) from public.group_members where user_id = '11111111-1111-1111-1111-111111111111')
        + (select count(*) from public.sharing_settings where user_id = '11111111-1111-1111-1111-111111111111'))::int,
  0, 'supprimer le compte de A efface ses adhésions et ses réglages');
select results_eq(
  $$ select g.name, m.display_name from public.groups g join public.group_members m on m.group_id = g.id $$,
  $$ values ('Les Jaffas'::text, 'Cécile'::text) $$,
  'le groupe reste pour C, son dernier membre');

select * from finish();
rollback;
