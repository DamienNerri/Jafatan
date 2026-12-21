# API utilisée par l'application

L'app est branchée sur l'API **BuildYourFuture** (projet `BUildYourFuture-API`, FastAPI).
La référence des endpoints est côté API : `docs/FRONTEND_API.md` et le Swagger `{BASE_URL}/docs`.

Ce fichier garde :

- la correspondance **écran → endpoint → code Dart** ;
- les **demandes** encore à faire côté API.

**À tenir à jour** : tout besoin de l'app que l'API ne couvre pas encore est ajouté dans « Demandes ouvertes », avec un mock côté app en attendant.

## Configuration de l'app

| Sujet | Règle |
| --- | --- |
| URL et clé | `flutter run --dart-define-from-file=config/dev.json` (`API_BASE_URL`, `API_KEY` = `APP_AUTH_KEY` de l'API). `config/dev.json` est ignoré par git ; modèle : `config/dev.example.json`. |
| URL par défaut | `http://localhost:8000` (simulateur iOS) ou `http://10.0.2.2:8000` (émulateur Android). Téléphone réel : IP de la machine sur le réseau local. |
| Authentification | En-tête `X-API-Key` (identifie l'app). Pas encore de comptes : le `profile_id` créé à l'inscription est gardé sur le téléphone (`shared_preferences`). |
| Erreurs | `ApiException.message` est toujours affichable : texte français du serveur pour 404 / 409 / 429 / 502 / 503, message générique sinon. |
| HTTP en clair | Autorisé seulement pour le développement : `usesCleartextTraffic` dans le manifeste Android *debug*, `NSAllowsLocalNetworking` sur iOS. |

## Correspondance écrans → API

| Écran | Endpoint | Code Dart |
| --- | --- | --- |
| Inscription | `POST /profiles`, `POST …/weights`, `POST …/equipment`, `POST …/recurring-activities`, puis `POST …/training-plans/generate` et `POST …/nutrition-plans/generate` | `OnboardingSubmitter` (`lib/features/onboarding/data/`) |
| Accueil : en-tête, objectif de poids | `GET /profiles/{id}` | `ProfileRepository` |
| Accueil : séances de la semaine | `GET …/workout-sessions?date_from&date_to`, `GET …/recurring-activities` (heure des créneaux fixes) | `TrainingRepository` |
| Accueil : repas de la semaine, recette | `GET …/meals?date_from&date_to` (recette incluse) ; `GET …/recipes/{id}` pour un lien direct | `NutritionRepository` |
| Accueil : suivi des programmes | `GET …/generation-jobs`, `GET …/training-plans/active`, `GET …/nutrition-plans/active`, `POST …/generate`, `POST …/{plan}/next-week` | `GenerationRepository`, `PlanStatesNotifier` |
| Suivi du poids, bouton « Pesée » | `GET …/weights`, `POST …/weights` (409 → `PATCH …/weights/{id}`) | `WeightRepository` |
| Liste de courses | `GET …/shopping-list?date_from&date_to` (dernier jour inclus) | `ShoppingRepository` |
| « Envoyer à ma sœur » | `POST …/shopping-list/email` (SMTP Gmail côté serveur) | `ShoppingRepository.sendByEmail` |
| Profil | `DELETE /profiles/{id}` | `ProfileRepository.deleteProfile` |
| Onglet Sport : programme, retour de séance | `GET …/training-plans/active`, `PATCH …/workout-sessions/{id}` (statut, effort ressenti) | `TrainingRepository` |
| Onglet Repas : objectifs, retour de repas, repas libre | `GET …/nutrition-plans/active`, `PATCH …/meals/{id}` (statut ; `scheduled_on` pour déplacer) | `NutritionRepository` |
| Déclarer un écart (BK, resto…) | `POST/GET/DELETE …/food-deviations` | `DeviationRepository` |
| Bilan de pesée (lancé tout seul par la pesée) | `GET …/weigh-in-reviews/latest`, `POST …/weigh-in-reviews/{id}/undo` | `WeightRepository`, `WeighInReviewCard` |
| Rappel de pesée | `weigh_in_every_days` du programme sportif + dernière pesée | `WeighInReminder` |

Points d'attention :

- **Parts** : `meal.servings` = parts mangées ; les quantités de la recette sont pour `recipe.servings` parts. L'app affiche `quantity_g × servings / recipe.servings`.
- **Jours de la semaine** : l'API compte 0 = lundi ; l'app 1 = lundi (`DateTime.weekday`). Conversion dans `OnboardingDraft`.
- **Données de santé** : envoyées seulement si la case de consentement (non pré-cochée) est cochée.
- **Délai pour les courses** : un nouveau plan nutritionnel commence `shoppingLeadDays` (3) jours après sa génération ; la semaine suivante est proposée dès qu'il reste 3 jours de repas prévus.
- **Repas libre** : créneau sans repas (ex. pas de dîner un jour). Le changer de jour = déplacer le repas du jour choisi vers le jour libre.
- **Poids** : à chaque semaine suivante, si le poids a changé d'au moins 2 kg depuis le calcul des objectifs (`reference_weight_kg`), l'API recalcule calories et macros.

## Demandes ouvertes

| ID | Besoin | Utilisé par | En attendant |
| --- | --- | --- | --- |
| API-08 | Vrais comptes utilisateurs (connexion, jeton par utilisateur) | Toute l'app | Clé d'app + `profile_id` local |
| API-09 | Heure des repas (`time`) | Tri du planning du jour | Heure habituelle par type de repas (`MealType.usualTime`) |

## Journal

| Date | Changement |
| --- | --- |
| 2026-11-12 | Création : API-01 à API-07, servies par des mocks. |
| 2026-11-13 | Branchement sur l'API BuildYourFuture : mocks supprimés, modèle de l'app aligné sur l'API (séances datées en 3 phases, 6 types de repas, parts). Rayon (`aisle`) des ingrédients et envoi du mail (`POST …/shopping-list/email`) ajoutés côté API. Nouvelles demandes API-08 et API-09. |
| 2026-11-13 | API : déplacement d'un repas (`scheduled_on`), objectifs recalculés selon le poids. App : onglets Sport et Repas, retours de séance et de repas, écarts, rappel de pesée, 3 jours de délai pour les courses. |
| 2026-11-16 | Liste de courses : une ligne par aliment (états normalisés, détail `states` par état) pour supprimer les doublons « cru » / « crus ». App : détail « 130 g cru + 150 g cuit ». |
| 2026-11-16 | « Je n'aime pas » depuis la liste de courses : `POST …/shopping-list/dislike` ajoute l'aliment à `disliked_foods` et lance une tâche `meal_replacement` qui refait les repas prévus concernés ; liste et repas rechargés à la fin. |
| 2026-12-08 | API : consignes IA revues (variété des repas, `recent_recipes` dans le contexte, macros d'après le poids objectif, bonus glucides les jours de sport, progression du sport d'après les dernières performances et le poids, `note` des créneaux fixes obligatoire). App : « Pas fait, remplacé (bar, resto…) » sur un repas, avec ce qui a été mangé à la place. |
| 2026-12-19 | Toute l'IA passe par un scénario Make (plus d'API Claude payante). Après chaque pesée du jour, bilan du coach : séances des 14 derniers jours relues, 7 prochains jours adaptés dans des limites fixées par l'API, annulation possible depuis l'accueil. |
