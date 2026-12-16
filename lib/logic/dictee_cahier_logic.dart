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
import 'dictee_groupes.dart';

export 'dictee_groupes.dart';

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

/// Les mots d'une phrase, tels qu'ils seront touchés à la correction.
List<String> motsDeLaPhrase(String phrase) =>
    phrase.trim().split(RegExp(r'\s+')).where((m) => m.isNotEmpty).toList();

final RegExp _bords = RegExp(r'^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$', unicode: true);

/// Le mot sans ponctuation autour (« jardins, » donne « jardins »). Vide si le
/// morceau n'est pas un mot (tiret seul, point d'interrogation...).
String nettoyerMot(String morceau) => morceau.replaceAll(_bords, '');

enum EtapeCahier { mots, dictee, relecture, correction, aReecrire, chasse, fin }

/// Ce que fait la séance sur cahier (les étapes du chemin, voir
/// `dictee_chemin.dart`).
enum ModeCahier {
  /// La dictée de phrases (étape 3 du chemin), comme avant.
  complet,

  /// Découvrir tous les mots : je regarde, je cache, j'écris, je vérifie.
  decouverte,

  /// La dictée de mots : la voix dit le mot, il l'écrit, puis correction.
  motsDictes,

  /// La dictée bilan (étape 5) : texte inédit validé par Papa, dicté par
  /// groupes puis corrigé comme la dictée de phrases (sans étoile ni mot rouge).
  bilan,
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
  /// Première phrase dictée dans cette séance (reprise après « J'arrête là »).
  final int debut;

  /// Rang après la dernière phrase de cette séance.
  int fin;

  /// Mots rouges des séances d'avant, pour la même dictée.
  final List<String> rougesAvant;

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

  /// Les groupes de morceaux qui deviennent rouges ensemble.
  final List<List<int>> Function(String phrase) grouper;

  /// Précision dite par la voix pour chaque phrase (souvent vide).
  final List<String> precisions;

  SeanceCahier({
    required this.motsPieges,
    required this.phrases,
    this.decouper = motsDeLaPhrase,
    this.grouper = groupesDeCorrection,
    Map<String, String> precisionsParent = const {},
    RepriseDictee? reprise,
    List<List<String>>? groupesDictes,
  }) : debut = reprise?.phrase ?? 0,
       fin = phrases.length,
       rougesAvant = reprise?.rouges ?? const [],
       groupes = groupesDictes ?? [for (final p in phrases) groupesDeMots(p)],
       precisions = precisionsDesPhrases(phrases, precisionsParent),
       _marques = [for (final _ in phrases) <int>{}],
       etape = motsPieges.isNotEmpty && reprise == null
           ? EtapeCahier.mots
           : phrases.isNotEmpty
           ? EtapeCahier.dictee
           : EtapeCahier.fin {
    phrase = debut;
    phraseCorrection = debut;
    motsRates.addAll(reprise?.difficiles ?? const []);
    final etat = reprise?.etat;
    if (etat != null) _appliquer(etat);
  }

  /// Vrai si Émile s'est arrêté avant la fin de la dictée.
  bool get partielle => fin < phrases.length;

  /// « J'arrête là » avec correction de ce qui est écrit : seulement à la fin
  /// d'une phrase de la dictée, et s'il en reste. À tout autre moment,
  /// « J'arrête là » met la séance en pause ([peutPauser]).
  bool get peutArreter =>
      etape == EtapeCahier.dictee &&
      phrases.length > phrase + 1 &&
      groupe + 1 == groupes[phrase].length;

  /// Il s'arrête : il relit et corrige ce qu'il a écrit.
  void arreterIci() {
    if (!peutArreter) return;
    fin = phrase + 1;
    etape = apresArret;
  }

  /// Étape qui suit un arrêt en fin de phrase (la dictée de mots n'a pas de
  /// relecture).
  EtapeCahier get apresArret => EtapeCahier.relecture;

  /// Pause possible à tout moment, tant que la séance n'est pas finie.
  bool get peutPauser =>
      etape != EtapeCahier.fin && etape != EtapeCahier.chasse;

  // ── Sauvegarde de la séance en cours (locale, à chaque pas) ─────────────
  /// Où il en est, pour reprendre exactement là (jamais synchronisé).
  Map<String, dynamic> instantane() => {
    'etape': etape.name,
    'indexMot': indexMot,
    'phrase': phrase,
    'groupe': groupe,
    'dicteeEcrite': dicteeEcrite,
    'question': question,
    'phraseCorrection': phraseCorrection,
    'marques': [for (final m in _marques) (m.toList()..sort())],
    'aReecrire': aReecrire,
    'indexReecrire': indexReecrire,
    'correctionFaite': correctionFaite,
    'fin': fin,
  };

  /// Reprise de la séance en cours : la position exacte, mots rouges compris.
  RepriseDictee get repriseEnCours => RepriseDictee(
    phrase: debut,
    rouges: rougesAvant,
    difficiles: List.of(motsRates),
    etat: instantane(),
  );

  void _appliquer(Map<String, dynamic> e) {
    int entier(String k, int max, int defaut) {
      final v = e[k];
      return v is int && v >= 0 && v <= max ? v : defaut;
    }

    final nom = e['etape'];
    final trouvee = EtapeCahier.values.where((x) => x.name == nom);
    if (trouvee.isEmpty ||
        trouvee.first == EtapeCahier.chasse ||
        trouvee.first == EtapeCahier.fin) {
      return;
    }
    etape = trouvee.first;
    indexMot = entier('indexMot', motsPieges.length, 0);
    if (etape == EtapeCahier.mots && indexMot >= motsPieges.length) {
      indexMot = 0;
    }
    final n = phrases.length;
    phrase = entier('phrase', n > 0 ? n - 1 : 0, debut);
    groupe = entier('groupe', n > 0 ? groupes[phrase].length - 1 : 0, 0);
    dicteeEcrite = e['dicteeEcrite'] == true;
    question = entier('question', kQuestionsRelecture.length - 1, 0);
    fin = entier('fin', n, n);
    phraseCorrection = entier('phraseCorrection', n > 0 ? n - 1 : 0, debut);
    final marques = e['marques'];
    if (marques is List && marques.length == n) {
      for (var p = 0; p < n; p++) {
        final m = marques[p];
        if (m is List) {
          _marques[p].addAll([
            for (final i in m)
              if (i is int && i >= 0) i,
          ]);
        }
      }
    }
    aReecrire = _listeTextes(e['aReecrire']);
    indexReecrire = entier('indexReecrire', aReecrire.length, 0);
    if (etape == EtapeCahier.aReecrire && indexReecrire >= aReecrire.length) {
      etape = EtapeCahier.correction;
    }
    correctionFaite = e['correctionFaite'] == true;
  }

  /// « Tu en étais à… » : où la séance reprend.
  String get ouEnEtait {
    final n = phrases.length;
    return switch (etape) {
      EtapeCahier.mots => 'au mot ${indexMot + 1} sur ${motsPieges.length}',
      EtapeCahier.dictee => '$aLUnite ${phrase + 1} sur $n',
      EtapeCahier.relecture => 'à ta relecture',
      EtapeCahier.correction =>
        'à la correction, $aLUnite ${phraseCorrection + 1} sur $n',
      EtapeCahier.aReecrire => 'aux mots à recopier',
      _ => 'à la fin',
    };
  }

  /// Ce qu'on dicte : « à la phrase » (dictée), « au mot » (dictée de mots).
  String get aLUnite => 'à la phrase';

  /// Le texte de cette séance.
  List<String> get phrasesDuJour => phrases.sublist(debut, fin);

  /// Où reprendre la prochaine fois, après un arrêt.
  RepriseDictee get repriseSuivante => RepriseDictee(
    phrase: fin,
    rouges: rouges,
    difficiles: List.of(motsRates),
  );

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

  /// Ce que la voix dit pour le groupe courant : ponctuation nommée et, au bon
  /// groupe, la précision de la phrase.
  String get groupeDit {
    final p = precisions[phrase];
    final ici =
        p.isNotEmpty && groupe == groupeDeLaPrecision(groupes[phrase], p);
    return texteDicte(groupeCourant, precision: ici ? p : '');
  }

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

  /// Émile touche un mot raté : tout son groupe devient rouge (le rouge
  /// s'enlève en touchant de nouveau).
  void basculerMot(int mot) {
    if (etape != EtapeCahier.correction) return;
    final morceaux = decouper(phraseACorriger);
    if (mot < 0 ||
        mot >= morceaux.length ||
        nettoyerMot(morceaux[mot]).isEmpty) {
      return;
    }
    final groupe = grouper(
      phraseACorriger,
    ).firstWhere((g) => g.contains(mot), orElse: () => [mot]);
    final marques = _marques[phraseCorrection];
    if (marques.contains(mot)) {
      marques.removeAll(groupe);
    } else {
      marques.addAll([
        for (final i in groupe)
          if (nettoyerMot(morceaux[i]).isNotEmpty) i,
      ]);
    }
  }

  /// Mots et groupes rouges de toute la dictée (séances d'avant comprises),
  /// sans doublon, dans l'ordre du texte.
  List<String> get rouges {
    final vus = <String>{};
    final res = <String>[];
    for (final m in rougesAvant) {
      if (vus.add(m.toLowerCase())) res.add(m);
    }
    for (final m in rougesDuJour) {
      if (vus.add(m.toLowerCase())) res.add(m);
    }
    return res;
  }

  /// Ceux de cette séance : les seuls à réécrire aujourd'hui.
  List<String> get rougesDuJour {
    final vus = <String>{};
    final res = <String>[];
    for (var p = 0; p < phrases.length; p++) {
      final morceaux = decouper(phrases[p]);
      for (final g in grouper(phrases[p])) {
        final m = [
          for (final i in g)
            if (_marques[p].contains(i)) nettoyerMot(morceaux[i]),
        ].join(' ');
        if (m.isNotEmpty && vus.add(m.toLowerCase())) res.add(m);
      }
    }
    return res;
  }

  /// Phrase suivante ; après la dernière, les mots rouges à réécrire (ou la
  /// fin s'il n'y en a pas).
  void phraseCorrectionSuivante() {
    if (etape != EtapeCahier.correction) return;
    if (phraseCorrection + 1 < fin) {
      phraseCorrection++;
      return;
    }
    aReecrire = rougesDuJour;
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
    if (etape == EtapeCahier.fin &&
        correctionFaite &&
        !partielle &&
        !chasseReussie) {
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
  bool get etoile2 => correctionFaite && !partielle;

  /// Étoile 3 : chasse aux fautes réussie.
  bool get etoile3 => chasseReussie;
}

// ── Reprise après « J'arrête là » (locale à l'appareil) ────────────────────

/// Clé locale de la reprise : ni synchronisée ni sauvegardée.
String cleRepriseDictee(String titre, {ModeCahier mode = ModeCahier.complet}) =>
    switch (mode) {
      ModeCahier.complet => 'dictee_reprise_$titre',
      ModeCahier.decouverte => 'dictee_reprise_decouverte_$titre',
      ModeCahier.motsDictes => 'dictee_reprise_mots_$titre',
      ModeCahier.bilan => 'dictee_reprise_bilan_$titre',
    };

/// Où Émile s'est arrêté, et ce qu'il a déjà raté.
class RepriseDictee {
  /// Première phrase pas encore écrite (à partir de 0).
  final int phrase;
  final List<String> rouges;
  final List<String> difficiles;

  /// Séance en cours, sauvegardée à chaque pas (absente après un « J'arrête
  /// là » de fin de phrase, et dans les sauvegardes d'avant 2.0.45).
  final Map<String, dynamic>? etat;

  const RepriseDictee({
    required this.phrase,
    this.rouges = const [],
    this.difficiles = const [],
    this.etat,
  });

  /// Le texte de la dictée est gardé : s'il change, la reprise ne vaut plus.
  String ecrire(List<String> phrases) => jsonEncode({
    'texte': phrases,
    'phrase': phrase,
    'rouges': rouges,
    'difficiles': difficiles,
    if (etat != null) 'etat': etat,
  });

  /// Null si rien, si c'est abîmé ou si le texte a changé.
  static RepriseDictee? lire(String? json, List<String> phrases) {
    if (json == null) return null;
    try {
      final v = jsonDecode(json) as Map;
      final n = v['phrase'] as int;
      if (jsonEncode(v['texte']) != jsonEncode(phrases)) return null;
      final e = v['etat'];
      final etat = e is Map ? Map<String, dynamic>.from(e) : null;
      // Sans séance en cours, la reprise vaut à partir de la 2e phrase.
      if (etat == null && (n <= 0 || n >= phrases.length)) return null;
      if (n < 0 || n > phrases.length) return null;
      return RepriseDictee(
        phrase: n,
        rouges: _listeTextes(v['rouges']),
        difficiles: _listeTextes(v['difficiles']),
        etat: etat,
      );
    } catch (_) {
      return null;
    }
  }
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

/// « Papa vérifie » : le parent touche le morceau [mot] de la phrase
/// [phrase]. S'il est déjà rouge (mot seul d'avant ou groupe), le rouge
/// s'enlève ; sinon tout son groupe devient rouge.
List<String> basculerRouge(
  List<String> phrases,
  List<String> rouges,
  int phrase,
  int mot, {
  List<String> Function(String phrase) decouper = motsDeLaPhrase,
  List<List<int>> Function(String phrase) grouper = groupesDeCorrection,
}) {
  final couvrent = {
    for (final r in rouges)
      if (occurrencesDans(
        phrases,
        r,
        decouper: decouper,
      ).any((o) => o.$1 == phrase && o.$2.contains(mot)))
        r,
  };
  if (couvrent.isNotEmpty) {
    return [
      for (final r in rouges)
        if (!couvrent.contains(r)) r,
    ];
  }
  final morceaux = decouper(phrases[phrase]);
  final groupe = grouper(
    phrases[phrase],
  ).firstWhere((g) => g.contains(mot), orElse: () => [mot]);
  final texte = [
    for (final i in groupe)
      if (nettoyerMot(morceaux[i]).isNotEmpty) nettoyerMot(morceaux[i]),
  ].join(' ');
  return texte.isEmpty ? rouges : [...rouges, texte];
}

/// Mots rouges de la dernière séance (ceux à retravailler).
List<String> motsRougesActuels(List<SeanceRouges> historique) =>
    historique.isEmpty ? const [] : historique.last.rouges;
