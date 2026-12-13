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

### Configurer Supabase en local

L'URL et la clé anon du projet Supabase ne sont jamais dans le dépôt (il est public). Elles sont lues depuis `Config/Secrets.xcconfig`, ignoré par git :

```bash
cp Config/Secrets.example.xcconfig Config/Secrets.xcconfig
# puis remplis SUPABASE_URL (écrite https:/$()/… à cause des commentaires xcconfig) et SUPABASE_ANON_KEY
xcodegen generate
```

Sans ce fichier, l'app compile quand même (c'est le cas de la CI) et affiche « Configuration Supabase manquante ».

Connexion : l'app demande un code à 6 chiffres envoyé par e-mail (pas de mot de passe, pas de lien magique). Côté projet Supabase (Authentication > Email Templates), le modèle « Magic Link » doit afficher le code avec `{{ .Token }}`. Par défaut, Supabase limite l'envoi à quelques e-mails par heure : l'app affiche alors un message pour patienter.

Tests du cœur, sur n'importe quelle machine avec Swift 5.9 ou plus :

```bash
cd Packages/JafatanCore && swift test
```

## Installation sur iPhone

Pas de compte développeur payant : l'app est installée avec un Apple ID gratuit (Xcode ou SideStore) et la signature est renouvelée tous les 7 jours.
