# Mettre à jour le Labo sans câble (Android)

Une fois ceci fait, chaque nouvelle version envoyée sur GitHub est fabriquée toute seule, et le téléphone la propose : « Nouvelle version disponible : mettre à jour ? ».

Les réglages de la connexion Google (obligatoires depuis la 2.0.31) sont expliqués dans [`CONNEXION.md`](CONNEXION.md).

Les étapes A et B se font **une seule fois**. L'étape A et ses secrets doivent être faits **avant** le premier envoi (push) de la version 2.0.30.

## A. Créer la clé de signature (sur le PC)

La clé prouve à Android que la mise à jour vient bien de toi. Tu n'as **aucun mot de passe à choisir ni à retenir** : le script le crée et le range à côté de la clé. **Si tu perds ce dossier, plus aucune mise à jour n'est possible** : il faudrait désinstaller et recommencer.

Avant de commencer, ouvre la page des secrets (partie B, étape 1) : le script enchaîne directement.

1. Ouvre PowerShell (menu Démarrer, tape « PowerShell »).
2. Copie cette ligne, colle-la (clic droit) et appuie sur Entrée :

   ```
   powershell -ExecutionPolicy RemoteSigned -File "C:\Users\proja\Projets\LaboEmile\tool\creer_cle.ps1"
   ```

   (La partie `-ExecutionPolicy RemoteSigned` autorise ce script du PC, pour cette fois seulement. Aucun réglage de Windows n'est changé.)
3. **Copie tout le dossier** `C:\Users\proja\Cles\labo-emile` en lieu sûr et privé (clé USB rangée, ou coffre en ligne privé). Il contient la clé (`labo-emile.p12`) et son mot de passe (`mot-de-passe.txt`).

N'envoie ces fichiers ni `android\key.properties` à personne, et ne les mets pas dans le dossier du projet.

## B. Donner la clé à GitHub (deux « secrets »)

1. Va sur <https://github.com/projaFR/labo-emile/settings/secrets/actions> (ou : le dépôt, puis **Settings**, **Secrets and variables**, **Actions**).
2. Le script a mis la **clé** dans le presse-papiers. **New repository secret**. Name : `LABO_CLE_BASE64`. Secret : colle (Ctrl+V). **Add secret**. Reviens dans PowerShell et appuie sur **Entrée**.
3. Le script a mis le **mot de passe** dans le presse-papiers. **New repository secret**. Name : `LABO_CLE_MOT_DE_PASSE`. Secret : colle (Ctrl+V). **Add secret**. Reviens dans PowerShell et appuie sur **Entrée**.
4. Le script vide le presse-papiers (ne ferme pas la fenêtre avant). Si l'historique du presse-papiers est activé : touches **Windows + V**, puis **Effacer tout**.

Raté ou interrompu ? Relance la même commande : la clé et le mot de passe existants sont gardés, jamais remplacés.

## C. Publier la version

Demande l'envoi (push) sur GitHub. Dans l'onglet **Actions**, « Publier l'APK Android » doit finir en vert (environ 10 minutes). La version apparaît alors dans <https://github.com/projaFR/labo-emile/releases>.

En rouge à cause d'un secret : crée-le, puis ouvre l'exécution rouge dans **Actions** et clique sur **Re-run all jobs**.

## D. Passer à la nouvelle clé (une seule fois par téléphone)

La nouvelle appli n'a pas la même signature : il faut **désinstaller** l'ancienne, ce qui efface ses données sur le téléphone. Fais **un téléphone à la fois, en entier**, et pendant ce temps **personne ne joue** sur aucun appareil (ni l'autre téléphone, ni le PC, ni l'iPad).

Pourquoi : « Restaurer une sauvegarde » remplace la progression **partout**, au prochain échange avec le nuage. Une sauvegarde prise juste avant ne perd rien ; une vieille sauvegarde effacerait ce qui a été fait depuis.

À noter avant de commencer, car **ni la synchro ni la sauvegarde ne les gardent** :
- le **code parent** (il redevient `1234` : change-le tout de suite après) ;
- la **clé Gemini**, le modèle choisi et les résultats des tests de modèles ;
- le **réglage de la voix** (voix choisie et vitesse) ;
- la **connexion au compte** (Google / Firebase) du téléphone.

La sauvegarde garde, elle : diamants, étoiles, leçons et dictées, mémoire des questions, mots découverts, questions masquées, sons, vibrations, temps du chrono et niveau. La synchro ramène la même chose **sauf** sons, vibrations, chrono et niveau.

1. **Synchro.** Synchronise d'abord les autres appareils où Émile a joué, puis ce téléphone : Espace Parent, **Synchroniser maintenant**. Vérifie le message « Synchronisation terminée » et note le nombre de diamants.
2. **Code de connexion.** Sur ce téléphone, bouton **Copier le code de connexion (iPad / Web)** (**Copier le code** depuis la 2.0.31), et colle-le dans une note à part. Ce code donne accès au compte : ne le partage pas, efface la note à la fin. (Pas de synchro configurée ? Saute les étapes 1, 2 et 8 : seule la sauvegarde compte.)
3. **Sauvegarde.** Espace Parent, **Copier la sauvegarde**, puis colle-la hors de l'appli (message à toi-même ou fichier).
4. **Vérifie la sauvegarde** : recopie le texte depuis ce message, **Restaurer une sauvegarde**, colle, **VÉRIFIER**. Le résumé doit montrer les bons diamants et leçons. Appuie sur **ANNULER**. Si le texte est refusé, il est coupé : envoie-le autrement, ne continue pas.
5. **Désinstalle** le Labo d'Émile.
6. **Installe** depuis le téléphone : ouvre <https://github.com/projaFR/labo-emile/releases>, touche le fichier `labo-emile-X.Y.Z.apk`, puis ouvre-le. Android demande d'autoriser le navigateur à installer des applis : active-le, reviens, **Installer**. (Si Play Protect s'inquiète : « Installer quand même ».)
7. **Restaure** : ouvre le Labo, Espace Parent (code `1234`), **Restaurer une sauvegarde**, colle la sauvegarde de l'étape 3, **VÉRIFIER**, **RESTAURER**.
8. **Reconnecte et synchronise** : Espace Parent, rubrique **Synchronisation**, colle le code dans « Coller le code », **Se connecter** (ou **Se connecter avec Google**). Puis **Synchroniser**.
9. Vérifie les diamants et les leçons. Remets le code parent, la clé Gemini et la voix. Efface la note du code de connexion.

Pour le **deuxième téléphone**, recommence à l'étape 1 (nouvelle synchro, **nouvelle** sauvegarde prise sur ce téléphone : ne réutilise pas celle du premier).

## E. Ensuite, à chaque mise à jour

- Au démarrage (une fois par jour au plus, avec Internet), le Labo propose la nouvelle version. « Plus tard » : elle n'est plus proposée toute seule.
- À tout moment : Espace Parent, tout en bas, **Rechercher une mise à jour**.
- La première fois, Android demande d'autoriser le **Labo d'Émile** à installer des applis : active, puis flèche retour.
- La progression est conservée.

## Pour le développeur

- Une version est publiée quand `pubspec.yaml` (`X.Y.Z+N`) et `lib/version.dart` portent un `X.Y.Z` nouveau, avec un `N` plus grand que celui de la dernière Release. Une Release existante n'est jamais écrasée.
- APK : `flutter build apk --release --target-platform android-arm64` (sans `--split-per-abi`, qui changerait le versionCode).
- Sur le PC, `android/key.properties` fait signer avec la même clé. Sans ce fichier, repli sur la clé de debug avec un avertissement : un tel APK ne s'installe pas par-dessus celui de GitHub.
