/// Logique pure de l'écran « Ce soir » et des évaluations programmées
/// (Dart pur, sans dépendance à Flutter ni au stockage).
library;

import 'dart:convert';
import '../models/lesson_model.dart';
import 'accueil_logic.dart';
import 'dictee_calendrier.dart';
import 'memoire.dart';

/// Clé SharedPreferences des évaluations programmées par le parent.
const String kCleEvaluations = 'evaluations_v1';

/// Nombre de jours avant une évaluation pendant lesquels ses leçons deviennent
/// prioritaires (J-3 à J-0).
const int kJoursPrioriteEvaluation = 3;

/// Évaluation ou bilan scolaire programmé par le parent.
class EvaluationProgramme {
  final String id;
  final String titre;

  /// Jour de l'épreuve (AAAA-MM-JJ).
  final String date;

  /// Codes de leçons (ex. `G3`, `Num4`) ou titres exacts visés.
  final List<String> cibles;

  /// Horodatage ISO-8601 UTC de dernière modification (pour la synchro).
  final String modifieLe;

  /// Vrai si supprimée (propagée entre appareils sans ressusciter).
  final bool supprimee;

  const EvaluationProgramme({
    required this.id,
    this.titre = '',
    required this.date,
    required this.cibles,
    required this.modifieLe,
    this.supprimee = false,
  });

  String get libelle => titre.trim().isNotEmpty ? titre.trim() : cibles.join(', ');

  EvaluationProgramme copyWith({
    String? id,
    String? titre,
    String? date,
    List<String>? cibles,
    String? modifieLe,
    bool? supprimee,
  }) => EvaluationProgramme(
    id: id ?? this.id,
    titre: titre ?? this.titre,
    date: date ?? this.date,
    cibles: cibles ?? this.cibles,
    modifieLe: modifieLe ?? this.modifieLe,
    supprimee: supprimee ?? this.supprimee,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    if (titre.trim().isNotEmpty) 'titre': titre.trim(),
    'date': date,
    'cibles': cibles,
    'modifieLe': modifieLe,
    if (supprimee) 'supprimee': true,
  };

  /// Lecture tolérante : renvoie `null` si l'entrée est invalide.
  static EvaluationProgramme? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final rawId = json['id'];
    if (rawId is! String || rawId.trim().isEmpty) return null;
    final id = rawId.trim();
    final supprimee = json['supprimee'] == true;
    final rawDate = json['date'];
    final date = rawDate is String ? rawDate.trim() : '';
    if (!supprimee && lireJour(date) == null) return null;

    final rawCibles = json['cibles'];
    final cibles = <String>[
      if (rawCibles is List)
        for (final c in rawCibles)
          if (c is String && c.trim().isNotEmpty) c.trim(),
    ];
    if (!supprimee && cibles.isEmpty) return null;

    final rawTitre = json['titre'];
    final titre = rawTitre is String ? rawTitre.trim() : '';
    final rawModif = json['modifieLe'];
    final modifieLe = rawModif is String ? rawModif.trim() : '';

    return EvaluationProgramme(
      id: id,
      titre: titre,
      date: date,
      cibles: cibles,
      modifieLe: modifieLe,
      supprimee: supprimee,
    );
  }
}

/// Lit une liste JSON d'évaluations. Tolérant : renvoie `const []` si vide
/// ou invalide.
List<EvaluationProgramme> lireEvaluations(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const [];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    return [
      for (final item in decoded) ?EvaluationProgramme.tryFromJson(item),
    ];
  } catch (_) {
    return const [];
  }
}

/// Sérialise les évaluations triées par `id` pour garantir un JSON déterministe.
String ecrireEvaluations(List<EvaluationProgramme> liste) {
  final triees = List<EvaluationProgramme>.from(liste)
    ..sort((a, b) => a.id.compareTo(b.id));
  return jsonEncode([for (final e in triees) e.toJson()]);
}

/// Fusionne les évaluations locales et distantes par `id`.
/// La version modifiée le plus récemment gagne ; à égalité d'horodatage, une
/// suppression l'emporte.
List<EvaluationProgramme> fusionnerEvaluations(
  List<EvaluationProgramme> locales,
  List<EvaluationProgramme> distantes,
) {
  final parId = <String, EvaluationProgramme>{};
  void prendre(EvaluationProgramme e) {
    final actuel = parId[e.id];
    if (actuel == null) {
      parId[e.id] = e;
      return;
    }
    final cmp = e.modifieLe.compareTo(actuel.modifieLe);
    if (cmp > 0 || (cmp == 0 && e.supprimee && !actuel.supprimee)) {
      parId[e.id] = e;
    }
  }

  for (final e in locales) {
    prendre(e);
  }
  for (final e in distantes) {
    prendre(e);
  }
  final res = parId.values.toList()..sort((a, b) => a.id.compareTo(b.id));
  return res;
}

// ── Résolution de codes & plages ─────────────────────────────────────────────

/// Normalise un code de leçon : sans espaces ni tirets, en minuscules
/// (`"Num 4"` → `"num4"`, `"G 6"` → `"g6"`).
String normaliserCodeLecon(String s) =>
    s.trim().toLowerCase().replaceAll(RegExp(r'[\s\-_]+'), '');

final RegExp _regCodeTete = RegExp(r'^([A-Za-zÀ-ÿ]{1,6}\s?\d{1,2})\b');

/// Retourne le code explicite d'une leçon ou l'extrait au début du titre.
String? extraireCodeDeLecon(LessonModel l) {
  final explicite = l.code?.trim();
  if (explicite != null && explicite.isNotEmpty) return explicite;
  final m = _regCodeTete.firstMatch(l.titre.trim());
  return m?.group(1)?.trim();
}

final RegExp _regTokenCodeOuPlage = RegExp(
  r'([A-Za-zÀ-ÿ]{1,6})\s?(\d{1,2})(?:\s*[-–]\s*(?:([A-Za-zÀ-ÿ]{1,6})\s?)?(\d{1,2}))?',
);

/// Découpe une saisie parent en cibles individuelles en étendant les plages
/// comme `G3-G5` ou `Num 1-4` (20 éléments maximum).
List<String> parserCodesCibles(String saisie) {
  final res = <String>[];
  final vus = <String>{};

  void ajouter(String cible) {
    final propre = cible.trim();
    if (propre.isEmpty) return;
    final cle = normaliserCodeLecon(propre);
    if (vus.add(cle)) res.add(propre);
  }

  for (final segment in saisie.split(RegExp(r'[,;+]+'))) {
    final seg = segment.trim();
    if (seg.isEmpty) continue;

    final matches = _regTokenCodeOuPlage.allMatches(seg).toList();
    final reste = seg.replaceAll(_regTokenCodeOuPlage, '').trim();
    if (matches.isNotEmpty && reste.isEmpty) {
      for (final m in matches) {
        final prefixe = m.group(1)!;
        final debut = int.parse(m.group(2)!);
        final prefixeFin = m.group(3);
        final finStr = m.group(4);
        if (finStr != null) {
          final fin = int.parse(finStr);
          final memePrefixe =
              prefixeFin == null ||
              prefixeFin.toLowerCase() == prefixe.toLowerCase();
          if (memePrefixe && debut <= fin && (fin - debut + 1) <= 20) {
            for (var i = debut; i <= fin; i++) {
              ajouter('$prefixe$i');
            }
          } else {
            ajouter(m.group(0)!);
          }
        } else {
          ajouter('$prefixe$debut');
        }
      }
    } else {
      ajouter(seg);
    }
  }
  return res;
}

bool _cibleCorrespondLecon(String cible, LessonModel lecon) {
  if (lecon.titre.trim().toLowerCase() == cible.trim().toLowerCase()) {
    return true;
  }
  final code = extraireCodeDeLecon(lecon);
  if (code == null) return false;
  return normaliserCodeLecon(code) == normaliserCodeLecon(cible);
}

/// Associe les leçons présentes aux cibles d'une évaluation, sans doublon.
List<LeconRef> leconsPourEvaluation(
  EvaluationProgramme eval,
  List<LeconRef> lecons,
) {
  final res = <LeconRef>[];
  final vus = <String>{};
  for (final cible in eval.cibles) {
    for (final r in lecons) {
      if (_cibleCorrespondLecon(cible, r.lecon) && vus.add(r.lecon.titre)) {
        res.add(r);
      }
    }
  }
  return res;
}

/// Cibles de l'évaluation pour lesquelles aucune leçon n'existe encore.
List<String> codesManquantsEvaluation(
  EvaluationProgramme eval,
  List<LeconRef> lecons,
) {
  final manquants = <String>[];
  final vus = <String>{};
  for (final cible in eval.cibles) {
    final trouvee = lecons.any((r) => _cibleCorrespondLecon(cible, r.lecon));
    if (!trouvee && vus.add(normaliserCodeLecon(cible))) {
      manquants.add(cible);
    }
  }
  return manquants;
}

// ── Fenêtre d'échéance & priorisation ────────────────────────────────────────

/// Vrai si l'évaluation est active et à J-0..J-3.
bool evaluationImminente(EvaluationProgramme eval, DateTime aujourdhui) {
  if (eval.supprimee) return false;
  final d = lireJour(eval.date);
  if (d == null) return false;
  final ecart = ecartJours(aujourdhui, d);
  return ecart >= 0 && ecart <= kJoursPrioriteEvaluation;
}

/// Vrai si l'évaluation est active et prévue aujourd'hui ou plus tard.
bool evaluationAVenir(EvaluationProgramme eval, DateTime aujourdhui) {
  if (eval.supprimee) return false;
  final d = lireJour(eval.date);
  if (d == null) return false;
  return ecartJours(aujourdhui, d) >= 0;
}

String libelleEcheance(int joursRestants) => switch (joursRestants) {
  0 => "Aujourd'hui !",
  1 => 'Demain',
  _ => 'Dans $joursRestants jours',
};

/// Évaluation imminente rapprochée des leçons disponibles.
class EvaluationImminente {
  final EvaluationProgramme evaluation;
  final int joursRestants;
  final List<LeconRef> lecons;
  final List<String> codesManquants;

  const EvaluationImminente({
    required this.evaluation,
    required this.joursRestants,
    required this.lecons,
    required this.codesManquants,
  });
}

/// Liste des évaluations dans les [kJoursPrioriteEvaluation] prochains jours,
/// triées de la plus urgente à la moins urgente.
List<EvaluationImminente> evaluationsImminentes(
  List<EvaluationProgramme> evaluations,
  List<LeconRef> lecons,
  DateTime aujourdhui,
) {
  final res = <EvaluationImminente>[];
  for (final e in evaluations) {
    if (!evaluationImminente(e, aujourdhui)) continue;
    final d = lireJour(e.date)!;
    res.add(
      EvaluationImminente(
        evaluation: e,
        joursRestants: ecartJours(aujourdhui, d),
        lecons: leconsPourEvaluation(e, lecons),
        codesManquants: codesManquantsEvaluation(e, lecons),
      ),
    );
  }
  res.sort((a, b) {
    final c = a.joursRestants.compareTo(b.joursRestants);
    if (c != 0) return c;
    final cd = a.evaluation.date.compareTo(b.evaluation.date);
    if (cd != 0) return cd;
    return a.evaluation.id.compareTo(b.evaluation.id);
  });
  return res;
}

/// Sélectionne jusqu'à [max] questions des leçons de l'évaluation, en
/// commençant par les boîtes les plus basses (0 = jamais vue).
List<RefQuestion> questionsPourEvaluation(
  Memoire memoire,
  List<RefQuestion> toutesQuestions,
  List<LeconRef> leconsEvaluation, {
  int max = kTailleRevision,
}) {
  final titres = {for (final r in leconsEvaluation) r.lecon.titre};
  if (titres.isEmpty) return const [];
  final vues = <String>{};
  final liste = <RefQuestion>[
    for (final q in toutesQuestions)
      if (titres.contains(q.lecon.titre) && vues.add(q.cle)) q,
  ];
  liste.sort((a, b) {
    final ea = memoire.etat(a.cle);
    final eb = memoire.etat(b.cle);
    final cb = (ea?.boite ?? 0).compareTo(eb?.boite ?? 0);
    if (cb != 0) return cb;
    final cr = (ea?.retour ?? '').compareTo(eb?.retour ?? '');
    if (cr != 0) return cr;
    return a.cle.compareTo(b.cle);
  });
  return liste.take(max).toList();
}

/// Choisit les questions de la Révision du jour : si une évaluation imminente
/// possède des leçons présentes, leurs questions dues puis non maîtrisées
/// passent en tête avant de compléter avec la file normale de révision.
List<RefQuestion> choisirQuestionsRevisionAvecEvaluations({
  required Memoire memoire,
  required List<RefQuestion> toutesQuestions,
  required List<LeconRef> lecons,
  required List<EvaluationProgramme> evaluations,
  required DateTime aujourdhui,
  int max = kTailleRevision,
}) {
  final imminentes = evaluationsImminentes(evaluations, lecons, aujourdhui);
  final titresUrgents = <String>{
    for (final im in imminentes)
      for (final r in im.lecons) r.lecon.titre,
  };
  if (titresUrgents.isEmpty) {
    return memoire.dues(toutesQuestions, max: max);
  }

  final refsUrgentes = [
    for (final q in toutesQuestions)
      if (titresUrgents.contains(q.lecon.titre)) q,
  ];
  final duesUrgentes = memoire.dues(refsUrgentes, max: max);
  final res = <RefQuestion>[];
  final cles = <String>{};

  for (final q in duesUrgentes) {
    if (res.length >= max) break;
    if (cles.add(q.cle)) res.add(q);
  }

  if (res.length < max) {
    final nonMaitrisees = <RefQuestion>[
      for (final q in refsUrgentes)
        if (!cles.contains(q.cle) &&
            (memoire.etat(q.cle)?.boite ?? 0) < kBoiteMaitrisee)
          q,
    ];
    nonMaitrisees.sort((a, b) {
      final ea = memoire.etat(a.cle);
      final eb = memoire.etat(b.cle);
      final cb = (ea?.boite ?? 0).compareTo(eb?.boite ?? 0);
      if (cb != 0) return cb;
      final cr = (ea?.retour ?? '').compareTo(eb?.retour ?? '');
      if (cr != 0) return cr;
      return a.cle.compareTo(b.cle);
    });
    for (final q in nonMaitrisees) {
      if (res.length >= max) break;
      if (cles.add(q.cle)) res.add(q);
    }
  }

  if (res.length < max) {
    for (final q in memoire.dues(toutesQuestions, max: max)) {
      if (res.length >= max) break;
      if (cles.add(q.cle)) res.add(q);
    }
  }
  return res;
}

// ── Programme « Ce soir » ────────────────────────────────────────────────────

/// Résumé du programme du soir et estimation de durée.
class ProgrammeCeSoir {
  final List<EvaluationImminente> evaluationsUrgentes;
  final bool aDictee;
  final bool aTables;
  final bool aAnglais;
  final bool aLecon;
  final int nbARevoir;
  final int dureeEstimeeMinutes;

  const ProgrammeCeSoir({
    required this.evaluationsUrgentes,
    required this.aDictee,
    required this.aTables,
    required this.aAnglais,
    required this.aLecon,
    required this.nbARevoir,
    required this.dureeEstimeeMinutes,
  });
}

ProgrammeCeSoir construireProgrammeCeSoir({
  required List<EvaluationImminente> evaluationsUrgentes,
  required bool aDictee,
  required bool aTables,
  required bool aAnglais,
  required bool aLecon,
  required bool leconTerminee,
  required int nbARevoir,
}) {
  final minEval = (evaluationsUrgentes.length * 5).clamp(0, 10);
  final minDictee = aDictee ? 5 : 0;
  final minTables = aTables ? 3 : 0;
  final minAnglais = aAnglais ? 3 : 0;
  final minLecon = (aLecon && !leconTerminee) ? 5 : 0;
  final minRevision = nbARevoir > 0 ? 3 : 0;
  return ProgrammeCeSoir(
    evaluationsUrgentes: evaluationsUrgentes,
    aDictee: aDictee,
    aTables: aTables,
    aAnglais: aAnglais,
    aLecon: aLecon,
    nbARevoir: nbARevoir,
    dureeEstimeeMinutes:
        minEval + minDictee + minTables + minAnglais + minLecon + minRevision,
  );
}
