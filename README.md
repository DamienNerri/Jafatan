# Jafatan

App iOS perso (sans but lucratif) qui accompagne une perte de poids ou une prise de masse de bout en bout : programme sportif, repas, recettes, liste de courses, le tout personnalisé par l'IA.

Le contexte complet du projet (vision, fonctionnalités, choix techniques, charte, décisions, agents) est dans l'espace Notion **Jafatan**. Les règles pour les agents IA sont dans [`CLAUDE.md`](CLAUDE.md).

## Structure

| Dossier | Contenu |
|---|---|
| `Packages/JafatanCore` | Logique métier en Swift pur (calculs nutritionnels, modèles). Testable sous Linux et macOS avec `swift test`. |
| `App/` | L'app SwiftUI (sources, tests, ressources). Le projet Xcode est généré par [XcodeGen](https://github.com/yonaskolb/XcodeGen) à partir de `project.yml`. |
| `supabase/` | Backend : migrations SQL et fonctions serveur. |
| `.github/workflows/` | CI : tests du cœur (Linux), build et tests de l'app (macOS). |

## Démarrer en local (Mac)

```bash
brew install xcodegen
xcodegen generate
open Jafatan.xcodeproj
```

Tests du cœur, sur n'importe quelle machine avec Swift 5.9 ou plus :

```bash
cd Packages/JafatanCore && swift test
```

## Installation sur iPhone

Pas de compte développeur payant : l'app est installée avec un Apple ID gratuit (Xcode ou SideStore) et la signature est renouvelée tous les 7 jours.
