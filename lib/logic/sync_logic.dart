import 'dart:convert';

import '../models/lesson_model.dart';
import 'ce_soir_logic.dart';
import 'dictee_sync_logic.dart';
import 'edition_logic.dart';
import 'memoire.dart';
import 'renommage_logic.dart';
import 'tables_logic.dart';

/// Logique pure (sans Flutter ni réseau) de synchronisation des leçons et de
/// la progression d'Émile.

String _sansAccentsSync(String s) {
  const de = 'àâäéèêëîïôöùûüçœæ';
  const vers = 'aaaeeeeiioouuucoa';
  final buf = StringBuffer();
  for (final code in s.runes) {
    final c = String.fromCharCode(code);
    final i = de.indexOf(c);
    buf.write(i >= 0 ? vers[i] : c);
  }
  return buf.toString();
}

/// Identifiant Firestore stable, lisible et sûr pour une leçon.
String identifiantLeconSync(String matiere, String titre) {
  final slug = _sansAccentsSync(
    '$matiere-$titre'.toLowerCase(),
  ).replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
  var court = slug.length > 48 ? slug.substring(0, 48) : slug;
  court = court.replaceAll(RegExp(r'-+$'), '');
  if (court.isEmpty) court = 'lecon';
  final hash = empreinte(
    '${matiere.trim().toLowerCase()}|${titre.trim().toLowerCase()}',
  ).substring(0, 8);
  return '${court}_$hash';
}

/// Version d'écriture des documents `labo_lecons`. Un document sans ce champ a
/// été écrit par une appli 2.0.19 ou plus ancienne ; `2` : 2.0.20 à 2.0.25.
const int kSchemaLeconSync = 4;

/// Remet dans la dictée [distante], écrite par une appli plus ancienne, les
/// champs que cette appli ne connaît pas. Les précisions (2.0.42) toujours ;
/// la date du bilan (même dictée, reconnue à sa date d'ajout), les phrases à
/// sujet nom, les traductions et les emojis seulement pour une appli 2.0.25 ou
/// plus ancienne : avec [seulementPrecisions], un champ vidé reste vide.
LessonModel reprendreChampsDictee(
  LessonModel locale,
  LessonModel distante, {
  bool seulementPrecisions = false,
}) {
  final a = locale.dictee;
  final b = distante.dictee;
  if (a == null || b == null) return distante;
  // Précisions : remises pour les phrases restées identiques.
  final precisions = b.precisions.isNotEmpty
      ? b.precisions
      : {
          for (final e in a.precisions.entries)
            if (b.phrases.contains(e.key)) e.key: e.value,
        };
  if (seulementPrecisions) {
    return distante.copyWith(dictee: b.copyWith(precisions: precisions));
  }
  final noms = {
    for (final m in a.mots)
      if (m.phrasesNoms.isNotEmpty) m.mot: m.phrasesNoms,
  };
  final traductions = {
    for (final m in a.mots)
      if (m.traduction.isNotEmpty) m.mot: m.traduction,
  };
  final emojis = {
    for (final m in a.mots)
      if (m.emoji.isNotEmpty) m.mot: m.emoji,
  };
  return distante.copyWith(
    dictee: b.copyWith(
      dateBilan: b.dateBilan.isEmpty && a.ajoutee == b.ajoutee
          ? a.dateBilan
          : b.dateBilan,
      precisions: precisions,
      mots: [
        for (final m in b.mots)
          (m.phrasesNoms.isEmpty && noms.containsKey(m.mot)) ||
                  (m.traduction.isEmpty && traductions.containsKey(m.mot)) ||
                  (m.emoji.isEmpty && emojis.containsKey(m.mot))
              ? MotDictee(
                  mot: m.mot,
                  categorie: m.categorie,
                  contexte: m.contexte,
                  formes: m.formes,
                  phrasesFormes: m.phrasesFormes,
                  phrasesNoms: m.phrasesNoms.isEmpty
                      ? (noms[m.mot] ?? const [])
                      : m.phrasesNoms,
                  traduction: m.traduction.isEmpty
                      ? (traductions[m.mot] ?? '')
                      : m.traduction,
                  emoji: m.emoji.isEmpty ? (emojis[m.mot] ?? '') : m.emoji,
                )
              : m,
      ],
    ),
  );
}

/// Représentation d'une leçon dans la collection Firestore `labo_lecons`.
class LeconSyncDistante {
  final String id;
  final String matiere;
  final LessonModel? lecon;
  final String modifieLe;
  final bool supprimee;

  /// Vrai si le document lu a été écrit par une ancienne appli (qui ne
  /// connaît ni `code` ni `dictee` et les efface en renvoyant une leçon).
  final bool ancienFormat;

  /// Vrai si le document lu a été écrit par une appli 2.0.25 ou plus
  /// ancienne, qui efface la date du bilan et les phrases à sujet nom.
  final bool avantCalendrier;

  /// Document écrit avant la 2.0.42 : il ne porte pas les précisions.
  final bool avantPrecisions;

  const LeconSyncDistante({
    required this.id,
    required this.matiere,
    required this.lecon,
    required this.modifieLe,
    this.supprimee = false,
    this.ancienFormat = false,
    this.avantCalendrier = false,
    this.avantPrecisions = false,
  });

  Map<String, Object?> toFirestoreFields() => {
    'matiere': matiere,
    'titre': lecon?.titre ?? '',
    // Une dictée voyage dans `jsonDictee` et laisse `json` vide : une
    // ancienne appli ignore alors le document (elle ne l'affiche pas, ne
    // l'abîme pas et ne le renvoie pas).
    'json': lecon == null || lecon!.estDictee
        ? ''
        : jsonEncode(lecon!.toJson()),
    if (lecon?.estDictee ?? false) 'jsonDictee': jsonEncode(lecon!.toJson()),
    'modifieLe': modifieLe,
    'supprimee': supprimee,
    'schema': kSchemaLeconSync,
  };

  static LeconSyncDistante? tryFromFirestoreFields(
    String id,
    Map<String, Object?> fields,
  ) {
    final rawMatiere = fields['matiere'];
    final matiere = (rawMatiere is String && rawMatiere.trim().isNotEmpty)
        ? rawMatiere.trim()
        : 'Mathématiques';
    final modifieLe = (fields['modifieLe'] is String)
        ? fields['modifieLe'] as String
        : '';
    final supprimee = fields['supprimee'] == true;
    final schema = fields['schema'];
    final ancienFormat = schema is! int;
    if (supprimee) {
      return LeconSyncDistante(
        id: id,
        matiere: matiere,
        lecon: null,
        modifieLe: modifieLe,
        supprimee: true,
        ancienFormat: ancienFormat,
      );
    }
    final rawDictee = fields['jsonDictee'];
    final rawJson = rawDictee is String && rawDictee.trim().isNotEmpty
        ? rawDictee
        : fields['json'];
    if (rawJson is! String || rawJson.trim().isEmpty) return null;
    try {
      final map = jsonDecode(rawJson) as Map<String, dynamic>;
      final lecon = LessonModel.fromJson(map);
      return LeconSyncDistante(
        id: id,
        matiere: matiere,
        lecon: lecon,
        modifieLe: modifieLe,
        supprimee: false,
        ancienFormat: ancienFormat,
        avantCalendrier: schema is! int || schema < 3,
        avantPrecisions: schema is! int || schema < 4,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Résultat de la fusion entre les leçons locales (hors base) et distantes.
class ResultatFusionLecons {
  final Map<String, List<LessonModel>> localesFusionnees;
  final List<LeconSyncDistante> aEnvoyer;
  final Map<String, String> suppressionsRestantes;
  final bool modifieLocalement;

  const ResultatFusionLecons({
    required this.localesFusionnees,
    required this.aEnvoyer,
    required this.suppressionsRestantes,
    required this.modifieLocalement,
  });
}

ResultatFusionLecons fusionnerLecons({
  required Map<String, List<LessonModel>> localesCustom,
  required Map<String, LeconSyncDistante> distantes,
  required Map<String, String> suppressionsLocales,
  required Set<String> titresBase,
  Map<String, String> modifsLocales = const {},
  String? maintenantIso,
}) {
  final now = maintenantIso ?? DateTime.now().toUtc().toIso8601String();
  final localesParId = <String, ({String matiere, LessonModel lecon})>{};
  for (final e in localesCustom.entries) {
    for (final l in e.value) {
      if (titresBase.contains(l.titre)) continue;
      final id = identifiantLeconSync(e.key, l.titre);
      localesParId[id] = (matiere: e.key, lecon: l);
    }
  }

  final fusion = <String, List<LessonModel>>{};
  final aEnvoyer = <LeconSyncDistante>[];
  final suppressions = Map<String, String>.from(suppressionsLocales);
  final traites = <String>{};
  var modifieLocal = false;

  void ajouterDansFusion(String matiere, LessonModel lecon) {
    final liste = fusion.putIfAbsent(matiere, () => []);
    final idx = liste.indexWhere((x) => x.titre == lecon.titre);
    if (idx >= 0) {
      liste[idx] = lecon;
    } else {
      liste.add(lecon);
    }
  }

  // 1. Parcourir les leçons distantes connues dans Firestore.
  for (final d in distantes.values) {
    traites.add(d.id);
    final loc = localesParId[d.id];
    final supLoc = suppressions[d.id];
    final modifLoc = modifsLocales[d.id];

    if (d.supprimee) {
      if (loc != null &&
          modifLoc != null &&
          modifLoc.compareTo(d.modifieLe) > 0) {
        // Ré-import local plus récent que la suppression distante.
        suppressions.remove(d.id);
        ajouterDansFusion(loc.matiere, loc.lecon);
        aEnvoyer.add(
          LeconSyncDistante(
            id: d.id,
            matiere: loc.matiere,
            lecon: loc.lecon,
            modifieLe: modifLoc,
            supprimee: false,
          ),
        );
      } else {
        if (loc != null) modifieLocal = true;
        if (supLoc == null || d.modifieLe.compareTo(supLoc) > 0) {
          suppressions[d.id] = d.modifieLe;
        }
      }
      continue;
    }

    // Leçon distante active.
    if (supLoc != null && supLoc.compareTo(d.modifieLe) >= 0) {
      // Suppression locale plus récente : on la propage vers Firestore.
      aEnvoyer.add(
        LeconSyncDistante(
          id: d.id,
          matiere: d.matiere,
          lecon: null,
          modifieLe: supLoc,
          supprimee: true,
        ),
      );
      if (loc != null) modifieLocal = true;
      continue;
    }

    suppressions.remove(d.id);
    final leconDist = d.lecon;
    if (leconDist == null) continue;

    // Document réécrit par une ancienne appli : ne rien perdre de ce qu'elle
    // ne connaît pas, et remettre la version complète dans Firestore.
    if (d.ancienFormat && loc != null) {
      final dicteeEcrasee = loc.lecon.estDictee && !leconDist.estDictee;
      final codePerdu = loc.lecon.code != null && leconDist.code == null;
      final niveauPerdu =
          loc.lecon.niveau != 'CE2' && leconDist.niveau == 'CE2';
      if (dicteeEcrasee || codePerdu || niveauPerdu) {
        final garderLocale =
            dicteeEcrasee ||
            (modifLoc != null && modifLoc.compareTo(d.modifieLe) > 0);
        final reparee = garderLocale
            ? loc.lecon
            : leconDist.copyWith(
                code: codePerdu ? loc.lecon.code : null,
                niveau: niveauPerdu ? loc.lecon.niveau : null,
              );
        final matiere = garderLocale ? loc.matiere : d.matiere;
        ajouterDansFusion(matiere, reparee);
        if (matiere != loc.matiere ||
            jsonEncode(reparee.toJson()) != jsonEncode(loc.lecon.toJson())) {
          modifieLocal = true;
        }
        aEnvoyer.add(
          LeconSyncDistante(
            id: d.id,
            matiere: matiere,
            lecon: reparee,
            modifieLe: now,
          ),
        );
        continue;
      }
    }

    // Dictée réécrite par une appli plus ancienne (avant 2.0.42), qui gagne :
    // ses changements sont gardés, les champs qu'elle ignore sont remis.
    if (d.avantPrecisions &&
        loc != null &&
        !(modifLoc != null && modifLoc.compareTo(d.modifieLe) > 0)) {
      final reprise = reprendreChampsDictee(
        loc.lecon,
        leconDist,
        seulementPrecisions: !d.avantCalendrier,
      );
      final json = jsonEncode(reprise.toJson());
      if (json != jsonEncode(leconDist.toJson())) {
        ajouterDansFusion(d.matiere, reprise);
        if (d.matiere != loc.matiere ||
            json != jsonEncode(loc.lecon.toJson())) {
          modifieLocal = true;
        }
        aEnvoyer.add(
          LeconSyncDistante(
            id: d.id,
            matiere: d.matiere,
            lecon: reprise,
            modifieLe: now,
          ),
        );
        continue;
      }
    }

    if (loc != null) {
      final jsonLoc = jsonEncode(loc.lecon.toJson());
      final jsonDist = jsonEncode(leconDist.toJson());
      if (jsonLoc == jsonDist && loc.matiere == d.matiere) {
        ajouterDansFusion(loc.matiere, loc.lecon);
      } else if (modifLoc != null && modifLoc.compareTo(d.modifieLe) > 0) {
        ajouterDansFusion(loc.matiere, loc.lecon);
        aEnvoyer.add(
          LeconSyncDistante(
            id: d.id,
            matiere: loc.matiere,
            lecon: loc.lecon,
            modifieLe: modifLoc,
            supprimee: false,
          ),
        );
      } else {
        ajouterDansFusion(d.matiere, leconDist);
        modifieLocal = true;
      }
    } else {
      ajouterDansFusion(d.matiere, leconDist);
      modifieLocal = true;
    }
  }

  // 2. Leçons locales absentes de Firestore : à envoyer.
  for (final e in localesParId.entries) {
    if (traites.contains(e.key)) continue;
    suppressions.remove(e.key);
    ajouterDansFusion(e.value.matiere, e.value.lecon);
    aEnvoyer.add(
      LeconSyncDistante(
        id: e.key,
        matiere: e.value.matiere,
        lecon: e.value.lecon,
        modifieLe: modifsLocales[e.key] ?? now,
        supprimee: false,
      ),
    );
  }

  // 3. Suppressions locales qui ne sont pas encore dans Firestore.
  for (final e in suppressionsLocales.entries) {
    if (traites.contains(e.key)) continue;
    aEnvoyer.add(
      LeconSyncDistante(
        id: e.key,
        matiere: '',
        lecon: null,
        modifieLe: e.value,
        supprimee: true,
      ),
    );
  }

  return ResultatFusionLecons(
    localesFusionnees: fusion,
    aEnvoyer: aEnvoyer,
    suppressionsRestantes: suppressions,
    modifieLocalement: modifieLocal,
  );
}

/// Fusionne deux mémoires par question sans perdre le travail fait sur l'un ou
/// l'autre appareil.
Memoire fusionnerMemoires(
  Memoire locale,
  Memoire distante, {
  Horloge? horloge,
}) {
  final etatsLoc = locale.etats;
  final etatsDist = distante.etats;
  final cles = {...etatsLoc.keys, ...etatsDist.keys};
  final fusion = <String, EtatQuestion>{};

  for (final cle in cles) {
    final a = etatsLoc[cle];
    final b = etatsDist[cle];
    if (a == null) {
      fusion[cle] = b!;
    } else if (b == null) {
      fusion[cle] = a;
    } else {
      fusion[cle] = meilleurEtat(a, b);
    }
  }
  return Memoire(horloge: horloge, etats: fusion);
}

/// Enveloppe complète de la progression synchronisable dans `labo_progression/emile`.
class ProgressionSync {
  final int diamants;
  final String diamantsModifieLe;
  final String? resetLe;
  final String? derniereLeconImportee;
  final String? revisionDiamantsJour;
  final Map<String, List<bool>> etoiles;
  final Map<String, String> cartesDiamant;
  final Map<String, List<String>> seanceVus;
  final String memoireJson;
  final List<String> leconsBaseSupprimees;
  final List<String> questionsMasquees;

  /// Leçons renommées, par ancien titre.
  final Map<String, Renommage> renommages;

  /// Questions dont la clé a changé, par ancienne clé (depuis 2.0.24).
  final Map<String, Correction> corrections;

  /// Évaluations programmées par le parent (depuis 2.0.33).
  final List<EvaluationProgramme> evaluations;

  /// Configuration des tables de multiplication (depuis 2.0.34).
  final ConfigTables? tablesConfig;

  /// Mots rouges, réussites, niveau 2, médailles et marqueur de la conversion
  /// des anciennes étoiles de dictée (depuis 2.0.40).
  final DonneesDictees dictees;

  const ProgressionSync({
    required this.diamants,
    required this.diamantsModifieLe,
    this.resetLe,
    this.derniereLeconImportee,
    this.revisionDiamantsJour,
    required this.etoiles,
    required this.cartesDiamant,
    required this.seanceVus,
    required this.memoireJson,
    this.leconsBaseSupprimees = const [],
    this.questionsMasquees = const [],
    this.renommages = const {},
    this.corrections = const {},
    this.evaluations = const [],
    this.tablesConfig,
    this.dictees = const DonneesDictees(),
  });

  String toJsonString() {
    final clesEtoiles = etoiles.keys.toList()..sort();
    final clesCartes = cartesDiamant.keys.toList()..sort();
    final clesVus = seanceVus.keys.toList()..sort();
    final baseSuppr = List<String>.from(leconsBaseSupprimees)..sort();
    final masquees = List<String>.from(questionsMasquees)..sort();
    final evalsTriees = List<EvaluationProgramme>.from(evaluations)
      ..sort((a, b) => a.id.compareTo(b.id));
    return jsonEncode({
      'v': 1,
      'diamants': diamants,
      'diamantsModifieLe': diamantsModifieLe,
      'resetLe': resetLe,
      'derniereLeconImportee': derniereLeconImportee,
      'revisionDiamantsJour': revisionDiamantsJour,
      'etoiles': {for (final k in clesEtoiles) k: etoiles[k]},
      'cartesDiamant': {for (final k in clesCartes) k: cartesDiamant[k]},
      'seanceVus': {
        for (final k in clesVus) k: (List<String>.from(seanceVus[k]!)..sort()),
      },
      'memoireJson': memoireJson,
      if (baseSuppr.isNotEmpty) 'leconsBaseSupprimees': baseSuppr,
      if (masquees.isNotEmpty) 'questionsMasquees': masquees,
      if (renommages.isNotEmpty) 'renommages': renommagesEnJson(renommages),
      if (corrections.isNotEmpty) 'corrections': correctionsEnJson(corrections),
      if (evalsTriees.isNotEmpty)
        'evaluations': [for (final e in evalsTriees) e.toJson()],
      if (tablesConfig != null && tablesConfig!.aSynchroniser)
        'tablesConfig': tablesConfig!.toJson(),
      if (!dictees.estVide) 'dictees': dictees.toJson(),
    });
  }

  static ProgressionSync? tryFromJsonString(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final diamants = (m['diamants'] as int?) ?? 0;
      final modifieLe = (m['diamantsModifieLe'] as String?) ?? '';
      final resetLe = m['resetLe'] as String?;
      final derniere = m['derniereLeconImportee'] as String?;
      final revJour = m['revisionDiamantsJour'] as String?;

      final etoiles = <String, List<bool>>{};
      final rawEtoiles = m['etoiles'];
      if (rawEtoiles is Map) {
        for (final e in rawEtoiles.entries) {
          if (e.key is String && e.value is List) {
            final vals = (e.value as List).map((x) => x == true).toList();
            while (vals.length < 3) {
              vals.add(false);
            }
            etoiles[e.key as String] = vals.take(3).toList();
          }
        }
      }

      final cartes = <String, String>{};
      final rawCartes = m['cartesDiamant'];
      if (rawCartes is Map) {
        for (final e in rawCartes.entries) {
          if (e.key is String && e.value is String) {
            cartes[e.key as String] = e.value as String;
          }
        }
      }

      final vus = <String, List<String>>{};
      final rawVus = m['seanceVus'];
      if (rawVus is Map) {
        for (final e in rawVus.entries) {
          if (e.key is String && e.value is List) {
            vus[e.key as String] = [
              for (final item in (e.value as List)) item.toString(),
            ];
          }
        }
      }

      final mem = (m['memoireJson'] as String?) ?? Memoire().toJsonString();
      final baseSuppr = <String>[
        if (m['leconsBaseSupprimees'] is List)
          for (final item in (m['leconsBaseSupprimees'] as List))
            item.toString(),
      ];
      final masquees = <String>[
        if (m['questionsMasquees'] is List)
          for (final item in (m['questionsMasquees'] as List)) item.toString(),
      ];
      final evaluations = <EvaluationProgramme>[
        if (m['evaluations'] is List)
          for (final item in (m['evaluations'] as List))
            ?EvaluationProgramme.tryFromJson(item),
      ];
      return ProgressionSync(
        diamants: diamants < 0 ? 0 : diamants,
        diamantsModifieLe: modifieLe,
        resetLe: resetLe,
        derniereLeconImportee: derniere,
        revisionDiamantsJour: revJour,
        etoiles: etoiles,
        cartesDiamant: cartes,
        seanceVus: vus,
        memoireJson: mem,
        leconsBaseSupprimees: baseSuppr,
        questionsMasquees: masquees,
        renommages: renommagesDepuis(m['renommages']),
        corrections: correctionsDepuis(m['corrections']),
        evaluations: evaluations,
        tablesConfig: ConfigTables.tryFromJson(m['tablesConfig']),
        dictees: DonneesDictees.tryFromJson(m['dictees']),
      );
    } catch (_) {
      return null;
    }
  }
}

/// Résultat de la fusion de la progression entre cet appareil et Firestore.
class ResultatFusionProgression {
  final ProgressionSync fusionnee;
  final bool doitEnvoyer;
  final bool modifieLocalement;

  const ResultatFusionProgression({
    required this.fusionnee,
    required this.doitEnvoyer,
    required this.modifieLocalement,
  });
}

String? _maxDateStr(String? a, String? b) {
  if (a == null || a.isEmpty) return b;
  if (b == null || b.isEmpty) return a;
  final pa = _analyserDateSimple(a);
  final pb = _analyserDateSimple(b);
  if (pa != null && pb != null) {
    return pa.isBefore(pb) ? b : a;
  }
  return a.compareTo(b) >= 0 ? a : b;
}

DateTime? _analyserDateSimple(String s) {
  final m = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(s);
  if (m == null) return null;
  return DateTime(
    int.parse(m.group(1)!),
    int.parse(m.group(2)!),
    int.parse(m.group(3)!),
  );
}

/// Fait suivre à [p] les leçons renommées, puis les questions modifiées (dont
/// aucune leçon présente ne porte plus l'ancienne clé). Un ancien titre porté par une leçon
/// présente ([titresLecons], ou leçon de base non supprimée) n'est pas touché.
ProgressionSync appliquerRenommages(
  ProgressionSync p,
  Map<String, Renommage> renommages, {
  Set<String> titresLecons = const {},
  Set<String> titresBase = const {},
  Map<String, Correction> corrections = const {},
  Iterable<LessonModel> lecons = const [],
  Iterable<LessonModel> leconsBase = const [],
  Horloge? horloge,
}) {
  final supprimees = p.leconsBaseSupprimees.toSet();
  final presents = {...titresLecons, ...titresBase.difference(supprimees)};
  final etoiles = Map<String, List<bool>>.from(p.etoiles);
  final cartes = Map<String, String>.from(p.cartesDiamant);
  final vus = Map<String, List<String>>.from(p.seanceVus);
  final lecture = Memoire.lire(p.memoireJson, horloge: horloge);
  final masquees = p.questionsMasquees.toSet();
  var evaluations = List<EvaluationProgramme>.from(p.evaluations);
  var derniere = p.derniereLeconImportee;
  var dictees = p.dictees;

  // Dans l'ordre : A devenu B puis C arrive bien à C.
  final ordre = renommages.entries.toList()
    ..sort((a, b) => a.value.le.compareTo(b.value.le));
  for (final e in ordre) {
    final de = e.key;
    final r = e.value;
    if (r.vers.isEmpty || r.vers == de || presents.contains(de)) continue;
    final deplacees = etoiles.remove(de);
    if (deplacees != null) {
      final la = etoiles[r.vers] ?? const [false, false, false];
      etoiles[r.vers] = [for (var i = 0; i < 3; i++) deplacees[i] || la[i]];
    }
    final carte = _maxDateStr(cartes.remove(de), cartes[r.vers]);
    if (carte != null) cartes[r.vers] = carte;
    final liste = vus.remove(de);
    if (liste != null) {
      vus[r.vers] = {...liste, ...?vus[r.vers]}.toList()..sort();
    }
    lecture.memoire.migrerCles(r.cles);
    for (final c in r.cles.entries) {
      if (masquees.remove(c.key)) masquees.add(c.value);
    }
    final deMin = de.trim().toLowerCase();
    evaluations = [
      for (final ev in evaluations)
        ev.cibles.any((c) => c.trim().toLowerCase() == deMin)
            ? ev.copyWith(
                cibles: [
                  for (final c in ev.cibles)
                    c.trim().toLowerCase() == deMin ? r.vers : c,
                ],
              )
            : ev,
    ];
    if (derniere == de) derniere = r.vers;
    dictees = dictees.renommer(de, r.vers);
  }

  var masqueesFinales = masquees;
  if (corrections.isNotEmpty) {
    final presentes = clesDesLecons([
      ...lecons,
      for (final l in leconsBase)
        if (!supprimees.contains(l.titre)) l,
    ]);
    final deplacements = deplacementsSelon(corrections, presentes);
    lecture.memoire.appliquerCorrections(deplacements, presentes);
    masqueesFinales = corrigerMasquees(masquees, deplacements, presentes);
  }

  return ProgressionSync(
    diamants: p.diamants,
    diamantsModifieLe: p.diamantsModifieLe,
    resetLe: p.resetLe,
    derniereLeconImportee: derniere,
    revisionDiamantsJour: p.revisionDiamantsJour,
    etoiles: etoiles,
    cartesDiamant: cartes,
    seanceVus: vus,
    // Une mémoire illisible est laissée telle quelle.
    memoireJson: lecture.corrompue
        ? p.memoireJson
        : lecture.memoire.toJsonString(),
    leconsBaseSupprimees: p.leconsBaseSupprimees,
    questionsMasquees: masqueesFinales.toList()..sort(),
    renommages: renommages,
    corrections: corrections,
    evaluations: evaluations,
    tablesConfig: p.tablesConfig,
    dictees: dictees,
  );
}

/// Convertit en mémoire les anciennes étoiles de dictée de [p] : médaille
/// Bronze « déjà faite », étoiles remises à zéro, marqueur posé à
/// [maintenant]. Le français ([titresFr]) et l'anglais ([titresEn], ignoré
/// s'il est absent) ont chacun leur marqueur : sans effet sur ce qui est déjà
/// converti (donc idempotente).
ProgressionSync convertirProgressionDictees(
  ProgressionSync p,
  Set<String> titresFr,
  String maintenant, {
  Set<String>? titresEn,
}) {
  final fr = !p.dictees.estConvertie;
  final en = titresEn != null && !p.dictees.estConvertieEn;
  if (!fr && !en) return p;
  final r = convertirAnciennesEtoiles(
    etoiles: p.etoiles,
    medailles: p.dictees.medailles,
    titres: {if (fr) ...titresFr, if (en) ...titresEn},
  );
  return ProgressionSync(
    diamants: p.diamants,
    diamantsModifieLe: p.diamantsModifieLe,
    resetLe: p.resetLe,
    derniereLeconImportee: p.derniereLeconImportee,
    revisionDiamantsJour: p.revisionDiamantsJour,
    etoiles: r.etoiles,
    cartesDiamant: p.cartesDiamant,
    seanceVus: p.seanceVus,
    memoireJson: p.memoireJson,
    leconsBaseSupprimees: p.leconsBaseSupprimees,
    questionsMasquees: p.questionsMasquees,
    renommages: p.renommages,
    corrections: p.corrections,
    evaluations: p.evaluations,
    tablesConfig: p.tablesConfig,
    dictees: p.dictees.copieAvec(
      convertieLe: fr ? maintenant : null,
      convertieEnLe: en ? maintenant : null,
      medailles: r.medailles,
    ),
  );
}

/// Convertit en mémoire (une seule fois, marqueur `convertieEtoilesLe`) les
/// anciennes étoiles de français de [p] vers les 4 étoiles de 2.0.47 : voir
/// [convertirEtoilesVersQuatre]. Sans effet si le marqueur est déjà posé. Une
/// appli 2.0.42 qui réécrit le document retire le marqueur et `suivi` mais
/// renvoie d'anciennes étoiles : elles sont reconverties ici, sans rien perdre
/// (ajout seulement, idempotent).
ProgressionSync convertirProgressionEtoiles(
  ProgressionSync p,
  Set<String> titresFr,
  String maintenant,
) {
  if (p.dictees.estConvertieEtoiles) return p;
  final r = convertirEtoilesVersQuatre(
    etoiles: p.etoiles,
    suivi: p.dictees.suivi,
    medailles: p.dictees.medailles,
    titres: titresFr,
  );
  return ProgressionSync(
    diamants: p.diamants,
    diamantsModifieLe: p.diamantsModifieLe,
    resetLe: p.resetLe,
    derniereLeconImportee: p.derniereLeconImportee,
    revisionDiamantsJour: p.revisionDiamantsJour,
    etoiles: r.etoiles,
    cartesDiamant: p.cartesDiamant,
    seanceVus: p.seanceVus,
    memoireJson: p.memoireJson,
    leconsBaseSupprimees: p.leconsBaseSupprimees,
    questionsMasquees: p.questionsMasquees,
    renommages: p.renommages,
    corrections: p.corrections,
    evaluations: p.evaluations,
    tablesConfig: p.tablesConfig,
    dictees: p.dictees.copieAvec(
      convertieEtoilesLe: maintenant,
      suivi: r.suivi,
    ),
  );
}

/// Toutes les étoiles de [distantes] sont déjà dans [ici].
bool _etoilesDejaLa(List<bool>? distantes, List<bool>? ici) {
  if (distantes == null || ici == null) return false;
  for (var i = 0; i < distantes.length; i++) {
    if (distantes[i] && !(i < ici.length && ici[i])) return false;
  }
  return true;
}

ResultatFusionProgression fusionnerProgression(
  ProgressionSync locale,
  ProgressionSync? distante, {
  Horloge? horloge,
  Set<String> titresLecons = const {},
  Set<String> titresBase = const {},
  Iterable<LessonModel> lecons = const [],
  Iterable<LessonModel> leconsBase = const [],
}) {
  // Une progression qui n'a pas le marqueur de conversion porte des étoiles de
  // dictée de l'ANCIEN système : on les convertit (en mémoire) avant de fusionner,
  // pour qu'elles ne ressuscitent pas. Ensuite la fusion est une simple union.
  final localeOrigine = locale;
  final maintenant = (horloge?.call() ?? DateTime.now())
      .toUtc()
      .toIso8601String();
  final titresFr = {
    for (final l in lecons)
      if (l.estDictee && l.dictee!.langue != 'en') l.titre,
  };
  final titresEn = {
    for (final l in [...lecons, ...leconsBase])
      if (l.estDictee && l.dictee!.langue == 'en') l.titre,
  };
  locale = convertirProgressionDictees(
    locale,
    titresFr,
    maintenant,
    titresEn: titresEn,
  );
  final distanteOrigine = distante;
  if (distante != null) {
    // Une ancienne appli qui réécrit le document perd un marqueur (2.0.37 : les
    // deux, 2.0.40 : celui d'anglais) : si elle ne fait que nous renvoyer des
    // étoiles que nous avons déjà, il n'y a rien d'ancien à convertir (pas de
    // Bronze offert par erreur).
    Set<String> aConvertir(Set<String> titres, bool convertiIci) => {
      for (final t in titres)
        if (!convertiIci ||
            !_etoilesDejaLa(
              distanteOrigine!.etoiles[t],
              localeOrigine.etoiles[t],
            ))
          t,
    };

    distante = convertirProgressionDictees(
      distante,
      aConvertir(titresFr, localeOrigine.dictees.estConvertie),
      maintenant,
      titresEn: aConvertir(titresEn, localeOrigine.dictees.estConvertieEn),
    );
  }
  // 2.0.47 : anciennes étoiles de français -> 4 étoiles (une seule fois ; les
  // deux côtés, le marqueur le plus ancien gagne à la fusion).
  locale = convertirProgressionEtoiles(locale, titresFr, maintenant);
  if (distante != null) {
    distante = convertirProgressionEtoiles(distante, titresFr, maintenant);
  }
  final choix = _choisirProgression(locale, distante, horloge: horloge);
  // Les renommages, évaluations et tables des deux côtés sont toujours gardés,
  // même après une remise à zéro.
  final renommages = fusionnerRenommages(
    locale.renommages,
    distante?.renommages ?? const {},
  );
  final corrections = fusionnerCorrections(
    locale.corrections,
    distante?.corrections ?? const {},
  );
  final evaluations = fusionnerEvaluations(
    locale.evaluations,
    distante?.evaluations ?? const [],
  );
  final tablesConfig = fusionnerConfigTables(
    locale.tablesConfig,
    distante?.tablesConfig,
  );
  // Les données de dictée sont toujours réunies, même après une remise à zéro.
  final dictees = DonneesDictees.fusionner(
    locale.dictees,
    distante?.dictees ?? const DonneesDictees(),
  );
  final base = ProgressionSync(
    diamants: choix.fusionnee.diamants,
    diamantsModifieLe: choix.fusionnee.diamantsModifieLe,
    resetLe: choix.fusionnee.resetLe,
    derniereLeconImportee: choix.fusionnee.derniereLeconImportee,
    revisionDiamantsJour: choix.fusionnee.revisionDiamantsJour,
    etoiles: choix.fusionnee.etoiles,
    cartesDiamant: choix.fusionnee.cartesDiamant,
    seanceVus: choix.fusionnee.seanceVus,
    memoireJson: choix.fusionnee.memoireJson,
    leconsBaseSupprimees: choix.fusionnee.leconsBaseSupprimees,
    questionsMasquees: choix.fusionnee.questionsMasquees,
    renommages: choix.fusionnee.renommages,
    corrections: choix.fusionnee.corrections,
    evaluations: evaluations,
    tablesConfig: tablesConfig,
    dictees: dictees,
  );
  final fusionnee = (renommages.isEmpty && corrections.isEmpty)
      ? base
      : appliquerRenommages(
          base,
          renommages,
          titresLecons: titresLecons,
          titresBase: titresBase,
          corrections: corrections,
          lecons: lecons,
          leconsBase: leconsBase,
          horloge: horloge,
        );
  final json = fusionnee.toJsonString();
  return ResultatFusionProgression(
    fusionnee: fusionnee,
    doitEnvoyer:
        distanteOrigine == null || json != distanteOrigine.toJsonString(),
    modifieLocalement: json != localeOrigine.toJsonString(),
  );
}

ResultatFusionProgression _choisirProgression(
  ProgressionSync locale,
  ProgressionSync? distante, {
  Horloge? horloge,
}) {
  if (distante == null) {
    return ResultatFusionProgression(
      fusionnee: locale,
      doitEnvoyer: true,
      modifieLocalement: false,
    );
  }

  final resetLoc = locale.resetLe;
  final resetDist = distante.resetLe;
  final resetLocGagne =
      resetLoc != null &&
      (resetDist == null || resetLoc.compareTo(resetDist) > 0) &&
      resetLoc.compareTo(distante.diamantsModifieLe) > 0;
  if (resetLocGagne) {
    return ResultatFusionProgression(
      fusionnee: locale,
      doitEnvoyer: true,
      modifieLocalement: false,
    );
  }

  final resetDistGagne =
      resetDist != null &&
      (resetLoc == null || resetDist.compareTo(resetLoc) > 0) &&
      resetDist.compareTo(locale.diamantsModifieLe) > 0;
  if (resetDistGagne) {
    return ResultatFusionProgression(
      fusionnee: distante,
      doitEnvoyer: false,
      modifieLocalement: locale.toJsonString() != distante.toJsonString(),
    );
  }

  final diamants = locale.diamants >= distante.diamants
      ? locale.diamants
      : distante.diamants;
  final modifieLe =
      _maxDateStr(locale.diamantsModifieLe, distante.diamantsModifieLe) ?? '';
  final resetLe = _maxDateStr(resetLoc, resetDist);

  final etoiles = <String, List<bool>>{};
  for (final k in {...locale.etoiles.keys, ...distante.etoiles.keys}) {
    final a = locale.etoiles[k] ?? const [false, false, false];
    final b = distante.etoiles[k] ?? const [false, false, false];
    etoiles[k] = [
      (a.isNotEmpty && a[0]) || (b.isNotEmpty && b[0]),
      (a.length > 1 && a[1]) || (b.length > 1 && b[1]),
      (a.length > 2 && a[2]) || (b.length > 2 && b[2]),
    ];
  }

  final cartesDiamant = <String, String>{};
  for (final k in {
    ...locale.cartesDiamant.keys,
    ...distante.cartesDiamant.keys,
  }) {
    final d = _maxDateStr(locale.cartesDiamant[k], distante.cartesDiamant[k]);
    if (d != null) cartesDiamant[k] = d;
  }

  final seanceVus = <String, List<String>>{};
  for (final k in {...locale.seanceVus.keys, ...distante.seanceVus.keys}) {
    final s = {...?locale.seanceVus[k], ...?distante.seanceVus[k]}.toList()
      ..sort();
    seanceVus[k] = s;
  }

  final memLoc = Memoire.lire(locale.memoireJson, horloge: horloge).memoire;
  final memDist = Memoire.lire(distante.memoireJson, horloge: horloge).memoire;
  final memFusion = fusionnerMemoires(memLoc, memDist, horloge: horloge);

  final revJour = _maxDateStr(
    locale.revisionDiamantsJour,
    distante.revisionDiamantsJour,
  );
  final derniere =
      distante.diamantsModifieLe.compareTo(locale.diamantsModifieLe) > 0 &&
          distante.derniereLeconImportee != null
      ? distante.derniereLeconImportee
      : (locale.derniereLeconImportee ?? distante.derniereLeconImportee);

  final baseSuppr = {
    ...locale.leconsBaseSupprimees,
    ...distante.leconsBaseSupprimees,
  }.toList()..sort();
  final masquees = {
    ...locale.questionsMasquees,
    ...distante.questionsMasquees,
  }.toList()..sort();

  final fusionnee = ProgressionSync(
    diamants: diamants,
    diamantsModifieLe: modifieLe,
    resetLe: resetLe,
    derniereLeconImportee: derniere,
    revisionDiamantsJour: revJour,
    etoiles: etoiles,
    cartesDiamant: cartesDiamant,
    seanceVus: seanceVus,
    memoireJson: memFusion.toJsonString(),
    leconsBaseSupprimees: baseSuppr,
    questionsMasquees: masquees,
  );

  final jsonFusion = fusionnee.toJsonString();
  return ResultatFusionProgression(
    fusionnee: fusionnee,
    doitEnvoyer: jsonFusion != distante.toJsonString(),
    modifieLocalement: jsonFusion != locale.toJsonString(),
  );
}
