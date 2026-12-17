-- JAF-18 : pesées et courbe de poids — une pesée par jour et par utilisateur.
--
-- `measured_on` est le jour local choisi dans l'app (jamais déduit de `measured_at` en UTC).
-- Migration non destructive : aucune colonne ni table supprimée. Seuls les éventuels doublons
-- d'un même jour sont retirés (on garde la pesée la plus récente), comme le prévoit la règle
-- « la dernière pesée du jour remplace la précédente ».

alter table public.weigh_ins add column measured_on date;

comment on column public.weigh_ins.measured_on is
  'Jour local de la pesée (choisi par l''app). Une seule pesée par utilisateur et par jour.';

-- Pesées existantes : jour vu depuis la France (fuseau de l'utilisateur de Jafatan).
update public.weigh_ins
   set measured_on = (measured_at at time zone 'Europe/Paris')::date
 where measured_on is null;

-- Doublons d'un même jour : on garde la plus récente (puis le plus grand id en cas d'égalité).
delete from public.weigh_ins older
 using public.weigh_ins newer
 where newer.user_id = older.user_id
   and newer.measured_on = older.measured_on
   and (newer.measured_at, newer.id) > (older.measured_at, older.id);

-- Par défaut (client qui n'envoie pas le jour) : aujourd'hui vu depuis la France, comme
-- `measured_at` qui vaut `now()` par défaut.
alter table public.weigh_ins
  alter column measured_on set default ((now() at time zone 'Europe/Paris')::date);

alter table public.weigh_ins alter column measured_on set not null;

-- Une pesée par jour : cible de l'upsert `on_conflict=user_id,measured_on` de l'app.
alter table public.weigh_ins
  add constraint weigh_ins_user_measured_on_key unique (user_id, measured_on);

-- Mise à jour toujours limitée aux colonnes métier (jamais id, user_id ni created_at) :
-- l'upsert de l'app n'envoie que weight_kg, measured_on et measured_at.
grant update (weight_kg, measured_at, measured_on) on table public.weigh_ins to authenticated;
