-- JAF-30 : bilan hebdomadaire et ajustement automatique des besoins caloriques.
--
-- Règles :
--   * Les calculs (tendance, décision, pas de ±100 kcal, bornes) sont faits en code
--     (JafatanCore `WeeklyReview` et son portage `_shared/nutrition/weekly-review.ts`), jamais par
--     l'IA. La base garde les dernières barrières : ajustement borné à [−300 ; +300], pas de
--     ±100 kcal au plus, un bilan au plus tous les 7 jours.
--   * L'ajustement (profiles.calorie_adjustment_kcal) et l'historique (weekly_reviews) ne sont
--     écrits QUE par la fonction serveur weekly-review, via public.apply_weekly_review, exécutable
--     par service_role uniquement : aucun droit d'écriture pour authenticated sur ces données.
--   * L'ajustement est remis à 0 dès que l'objectif ou l'allure change (trigger).
--   * Aucun nom ni e-mail. RLS : chacun ne lit que ses propres bilans.
-- Migration non destructive : ajout d'une colonne, d'une table, d'un trigger et d'une fonction.

-- ---------------------------------------------------------------------------
-- profiles.calorie_adjustment_kcal
-- ---------------------------------------------------------------------------
alter table public.profiles
  add column calorie_adjustment_kcal integer not null default 0
  constraint profiles_calorie_adjustment_kcal_check check (calorie_adjustment_kcal between -300 and 300);

comment on column public.profiles.calorie_adjustment_kcal is
  'Ajustement calorique du bilan hebdomadaire (kcal/jour, −300 à +300). Écrit uniquement par apply_weekly_review.';

-- Le droit UPDATE de authenticated reste limité aux colonnes métier (JAF-4) : la nouvelle colonne
-- n'y est pas. Le droit INSERT, lui, portait sur toute la table : il est remplacé par un droit
-- limité aux colonnes envoyées par l'app (l'ajustement prend toujours sa valeur par défaut, 0).
revoke insert on table public.profiles from authenticated;
grant insert (id, weight_kg, height_cm, age_years, sex, activity, goal, pace, food_preferences, sport_preferences)
  on table public.profiles to authenticated;

-- Remise à 0 quand l'objectif ou l'allure change réellement.
create function public.reset_calorie_adjustment()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.goal is distinct from old.goal or new.pace is distinct from old.pace then
    new.calorie_adjustment_kcal := 0;
  end if;
  return new;
end;
$$;

revoke execute on function public.reset_calorie_adjustment() from public, anon, authenticated;

create trigger profiles_reset_calorie_adjustment
  before update of goal, pace on public.profiles
  for each row execute function public.reset_calorie_adjustment();

-- ---------------------------------------------------------------------------
-- weekly_reviews : historique des bilans
-- ---------------------------------------------------------------------------
create table public.weekly_reviews (
  id                    bigint generated always as identity primary key,
  user_id               uuid          not null references auth.users (id) on delete cascade,
  reviewed_on           date          not null,
  goal                  text          not null check (goal in ('loseWeight', 'gainMass')),
  trend_kg              numeric(5, 2) not null check (trend_kg between 30 and 300),
  previous_trend_kg     numeric(5, 2) not null check (previous_trend_kg between 30 and 300),
  change_kg             numeric(5, 2) not null,
  decision              text          not null check (decision in ('tooFast', 'stagnation', 'none')),
  delta_kcal            smallint      not null check (delta_kcal in (-100, 0, 100)),
  adjustment_after_kcal smallint      not null check (adjustment_after_kcal between -300 and 300),
  calories_kcal         integer       not null check (calories_kcal between 1 and 20000),
  message               text          not null check (char_length(message) between 1 and 2000),
  created_at            timestamptz   not null default now(),
  constraint weekly_reviews_user_reviewed_on_key unique (user_id, reviewed_on)
);

comment on table public.weekly_reviews is
  'Bilans hebdomadaires (JAF-30) : tendance du poids, décision calculée en code, ajustement et message.';

create index weekly_reviews_user_reviewed_on_idx on public.weekly_reviews (user_id, reviewed_on desc);

alter table public.weekly_reviews enable row level security;

create policy "weekly_reviews_select_own" on public.weekly_reviews
  for select to authenticated
  using ((select auth.uid()) = user_id);

-- Lecture seule pour authenticated ; aucune écriture directe (ni insert, ni update, ni delete).
revoke all on table public.weekly_reviews from anon, authenticated;
grant select on table public.weekly_reviews to authenticated;

-- ---------------------------------------------------------------------------
-- apply_weekly_review : enregistre un bilan en une transaction (service_role uniquement)
-- ---------------------------------------------------------------------------
-- SECURITY DEFINER car l'appelant (la fonction serveur, clé service_role) écrit des données que
-- l'utilisateur ne peut pas modifier lui-même. Contrôles :
--   * un bilan au plus tous les 7 jours (sinon 55000) ;
--   * l'objectif n'a pas changé depuis le calcul (sinon 40001) ;
--   * nouvel ajustement = ajustement actuel + p_delta_kcal, pas de ±100 au plus (sinon 22023) ;
--   * bornes des colonnes (−300..300, poids 30..300) en dernière barrière.
create function public.apply_weekly_review(
  p_user_id               uuid,
  p_reviewed_on           date,
  p_goal                  text,
  p_trend_kg              numeric,
  p_previous_trend_kg     numeric,
  p_change_kg             numeric,
  p_decision              text,
  p_delta_kcal            integer,
  p_adjustment_after_kcal integer,
  p_calories_kcal         integer,
  p_new_weight_kg         numeric,
  p_message               text
) returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_current_adjustment integer;
  v_current_goal       text;
  v_review_id          bigint;
begin
  if p_user_id is null or p_reviewed_on is null then
    raise exception 'apply_weekly_review : utilisateur et jour obligatoires' using errcode = '22023';
  end if;

  -- Verrou : deux bilans simultanés du même utilisateur passent l'un après l'autre.
  select calorie_adjustment_kcal, goal
    into v_current_adjustment, v_current_goal
    from public.profiles
   where id = p_user_id
     for update;
  if not found then
    raise exception 'apply_weekly_review : profil introuvable' using errcode = 'P0002';
  end if;

  if exists (
    select 1 from public.weekly_reviews
     where user_id = p_user_id
       and reviewed_on > p_reviewed_on - 7
  ) then
    raise exception 'apply_weekly_review : un bilan a déjà été fait ces 7 derniers jours' using errcode = '55000';
  end if;

  if v_current_goal is distinct from p_goal then
    raise exception 'apply_weekly_review : l''objectif a changé pendant le bilan' using errcode = '40001';
  end if;

  if p_delta_kcal is null or p_delta_kcal not in (-100, 0, 100)
     or p_adjustment_after_kcal is distinct from v_current_adjustment + p_delta_kcal then
    raise exception 'apply_weekly_review : ajustement incohérent' using errcode = '22023';
  end if;

  update public.profiles
     set calorie_adjustment_kcal = p_adjustment_after_kcal,
         weight_kg = coalesce(p_new_weight_kg, weight_kg)
   where id = p_user_id;

  insert into public.weekly_reviews
    (user_id, reviewed_on, goal, trend_kg, previous_trend_kg, change_kg, decision, delta_kcal,
     adjustment_after_kcal, calories_kcal, message)
  values
    (p_user_id, p_reviewed_on, p_goal, p_trend_kg, p_previous_trend_kg, p_change_kg, p_decision,
     p_delta_kcal, p_adjustment_after_kcal, p_calories_kcal, p_message)
  returning id into v_review_id;

  return v_review_id;
end;
$$;

comment on function public.apply_weekly_review(uuid, date, text, numeric, numeric, numeric, text, integer, integer, integer, numeric, text) is
  'Enregistre un bilan hebdomadaire calculé en code et met à jour l''ajustement et le poids du profil (service_role uniquement).';

revoke all on function public.apply_weekly_review(uuid, date, text, numeric, numeric, numeric, text, integer, integer, integer, numeric, text)
  from public, anon, authenticated;
grant execute on function public.apply_weekly_review(uuid, date, text, numeric, numeric, numeric, text, integer, integer, integer, numeric, text)
  to service_role;
