import 'dart:convert';

/// Logique pure (sans Flutter, sans réseau, sans fichier) de la mise à jour de
/// l'appli Android depuis les GitHub Releases du Labo.

const String kDepotMaj = 'projaFR/labo-emile';

/// Dernière version publiée.
const String kUrlDerniereVersion =
    'https://api.github.com/repos/$kDepotMaj/releases/latest';

/// Seul début d'adresse accepté pour télécharger un APK.
const String kPrefixeUrlApk =
    'https://github.com/$kDepotMaj/releases/download/';

/// Serveurs de fichiers de GitHub vers lesquels un téléchargement peut être
/// redirigé.
const Set<String> kHotesFichiersGithub = {
  'objects.githubusercontent.com',
  'release-assets.githubusercontent.com',
  'github-releases.githubusercontent.com',
};

/// Taille maximale acceptée (l'APK fait environ 22 Mo).
const int kTailleMaxApk = 200 * 1024 * 1024;

const String kCleMajDernierControle = 'maj_dernier_controle';
const String kCleMajVersionRefusee = 'maj_version_refusee';
const String kCleMajReprise = 'maj_reprise';

/// Les trois nombres de « 2.0.30 » ou « v2.0.30 » ; null si le texte n'a pas
/// cette forme.
List<int>? lireVersion(String texte) {
  final m = RegExp(
    r'^v?(\d{1,6})\.(\d{1,6})\.(\d{1,6})$',
  ).firstMatch(texte.trim());
  if (m == null) return null;
  return [for (var i = 1; i <= 3; i++) int.parse(m.group(i)!)];
}

/// Vrai seulement si [candidate] est lisible et strictement plus récente que
/// [installee] (lisible elle aussi).
bool versionPlusRecente(String candidate, String installee) {
  final a = lireVersion(candidate);
  final b = lireVersion(installee);
  if (a == null || b == null) return false;
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i] > b[i];
  }
  return false;
}

bool _httpsSimple(Uri u) =>
    u.scheme == 'https' && u.userInfo.isEmpty && u.port == 443;

/// Adresse d'un APK publié dans les Releases de ce dépôt, et rien d'autre.
bool urlApkAutorisee(String url) {
  if (!url.startsWith(kPrefixeUrlApk)) return false;
  // Pas de caractère codé, de retour en arrière ni d'espace.
  if (url.contains('%') ||
      url.contains('..') ||
      url.contains(r'\') ||
      url.contains(RegExp(r'\s'))) {
    return false;
  }
  final u = Uri.tryParse(url);
  return u != null &&
      _httpsSimple(u) &&
      u.host == 'github.com' &&
      u.toString().startsWith(kPrefixeUrlApk);
}

/// Adresse vers laquelle on accepte d'être redirigé pendant le téléchargement.
bool redirectionAutorisee(Uri u) {
  if (!_httpsSimple(u)) return false;
  if (kHotesFichiersGithub.contains(u.host)) return true;
  return urlApkAutorisee(u.toString());
}

/// Échec à montrer au parent, en français.
class ErreurMaj implements Exception {
  final String message;
  const ErreurMaj(this.message);
  @override
  String toString() => message;
}

/// Une version publiée et son APK.
class InfoMaj {
  final String version;
  final String url;
  final int taille;

  /// Empreinte en hexadécimal, si GitHub la fournit.
  final String? sha256;

  const InfoMaj({
    required this.version,
    required this.url,
    required this.taille,
    this.sha256,
  });
}

/// Lit la réponse de `releases/latest`. Renvoie null si elle ne contient pas
/// de mise à jour utilisable (brouillon, version illisible, APK absent ou à une
/// adresse refusée).
InfoMaj? lireDerniereVersion(String corps) {
  final Object? brut;
  try {
    brut = jsonDecode(corps);
  } catch (_) {
    return null;
  }
  if (brut is! Map) return null;
  if (brut['draft'] == true || brut['prerelease'] == true) return null;
  final etiquette = brut['tag_name'];
  if (etiquette is! String || lireVersion(etiquette) == null) return null;
  final version = lireVersion(etiquette)!.join('.');
  final fichiers = brut['assets'];
  if (fichiers is! List) return null;
  for (final f in fichiers) {
    if (f is! Map) continue;
    final nom = f['name'];
    final url = f['browser_download_url'];
    final taille = f['size'];
    if (nom != 'labo-emile-$version.apk') continue;
    if (url is! String || !urlApkAutorisee(url)) continue;
    if (taille is! int || taille <= 0 || taille > kTailleMaxApk) continue;
    final empreinte = f['digest'];
    String? sha256;
    if (empreinte != null) {
      // Une empreinte annoncée mais illisible : on refuse le fichier.
      final m = empreinte is String
          ? RegExp(r'^sha256:([0-9a-fA-F]{64})$').firstMatch(empreinte)
          : null;
      if (m == null) continue;
      sha256 = m.group(1)!.toLowerCase();
    }
    return InfoMaj(version: version, url: url, taille: taille, sha256: sha256);
  }
  return null;
}

/// Jour (heure du téléphone) tel qu'il est noté.
String jourMaj(DateTime d) => '${d.year}-${d.month}-${d.day}';

/// Contrôle automatique : une fois par jour au plus.
bool controleAFaire(String? dernierControle, DateTime maintenant) =>
    dernierControle != jourMaj(maintenant);

/// Contrôle automatique : propose une version plus récente, sauf si elle (ou
/// une plus récente) a déjà été refusée.
bool aProposer({
  required String disponible,
  required String installee,
  String? refusee,
}) =>
    versionPlusRecente(disponible, installee) &&
    (refusee == null ||
        lireVersion(refusee) == null ||
        versionPlusRecente(disponible, refusee));
