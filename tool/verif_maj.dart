// Sans Flutter : dart run tool/verif_maj.dart
// Mise à jour Android : versions, filtrage des adresses, lecture de la Release,
// téléchargement (faux serveur) et accord entre pubspec.yaml et version.dart.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:myapp/logic/maj_logic.dart';
import 'package:myapp/services/maj_telechargement.dart';
import 'package:myapp/version.dart';

var _faits = 0;

void verifier(bool condition, String nom) {
  if (!condition) {
    stderr.writeln('ECHEC : $nom');
    exit(1);
  }
  _faits++;
}

const _url = '${kPrefixeUrlApk}v2.0.31/labo-emile-2.0.31.apk';
const _cdn = 'https://release-assets.githubusercontent.com/x/y?sig=a%2Fb';

String _release({
  String etiquette = 'v2.0.31',
  String? nom,
  String url = _url,
  Object? taille = 6,
  Object? digest,
  bool brouillon = false,
}) => jsonEncode({
  'tag_name': etiquette,
  'draft': brouillon,
  'prerelease': false,
  'assets': [
    {
      'name': nom ?? 'labo-emile-2.0.31.apk',
      'browser_download_url': url,
      'size': taille,
      'digest': ?digest,
    },
  ],
});

Future<void> main() async {
  // Versions.
  verifier(versionPlusRecente('2.0.31', '2.0.30'), 'plus récente');
  verifier(versionPlusRecente('v2.0.100', '2.0.99'), 'nombres, pas texte');
  verifier(versionPlusRecente('2.1.0', '2.0.99'), 'mineure');
  verifier(versionPlusRecente('10.0.0', '9.9.9'), 'majeure');
  verifier(!versionPlusRecente('2.0.30', '2.0.30'), 'identique');
  verifier(!versionPlusRecente('2.0.9', '2.0.30'), 'plus ancienne');
  for (final mauvais in ['', '2.0', '2.0.31-beta', 'abc', '2.0.31+37']) {
    verifier(!versionPlusRecente(mauvais, '2.0.30'), 'illisible $mauvais');
  }

  // Adresses.
  verifier(urlApkAutorisee(_url), 'adresse normale');
  for (final u in [
    _url.replaceFirst('https', 'http'),
    _url.replaceFirst('github.com', 'github.com.exemple.net'),
    _url.replaceFirst('github.com', 'github.com:8443'),
    _url.replaceFirst('https://', 'https://moi@'),
    _url.replaceFirst('projaFR', 'autre'),
    '$kPrefixeUrlApk../../../../autre/depot/x.apk',
    '$kPrefixeUrlApk%2e%2e/%2e%2e/x.apk',
    '$kPrefixeUrlApk..\\x.apk',
    'https://exemple.net/?u=$_url',
    _cdn,
  ]) {
    verifier(!urlApkAutorisee(u), 'adresse refusée $u');
  }
  verifier(redirectionAutorisee(Uri.parse(_cdn)), 'CDN GitHub');
  verifier(
    redirectionAutorisee(Uri.parse('https://objects.githubusercontent.com/a')),
    'ancien CDN',
  );
  for (final u in [
    'http://objects.githubusercontent.com/a',
    'https://raw.githubusercontent.com/a',
    'https://objects.githubusercontent.com.exemple.net/a',
    'https://moi@objects.githubusercontent.com/a',
    'https://github.com/autre/depot/releases/download/v1/a.apk',
  ]) {
    verifier(!redirectionAutorisee(Uri.parse(u)), 'redirection refusée $u');
  }

  // Release.
  final empreinte = 'A' * 64;
  final info = lireDerniereVersion(_release(digest: 'sha256:$empreinte'))!;
  verifier(info.version == '2.0.31' && info.taille == 6, 'release lue');
  verifier(info.sha256 == empreinte.toLowerCase(), 'empreinte');
  verifier(lireDerniereVersion(_release())!.sha256 == null, 'sans empreinte');
  verifier(lireDerniereVersion(_release(digest: 'md5:12')) == null, 'md5');
  verifier(lireDerniereVersion(_release(brouillon: true)) == null, 'brouillon');
  verifier(lireDerniereVersion(_release(etiquette: 'essai')) == null, 'tag');
  verifier(lireDerniereVersion(_release(nom: 'autre.apk')) == null, 'nom');
  verifier(lireDerniereVersion(_release(url: _cdn)) == null, 'url');
  verifier(lireDerniereVersion(_release(taille: 0)) == null, 'taille nulle');
  verifier(lireDerniereVersion('pas du json') == null, 'texte');
  verifier(lireDerniereVersion('[]') == null, 'liste');

  // Une fois par jour, et refus retenu jusqu'à la version suivante.
  final jour = DateTime(2026, 12, 1, 8);
  verifier(controleAFaire(null, jour), 'premier contrôle');
  verifier(
    !controleAFaire(jourMaj(jour), DateTime(2026, 12, 1, 23)),
    'même jour',
  );
  verifier(controleAFaire(jourMaj(jour), DateTime(2026, 12, 2)), 'lendemain');
  bool propose(String dispo, String? refusee) =>
      aProposer(disponible: dispo, installee: '2.0.30', refusee: refusee);
  verifier(propose('2.0.31', null), 'proposée');
  verifier(!propose('2.0.31', '2.0.31'), 'refusée');
  verifier(propose('2.0.32', '2.0.31'), 'suivante');
  verifier(!propose('2.0.30', null), 'déjà installée');

  // Téléchargement avec un faux serveur.
  final dossier = Directory.systemTemp.createTempSync('verif_maj');
  final cible = File('${dossier.path}/labo-emile.apk');
  final partiel = File('${cible.path}.part');
  const apk = InfoMaj(version: '2.0.31', url: _url, taille: 6);
  Stream<List<int>> blocs(List<List<int>> b) => Stream.fromIterable(b);
  final visites = <String>[];
  OuvrirMaj serveur(
    List<List<int>> corps, {
    String redirection = _cdn,
    int statut = 200,
  }) => (url) async {
    visites.add(url.toString());
    return url.host == 'github.com'
        ? ReponseMaj(302, redirection, blocs([]))
        : ReponseMaj(statut, null, blocs(corps));
  };

  final parts = <double>[];
  await telechargerApk(
    apk,
    cible,
    ouvrir: serveur([
      [1, 2, 3],
      [4, 5, 6],
    ]),
    progression: parts.add,
  );
  verifier(cible.lengthSync() == 6 && !partiel.existsSync(), 'complet');
  verifier(parts.length == 2 && parts.last == 1, 'progression');
  verifier(visites.length == 2, 'une redirection');

  Future<void> echec(
    String nom,
    OuvrirMaj ouvrir, {
    bool Function()? annule,
  }) async {
    var refuse = false;
    try {
      await telechargerApk(apk, cible, ouvrir: ouvrir, annule: annule);
    } on ErreurMaj {
      refuse = true;
    }
    verifier(refuse && !cible.existsSync() && !partiel.existsSync(), nom);
  }

  await echec(
    'trop court',
    serveur([
      [1, 2, 3],
    ]),
  );
  await echec(
    'trop long',
    serveur([
      [1, 2, 3, 4, 5, 6, 7],
    ]),
  );
  await echec(
    'annulé',
    serveur([
      [1, 2, 3],
    ]),
    annule: () => true,
  );
  await echec('statut', serveur([], statut: 500));
  await echec(
    'coupure',
    (url) async => ReponseMaj(200, null, () async* {
      yield [1, 2];
      throw const SocketException('coupé');
    }()),
  );
  visites.clear();
  await echec(
    'redirection inconnue',
    serveur([], redirection: 'https://exemple.net/a.apk'),
  );
  verifier(visites.length == 1, 'adresse inconnue jamais contactée');
  await echec(
    'redirection en http',
    serveur([], redirection: 'http://objects.githubusercontent.com/a'),
  );
  await echec('boucle', (url) async => ReponseMaj(302, _url, blocs([])));
  // « Annuler » pendant que le réseau ne répond plus.
  for (final (nom, ouvrir) in <(String, OuvrirMaj)>[
    ('annulé avant la réponse', (url) => Completer<ReponseMaj>().future),
    (
      'annulé en plein fichier',
      (url) async => ReponseMaj(200, null, () async* {
        yield [1, 2];
        await Completer<void>().future;
      }()),
    ),
  ]) {
    var annule = false;
    Timer(const Duration(milliseconds: 100), () => annule = true);
    final chrono = Stopwatch()..start();
    await echec(nom, ouvrir, annule: () => annule);
    verifier(chrono.elapsed < const Duration(seconds: 2), '$nom : immédiat');
  }
  dossier.deleteSync(recursive: true);

  // La version affichée est celle de pubspec.yaml.
  final pubspec = File('pubspec.yaml').readAsStringSync();
  verifier(
    RegExp(
      '^version: ${RegExp.escape(kVersionAppli)}\\+\\d+\\s*\$',
      multiLine: true,
    ).hasMatch(pubspec),
    'version.dart = pubspec.yaml',
  );

  stdout.writeln('verif_maj : $_faits vérifications réussies.');
}
