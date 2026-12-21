# Jafatan — Build your Future (Flutter)

Application mobile **Flutter (iOS et Android)** de coaching sport et nutrition : l'utilisateur renseigne son profil et son objectif, l'API génère par IA ses programmes d'entraînement et de repas, puis l'app l'accompagne au quotidien (séances, repas, recettes, pesées, liste de courses).

> L'ancienne version iOS native (SwiftUI + Supabase) est conservée dans la branche [`archive/app-ios-swiftui`](../../tree/archive/app-ios-swiftui).

## Fonctionnalités

- **Inscription guidée** : profil, poids, équipement, activités régulières, puis génération des programmes sportif et alimentaire.
- **Accueil** : planning de la semaine (séances et repas), suivi des générations IA en cours.
- **Sport** : programme actif, détail des séances, retour de séance (statut, effort ressenti), semaine suivante générée à la demande.
- **Repas** : objectifs nutritionnels, recettes, repas déplaçables, déclaration d'écarts (resto, fast-food…).
- **Poids** : pesées, courbe (fl_chart), rappel de pesée, bilan automatique après chaque pesée.
- **Liste de courses** : regroupée par rayon, envoyée par e-mail depuis l'API.

## Stack

| Sujet | Choix |
| --- | --- |
| Framework | Flutter, Dart 3 |
| État | Riverpod |
| Navigation | go_router |
| Réseau | `http`, API REST FastAPI (projet BuildYourFuture API), clé d'application en en-tête `X-API-Key` |
| Graphiques | fl_chart |
| Stockage local | shared_preferences |
| Qualité | very_good_analysis, tests unitaires, de widgets et d'intégration |

La configuration (URL de l'API, clé) est passée au lancement avec `--dart-define-from-file` ; les vrais fichiers `config/*.json` ne sont jamais commités (modèles : `config/*.example.json`).


Application Flutter (iOS + Android). Architecture « feature-first », état avec Riverpod, navigation avec go_router.

## Commandes

| Action | Commande |
| --- | --- |
| Installer les dépendances | `flutter pub get` |
| Lancer l'app | `flutter run` |
| Analyse statique (linter) | `flutter analyze` |
| Formater le code | `dart format .` |
| Tests | `flutter test` |

## Organisation du code

```
lib/
├── main.dart              # Point d'entrée (ProviderScope)
├── app.dart               # MaterialApp : thème + routeur
├── core/                  # Transverse, sans logique métier
│   ├── router/            # Routes go_router (AppRoutes)
│   └── theme/             # Charte Figma : AppColors (clair / sombre), polices Poppins + Inter
├── shared/
│   └── widgets/           # Widgets réutilisés par plusieurs fonctionnalités
└── features/              # Une fonctionnalité = un dossier
    ├── home/              # Écran d'accueil (assemble les fonctionnalités ci-dessous)
    ├── activities/        # Programmes de sport
    ├── nutrition/         # Programmes alimentaires et recettes
    ├── profile/           # Profil et objectif de poids
    ├── shopping/          # Liste de courses par rayon, envoi par mail (API → SMTP Gmail)
    └── weight/            # Suivi du poids
        ├── domain/        # Modèles et règles métier purs (pas de Flutter)
        ├── data/          # Sources de données (API, stockage) derrière une interface
        └── presentation/  # Écrans, widgets et contrôleurs Riverpod
test/                      # Même arborescence que lib/
docs/api/demandes_api.md   # Endpoints attendus côté API (les données sont mockées en attendant)
```

Règles :

- `presentation` dépend de `domain` et `data` ; `domain` ne dépend de rien.
- Une fonctionnalité n'importe pas les fichiers internes d'une autre ; ce qui est partagé va dans `shared/` ou `core/`.
- Imports en `package:flutter_app/...` (pas de chemins relatifs).
- Exception : `home` est un écran de synthèse, il peut lire les providers et widgets publics des autres fonctionnalités.
- Toute donnée servie par un mock est décrite dans `docs/api/demandes_api.md` (une demande par endpoint).

## Ajouter une fonctionnalité

1. Créer `lib/features/<nom>/{domain,data,presentation}`.
2. Ajouter la route dans `lib/core/router/app_router.dart`.
3. Ajouter les tests dans `test/features/<nom>/`.

## Qualité

Le linter est configuré dans `analysis_options.yaml` (base `very_good_analysis`, lignes de 100 caractères). IntelliJ affiche les avertissements en direct ; `flutter analyze` doit sortir sans erreur avant chaque commit.
