-- JAF-29 : groupe d'amis — création, invitation par code, réglages de partage.
--
-- Règles (décision JAF-14) :
--   * Par défaut rien n'est partagé. Deux réglages indépendants, désactivés au départ :
--     tendance du poids seulement (jamais le poids exact ni la variation en kg) et nombre de
--     séances réalisées dans la semaine. Le partage de recettes viendra avec JAF-34.
--   * Le pseudo affiché est choisi par l'utilisateur (2 à 30 caractères, sans « @ ») ; l'e-mail
--     n'est jamais lu ni renvoyé : aucune fonction ne touche aux colonnes de auth.users.
--   * Les écritures sur groups, group_members et group_invites passent UNIQUEMENT par les
--     fonctions ci-dessous (SECURITY DEFINER, search_path vide, tout filtré par auth.uid()).
--   * RLS : un membre ne lit que les groupes dont il fait partie et ses propres lignes de
--     membre ; la liste des autres membres (pseudo + réglages de partage) passe par
--     group_members_of(). Les données elles-mêmes (pesées, séances) restent protégées par leur
--     RLS existante : ce ticket n'ouvre aucun accès à celles d'un autre utilisateur.
--   * Bornes cohérentes avec JafatanCore (GroupInput) : nom de groupe 1 à 40 caractères, pseudo
--     2 à 30, code de 8 caractères de l'alphabet sans 0, O, 1 ni I.
--   * Migration non destructive : création de tables et de fonctions seulement.

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
create table public.groups (
  id         bigint      generated always as identity primary key,
  name       text        not null check (char_length(name) between 1 and 40 and name = btrim(name)),
  created_by uuid        references auth.users (id) on delete set null,
  created_at timestamptz not null default now()
);

comment on table public.groups is 'Groupe d''amis (nom choisi par ses membres, sans e-mail).';

create table public.group_members (
  group_id     bigint      not null references public.groups (id) on delete cascade,
  user_id      uuid        not null references auth.users (id) on delete cascade,
  -- Pseudo choisi par l'utilisateur, distinct de son e-mail.
  display_name text        not null check (char_length(display_name) between 2 and 30
                                           and display_name = btrim(display_name)
                                           and position('@' in display_name) = 0),
  joined_at    timestamptz not null default now(),
  primary key (group_id, user_id)
);

comment on table public.group_members is 'Membres d''un groupe d''amis, avec le pseudo affiché aux autres.';

create index group_members_user_idx on public.group_members (user_id);

create table public.group_invites (
  code       text        primary key check (code ~ '^[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{8}$'),
  group_id   bigint      not null references public.groups (id) on delete cascade,
  created_by uuid        references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '7 days'),
  max_uses   smallint    not null default 5 check (max_uses between 1 and 20),
  uses       smallint    not null default 0 check (uses >= 0),
  constraint group_invites_uses_within_max check (uses <= max_uses)
);

comment on table public.group_invites is 'Codes d''invitation à usage limité (5 usages, 7 jours). Lus et écrits par fonctions seulement.';

create index group_invites_group_idx on public.group_invites (group_id);

create table public.sharing_settings (
  user_id             uuid        primary key default auth.uid() references auth.users (id) on delete cascade,
  share_weight_trend  boolean     not null default false,
  share_workout_count boolean     not null default false,
  updated_at          timestamptz not null default now()
);

comment on table public.sharing_settings is
  'Ce que l''utilisateur partage avec ses groupes. Par défaut rien. Jamais le poids exact ni la variation en kg.';

create trigger sharing_settings_set_updated_at
  before update on public.sharing_settings
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Aides internes
-- ---------------------------------------------------------------------------

-- Vrai si l'utilisateur connecté est membre du groupe. SECURITY DEFINER : lit group_members sans
-- repasser par sa RLS (évite la récursion dans la politique de groups).
create function public.is_group_member(p_group_id bigint)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.group_members m
    where m.group_id = p_group_id and m.user_id = auth.uid()
  );
$$;

-- Pseudo normalisé (espaces retirés aux bords) ou erreur 23514.
create function public.normalized_display_name(p_display_name text)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_name text := btrim(coalesce(p_display_name, ''), E' \t\r\n');
begin
  if char_length(v_name) not between 2 and 30 or position('@' in v_name) > 0 then
    raise exception 'Pseudo invalide (2 à 30 caractères, sans e-mail)' using errcode = '23514';
  end if;
  return v_name;
end;
$$;

-- Un groupe sans membre est supprimé (dernier membre parti ou compte supprimé).
create function public.delete_empty_group()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (select 1 from public.group_members m where m.group_id = old.group_id) then
    delete from public.groups g where g.id = old.group_id;
  end if;
  return null;
end;
$$;

create trigger group_members_delete_empty_group
  after delete on public.group_members
  for each row execute function public.delete_empty_group();

-- ---------------------------------------------------------------------------
-- Fonctions appelées par l'app
-- ---------------------------------------------------------------------------

-- Crée un groupe et y ajoute l'appelant avec son pseudo. Renvoie l'identifiant du groupe.
create function public.create_group(p_name text, p_display_name text)
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid      uuid := auth.uid();
  v_name     text := btrim(coalesce(p_name, ''), E' \t\r\n');
  v_pseudo   text;
  v_group_id bigint;
begin
  if v_uid is null then
    raise exception 'create_group : utilisateur non authentifié' using errcode = '42501';
  end if;
  if char_length(v_name) not between 1 and 40 then
    raise exception 'Nom de groupe invalide (1 à 40 caractères)' using errcode = '23514';
  end if;
  v_pseudo := public.normalized_display_name(p_display_name);

  insert into public.groups (name, created_by) values (v_name, v_uid)
  returning id into v_group_id;
  insert into public.group_members (group_id, user_id, display_name)
  values (v_group_id, v_uid, v_pseudo);
  return v_group_id;
end;
$$;

-- Crée un code d'invitation (8 caractères tirés au hasard côté serveur, 5 usages, 7 jours).
-- Réservé aux membres du groupe : sinon « introuvable » (P0002), sans dire si le groupe existe.
create function public.create_group_invite(p_group_id bigint)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v_uid   uuid := auth.uid();
  v_bytes bytea;
  v_code  text;
  v_try   int := 0;
  v_i     int;
begin
  if v_uid is null then
    raise exception 'create_group_invite : utilisateur non authentifié' using errcode = '42501';
  end if;
  if not public.is_group_member(p_group_id) then
    raise exception 'Groupe introuvable' using errcode = 'P0002';
  end if;

  loop
    v_try := v_try + 1;
    if v_try > 10 then
      raise exception 'create_group_invite : impossible de tirer un code libre' using errcode = '55000';
    end if;
    -- Octets aléatoires de gen_random_uuid() (v4) ; les octets 6 et 8 portent la version et la
    -- variante, on ne les utilise pas. 32 symboles : modulo sans biais.
    v_bytes := decode(replace(gen_random_uuid()::text, '-', ''), 'hex');
    v_code := '';
    foreach v_i in array array[0, 1, 2, 3, 4, 5, 7, 9] loop
      v_code := v_code || substr(v_alphabet, (get_byte(v_bytes, v_i) % 32) + 1, 1);
    end loop;
    begin
      insert into public.group_invites (code, group_id, created_by)
      values (v_code, p_group_id, v_uid);
      return v_code;
    exception when unique_violation then
      -- Collision (très improbable) : on retire un nouveau code.
      null;
    end;
  end loop;
end;
$$;

-- Rejoint un groupe avec un code. Code inconnu, expiré ou épuisé : même erreur 22023
-- « Code invalide ou expiré » (aucune information sur la raison). Déjà membre : renvoie le
-- groupe sans consommer d'usage.
create function public.join_group(p_code text, p_display_name text)
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid    uuid := auth.uid();
  v_code   text := upper(regexp_replace(coalesce(p_code, ''), '[\s-]', '', 'g'));
  v_pseudo text;
  v_invite public.group_invites%rowtype;
begin
  if v_uid is null then
    raise exception 'join_group : utilisateur non authentifié' using errcode = '42501';
  end if;
  v_pseudo := public.normalized_display_name(p_display_name);

  -- Verrou : deux personnes qui utilisent le dernier usage en même temps ne passent pas toutes les deux.
  select * into v_invite from public.group_invites i where i.code = v_code for update;
  if not found or v_invite.expires_at <= now() then
    raise exception 'Code invalide ou expiré' using errcode = '22023';
  end if;

  if exists (select 1 from public.group_members m
             where m.group_id = v_invite.group_id and m.user_id = v_uid) then
    return v_invite.group_id;
  end if;

  if v_invite.uses >= v_invite.max_uses then
    raise exception 'Code invalide ou expiré' using errcode = '22023';
  end if;

  update public.group_invites i set uses = i.uses + 1 where i.code = v_invite.code;
  insert into public.group_members (group_id, user_id, display_name)
  values (v_invite.group_id, v_uid, v_pseudo);
  return v_invite.group_id;
end;
$$;

-- Quitte un groupe (sa propre ligne seulement). Le groupe vide est supprimé par le trigger.
create function public.leave_group(p_group_id bigint)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'leave_group : utilisateur non authentifié' using errcode = '42501';
  end if;
  delete from public.group_members m where m.group_id = p_group_id and m.user_id = v_uid;
end;
$$;

-- Membres d'un groupe dont l'appelant fait partie : pseudo et réglages de partage, rien d'autre
-- (ni e-mail ni aucune colonne de auth.users). Non-membre : résultat vide.
create function public.group_members_of(p_group_id bigint)
returns table (
  user_id             uuid,
  display_name        text,
  share_weight_trend  boolean,
  share_workout_count boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  select m.user_id,
         m.display_name,
         coalesce(s.share_weight_trend, false),
         coalesce(s.share_workout_count, false)
  from public.group_members m
  left join public.sharing_settings s on s.user_id = m.user_id
  where m.group_id = p_group_id
    and auth.uid() is not null
    and public.is_group_member(p_group_id)
  order by m.joined_at, m.display_name;
$$;

-- ---------------------------------------------------------------------------
-- RLS
-- ---------------------------------------------------------------------------
alter table public.groups           enable row level security;
alter table public.group_members    enable row level security;
alter table public.group_invites    enable row level security;
alter table public.sharing_settings enable row level security;

create policy "groups_select_member" on public.groups
  for select to authenticated
  using (public.is_group_member(id));

create policy "group_members_select_own" on public.group_members
  for select to authenticated
  using ((select auth.uid()) = user_id);

-- group_invites : aucune politique, donc aucune ligne lisible ni modifiable en direct.

create policy "sharing_settings_select_own" on public.sharing_settings
  for select to authenticated
  using ((select auth.uid()) = user_id);

create policy "sharing_settings_insert_own" on public.sharing_settings
  for insert to authenticated
  with check ((select auth.uid()) = user_id);

create policy "sharing_settings_update_own" on public.sharing_settings
  for update to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

create policy "sharing_settings_delete_own" on public.sharing_settings
  for delete to authenticated
  using ((select auth.uid()) = user_id);

-- ---------------------------------------------------------------------------
-- Droits : rien pour anon. Lecture seule de groups et group_members (écritures par fonctions),
-- aucun accès direct à group_invites. sharing_settings : CRUD de sa ligne, mise à jour limitée
-- aux deux réglages (upsert de l'app sans user_id, comme JAF-12 et JAF-18).
-- ---------------------------------------------------------------------------
revoke all on table public.groups, public.group_members, public.group_invites, public.sharing_settings
  from anon, authenticated;

grant select on table public.groups, public.group_members to authenticated;
grant select, insert, delete on table public.sharing_settings to authenticated;
grant update (share_weight_trend, share_workout_count) on table public.sharing_settings to authenticated;

revoke execute on function public.is_group_member(bigint) from public, anon;
grant execute on function public.is_group_member(bigint) to authenticated;
revoke execute on function public.normalized_display_name(text) from public, anon, authenticated;
revoke execute on function public.delete_empty_group() from public, anon, authenticated;

revoke execute on function public.create_group(text, text) from public, anon;
revoke execute on function public.create_group_invite(bigint) from public, anon;
revoke execute on function public.join_group(text, text) from public, anon;
revoke execute on function public.leave_group(bigint) from public, anon;
revoke execute on function public.group_members_of(bigint) from public, anon;

grant execute on function public.create_group(text, text) to authenticated;
grant execute on function public.create_group_invite(bigint) to authenticated;
grant execute on function public.join_group(text, text) to authenticated;
grant execute on function public.leave_group(bigint) to authenticated;
grant execute on function public.group_members_of(bigint) to authenticated;
