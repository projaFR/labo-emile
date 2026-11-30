// `dart:io` : jamais importé directement par l'appli web (voir maj_plateforme).
import 'dart:async';
import 'dart:io';

import '../logic/maj_logic.dart';

/// Réponse d'une seule requête, sans redirection suivie.
class ReponseMaj {
  final int statut;
  final String? location;
  final Stream<List<int>> corps;
  const ReponseMaj(this.statut, this.location, this.corps);
}

typedef OuvrirMaj = Future<ReponseMaj> Function(Uri url);

const int kRedirectionsMax = 5;

/// Requête réelle : les redirections sont vérifiées une par une par l'appelant.
OuvrirMaj ouvrirAvec(HttpClient client) => (url) async {
  final requete = await client.getUrl(url).timeout(const Duration(seconds: 20));
  requete.followRedirects = false;
  final reponse = await requete.close().timeout(const Duration(seconds: 30));
  return ReponseMaj(
    reponse.statusCode,
    reponse.headers.value(HttpHeaders.locationHeader),
    reponse,
  );
};

/// Télécharge l'APK de [info] dans [destination]. Le fichier n'existe à ce nom
/// que s'il est complet ; au moindre problème, le fichier partiel est supprimé.
Future<void> telechargerApk(
  InfoMaj info,
  File destination, {
  required OuvrirMaj ouvrir,
  void Function(double part)? progression,
  bool Function()? annule,
  Duration attente = const Duration(seconds: 60),
}) async {
  if (!urlApkAutorisee(info.url)) {
    throw const ErreurMaj('Adresse de téléchargement refusée.');
  }
  final partiel = File('${destination.path}.part');
  IOSink? sortie;
  StreamIterator<List<int>>? blocs;
  var fini = false;
  // « Annuler » agit sans attendre le réseau : chaque attente est abandonnée.
  final arret = Completer<void>();
  final guet = Timer.periodic(const Duration(milliseconds: 200), (_) {
    if (!arret.isCompleted && (annule?.call() ?? false)) arret.complete();
  });
  Future<T> ouAnnule<T>(Future<T> action) => Future.any([
    action,
    arret.future.then<T>(
      (_) => throw const ErreurMaj('Téléchargement annulé.'),
    ),
  ]);
  try {
    await destination.parent.create(recursive: true);
    if (await destination.exists()) await destination.delete();

    var url = Uri.parse(info.url);
    var reponse = await ouAnnule(ouvrir(url));
    var sauts = 0;
    while (const {301, 302, 303, 307, 308}.contains(reponse.statut)) {
      await ouAnnule(reponse.corps.drain<void>());
      final suite = reponse.location;
      if (suite == null || ++sauts > kRedirectionsMax) {
        throw const ErreurMaj('Le téléchargement a été trop redirigé.');
      }
      url = url.resolve(suite);
      if (!redirectionAutorisee(url)) {
        throw const ErreurMaj('Redirection refusée : adresse inconnue.');
      }
      reponse = await ouAnnule(ouvrir(url));
    }
    if (reponse.statut != 200) {
      throw ErreurMaj('Téléchargement impossible (${reponse.statut}).');
    }

    sortie = partiel.openWrite();
    var recu = 0;
    blocs = StreamIterator(reponse.corps.timeout(attente));
    while (await ouAnnule(blocs.moveNext())) {
      final bloc = blocs.current;
      if (annule?.call() ?? false) {
        throw const ErreurMaj('Téléchargement annulé.');
      }
      recu += bloc.length;
      if (recu > info.taille) {
        throw const ErreurMaj("Le fichier reçu n'a pas la bonne taille.");
      }
      sortie.add(bloc);
      await sortie.flush();
      progression?.call(recu / info.taille);
    }
    await sortie.close();
    sortie = null;
    if (recu != info.taille) {
      throw const ErreurMaj('Le téléchargement est incomplet.');
    }
    if (annule?.call() ?? false) {
      throw const ErreurMaj('Téléchargement annulé.');
    }
    await partiel.rename(destination.path);
    fini = true;
  } on ErreurMaj {
    rethrow;
  } catch (_) {
    throw const ErreurMaj(
      'Le téléchargement a échoué. Vérifie la connexion Internet.',
    );
  } finally {
    guet.cancel();
    // Sans attendre : un réseau figé ne doit pas retenir la fermeture.
    blocs?.cancel().ignore();
    if (!fini) {
      try {
        await sortie?.close();
      } catch (_) {}
      try {
        if (await partiel.exists()) await partiel.delete();
      } catch (_) {}
    }
  }
}
