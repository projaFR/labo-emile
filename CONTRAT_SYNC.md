# Contrat de synchronisation Firebase — Le Labo d'Émile

Le Labo d'Émile synchronise ses leçons et la progression d'Émile entre le téléphone Android et le PC Windows en passant uniquement par l'API REST de Firebase (`package:http`, aucune DLL sous Windows).

Les collections du Labo sont **complètement séparées** des collections de **Réviser** (`packs/` et `users/`).

---

## 1. Collections Firestore (projet `reviser-bdd1a`)

1. **`labo_lecons/{leconId}`** — une leçon importée ou créée par photo :
   - `matiere` (string) : matière de la leçon (ex. `"Français"`).
   - `titre` (string) : titre classique de la leçon.
   - `json` (string) : JSON complet de `LessonModel` (`titre`, `niveau`, `succes`, `code` optionnels, `astuces`, `exercices`, `quiz`). **Vide pour une dictée.**
   - `jsonDictee` (string, dictées seulement, depuis 2.0.20) : JSON complet de la leçon, avec son champ `dictee`.
   - `schema` (integer, depuis 2.0.20) : `4` depuis 2.0.42 (champ `precisions`) ; `3` = 2.0.26 à 2.0.41 ; `2` = document écrit par une appli 2.0.20 à 2.0.25 ; absent = 2.0.19 ou plus ancienne.
   - `modifieLe` (string) : horodatage ISO-8601 UTC (`2026-11-17T00:30:00.000Z`).
   - `supprimee` (boolean) : `true` si la leçon a été supprimée dans l'Espace Parent (pour propager la suppression sans ressusciter la leçon sur l'autre appareil).

2. **`labo_progression/emile`** — progression fusionnée d'Émile :
   - `json` (string) : JSON contenant `diamants`, `diamantsModifieLe`, `resetLe`, `derniereLeconImportee`, `revisionDiamantsJour`, `etoiles`, `cartesDiamant`, `seanceVus`, `memoireJson`, et en option `leconsBaseSupprimees`, `questionsMasquees`, `renommages`, `corrections`, `evaluations`, `tablesConfig`, `dictees`.
   - `evaluations` (2.0.33, facultatif) : liste de `{id, titre?, date (AAAA-MM-JJ), cibles ([codes ou titres]), modifieLe, supprimee?}`. Fusion par `id` : le plus récent (`modifieLe`) gagne ; à égalité, `supprimee: true` gagne. Les applis 2.0.18 à 2.0.32 ignorent ce champ et l'omettent si elles réécrivent le document ; un appareil 2.0.33+ qui synchronise le rétablit.
   - `tablesConfig` (2.0.34, facultatif) : `{tableDuMoment (0 ou 2..10), tablesApprises ([2..10]), modifieLe}`. Le plus récent (`modifieLe`) gagne. Les faits de multiplication utilisent les clés `table␁<a>␁<b>` (avec `a <= b`) dans `memoireJson`. Les applis antérieures à 2.0.34 ignorent `tablesConfig` et conservent les clés génériques dans `memoireJson`.
   - `dictees` (2.0.40, facultatif) : données de la dictée sur cahier, par titre de dictée (français, et English test depuis 2.0.41). Objet `{v: 1, convertieLe?, convertieEnLe?, convertieEtoilesLe?, suivi?, medailles?, rouges?, reussites?, niveau2?, niveau2Reussi?}` (`convertieEtoilesLe` et `suivi` : 2.0.47) :
     - `convertieLe` : **marqueur de la conversion des anciennes étoiles** (horodatage ISO). Un côté qui l'a porte des étoiles de dictée du **nouveau** système ; un côté qui ne l'a pas (document d'une appli antérieure à 2.0.40, ou appareil pas encore converti) porte celles de l'**ancien** système.
     - `convertieEnLe` (2.0.41, facultatif) : **second marqueur, pour les étoiles d'anglais** (horodatage ISO), indépendant de `convertieLe` : le français déjà converti ne l'est jamais de nouveau. Fusion : le plus ancien.
     - `medailles` : `{titre: {bronze?, argent?, or?, diamant?}}`, chaque valeur étant le jour d'obtention (`AAAA-MM-JJ`) ou `"deja"` (Bronze « déjà faite » venu de la conversion).
     - `rouges` : `{titre: [{jour, rouges: [mots], difficiles?: [mots], id?, maj?}]}` : les 30 dernières séances de dictée. `id` (horodatage de création) reconnaît la même séance d'un appareil à l'autre ; `maj` date la dernière retouche de « Papa vérifie ».
     - `reussites` : `{titre: {mot en minuscules: [{jour, ok}]}}` : au plus 20 essais par mot rouge.
     - **Groupes rouges (2.0.42)** : une entrée de `rouges` (et la clé de `reussites`) peut être un groupe de mots d'une phrase (« une incroyable cité », sans ponctuation). Format inchangé (des textes) ; les mots seuls d'avant restent valables. Une appli 2.0.40 / 2.0.41 garde et fusionne ces groupes sans perte, mais ne les propose pas en Révision du jour et ne note pas de réussite pour eux (pas d'Argent ni de Diamant sur cet appareil tant qu'il n'est pas à jour).
     - `niveau2` : `[titres]` dont la chasse aux fautes de niveau 2 est débloquée. `niveau2Reussi` : `{titre: [jours]}` où elle a été réussie (dictées sans mot rouge).
     - Fusion (sans perte, commutative, idempotente) : `medailles` union, le jour le plus ancien (une vraie date l'emporte sur `"deja"`) ; `rouges` union par `id` (ou, sans `id`, par contenu), la `maj` la plus récente gagne, tri par jour, 30 dernières ; `reussites` union où chaque (jour, résultat) garde le plus grand nombre vu d'un côté ou de l'autre, 20 derniers ; `niveau2` et `niveau2Reussi` union ; `convertieLe` le plus ancien. Toujours réunies, **même après une remise à zéro** (une médaille n'est jamais perdue).
     - **Conversion (une seule fois, partout)** : à chaque fusion, un côté sans `convertieLe` est converti **en mémoire avant** la fusion : chaque dictée de français qui y avait au moins une étoile reçoit la médaille Bronze `"deja"` et ses étoiles 0/1/2 repartent à zéro ; les autres leçons ne sont pas touchées. Depuis 2.0.41, un côté sans `convertieEnLe` subit la même conversion pour ses listes d'anglais. Un appareil 2.0.40+ convertit aussi ses propres étoiles locales au premier lancement (et après une restauration d'une sauvegarde plus ancienne), **avant** toute synchro : ses anciennes étoiles ne partent donc jamais vers Firestore. Ensuite la fusion des étoiles est la simple union habituelle. Deux appareils qui se convertissent en même temps arrivent au même résultat. Une ancienne appli (2.0.37) qui réécrit le document perd `dictees` et peut renvoyer ses vieilles étoiles : un appareil 2.0.40+ les convertit de nouveau (Bronze, idempotent) sans toucher aux étoiles du nouveau système qu'il garde, et rétablit `dictees`.
     - **Anglais et applis 2.0.37 / 2.0.40** : elles ignorent `convertieEnLe` et le retirent en réécrivant le document (le reste de `dictees` est gardé par la 2.0.40). Leurs anciennes étoiles d'anglais sont donc de nouveau converties par un appareil 2.0.41, sans revenir comme étoiles neuves. Si le document ne renvoie que des étoiles que l'appareil a déjà, rien n'est converti (pas de Bronze offert) ; depuis 2.0.41, ce filtre vaut aussi pour le français (réécriture 2.0.37). Limite : des étoiles d'anglais neuves d'un autre appareil 2.0.41, passées par une réécriture 2.0.40, sont lues comme anciennes par un troisième appareil : il leur donne un Bronze « déjà faite » qui reste (les médailles sont réunies, jamais retirées). Les étoiles reviennent à la synchro suivante de l'appareil qui les a gagnées ; elles ne sont pas perdues.
     - Compatibilité : les applis antérieures à 2.0.40 ignorent `dictees` et l'omettent si elles réécrivent le document (le champ est rétabli par le premier appareil 2.0.40+ qui synchronise) ; elles lisent le reste sans erreur. Une appli 2.0.40+ lit sans erreur un document sans `dictees` ou avec un `dictees` abîmé (ignoré valeur par valeur). Perte possible : des séances, essais ou médailles ajoutés sur un appareil 2.0.40+ qui n'a pas pu synchroniser avant que tous les appareils 2.0.40+ aient été remplacés/réinitialisés (les données locales restent la source). Les règles Firestore ne changent pas : `dictees` est dans le champ `json` déjà autorisé.
     - **2.0.47 : 4 étoiles et échelle de médailles (français seulement ; l'English test ne change pas).** Deux champs FACULTATIFS, ajoutés à `dictees` :
       - `suivi` : `{titre: {e: [0|1 ×4], chasse?: [jours], zero?: [jours], retour?: {"1"|"2": {hote, mots: [texte], ok?: [mots en minuscules], vu?: 1}}}}`. `e` = les 4 étoiles (mots découverts, dictée de mots, dictée de phrases, dictée bilan ; une par étape finie, la chasse est facultative et n'a pas d'étoile propre). `chasse` = jours où une chasse aux fautes a été réussie (`"deja"` quand elle vient de la conversion). `zero` = jours où une dictée bilan a été écrite et corrigée sans aucune faute. `retour` = les « mots de retour » : `"1"` (la dictée suivante : 4 ou 5 mots) et `"2"` (celle d'après : 3 mots) ; `hote` = titre de la dictée où ils sont glissés (sans annonce, dans la dictée de mots) ; `ok` = mots écrits justes du premier coup ; `vu` = le rappel a déjà été passé une fois (seul ce premier passage compte, un rejeu ne change rien). Le choix des mots est déterministe et mémorisé (même résultat sur tous les appareils). Un tableau `e` plus court est complété par `false`, un champ abîmé est ignoré valeur par valeur.
       - `convertieEtoilesLe` : **marqueur de la conversion vers les 4 étoiles** (horodatage ISO), indépendant de `convertieLe` et `convertieEnLe`. Fusion : le plus ancien.
       - **Règles de médailles du français** (calculées localement, jamais écrites en dehors de `medailles`) : Bronze = étoiles 1 à 3 ; Argent = Bronze + une chasse réussie + étoile 4 ; Or = Argent + au moins un jour de `zero` (le premier bilan, ou un bilan refait un AUTRE jour) ; Diamant = Or + au moins un rappel (`"1"` ou `"2"`) dont TOUS les mots sont dans `ok`. « Diamant prêt » (affichage seulement) : un rappel complet mais l'Or manque encore. Une médaille déjà gagnée (y compris celles de 2.0.42) n'est jamais retirée. Les mots rouges et la Révision du jour ne comptent plus pour ces médailles.
       - **Fusion de `suivi`** (sans perte, commutative, idempotente, jamais de suppression) : étoiles en « ou » ; `chasse` et `zero` en union ; pour chaque rappel, mêmes mots -> `ok` en union et `vu` en « ou » ; choix différents (rare) -> celui qui a le plus de réussites, puis le plus petit dans l'ordre alphabétique (les réussites de l'autre qui concernent les mots gardés sont conservées).
       - **Conversion v3 (une seule fois, partout, idempotente)** : un côté sans `convertieEtoilesLe` est converti **en mémoire avant** la fusion, puis reçoit le marqueur. Pour chaque dictée de français : ancienne étoile « correction faite » (ou Bronze gagné pour de vrai, ou étape « dictée de phrases » du chemin local) -> étoile 3 (dictée de phrases) ; ancienne étoile « chasse » (ou Bronze réel) -> `chasse: ["deja"]` ; étapes locales du chemin (découvrir, dictée de mots) -> étoiles 1 et 2 ; une ancienne étoile « dictée écrite » seule ne donne rien ; **jamais d'étoile 4 offerte** (une vraie dictée bilan est nécessaire). Les anciennes étoiles de ces dictées sont remises à zéro (`etoiles[titre]` = `[false, false, false]`) ; les médailles ne sont pas touchées (Bronze « déjà faite », Argent, Or, Diamant de 2.0.42 restent). Sur l'appareil, la conversion se fait au premier lancement (et après une restauration), avant toute synchro.
       - **Effet sur une 2.0.42** : elle lit le document sans erreur (`suivi` et `convertieEtoilesLe` sont des clés inconnues, ignorées ; `etoiles[titre]` garde 3 emplacements). Si elle réécrit le document, elle OMET `suivi` et `convertieEtoilesLe`. L'appareil 2.0.47 refusionne alors avec son stockage local, qui a tout gardé : le marqueur local (le plus ancien) et le suivi reviennent, et il renvoie le document complet. Les anciennes étoiles que la 2.0.42 renvoie sont reconverties (ajout seulement : jamais de perte, jamais d'étoile 4). Une 2.0.42 n'a ni étoile 4 ni échelle : elle voit encore ses 3 étoiles et ses anciennes règles de médailles ; ce qu'elle gagne ne compte dans l'échelle 2.0.47 que par la reconversion ci-dessus. Tant qu'une 2.0.42 reste en service, ses anciennes étoiles et le document peuvent s'échanger à chaque synchro (quelques écritures de plus) ; **mettre tous les appareils à jour en même temps**, et ne pas vider un appareil 2.0.47 tant qu'une 2.0.42 reste, car le suivi n'existe plus nulle part ailleurs. Les règles Firestore ne changent pas (`dictees` est dans le champ `json` déjà autorisé).
     - Sur l'appareil (SharedPreferences, sauvegardées avec le reste) : `dictee_rouges_<titre>`, `dictee_reussites_<titre>`, `chasse_niveau2_<titre>`, `chasse_niveau2ok_<titre>` (liste de jours), `dictee_medailles_<titre>`, `dictee_suivi_<titre>` (2.0.47), `dictee_conversion_v2`, `dictee_conversion_en_v1` et `dictee_conversion_v3` (les marqueurs). Restent locaux, jamais synchronisés : `dictee_bilan_jour_<titre>` (jour du dernier bilan, pour l'Or). Les mots rouges d'un English test sont les entrées anglaises entières (« a bus »).
   - `renommages` (2.0.20) : `{ancienTitre: {vers, le, cles}}` ; `cles` associe les anciennes clés de questions aux nouvelles. Le plus récent (`le`) gagne, `vers` vide annule. Après fusion, la progression d'un ancien titre qu'aucune leçon ne porte rejoint `vers`.
   - `corrections` (2.0.24) : `{ancienneCle: {vers, le}}`, une entrée par question dont la clé a changé (texte ou titre modifié) ; `vers` vide = le parent repart à zéro ; `vers` égal à l'ancienne clé = correction annulée (une question réimportée ou ajoutée porte de nouveau ce texte). Si deux appareils ont corrigé la même clé différemment, la plus récente gagne et l'autre nouvelle clé la rejoint. Le plus récent (`le`) gagne. Après la fusion, la mémoire et le masquage d'une clé **qu'aucune question présente ne porte** rejoignent `vers` (chaînes suivies vers des corrections plus récentes seulement).
     - Appareils 2.0.18 à 2.0.23 : ils ignorent le champ et le retirent en réécrivant le document (un appareil 2.0.24 le remet). Ils reçoivent la leçon modifiée sans doublon (ancien document `supprimee`). La progression déplacée leur arrive par `memoireJson` une fois qu'un appareil 2.0.24 a synchronisé ; avant, une question au texte corrigé y paraît neuve. L'ancienne clé qu'ils renvoient est de nouveau déplacée (le meilleur état est gardé) ; une question masquée peut ainsi être masquée de nouveau.
     - 2.0.18 et 2.0.19 ignorent aussi `renommages` : après un changement de titre, étoiles et progression leur arrivent par la même fusion.
   - Une leçon de base notée dans `leconsBaseSupprimees` puis remplacée sous le même titre se synchronise dans `labo_lecons`.
   - `modifieLe` (string) : horodatage ISO-8601 UTC de la dernière mise à jour.

---

### Champs de la leçon (JSON)

Tous les ajouts sont **facultatifs** : une leçon sans eux s'importe et fonctionne comme avant.

| Champ | Depuis | Sens |
|---|---|---|
| `niveau` | 2.0.19 | Niveau scolaire (ex. `CM1`). Absent = `CE2`. |
| `code` | 2.0.20 | Code de la fiche (ex. `Num4`, `G6`). |
| `dictee` | 2.0.20 | Présent = dictée de la semaine (`astuces` et `quiz` sont alors des listes vides ; `exercices` aussi, sauf l'exercice à classer sur la règle, 2.0.29). |

Objet `dictee` :

```json
{
  "regle": "Au pluriel, les noms prennent souvent un s.",
  "langue": "fr",
  "mots": [
    { "mot": "des contes", "categorie": "nom", "contexte": "Les contes de fées sont jolis." },
    { "mot": "admirer", "categorie": "verbe", "contexte": "Il faut admirer la mer.",
      "formes": ["j'admire", "tu admires", "il admire", "nous admirons", "vous admirez", "ils admirent"],
      "phrasesFormes": ["J'admire la mer.", "Tu admires la mer.", "Il admire la mer.", "Nous admirons la mer.", "Vous admirez la mer.", "Ils admirent la mer."],
      "phrasesNoms": [ { "phrase": "La fée admire la mer.", "pronom": "elle" }, { "phrase": "Les gens admirent la mer.", "pronom": "ils" } ] }
  ],
  "phrases": ["Les gens admirent les ruines."],
  "ajoutee": "2026-11-24",
  "dateBilan": "2026-11-30"
}
```

- `langue` : `fr` ou `en`. `categorie` : `nom`, `adjectif`, `verbe`, `mot outil`.
- `mot` : tel qu'écrit sur la feuille, avec son déterminant.
- `traduction`, `emoji` (facultatifs, depuis 2.0.35, anglais) : traduction française et emoji d'indice pour un mot d'English test.
- `formes` : présent aux 6 personnes, pronom compris (verbes seulement) ; `phrasesFormes` : une phrase par forme, même ordre.
- `phrases` : phrases de la dictée bilan blanche, sans limite de nombre ; depuis 2.0.26, elles doivent employer tous les mots (environ 5 à 8). `ajoutee` : la dictée la plus récente est « la dictée de la semaine » (séparée pour `fr` et `en` depuis 2.0.35).
- `precisions` (facultatif, 2.0.42) : objet `{phrase exacte: texte}` dit par la voix après le groupe concerné (« ils, au pluriel ») ; `-` = ne rien dire. Les applis plus anciennes l'ignorent ; si elles modifient la dictée, le champ disparaît du document et un appareil 2.0.42 qui l'a encore le remet (pour les phrases restées identiques).
- `dateBilan` (facultatif, 2.0.26) : jour `AAAA-MM-JJ` de la dictée bilan à l'école. Absent ou invalide = le lundi qui suit `ajoutee` en français, ou le vendredi suivant en anglais (depuis 2.0.35) ; sans `ajoutee`, pas de calendrier.
- `phrasesNoms` (facultatif, verbes, 2.0.26) : phrases à sujet nom, 3e personne du singulier et du pluriel. La phrase commence par le sujet, suivi de la forme de `formes[2]` ou `formes[5]` (c'est ce qui donne la personne). `pronom` (facultatif) sert à l'indice. Un simple texte est accepté à la place de l'objet. Absent = phrases à pronom seulement.

### Exercice sur la règle (dictées, 2.0.29)

Aucun champ nouveau : `exercices` contient des exercices ordinaires `"type": "classement"` (`options` = mots de la liste, `reponsesMultiples` = boîte de chacun), en séries d'au plus 8 mots. Ils voyagent dans `jsonDictee` ; leur mémoire suit la règle des exercices (titre + question). `regle` peut tenir sur plusieurs lignes, sans limite de longueur. Une dictée sans exercice reste valable.

Appli 2.0.28 : elle garde ces exercices (modification et synchro comprises) mais ne les montre pas sur la page de la dictée ; ils apparaissent dans le test des exercices de l'Espace Parent et peuvent venir en révision.

### Mémoire des mots (dans `memoireJson`, format inchangé)

Clé d'un mot : empreinte de `dictee␁<langue>␁mot␁<mot normalisé>` ; d'une forme : `dictee␁<langue>␁forme␁<forme normalisée>`. **Le titre n'intervient pas** : renommer ou réimporter une dictée garde la mémoire. Le calcul des clés des leçons ordinaires (titre + type + question) ne change pas ; quand le titre ou le texte est modifié, voir `corrections`. Les mots déjà « découverts » sont dans `seanceVus["<titre>"]` (déjà synchronisé et sauvegardé ; déplacé au renommage).

### Compatibilité avec les applis 2.0.20 à 2.0.25

- Elles lisent la dictée et ignorent `dateBilan` et `phrasesNoms` (ancien calendrier selon le jour de la semaine). Recevoir une leçon ne modifie rien dans Firestore.
- Si l'une d'elles **modifie** la dictée, le document repart avec `schema: 2`, sans ces champs. Un appareil 2.0.26 qui les a encore garde les changements reçus, remet les champs (la date seulement si `ajoutee` est identique ; les phrases à nom par mot identique) et renvoie le document en `schema: 3`.
- Perte possible : titre ou matière changés sur l'ancienne appli (nouveau document), aucun appareil 2.0.26 ayant gardé la leçon, ou sauvegarde restaurée puis modifiée sur une ancienne appli. La date redevient alors le lundi qui suit l'ajout et les phrases à nom sont à ressaisir. La mémoire des mots n'est jamais touchée.

### Compatibilité avec les anciennes applis (2.0.19 et avant)

- Une dictée a `json` vide : l'ancienne appli **ignore le document** (pas affichée, pas modifiée, pas renvoyée, pas de plantage). Il faut mettre l'appli à jour pour la voir.
- `code` : une ancienne appli l'ignore ; si elle renvoie la leçon (réimport, renommage), le champ disparaît du document. Une appli 2.0.20 qui l'a encore le rétablit à la synchro suivante (document sans `schema`). Même protection pour `niveau` et pour une dictée écrasée par une leçon ordinaire de même matière et titre. Un appareil neuf qui n'a jamais eu la version complète ne peut pas la deviner ; de même, un renommage fait sur une ancienne appli perd `code`.
- La mémoire des mots et les mots découverts traversent une ancienne appli sans perte (cartes génériques fusionnées).
- Restaurer une sauvegarde 2.0.20 dans une ancienne appli **retire le contenu des dictées** (leçon vide) : à éviter.

---

## 2. Règles Firestore (`firestore.rules` dans la console Firebase)

Copie-colle ce bloc complet dans **Console Firebase → Firestore Database → Règles** puis clique sur **Publier** :

```
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {
    // Le seul compte autorisé (adresse Google vérifiée).
    function estThibaut() {
      return request.auth != null
        && request.auth.token.email == 'thibautlb@gmail.com'
        && request.auth.token.email_verified == true;
    }

    // Règles existantes de Réviser (même effet) :
    match /users/{uid}/{document=**} {
      allow read, write: if request.auth != null && request.auth.uid == uid;
    }
    match /packs/{coursId} {
      allow read: if estThibaut();
      allow write: if false;
    }

    // Règles du Labo d'Émile (collections séparées) :
    match /labo_lecons/{leconId} {
      allow read, write: if estThibaut();
    }
    match /labo_progression/{docId} {
      allow read, write: if estThibaut();
    }
  }
}
```

---

## 3. Mise en route

Pas-à-pas détaillé : [`doc/CONNEXION.md`](doc/CONNEXION.md).

1. **Publier les règles** de la section 2 (Console Firebase → Firestore Database → Règles → Publier).
2. **Créer les 3 variables GitHub** `LABO_FIREBASE_PROJET`, `LABO_FIREBASE_CLE_API`, `LABO_GOOGLE_CLIENT_WEB`.
3. **Déclarer dans Firebase l'appli Android** `fr.thibaut.laboemile` avec l'empreinte SHA-1 affichée par le workflow « Publier l'APK Android ».
4. Dans chaque appli : Espace Parent → Synchronisation → connexion avec Google ou avec le code copié depuis un appareil connecté.

Le code de connexion (préfixe `LABO1:`) est le JSON, en base64 URL, de `projectId`, `webApiKey`, `email`, `refreshToken` et `uid`. Les codes des versions précédentes, qui portaient en plus `desktopClientId` et `desktopClientSecret`, restent acceptés.

Un compte refusé par les règles est déconnecté (« Ce compte n'a pas accès. ») ; les leçons et la progression restent sur l'appareil.
