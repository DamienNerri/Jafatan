# Règles pour les agents IA : Jafatan

Lis ce fichier en entier avant toute modification.

## Contexte
- Le contexte du projet est dans Notion, espace **Jafatan** (Espace Perso de Damien) : Vision, Utilisateurs, Fonctionnalités, Choix techniques, Design et ton, Décisions, Agents.
- Les tâches sont dans la base Notion **🎫 Tickets pour Claude**. Un ticket = une branche = une pull request. Circuit : À faire → En cours → À valider (Relecture puis Ship) → Terminé (fusionné par Ship). Damien n'a aucune interaction avec ce circuit.
- Chaque agent suit sa fiche dans la page Notion **8. Agents**.

## Stack
- App : Swift + SwiftUI, iOS 17 minimum, projet généré par XcodeGen (`project.yml`). Ne jamais committer `Jafatan.xcodeproj`.
- Logique métier : `Packages/JafatanCore`, en Swift pur **sans import d'UIKit ni de SwiftUI**, pour rester testable sous Linux.
- Backend : Supabase (migrations SQL dans `supabase/migrations`, fonctions serveur dans `supabase/functions`).
- IA de l'app : Mistral (offre gratuite) en principal, Gemini (offre gratuite) en secours, appelés **uniquement côté serveur** via une interface unique.

## Règles absolues
1. **Jamais de commit ni de push sur `main`.** Toujours une branche `jaf-<numéro>-<titre-court>` et une pull request. **Seul Ship fusionne** (skill `ship`, mode « valider ») : uniquement une PR ouverte vers `main`, fusionnable, dont tous les check-runs sont verts, qui a reçu « ✅ Relecture OK » sans commit poussé depuis, et dont les tickets « Dépend de » sont « Terminé ». Il fusionne en squash puis passe le ticket à « Terminé ». Aucun autre agent ne fusionne. Damien peut aussi fusionner à la main.
2. **Aucun secret dans le dépôt** (il est public) : pas de clé API, pas de mot de passe, pas d'URL privée. Variables d'environnement et secrets GitHub uniquement.
3. **Calculs nutritionnels en code**, jamais par l'IA. Toute nouvelle règle de calcul vient avec ses tests.
4. **Sécurité santé** : planchers caloriques et vitesses maximales sont définis dans `JafatanCore` et testés. Ne jamais les abaisser sans ticket validé par Damien.
5. **Données personnelles** : ni nom ni e-mail envoyés à l'IA. Accès Supabase protégé par RLS : chacun ne voit que ses données.
6. **Limites de l'Apple ID gratuit** : pas de notifications push à distance, pas de « Se connecter avec Apple », pas de nouvel App ID (extension, widget) sans ticket validé.
7. Couleurs et polices uniquement via le catalogue d'assets (charte : accent Orange Jaffa `#FF6B1A`). Textes de l'app en français, tutoiement, ton motivant.

## Tests et CI
- L'environnement des agents est **Linux** : il ne peut pas compiler l'app iOS. Seul `swift test` dans `Packages/JafatanCore` peut tourner en local (si Swift est installé).
- **La CI GitHub Actions fait foi** : job `core` (Linux, `swift test`) et job `ios` (macOS, XcodeGen + `xcodebuild test`).
- Après avoir poussé, attends la fin de la CI (`gh api repos/DamienNerri/jafatan/commits/<sha>/check-runs`) et corrige jusqu'à ce qu'elle soit verte. Une PR avec une CI rouge n'est jamais passée en relecture.
- Toute logique nouvelle dans `JafatanCore` a des tests unitaires. Toute vue nouvelle a au moins un test d'état de son ViewModel.

## Pull requests
- Titre : `JAF-<numéro> : <titre>`.
- Description en français : ce qui change, comment tester, captures si c'est de l'interface, lien du ticket Notion.
- Petite et ciblée : un ticket à la fois.
