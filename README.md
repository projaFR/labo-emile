# 🔬 Labo d'Émile — version 2.0.44

Application éducative Flutter (vraie appli Android `fr.thibaut.laboemile`, et PWA web) pour enfants, conçue pour apprendre en s'amusant grâce à un système de leçons injectées par l'IA.

---

## 📱 Fonctionnalités

### Bouton « Réviser » dans chaque leçon (2.0.44)
- Gros bouton orange sur la page de la leçon : une manche de **8 questions de cette leçon**, choisies par l'appli (d'abord ce qui a été raté, puis ce qui n'a jamais été vu, puis ce qui est le plus en retard), sans doublon, sans chrono. Les réponses comptent dans la mémoire comme d'habitude.
- Bilan simple (« x bonnes réponses sur 8 »), puis « Encore 8 ! » (reprend d'abord les questions pas encore revues dans la séance) ou « J'arrête ». Leçon de moins de 8 questions : manche plus courte. Rien de nouveau n'est mémorisé ni synchronisé. La Révision du jour reste en place. Dictées : inchangées. Code : `lib/logic/reviser_lecon_logic.dart`, `lib/views/reviser_lecon_view.dart`.

### Dictée : découpage et « J'arrête là » (2.0.43)
- Groupes dictés coupés de préférence **entre le sujet et le verbe** (« Le jeune pharaon / repose dans un grand sarcophage »), le verbe restant avec son complément. Verbes reconnus par une liste fermée (`lib/logic/dictee_groupes.dart`).
- **« J'arrête là »** (français) à la fin d'une phrase : Émile corrige ce qu'il a écrit, puis reprend à la phrase suivante (ou tout depuis le début). Étoiles, médailles, chasse et mots rouges enregistrés seulement quand toute la dictée est corrigée. La position de reprise reste sur l'appareil (`dictee_reprise_<titre>`), effacée si le texte change.

### Écran allumé pendant la dictée (2.0.43)
- L'écran ne s'éteint plus pendant la dictée sur cahier (français et anglais) ni pendant la chasse aux fautes ; il est relâché en quittant l'écran (`lib/services/ecran_allume.dart`).
- Android : `FLAG_KEEP_SCREEN_ON` (canal natif). Web : Screen Wake Lock (iPad : iPadOS 16.4 ou plus ; 18.4 ou plus pour l'appli ajoutée à l'écran d'accueil). Windows : rien, aucune DLL.

### Dictée : retouches après le premier essai (2.0.42)
- **Groupes dictés selon le sens** (ponctuation, puis sujet, verbe, compléments ; 3 à 7 mots environ) et **ponctuation dite** (« virgule », « point »). Règles fixes dans `lib/logic/dictee_groupes.dart`.
- **Précisions** : « ils, au pluriel » seulement quand ni la phrase ni la précédente ne permettent de le savoir ; le parent en ajoute ou en retire (« - ») sous chaque phrase dans « Modifier la leçon ».
- **Correction par groupes** (« une incroyable cité ») : le groupe devient rouge et se recopie 2 fois.
- **Texte en lignes** dans la correction, la chasse et « Papa vérifie ».
- **Chasse** : genre (« un » pour « une »), pluriel des adjectifs et après « équipe de », x final, élisions.

### English test sur cahier (2.0.41)
- Plus de clavier en anglais : Émile écrit les mots sur son cahier, **dans les 2 sens** (moitié vers l'anglais, moitié vers le français, au hasard), se corrige (mots ratés en rouge, puis réécrits), puis chasse les mots anglais mal écrits (fautes fabriquées sans IA : `lib/logic/anglais_fautes_logic.dart`).
- Mêmes 3 étoiles, médailles, mots rouges en Révision du jour et « Papa vérifie » que la dictée. Sans voix anglaise, les mots sont écrits à l'écran.
- Les anciennes étoiles d'anglais deviennent une médaille Bronze « déjà faite » (une seule fois, marqueur à part).

### Médailles des dictées, « Papa vérifie » et synchro (2.0.40)
- **Médailles par dictée** (même système et même affichage que les tables) : 🥉 Bronze = les 3 étoiles ; 🥈 Argent = mots rouges retrouvés sur 2 jours différents ; 🥇 Or = dictée refaite avant l'évaluation avec moins de mots rouges (déclaratif) ; 💎 Diamant = chaque mot rouge réussi 3 fois. Une médaille n'est jamais perdue. Dictée sans mot rouge : Argent = chasse de niveau 2 réussie sur 2 jours, Diamant = sur 3 jours, Or = refaite avant l'évaluation, toujours sans mot rouge.
- **« Papa vérifie »** (bouton discret en fin de séance, code parent) : le parent touche les mots du texte pour ajouter ou enlever des mots rouges ; aucune étoile n'est retirée.
- **Anciennes étoiles de dictée** : au premier lancement, chaque dictée de français qui en avait devient une médaille Bronze « déjà faite » et ses étoiles repartent à zéro (une seule fois, sur tous les appareils ; l'anglais n'est pas touché).
- **Synchro et sauvegarde** : mots rouges, réussites, niveau 2, médailles et marqueur de conversion voyagent dans `labo_progression/emile` (champ facultatif `dictees`, voir `CONTRAT_SYNC.md`) et dans la sauvegarde.

### Dictée sur cahier (2.0.38)
- Plus de clavier dans la dictée de français : l'appli dicte, Émile écrit à la main sur son cahier. Étapes : mots difficiles (je regarde, je cache, j'écris, je vérifie), dictée par groupes de mots (texte jamais affiché ; Répéter, Plus lentement, Suivant), je me relis (3 questions), je me corrige (mots ratés en rouge, puis réécriture sur le cahier).
- Étoiles : dictée écrite jusqu'au bout, correction faite (aucune ne dépend du nombre de mots rouges) ; la 3e (chasse aux fautes) viendra ensuite. Les mots rouges sont gardés sur l'appareil (`dictee_rouges_<titre>`). L'English test garde pour l'instant sa séance au clavier.

### Écran « Ce soir », Tables et English test (2.0.33 – 2.0.35)
- **Ce soir & évaluations (2.0.33)** : bandeau « Ce soir » avec durée estimée, programmation rapide d'évaluations (codes `G3-G5`, `Num4`… et date) dans l'Espace Parent, carte d'alerte à J-3..J-0 et priorité automatique dans la Révision du jour.
- **Tables de multiplication (2.0.34)** : entraînement généré sans IA (tables de 2 à 10), mémoire Leitner commutative par calcul, séance mêlant table du moment et tables déjà apprises, pavé numérique intégré et chrono facultatif sans pénalité.
- **English test du vendredi (2.0.35)** : listes d'anglais séparées de la dictée de français sur l'accueil, traduction française et emoji comme indices, échéance par défaut au vendredi suivant, et fonctionnement possible même sans voix anglaise.

### Tous les mots dans les phrases de la dictée (2.0.32)
- Quand des mots de la feuille manquent dans les phrases, l'appli redemande d'elle-même à Gemini (texte seul, 2 demandes au plus) des phrases pour ces seuls mots. Sur l'écran de vérification : bouton « Compléter les phrases » (avec une clé Gemini) et confirmation avant d'enregistrer une liste incomplète.

### Connexion et protection des données (2.0.31)
- Espace Parent > Synchronisation : « Se connecter avec Google » (Android et PC) ou un code de connexion (tous les appareils). Le code ne contient plus les identifiants du PC ; il donne accès au compte : à ne partager avec personne.
- Les règles Firestore n'ouvrent les leçons et la progression qu'au compte du parent (voir `CONTRAT_SYNC.md`). Connexion e-mail / mot de passe et transfert USB supprimés.
- Android : réglages donnés à la fabrication (`--dart-define` `LABO_FIREBASE_PROJET`, `LABO_FIREBASE_CLE_API`, `LABO_GOOGLE_CLIENT_WEB`) ; sans eux, pas de bouton Google. Mise en route : [`doc/CONNEXION.md`](doc/CONNEXION.md).

### Mise à jour sans câble (2.0.30, Android seulement)
- Au démarrage (une fois par jour au plus, silence sans réseau) et par Espace Parent > « Rechercher une mise à jour », l'appli lit la dernière GitHub Release. Plus récente : question, téléchargement avec progression, vérifications (HTTPS, adresse, taille, empreinte, nom de paquet, version, signature), puis installeur d'Android. Un refus est retenu jusqu'à la version suivante ; le bouton la repropose. Jamais pendant un exercice. Rien sur le web ni sous Windows.
- Pas-à-pas (clé, secrets, réinstallation unique) : [`doc/MISE_A_JOUR.md`](doc/MISE_A_JOUR.md).

### Formules de maths (2.0.27)
- Les textes des leçons peuvent contenir des formules LaTeX entre `$…$` (dessinées par `flutter_math_fork`, Dart pur) ; une formule mal écrite est montrée en texte simple (`4/7`). Dans les puces et les boutons (2.0.28), les racines, accents, encadrés et parenthèses étirées sont aussi écrits en texte ; les fractions restent dessinées. Les textes enregistrés ne sont jamais réécrits.

### Voix (2.0.27)
- Choix automatique de la meilleure voix, ou choix et vitesse dans l'Espace Parent (réglage propre à l'appareil).

### Dictée de la semaine (2.0.20)
- **Import** : photos de la liste de mots ET de la fiche de lecture (cocher « feuille de dictée », 3 photos au plus), puis **liste vérifiable** par le parent (mots, catégories, phrases, 6 formes des verbes, règle, code, classement) avant enregistrement. « Modifier la leçon » pour la corriger.
- **Fiche de lecture** (2.0.29) : les mots viennent de la liste seule ; la règle recopie l'encadré « À retenir » ; les phrases s'inspirent du texte. Une forme figée (« il était ») est apprise telle quelle.
- **Classer avec la règle** (2.0.29) : carte sur la page de la dictée, séries d'au plus 8 mots, sans étoile. Pour c, ç et qu, l'appli classe elle-même (un mot ambigu est laissé de côté) ; pour les autres règles, la proposition de Gemini est filtrée sur la liste. Le parent corrige les boîtes.
- **Calendrier** (2.0.26) calculé depuis la **date de la dictée bilan** (par défaut le lundi qui suit l'ajout, modifiable dans la vérification et la modification) : premier soir, découvrir ; veille, dictée bilan blanche ; entre les deux, dictée de mots. Après le bilan, la mémoire espacée reprend la main. Tout reste accessible, un soir manqué ne bloque rien.
- **Découvrir** : la règle, tous les mots (regarder, cacher, écrire, vérifier), puis le tableau au présent de chaque verbe, terminaisons en couleur, à lire seulement (2.0.29) ; le verbe est découvert après « J'ai lu ».
- **Dictée de mots** : tous les mots de la feuille (découverts ou non), 2 formes par verbe dans une phrase, au plus 3 anciens mots dus. Les ratés sont redictés à la fin jusqu'à être justes (bouton « Arrêter là »). Étoile : tous les mots de la semaine justes au plus au 2e essai.
- **Verbes** (2.0.29, dans la dictée de mots) : les formes où la règle compte (« nous menaçons ») sont favorisées ; surtout il/elle et ils/elles, le plus souvent avec un nom pour sujet. D'abord les formes ratées à revoir, puis celles pas encore posées : les 6 personnes passent en 3 soirs. Avec moins de soirs avant le bilan, les 3e personnes d'abord ; jamais plus de phrases. Quand tout a été posé, un verbe irrégulier prend une forme de plus à un verbe en -er. Les formes posées sont notées avec les mots découverts (`seance_vus_*`). Après une erreur de terminaison, l'indice fait chercher le sujet.
- **Bilan blanc** : les phrases emploient tous les mots ; l'écran du parent liste les mots absents.
- **Correction** lettre par lettre (accents et apostrophes comptent ; majuscules, ponctuation et espaces en trop non), 2e essai avec indice, puis le bon mot à réécrire.
- **Mémoire** : boîtes 1-2-4-8-16 jours par mot et par forme ; quelques mots des semaines passées reviennent.
- **Voix**, sans plugin : navigateur (web et iPad), TextToSpeech (Android, canal natif dans `MainActivity`), System.Speech lancé par PowerShell (Windows, texte transmis codé par variable d'environnement). Sans voix de la langue : message clair.

### Modifier une leçon (2.0.24)
- Bouton crayon dans la liste, sur la page d'une leçon et « Modifier la leçon » dans l'Espace Parent (code parent).
- Tout se voit et se modifie : titre, code, matière, niveau, badge, astuces, exercices (tous les champs), quiz ; ajouter, supprimer, monter, descendre. Les dictées ouvrent l'écran de vérification, complété.
- La progression d'Émile suit une faute corrigée, un déplacement ou un changement de titre. Si le texte d'une question déjà travaillée change beaucoup (nombres différents ou plus de 40 % des lettres), le parent choisit de repartir à zéro. Dans une dictée, un mot dont l'orthographe change est à redécouvrir.

### Nouveautés de la version 2.0
- **🌙 Leçon du soir** : l'onglet « Aujourd'hui » propose la leçon à faire et un bouton « Commencer / Continuer »
- **🧭 Parcours guidé** : Astuces, puis Entraînement, puis Défi Chrono, avec un récapitulatif et des étoiles à la fin
- **🧠 Mémoire par question et Révision du jour** : chaque question revient au bon moment (boîtes de révision) ; « Réviser quand même » reprend les plus faibles
- **🏆 Trophées** : niveau, diamants, combo, étoiles et progression
- **🌿 Séances douces** : les exercices déjà vus passent après les nouveaux, sans pression
- **🔀 Ordre au hasard** (2.0.25) : mots de la dictée, cartes et quiz mélangés à chaque séance ; exercices mélangés dans chaque tiers de la leçon (les faciles d'abord). La leçon enregistrée ne change pas.
- **💾 Sauvegarde / restauration** de la progression (Espace Parent)

### 3 modules d'apprentissage
- **🃏 Astuces** — Flashcards avec retournement animé (« dis-la dans ta tête » avant de retourner ; les cartes « À revoir » reviennent dans le tour)
- **🎯 Entraînement** — Séances de 10 exercices tirés de la leçon (à trous et QCM) ; 2 essais avec indice, puis la bonne réponse est montrée
- **⏱️ Défi Chrono** — Quiz avec temps réglable (sans / 15 s / 30 s, 30 s par défaut) ; le temps écoulé n'est pas une faute

### Système de récompenses
- **💎 Diamants** gagnés à chaque bonne réponse (exercices, quiz) ; 1 diamant par paquet de cartes fini (une fois par jour), rien pour « Maîtrisé »
- **🔥 Combo** : x3 diamants après 5 bonnes réponses consécutives ; une erreur fait redescendre le combo d'un cran
- **⭐ Étoiles** par leçon (Astuces : paquet fini sans « À revoir » ; Entraînement : séance toute juste, au besoin au 2e essai ; Chrono : tout juste)
- **🎊 Confettis** à chaque étoile débloquée
- **100 niveaux RPG** avec 10 titres qui changent tous les 10 niveaux :
  - Nv.1-10 : 🥚 Oeuf Mystérieux
  - Nv.11-20 : 🐣 Poussin Curieux
  - Nv.21-30 : 🗡️ Recrue Courageuse
  - Nv.31-40 : 🛡️ Chevalier Junior
  - Nv.41-50 : 🏹 Archer Savant
  - Nv.51-60 : 🔮 Mage des Formules
  - Nv.61-70 : 🐉 Dompteur de Dragons
  - Nv.71-80 : ⚡ Maître du Tonnerre
  - Nv.81-90 : 💫 Élu des Étoiles
  - Nv.91-100 : 👑 Dieu du Savoir

### Sons & haptique
- Son de succès (notes montantes) et d'erreur (notes descendantes)
- Vibrations légères/fortes selon le résultat
- Sons générés synthétiquement en mémoire (aucun fichier asset requis)

### Espace Parent (protégé par PIN)
- Injection de leçons via JSON généré par Gemini
- Ajout/remise à zéro des diamants
- Réglages : sons, vibrations, temps du Défi Chrono
- Suppression de leçons
- Changement du code PIN
- **Copier la sauvegarde** / **Restaurer une sauvegarde** (voir plus bas)

### Launch screen
- Écran d'accueil animé avec étoiles flottantes et logo 🔬

---

## 🏗️ Architecture

```
lib/
├── main.dart                  # Point d'entrée, launch screen
├── data/
│   └── database.dart          # Leçons par défaut
├── models/
│   └── lesson_model.dart      # Modèles de données (LessonModel, ExerciseModel, QuizModel...)
├── services/
│   └── sound_service.dart     # Sons synthétiques WAV
└── views/
    ├── home_screen.dart       # Écran principal, navigation, diamants, niveaux
    ├── launch_screen.dart     # Écran de démarrage animé
    ├── flashcards_view.dart   # Module Astuces
    ├── exercise_view.dart     # Module Entraînement
    ├── quiz_view.dart         # Module Défi Chrono
    └── parent_view.dart       # Espace Administration
```

---

## 📦 Dépendances

```yaml
dependencies:
  flutter:
    sdk: flutter
  cupertino_icons: ^1.0.8
  shared_preferences: ^2.2.0   # Persistance locale (diamants, étoiles, PIN)
  audioplayers: ^6.0.0          # Sons
  confetti: ^0.7.0              # Confettis
```

---

## 🤖 Générer des leçons avec Gemini

### Création depuis une photo : modèles et attente (2.0.23)
- **Automatique** : le modèle gardé par le parent, sinon `gemini-4-hydrogen`, puis un Flash, puis Flash-Lite en secours (réflexion réduite à `low` pour Hydrogen et les Flash 3.x).
- **Attente** : 5 minutes au plus par modèle, 8 au total ; un modèle muet 2 minutes est abandonné s’il reste un suivant. « Annuler » et « Essayer le modèle suivant » coupent la demande.
- **Tester** attend jusqu’à 2 minutes et affiche le temps de réponse.


### Format JSON attendu

```json
{
  "matiere": "Mathématiques",
  "titre": "Les Fractions",
  "astuces": [
    { "question": "...", "reponse": "..." }
  ],
  "exercices": [
    {
      "question": "3 x [?] = 12",
      "consigne": "Trouve le nombre manquant :",
      "reponseAttendue": "4",
      "astuceErreur": "..."
    }
  ],
  "quiz": [
    {
      "question": "...",
      "options": ["A", "B", "C", "D"],
      "indexCorrect": 0
    }
  ]
}
```

### Types d'exercices

| Type | Quand l'utiliser | Clé de réponse |
|------|-----------------|----------------|
| **A — Trou numérique** | Réponse = un nombre | `reponseAttendue` (1 trou) ou `reponsesMultiples` (2+ trous) |
| **B — QCM texte** | Réponse = un mot/phrase | `options` + `reponseAttendue` |

### Règles importantes
- `[?]` dans la question = une case interactive
- TYPE A à 2+ trous → `reponsesMultiples` obligatoire (même nombre que les `[?]`)
- TYPE B → toujours exactement 0 ou 1 `[?]` dans la question
- Les valeurs numériques sans espaces (`"1000"` et non `"1 000"`)

---

## 🚀 Installation

### Prérequis
- Flutter SDK 3.9+
- Dart SDK 3.0+
- Android SDK (pour build APK)

### Lancer en développement
```bash
flutter pub get
flutter run -d web-server --web-port 8080  # Web
flutter run -d emulator-5554               # Émulateur Android
```

### APK Android : publication (depuis 2.0.30)
Chaque push sur `master` avec une nouvelle version (`pubspec.yaml` et `lib/version.dart`, numéro après le `+` plus grand) lance `.github/workflows/release-apk.yml` : APK arm64 signé avec la clé du Labo, publié en Release `vX.Y.Z`. Secrets : `LABO_CLE_BASE64`, `LABO_CLE_MOT_DE_PASSE`. Variables : voir [`doc/CONNEXION.md`](doc/CONNEXION.md). Une Release existante n'est jamais écrasée.

Sur le PC :
```bash
flutter build apk --release --target-platform android-arm64
```
La clé est lue dans `android/key.properties` (ignoré par Git, écrit par `tool/creer_cle.ps1`, qui tire aussi le mot de passe et le range avec la clé dans `%USERPROFILE%\Cles\labo-emile` : copier tout ce dossier en lieu sûr et privé). Sans ce fichier, repli sur la clé de debug avec un avertissement : cet APK ne s'installe pas par-dessus celui de GitHub. La version Windows reste à 2.0.4.

### Installer ou mettre à jour sur un téléphone
Voir [`doc/MISE_A_JOUR.md`](doc/MISE_A_JOUR.md). Passer d'un APK signé « debug » (2.0.29 et avant) à la clé du Labo demande de désinstaller une fois : synchro et sauvegarde d'abord.

### Version web (PWA)
```bash
flutter build web --release --base-href "/labo-emile/"
```

### Version Windows (vraie appli PC)
Prérequis : Visual Studio 2022 avec la charge « Développement Desktop en C++ » (et Flutter avec Windows activé).

```bash
flutter build windows --release
```
- Résultat : `build\windowsd
unner\Release\labo_emile.exe` (fenêtre « Labo d'Émile », 520 × 900 au départ, redimensionnable ; le contenu reste centré à 720 px max).
- Lancer : double-clic sur `Labo_PC.bat` (à la racine) ou sur `labo_emile.exe`.
- Raccourci (à faire toi-même) : clic droit sur `Labo_PC.bat` ou `labo_emile.exe` > « Afficher plus d'options » > « Créer un raccourci », puis glisser le raccourci sur le Bureau. Pour l'épingler à la barre des tâches, utiliser le raccourci de `labo_emile.exe`.
- Données : `%APPDATA%r.thibaut\Labo d'Emile\shared_preferences.json` (créé à la première sauvegarde de progression). Supprimer ce fichier remet le Labo à zéro.
- Transférer la progression du téléphone au PC : sur le téléphone, Espace Parent > « Copier la sauvegarde », envoyer le texte au PC (message à soi-même, par exemple) ; sur le PC, Espace Parent > « Restaurer une sauvegarde », coller, confirmer. Dans l'autre sens, c'est pareil.

**Aucune DLL de plugin (Smart App Control).** Smart App Control bloque les DLL de plugins Flutter. Le dossier `Release` ne contient donc que `labo_emile.exe`, `flutter_windows.dll` et `data\`. La technique :
- `windows\CMakeLists.txt` n'inclut plus `flutter/generated_plugins.cmake` (que `flutter pub get` régénère avec audioplayers et url_launcher) et `windows
unner\CMakeLists.txt` ne compile plus `generated_plugin_registrant.cc` ; `flutter_window.cpp` n'appelle plus `RegisterPlugins`. Ces trois fichiers ne sont jamais réécrits par Flutter, donc `pub get` et `build` ne défont rien.
- Son : sous Windows, `lib/services/lecteur_son_io.dart` joue le WAV en mémoire avec `PlaySound` (`winmm.dll`, via `dart:ffi` et le paquet `ffi`, Dart pur). Android et web gardent `audioplayers`.
- Liens (« Créer avec Claude ») : `lib/services/ouvrir_lien_io.dart` utilise `cmd /c start`. Android et web gardent `url_launcher`.
- `shared_preferences` et `confetti` sont du Dart pur.
- Si on ajoute un jour un plugin natif, il ne fonctionnera pas sous Windows tant qu'on ne le déclare pas à la main dans `windows\CMakeLists.txt` (et il risque d'être bloqué).

---

## 💾 Persistance des données

Toutes les données sont stockées localement via `SharedPreferences` :

Format complet et champs facultatifs (`niveau`, `code`, `dictee`) : voir `CONTRAT_SYNC.md`.

| Clé | Description |
|-----|-------------|
| `emile_diamonds` | Total de diamants |
| `parent_pin` | Code PIN parent |
| `{titre}_star_astuces` | Étoile module Astuces |
| `{titre}_star_train` | Étoile module Entraînement |
| `{titre}_star_quiz` | Étoile module Défi Chrono |

### Sauvegarde / restauration
Espace Parent, rubrique « Sauvegarde de la progression » :
- **Copier la sauvegarde** copie un texte JSON (`sauvegardeVersion: 1`) dans le presse-papiers : diamants, étoiles, leçons importées, mémoire par question, réglages (sons, vibrations, chrono) et clés de séance. Le code parent n'est jamais inclus. Le niveau se recalcule avec les diamants.
- **Restaurer une sauvegarde** : coller le texte, vérification, résumé (leçons, niveau, diamants), confirmation. En cas d'erreur rien n'est modifié ; l'état d'avant est gardé dans la clé `sauvegarde_avant_restauration`.

---

## 📋 Versions

### v2.0.0 — Vraie appli Android
- Identifiant `fr.thibaut.laboemile`, version 2.0.0+6, leçon du soir, parcours guidé, mémoire par question, Trophées, séances douces, sauvegarde/restauration

### v1.0.0 — Première version complète
- Système de 3 modules (Astuces, Entraînement, Défi Chrono)
- Injection de leçons JSON via espace parent
- 100 niveaux RPG avec progression exponentielle
- Sons synthétiques + vibrations haptiques
- Confettis sur récompenses
- Launch screen animé
- Ordre aléatoire des questions et options
- Validation JSON à l'import (détection des erreurs de format)
- Suppression de leçons fonctionnelle
## Régénérer l'icône de l'appli

1. `flutter test tool/generer_icone_test.dart` repeint le widget `MicroscopeIcon` dans `assets/` et `web/` (hors de `test/`, donc non lancé par `flutter test`).
2. `python tool/generer_ico_windows.py` régénère `windows/runner/resources/app_icon.ico` (coins arrondis 25 %, fond transparent) à partir de `assets/icon.png`.
3. `dart run flutter_launcher_icons` régénère les icônes Android (mipmaps et icône adaptative).
4. Remettre `pubspec.lock` tel quel (`git checkout -- pubspec.lock`) s'il a bougé.
