/// Dictée sur cahier (Dart pur, sans Flutter ni stockage).
///
/// Émile écrit à la main sur son cahier : l'appli dicte, puis il se relit et se
/// corrige lui-même. Aucune saisie au clavier, et le texte n'est jamais montré
/// pendant la dictée.
///
/// ÉTOILES :
///  - étoile 1 : la dictée a été dictée et écrite jusqu'au bout ;
///  - étoile 2 : la correction est faite (toutes les phrases passées, tous les
///    mots rouges réécrits) ;
///  - étoile 3 : la chasse aux fautes de l'étape 5 est réussie (la seule que
///    l'appli vérifie vraiment : voir `chasse_jeu_logic.dart`).
/// Aucune étoile ne dépend du NOMBRE de mots rouges déclarés : sinon Émile
/// serait tenté de cacher ses fautes.
library;

import 'dart:convert';

import '../models/lesson_model.dart';

/// Les 3 questions de l'étape « je me relis ».
const List<String> kQuestionsRelecture = [
  'Majuscules et points : chaque phrase commence-t-elle par une majuscule '
      'et finit-elle par un point ?',
  'Qui fait l\'action ? Cherche le verbe de chaque phrase : s\'accorde-t-il '
      'avec celui qui fait l\'action ?',
  'Les pluriels : les noms qui sont plusieurs ont-ils un s à la fin ?',
];

/// Le texte de la dictée, phrase par phrase : les phrases de la feuille ; à
/// défaut, les courtes phrases dites avec les mots.
List<String> phrasesDeLaDictee(DicteeModel d) {
  final phrases = [
    for (final p in d.phrases)
      if (p.trim().isNotEmpty) p.trim(),
  ];
  if (phrases.isNotEmpty) return phrases;
  return [
    for (final m in d.mots)
      if (m.contexte.trim().isNotEmpty) m.contexte.trim(),
  ];
}

/// La phrase découpée en groupes de mots à dicter (au plus [taille] mots, on
/// coupe aussi après une virgule). Aucun groupe vide.
List<String> groupesDeMots(String phrase, {int taille = 4}) {
  final mots = phrase.trim().split(RegExp(r'\s+')).where((m) => m.isNotEmpty);
  final propositions = <List<String>>[];
  var courante = <String>[];
  for (final m in mots) {
    courante.add(m);
    if (RegExp(r'[,;:]$').hasMatch(m)) {
      propositions.add(courante);
      courante = [];
    }
  }
  if (courante.isNotEmpty) propositions.add(courante);
  final groupes = <String>[];
  for (final p in propositions) {
    // Morceaux de taille égale plutôt qu'un dernier groupe d'un seul mot.
    final n = (p.length / taille).ceil();
    final t = (p.length / n).ceil();
    for (var i = 0; i < p.length; i += t) {
      groupes.add(p.sublist(i, i + t > p.length ? p.length : i + t).join(' '));
    }
  }
  return groupes;
}

/// Les mots d'une phrase, tels qu'ils seront touchés à la correction.
List<String> motsDeLaPhrase(String phrase) =>
    phrase.trim().split(RegExp(r'\s+')).where((m) => m.isNotEmpty).toList();

final RegExp _bords = RegExp(r'^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$', unicode: true);

/// Le mot sans ponctuation autour (« jardins, » donne « jardins »). Vide si le
/// morceau n'est pas un mot (tiret seul, point d'interrogation...).
String nettoyerMot(String morceau) => morceau.replaceAll(_bords, '');

enum EtapeCahier {
  mots,
  dictee,
  relecture,
  correction,
  aReecrire,
  chasse,
  fin,
}

/// Déroulé d'une séance de dictée sur cahier.
class SeanceCahier {
  final List<MotDictee> motsPieges;
  final List<String> phrases;
  final List<List<String>> groupes;

  EtapeCahier etape;

  // Étape 1 : mots difficiles.
  int indexMot = 0;
  final List<String> motsRates = [];

  // Étape 2 : la dictée.
  int phrase = 0;
  int groupe = 0;
  bool dicteeEcrite = false;

  // Étape 3 : je me relis.
  int question = 0;

  // Étape 4 : je me corrige.
  int phraseCorrection = 0;
  final List<Set<int>> _marques;
  List<String> aReecrire = const [];
  int indexReecrire = 0;
  bool correctionFaite = false;

  // Étape 5 : chasse aux fautes.
  bool chasseReussie = false;

  /// Découpage d'une phrase en morceaux touchables à la correction.
  final List<String> Function(String phrase) decouper;

  SeanceCahier({
    required this.motsPieges,
    required this.phrases,
    this.decouper = motsDeLaPhrase,
  }) : groupes = [for (final p in phrases) groupesDeMots(p)],
      _marques = [for (final _ in phrases) <int>{}],
      etape = motsPieges.isNotEmpty
          ? EtapeCahier.mots
          : phrases.isNotEmpty
          ? EtapeCahier.dictee
          : EtapeCahier.fin;

  // ── Étape 1 ──────────────────────────────────────────────────────────────
  MotDictee get motCourant => motsPieges[indexMot];

  /// Émile a vérifié son mot sur le cahier : juste ou raté.
  void repondreMot({required bool juste}) {
    if (etape != EtapeCahier.mots) return;
    if (!juste) motsRates.add(motCourant.mot);
    indexMot++;
    if (indexMot >= motsPieges.length) {
      etape = phrases.isNotEmpty ? EtapeCahier.dictee : EtapeCahier.fin;
    }
  }

  // ── Étape 2 ──────────────────────────────────────────────────────────────
  String get groupeCourant => groupes[phrase][groupe];

  /// « Suivant » : le groupe suivant, la phrase suivante, puis la relecture.
  void dicterSuivant() {
    if (etape != EtapeCahier.dictee) return;
    if (groupe + 1 < groupes[phrase].length) {
      groupe++;
    } else if (phrase + 1 < phrases.length) {
      phrase++;
      groupe = 0;
    } else {
      dicteeEcrite = true;
      etape = EtapeCahier.relecture;
    }
  }

  // ── Étape 3 ──────────────────────────────────────────────────────────────
  /// Question de relecture suivante ; après la dernière, la correction.
  void questionSuivante() {
    if (etape != EtapeCahier.relecture) return;
    question++;
    if (question >= kQuestionsRelecture.length) {
      etape = EtapeCahier.correction;
    }
  }

  // ── Étape 4 ──────────────────────────────────────────────────────────────
  String get phraseACorriger => phrases[phraseCorrection];

  bool estRouge(int phraseIndex, int mot) =>
      _marques[phraseIndex].contains(mot);

  /// Émile touche un mot raté (le rouge s'enlève en touchant de nouveau).
  void basculerMot(int mot) {
    if (etape != EtapeCahier.correction) return;
    final morceaux = decouper(phraseACorriger);
    if (mot < 0 ||
        mot >= morceaux.length ||
        nettoyerMot(morceaux[mot]).isEmpty) {
      return;
    }
    if (!_marques[phraseCorrection].remove(mot)) {
      _marques[phraseCorrection].add(mot);
    }
  }

  /// Mots rouges de toute la séance, sans doublon, dans l'ordre du texte.
  List<String> get rouges {
    final vus = <String>{};
    final res = <String>[];
    for (var p = 0; p < phrases.length; p++) {
      final morceaux = decouper(phrases[p]);
      for (final i in _marques[p].toList()..sort()) {
        final m = nettoyerMot(morceaux[i]);
        if (m.isNotEmpty && vus.add(m.toLowerCase())) res.add(m);
      }
    }
    return res;
  }

  /// Phrase suivante ; après la dernière, les mots rouges à réécrire (ou la
  /// fin s'il n'y en a pas).
  void phraseCorrectionSuivante() {
    if (etape != EtapeCahier.correction) return;
    if (phraseCorrection + 1 < phrases.length) {
      phraseCorrection++;
      return;
    }
    aReecrire = rouges;
    indexReecrire = 0;
    if (aReecrire.isEmpty) {
      correctionFaite = true;
      etape = EtapeCahier.fin;
    } else {
      etape = EtapeCahier.aReecrire;
    }
  }

  String get motAReecrire => aReecrire[indexReecrire];

  /// Émile a réécrit le mot rouge sur son cahier.
  void motReecrit() {
    if (etape != EtapeCahier.aReecrire) return;
    indexReecrire++;
    if (indexReecrire >= aReecrire.length) {
      correctionFaite = true;
      etape = EtapeCahier.fin;
    }
  }

  // ── Étape 5 ──────────────────────────────────────────────────────────────
  /// La correction est faite : place à la chasse aux fautes (si le texte permet
  /// des fautes sûres ; sinon la séance reste à sa fin).
  void passerALaChasse() {
    if (etape == EtapeCahier.fin && correctionFaite && !chasseReussie) {
      etape = EtapeCahier.chasse;
    }
  }

  /// La chasse aux fautes est terminée (réussie ou non) : fin de la séance.
  void chasseTerminee({required bool reussie}) {
    if (etape != EtapeCahier.chasse) return;
    chasseReussie = reussie;
    etape = EtapeCahier.fin;
  }

  // ── Étoiles ──────────────────────────────────────────────────────────────
  /// Étoile 1 : dictée écrite jusqu'au bout.
  bool get etoile1 => dicteeEcrite;

  /// Étoile 2 : correction faite. Ne dépend pas du nombre de mots rouges.
  bool get etoile2 => correctionFaite;

  /// Étoile 3 : chasse aux fautes réussie.
  bool get etoile3 => chasseReussie;
}

// ── Mots rouges enregistrés ─────────────────────────────────────────────────

/// Clé de stockage local (SharedPreferences) des mots rouges d'une dictée.
/// Depuis 2.0.40 : synchronisés (`dictees` de la progression) et sauvegardés.
String cleMotsRouges(String titre) => 'dictee_rouges_$titre';

/// Les mots rouges d'une séance, et les mots difficiles ratés à l'étape 1.
class SeanceRouges {
  /// Jour de la séance (AAAA-MM-JJ).
  final String jour;
  final List<String> rouges;
  final List<String> difficiles;

  /// Identité de la séance (horodatage de sa création, 2.0.40) : sert à la
  /// retrouver d'un appareil à l'autre. Absente d'une séance plus ancienne.
  final String? id;

  /// Dernière retouche de « Papa vérifie » (horodatage) ; la plus récente gagne
  /// à la fusion entre appareils.
  final String? maj;

  const SeanceRouges({
    required this.jour,
    required this.rouges,
    this.difficiles = const [],
    this.id,
    this.maj,
  });

  /// Même séance, avec d'autres mots rouges (retouche de « Papa vérifie »).
  SeanceRouges avecRouges(List<String> nouveaux, String majLe) => SeanceRouges(
    jour: jour,
    rouges: nouveaux,
    difficiles: difficiles,
    id: id,
    maj: majLe,
  );

  /// Ce qui permet de reconnaître la même séance sur deux appareils.
  String get identite =>
      id ??
      'x|$jour|${(rouges.map((m) => m.toLowerCase()).toList()..sort()).join(',')}'
          '|${(difficiles.map((m) => m.toLowerCase()).toList()..sort()).join(',')}';

  Map<String, dynamic> toJson() => {
    'jour': jour,
    'rouges': rouges,
    if (difficiles.isNotEmpty) 'difficiles': difficiles,
    if (id != null) 'id': id,
    if (maj != null) 'maj': maj,
  };
}

List<String> _listeTextes(Object? v) => [
  if (v is List)
    for (final e in v)
      if (e is String && e.trim().isNotEmpty) e,
];

/// Lecture tolérante de l'historique : un texte abîmé donne une liste vide.
List<SeanceRouges> lireHistoriqueRouges(String? json) {
  if (json == null || json.isEmpty) return const [];
  try {
    final v = jsonDecode(json);
    final liste = v is Map ? v['seances'] : null;
    if (liste is! List) return const [];
    return [
      for (final s in liste)
        if (s is Map && s['jour'] is String)
          SeanceRouges(
            jour: s['jour'] as String,
            rouges: _listeTextes(s['rouges']),
            difficiles: _listeTextes(s['difficiles']),
            id: s['id'] is String ? s['id'] as String : null,
            maj: s['maj'] is String ? s['maj'] as String : null,
          ),
    ];
  } catch (_) {
    return const [];
  }
}

/// Nombre de séances gardées dans l'historique d'une dictée.
const int kSeancesGardees = 30;

String ecrireHistoriqueRouges(List<SeanceRouges> seances) => jsonEncode({
  'v': 1,
  'seances': [for (final x in seances) x.toJson()],
});

/// Ajoute une séance à l'historique (les [max] dernières sont gardées).
String ajouterSeanceRouges(
  String? json,
  SeanceRouges s, {
  int max = kSeancesGardees,
}) {
  final toutes = [...lireHistoriqueRouges(json), s];
  final gardees = toutes.length > max
      ? toutes.sublist(toutes.length - max)
      : toutes;
  return ecrireHistoriqueRouges(gardees);
}

/// « Papa vérifie » : remplace les mots rouges de la dernière séance (celle
/// qui vient de finir). Sans séance, en crée une pour [jour].
String remplacerRougesDerniereSeance(
  String? json,
  List<String> rouges, {
  required String jour,
  required String maj,
}) {
  final h = lireHistoriqueRouges(json);
  if (h.isEmpty) {
    return ecrireHistoriqueRouges([
      SeanceRouges(jour: jour, rouges: rouges, id: maj, maj: maj),
    ]);
  }
  return ecrireHistoriqueRouges([
    ...h.sublist(0, h.length - 1),
    h.last.avecRouges(rouges, maj),
  ]);
}

/// Les mots rouges du texte d'après les mots choisis (en minuscules), sans
/// doublon et dans l'ordre du texte, avec leur écriture du texte.
List<String> rougesDuTexte(
  List<String> phrases,
  Set<String> choisis, {
  List<String> Function(String phrase) decouper = motsDeLaPhrase,
}) {
  final vus = <String>{};
  final res = <String>[];
  for (final p in phrases) {
    for (final morceau in decouper(p)) {
      final m = nettoyerMot(morceau);
      final cle = m.toLowerCase();
      if (m.isNotEmpty && choisis.contains(cle) && vus.add(cle)) res.add(m);
    }
  }
  return res;
}

/// Mots rouges de la dernière séance (ceux à retravailler).
List<String> motsRougesActuels(List<SeanceRouges> historique) =>
    historique.isEmpty ? const [] : historique.last.rouges;
