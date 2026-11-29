/// Choix de la voix de lecture (Dart pur), et réglage « Voix » du parent. Le
/// réglage reste sur l'appareil : ni synchronisé, ni dans la sauvegarde.
library;

import 'package:shared_preferences/shared_preferences.dart';

/// Une voix proposée par l'appareil.
class InfoVoix {
  /// Identifiant stable, rangé dans le réglage.
  final String id;
  final String nom;

  /// « fr-FR », « en_GB »…
  final String langue;
  final bool locale;

  const InfoVoix(this.id, this.nom, this.langue, {this.locale = true});

  String get _code => langue.toLowerCase().replaceAll('_', '-');
}

/// Voix « fantaisie » d'Apple (robots, cloches, grands-parents…).
const Set<String> _fantaisies = {
  'albert', 'bad news', 'bahh', 'bells', 'boing', 'bubbles', 'cellos', //
  'deranged', 'eddy', 'flo', 'fred', 'good news', 'grandma', 'grandpa',
  'grand-mère', 'grand-père', 'hysterical', 'jester', 'junior', 'kathy',
  'organ', 'pipe organ', 'ralph', 'reed', 'rocko', 'sandy', 'shelley',
  'superstar', 'trinoids', 'whisper', 'wobble', 'zarvox',
};

bool estFantaisie(InfoVoix v) =>
    v.id.toLowerCase().contains('eloquence') ||
    _fantaisies.contains(v.nom.split('(').first.trim().toLowerCase());

const Map<String, List<String>> _connues = {
  'fr': ['thomas', 'audrey', 'aurélie', 'aurelie', 'marie', 'google', //
    'denise', 'henri', 'hortense', 'julie', 'paul'],
  'en': ['daniel', 'kate', 'serena', 'arthur', 'martha', 'oliver', 'google', //
    'hazel', 'susan', 'george'],
};

/// Plus la note est petite, meilleure est la voix.
List<int> _note(InfoVoix v, String langue) {
  final texte = '${v.nom} ${v.id}'.toLowerCase();
  final preferee = v._code == (langue == 'en' ? 'en-gb' : 'fr-fr');
  final qualite = [
    'premium',
    'enhanced',
    'amélior',
    'siri',
  ].indexWhere(texte.contains);
  final connue = (_connues[langue] ?? const []).indexWhere(
    v.nom.toLowerCase().contains,
  );
  final (int groupe, int rang) = preferee
      ? (qualite >= 0
            ? (0, qualite)
            : connue >= 0
            ? (1, connue)
            : (2, 0))
      // Puis les autres pays : le Canada d'abord pour le français.
      : (v._code == 'fr-ca' ? 3 : 4, qualite >= 0 ? qualite : 9);
  return [estFantaisie(v) ? 1 : 0, groupe, rang, v.locale ? 0 : 1];
}

/// Voix de [langue] ('fr' ou 'en'), la meilleure d'abord. Les voix fantaisie
/// n'y sont que s'il n'y a rien d'autre.
List<InfoVoix> voixClassees(List<InfoVoix> voix, String langue) {
  final de = [
    for (final v in voix)
      if (v._code.split('-').first == langue) v,
  ];
  final serieuses = [
    for (final v in de)
      if (!estFantaisie(v)) v,
  ];
  final res = serieuses.isEmpty ? de : serieuses;
  final notes = {for (final v in res) v: _note(v, langue)};
  final rangs = {for (var i = 0; i < res.length; i++) res[i]: i};
  return [...res]..sort((a, b) {
    for (var i = 0; i < notes[a]!.length; i++) {
      final c = notes[a]![i].compareTo(notes[b]![i]);
      if (c != 0) return c;
    }
    return rangs[a]!.compareTo(rangs[b]!);
  });
}

/// La voix [choisie] par le parent si elle existe encore, sinon la meilleure
/// (« Automatique ») ; null s'il n'y a aucune voix dans cette langue.
InfoVoix? choisirVoix(List<InfoVoix> voix, String langue, {String? choisie}) {
  final classees = voixClassees(voix, langue);
  for (final v in classees) {
    if (v.id == choisie) return v;
  }
  return classees.firstOrNull;
}

/// Réglage « Voix » de cet appareil, gardé en mémoire pour être lu sans
/// attente (Safari exige que la lecture parte dès l'appui).
class ReglagesVoix {
  static const int vitesseMin = -2;
  static const int vitesseMax = 2;

  /// Pas de vitesse : 0 = normale.
  static int vitesse = 0;
  static final Map<String, String> _choix = {};

  /// null = Automatique.
  static String? choisie(String langue) => _choix[langue];

  /// Multiplie la vitesse de lecture, normale comme lente.
  static double get facteur => 1 + vitesse * 0.12;

  static String _cle(String langue) => 'voix_choisie_$langue';
  static const String _cleVitesse = 'voix_vitesse';

  static Future<void> charger() async {
    final prefs = await SharedPreferences.getInstance();
    vitesse = (prefs.getInt(_cleVitesse) ?? 0).clamp(vitesseMin, vitesseMax);
    _choix.clear();
    for (final langue in const ['fr', 'en']) {
      final v = prefs.getString(_cle(langue));
      if (v != null) _choix[langue] = v;
    }
  }

  static Future<void> choisir(String langue, String? id) async {
    id == null ? _choix.remove(langue) : _choix[langue] = id;
    final prefs = await SharedPreferences.getInstance();
    id == null
        ? await prefs.remove(_cle(langue))
        : await prefs.setString(_cle(langue), id);
  }

  static Future<void> reglerVitesse(int v) async {
    vitesse = v.clamp(vitesseMin, vitesseMax);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_cleVitesse, vitesse);
  }
}
