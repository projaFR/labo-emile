# Connexion Google et protection des données (à faire une seule fois)

À faire par le parent, avec le compte Google `thibautlb@gmail.com`. Faire les étapes **dans l'ordre**, les étapes 1 à 3 **avant** l'envoi (push) de la version 2.0.31.

Aucune des valeurs ci-dessous ne s'écrit dans le dossier du projet : on les copie d'une page web à l'autre.

## 1. Activer Google (probablement déjà fait pour Réviser)

1. Ouvre <https://console.firebase.google.com> et clique sur le projet (celui de Réviser).
2. À gauche : **Authentication** (parfois rangé sous « Créer » ou « Sécurité »), onglet **Méthode de connexion** (Sign-in method).
3. La ligne **Google** doit être « Activé ». Sinon : **Ajouter un fournisseur**, **Google**, **Activer**, **Enregistrer**.
4. Conseillé : si les lignes **Adresse e-mail/Mot de passe** ou **Anonyme** sont « Activé », désactive-les (clique sur la ligne, éteins **Activer**, **Enregistrer**). Ni le Labo (depuis la 2.0.31) ni Réviser ne s'en servent : les deux se connectent avec Google seulement (vérifié dans leur code), et Cartable utilise un compte de service, qui n'est pas concerné. Un appareil du Labo resté sur l'ancien compte e-mail devra se reconnecter.

## 2. Publier les règles de protection

1. À gauche : **Firestore Database**, onglet **Règles**.
2. Par prudence, copie d'abord le texte actuel dans un message à toi-même.
**Attention :** colle toujours le bloc **complet** de `CONTRAT_SYNC.md`, jamais le fichier `firestore.rules` de Réviser seul. Il ne contient pas les règles du Labo : le publier couperait la synchronisation du Labo.

3. Ouvre [`../CONTRAT_SYNC.md`](../CONTRAT_SYNC.md), section 2. Copie **tout** le bloc (de `rules_version` à la dernière accolade).
4. Dans la console, efface tout, colle, **Publier**.

Dès cet instant, seul `thibautlb@gmail.com` lit et écrit les données du Labo, même avec les anciennes versions de l'appli. Un appareil connecté autrement (ancien compte e-mail / mot de passe) ne synchronise plus : il suffira de le reconnecter avec Google ou avec un code.

## 3. Créer les 3 variables GitHub

Ouvre <https://github.com/projaFR/labo-emile/settings/variables/actions> (ou : le dépôt, **Settings**, **Secrets and variables**, **Actions**, onglet **Variables**). Pour chaque ligne : **New repository variable**, recopie le nom, colle la valeur (sans guillemets ni espace), **Add variable**.

| Nom | Où trouver la valeur dans la console Firebase |
|---|---|
| `LABO_FIREBASE_PROJET` | Roue dentée en haut à gauche, **Paramètres du projet**, onglet **Général**, ligne **ID du projet**. |
| `LABO_FIREBASE_CLE_API` | Même page, ligne **Clé API Web**. |
| `LABO_GOOGLE_CLIENT_WEB` | **Authentication**, **Méthode de connexion**, **Google**, déplie **Configuration du SDK Web**, ligne **ID client Web** (finit par `.apps.googleusercontent.com`). Ne copie pas le « code secret ». |

Ce sont des **variables**, pas des secrets : ces trois valeurs sont publiques par nature (elles sont dans l'appli) et peuvent apparaître dans les journaux GitHub. Ce qui protège les données, ce sont les règles de l'étape 2.

Si la ligne **Clé API Web** n'existe pas, c'est la même valeur que **« webApiKey »** (ou **« apiKey »**, elle commence par `AIza`) dans le fichier `assets\firebase_config.json` de Réviser, que le parent ouvre lui-même.

**Restrictions de la clé API** (page « Identifiants » de la console Google Cloud) :

- Aucune restriction **d'application** (« applications Android » ou « sites web ») : les appels de l'appli seraient refusés (erreur 403).
- Ne change rien à ses restrictions sans besoin.
- Si une restriction **d'API** est en place ou ajoutée, garde au moins **Identity Toolkit API**, **Token Service API** et **Cloud Firestore API** (ce sont aussi celles que Réviser utilise, avec le même projet), ainsi que toute autre API déjà cochée dont tu ne connais pas l'usage. Teste ensuite la connexion et la synchronisation du Labo **et** de Réviser.

## 4. Publier la version, puis lire l'empreinte SHA-1

1. Demande l'envoi (push) sur GitHub.
2. Onglet **Actions** du dépôt, « Publier l'APK Android », ouvre l'exécution. Elle doit finir en vert.
   - Rouge avec « Variable ... absente » : refais l'étape 3, puis **Re-run all jobs**.
3. Sur la page de l'exécution, en bas, le résumé « Appli Android à déclarer dans Firebase » affiche le nom du package et l'**empreinte SHA-1**. Copie l'empreinte.

## 5. Déclarer l'appli Android dans Firebase

1. Console Firebase, **Paramètres du projet**, onglet **Général**, tout en bas **Vos applications**.
2. S'il n'y a pas encore d'appli `fr.thibaut.laboemile` : **Ajouter une application**, icône **Android**. Nom du package : `fr.thibaut.laboemile`. Pseudo : `Labo d'Émile`. Certificat de signature SHA-1 : colle l'empreinte. **Enregistrer l'application**.
3. Si elle existe déjà : clique dessus, **Ajouter une empreinte**, colle, **Enregistrer**.
4. Le fichier `google-services.json` proposé est **inutile** : ne le télécharge pas. Ignore aussi les étapes « Ajouter le SDK » (clique sur Suivant jusqu'à la fin).

Aucune nouvelle fabrication n'est nécessaire après cette étape. Compte quelques minutes avant que Google la prenne en compte.

## 6. Se connecter

- **Téléphone** : mets l'appli à jour, Espace Parent, **Synchronisation**, **Se connecter avec Google**, choisis `thibautlb@gmail.com`. Un téléphone déjà connecté avec ce compte le reste : rien à faire.
- **PC** : même bouton (la connexion s'ouvre dans le navigateur).
- **iPad / navigateur** : sur un appareil connecté, **Copier le code** ou **Envoyer par e-mail** ; sur l'iPad, colle-le dans **Coller le code**, **Se connecter**.

Le code de connexion ouvre le compte à qui le possède : ne l'envoie qu'à toi-même et supprime le message ensuite.

## En cas de souci

| Ce qu'on voit | Que faire |
|---|---|
| Pas de bouton Google sur le téléphone | L'APK n'a pas été fabriqué par GitHub avec les 3 variables (un APK fabriqué sur le PC n'a pas le bouton, sauf avec les `--dart-define`). |
| On choisit le compte et rien ne se passe, ou « Connexion Google refusée » | Empreinte SHA-1 ou nom du package mal recopiés (étape 5), ou `LABO_GOOGLE_CLIENT_WEB` qui n'est pas l'ID client **Web**. |
| « Connexion refusée (400) » | `LABO_FIREBASE_CLE_API` mal recopiée, ou ID client d'un autre projet. |
| « Ce compte n'a pas accès. » | Un autre compte Google a été choisi. Reconnecte-toi avec `thibautlb@gmail.com`. Les leçons de l'appareil sont intactes. |
