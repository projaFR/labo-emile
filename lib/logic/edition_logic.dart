/// Modification d'une leçon (Dart pur) : validation, et suivi de la progression
/// d'Émile quand le texte d'une question change.
///
/// La mémoire et le masquage d'une question sont rangés sous une clé calculée
/// avec le titre, le type et le texte ([cleQuestion]). Chaque changement de clé
/// est noté (ancienne → nouvelle, avec sa date) et synchronisé, pour que les
/// autres appareils déplacent eux aussi la progression.
library;

import 'dart:convert';

import 'texte_maths.dart';
import '../models/lesson_model.dart';
import 'lecon_json_logic.dart';
import 'memoire.dart';

/// Clé de stockage des corrections de questions.
const String kCleCorrections = 'corrections_questions_v1';

/// Une ancienne clé de question a changé.
class Correction {
  /// Nouvelle clé ; vide si le parent a choisi de repartir à zéro ; égale à
  /// l'ancienne si la correction est annulée (une question la porte de nouveau).
  final String vers;

  /// Horodatage ISO-8601 UTC : le plus récent gagne.
  final String le;

  const Correction(this.vers, this.le);

  Map<String, dynamic> toJson() => {'vers': vers, 'le': le};
}

/// Corrections indexées par ancienne clé. Lecture tolérante.
Map<String, Correction> correctionsDepuis(Object? json) => {
  if (json is Map)
    for (final e in json.entries)
      if (e.value case {'vers': final String vers, 'le': final String le})
        if (e.key is String) e.key as String: Correction(vers, le),
};

Map<String, Correction> lireCorrections(String? texte) {
  if (texte == null || texte.isEmpty) return {};
  try {
    return correctionsDepuis(jsonDecode(texte));
  } catch (_) {
    return {};
  }
}

Map<String, dynamic> correctionsEnJson(Map<String, Correction> c) => {
  for (final k in c.keys.toList()..sort()) k: c[k]!.toJson(),
};

String ecrireCorrections(Map<String, Correction> c) =>
    jsonEncode(correctionsEnJson(c));

Map<String, Correction> fusionnerCorrections(
  Map<String, Correction> a,
  Map<String, Correction> b,
) {
  final res = Map<String, Correction>.from(a);
  final suites = <String, Correction>{};
  for (final e in b.entries) {
    final present = res[e.key];
    if (present == null) {
      res[e.key] = e.value;
      continue;
    }
    final recente = e.value.le.compareTo(present.le) > 0;
    final garde = recente ? e.value : present;
    final perdue = recente ? present : e.value;
    res[e.key] = garde;
    // Deux appareils ont corrigé A, l'un en B, l'autre en C : la version
    // gardée (C) reprend aussi ce qui a été fait sous B.
    if (garde.vers.isNotEmpty &&
        perdue.vers.isNotEmpty &&
        garde.vers != perdue.vers &&
        garde.vers != e.key &&
        perdue.vers != e.key &&
        !a.containsKey(perdue.vers) &&
        !b.containsKey(perdue.vers)) {
      suites[perdue.vers] = Correction(garde.vers, garde.le);
    }
  }
  for (final e in suites.entries) {
    res.putIfAbsent(e.key, () => e.value);
  }
  return res;
}

/// Déplacements à faire d'après [corrections] : seulement pour les clés
/// qu'aucune question présente ([presentes]) ne porte. Suit les chaînes
/// (A devenu B puis C), toujours vers des corrections plus récentes : un retour
/// à l'ancien texte l'emporte donc.
List<(String, String)> deplacementsSelon(
  Map<String, Correction> corrections,
  Set<String> presentes,
) {
  final res = <(String, String)>[];
  for (final e in corrections.entries) {
    if (presentes.contains(e.key)) continue;
    var c = e.value;
    final vues = {e.key};
    while (c.vers.isNotEmpty &&
        !presentes.contains(c.vers) &&
        vues.add(c.vers)) {
      final suite = corrections[c.vers];
      if (suite == null || suite.le.compareTo(c.le) < 0) break;
      c = suite;
    }
    if (c.vers != e.key) res.add((e.key, c.vers));
  }
  return res;
}

/// Même opération sur les questions masquées.
Set<String> corrigerMasquees(
  Set<String> masquees,
  List<(String, String)> deplacements,
  Set<String> presentes,
) {
  final res = {...masquees};
  for (final (de, _) in deplacements) {
    if (!presentes.contains(de)) res.remove(de);
  }
  for (final (de, vers) in deplacements) {
    if (vers.isNotEmpty && masquees.contains(de)) res.add(vers);
  }
  return res;
}

Set<String> clesDesLecons(Iterable<LessonModel> lecons) => {
  for (final l in lecons)
    for (final q in questionsDeLecon(l)) q.cle,
};

/// Ce que renvoient les écrans de modification.
class ResultatEdition {
  final LeconImportee importee;

  /// Pour chaque question de la nouvelle leçon, son rang dans l'ancienne
  /// (null = ajoutée). Absent : les questions n'ont ni bougé ni changé.
  final Map<TypeQuestion, List<int?>>? origines;

  /// Anciennes clés pour lesquelles le parent veut repartir à zéro.
  final Set<String> aZero;

  const ResultatEdition(this.importee, {this.origines, this.aZero = const {}});
}

/// Changements de clés entre [avant] et [apres] : (ancienne, nouvelle), la
/// nouvelle étant vide pour « repartir à zéro ».
List<(String, String)> changementsDeCles(
  LessonModel avant,
  LessonModel apres, {
  Map<TypeQuestion, List<int?>>? origines,
  Set<String> aZero = const {},
}) {
  final anciennes = {
    for (final q in questionsDeLecon(avant)) (q.type, q.index): q.cle,
  };
  final res = <(String, String)>[];
  for (final q in questionsDeLecon(apres)) {
    final o = origines == null ? q.index : origines[q.type]?[q.index];
    final ancienne = anciennes[(q.type, o)];
    if (ancienne == null || ancienne == q.cle) continue;
    res.add((ancienne, aZero.contains(ancienne) ? '' : q.cle));
  }
  return res;
}

List<String> textesDe(LessonModel l, TypeQuestion type) => switch (type) {
  TypeQuestion.astuce => [for (final a in l.astuces) a.question],
  TypeQuestion.exercice => [for (final e in l.exercices) e.question],
  TypeQuestion.quiz => [for (final q in l.quiz) q.question],
};

String nomQuestion(TypeQuestion type, int index) => switch (type) {
  TypeQuestion.astuce => 'Astuce n°${index + 1}',
  TypeQuestion.exercice => 'Exercice n°${index + 1}',
  TypeQuestion.quiz => 'Quiz n°${index + 1}',
};

/// Vrai si le texte change tellement que l'ancienne progression n'a peut-être
/// plus de sens : les nombres ne sont plus les mêmes, ou plus de 40 % des
/// caractères diffèrent. Majuscules et espaces ne comptent pas.
bool changementImportant(String avant, String apres) {
  String propre(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
  List<String> nombres(String s) =>
      [for (final m in RegExp(r'\d+').allMatches(s)) m.group(0)!]..sort();
  final a = propre(avant);
  final b = propre(apres);
  if (a == b) return false;
  if (nombres(a).join(' ') != nombres(b).join(' ')) return true;
  final longueur = a.length > b.length ? a.length : b.length;
  return _distance(a, b) > longueur * 0.4;
}

/// Distance de Levenshtein.
int _distance(String a, String b) {
  var ligne = List<int>.generate(b.length + 1, (j) => j);
  for (var i = 1; i <= a.length; i++) {
    final suivante = List<int>.filled(b.length + 1, i);
    for (var j = 1; j <= b.length; j++) {
      var m = ligne[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1);
      if (ligne[j] + 1 < m) m = ligne[j] + 1;
      if (suivante[j - 1] + 1 < m) m = suivante[j - 1] + 1;
      suivante[j] = m;
    }
    ligne = suivante;
  }
  return ligne[b.length];
}

/// Valide une leçon modifiée (JSON au format d'import) : les règles de
/// l'import, puis quelques contrôles sur les questions ajoutées ou changées.
/// Une question restée telle quelle n'est jamais refusée par ces contrôles.
/// Lève une [FormatException] dont le message désigne la question et le champ.
LeconImportee validerModification(
  Map<String, dynamic> json,
  LessonModel avant,
  Map<TypeQuestion, List<int?>> origines,
) {
  Never refuser(String message) => throw FormatException('❌ $message');

  // Message plus parlant que celui de l'import pour une case non cochée.
  final quiz = json['quiz'];
  if (quiz is List) {
    for (var i = 0; i < quiz.length; i++) {
      final q = quiz[i];
      if (q case {'options': final List o, 'indexCorrect': final int c}) {
        if (c < 0 || c >= o.length) {
          refuser(
            '${nomQuestion(TypeQuestion.quiz, i)} : coche la bonne réponse '
            'dans « Options ».',
          );
        }
      }
    }
  }
  final res = analyserJsonLecon(jsonEncode(json));
  final apres = res.lecon;

  String brut(Object? q) => jsonEncode(q);
  final anciens = {
    TypeQuestion.astuce: [for (final a in avant.astuces) brut(a.toJson())],
    TypeQuestion.exercice: [for (final e in avant.exercices) brut(e.toJson())],
    TypeQuestion.quiz: [for (final q in avant.quiz) brut(q.toJson())],
  };
  final nouveaux = {
    TypeQuestion.astuce: [for (final a in apres.astuces) brut(a.toJson())],
    TypeQuestion.exercice: [for (final e in apres.exercices) brut(e.toJson())],
    TypeQuestion.quiz: [for (final q in apres.quiz) brut(q.toJson())],
  };
  bool modifiee(TypeQuestion t, int i) {
    final o = origines[t]![i];
    return o == null || anciens[t]![o] != nouveaux[t]![i];
  }

  void rempli(String valeur, String ou, String champ) {
    if (valeur.trim().isEmpty) {
      refuser('$ou : le champ « $champ » est vide.');
    }
  }

  void sansVide(List<String> l, String ou, String champ) {
    if (l.any((v) => v.trim().isEmpty)) {
      refuser('$ou : une case de « $champ » est vide.');
    }
  }

  for (var i = 0; i < apres.astuces.length; i++) {
    if (!modifiee(TypeQuestion.astuce, i)) continue;
    final ou = nomQuestion(TypeQuestion.astuce, i);
    rempli(apres.astuces[i].question, ou, 'Recto');
    rempli(apres.astuces[i].reponse, ou, 'Verso');
  }

  for (var i = 0; i < apres.exercices.length; i++) {
    if (!modifiee(TypeQuestion.exercice, i)) continue;
    final e = apres.exercices[i];
    final ou = nomQuestion(TypeQuestion.exercice, i);
    rempli(e.question, ou, 'Question');
    sansVide(e.options, ou, 'Options');
    sansVide(e.reponsesMultiples, ou, 'Réponses multiples');
    sansVide(e.reponsesAcceptees, ou, 'Autres réponses acceptées');
    final type = e.type;
    if (type == ExerciseType.ordre ||
        type == ExerciseType.association ||
        type == ExerciseType.classement) {
      continue; // listes déjà contrôlées par l'import
    }
    if (e.reponsesMultiples.isEmpty) {
      rempli(e.reponseAttendue, ou, 'Réponse attendue');
    }
    if (type == ExerciseType.textQcm) {
      if (e.options.length < 2) {
        refuser('$ou : un QCM demande au moins 2 cases dans « Options ».');
      }
      String propre(String s) => reponseNormalisee(s).toLowerCase();
      final options = {for (final o in e.options) propre(o)};
      final attendues = e.reponsesMultiples.isNotEmpty
          ? e.reponsesMultiples
          : [e.reponseAttendue];
      for (final r in attendues) {
        if (!options.contains(propre(r))) {
          refuser(
            '$ou : la réponse attendue « $r » n\'est pas dans les « Options ».',
          );
        }
      }
    }
  }

  for (var i = 0; i < apres.quiz.length; i++) {
    if (!modifiee(TypeQuestion.quiz, i)) continue;
    final ou = nomQuestion(TypeQuestion.quiz, i);
    rempli(apres.quiz[i].question, ou, 'Question');
    sansVide(apres.quiz[i].options, ou, 'Options');
  }

  // Deux questions identiques partageraient leur progression.
  for (final t in TypeQuestion.values) {
    final textes = textesDe(apres, t);
    final avantTextes = textesDe(avant, t);
    bool texteChange(int i) {
      final o = origines[t]![i];
      return o == null || avantTextes[o] != textes[i];
    }

    for (var i = 0; i < textes.length; i++) {
      if (!texteChange(i)) continue;
      for (var j = 0; j < textes.length; j++) {
        if (i != j && textes[i] == textes[j]) {
          refuser(
            '${nomQuestion(t, i)} et ${nomQuestion(t, j)} ont le même texte '
            'dans « ${t == TypeQuestion.astuce ? 'Recto' : 'Question'} » : '
            'change l\'un des deux.',
          );
        }
      }
      // Un texte repris d'une autre question, elle-même changée ou supprimée,
      // mélangerait les deux progressions.
      final origine = origines[t]![i];
      if (origine == null) continue;
      for (var k = 0; k < avantTextes.length; k++) {
        if (k != origine &&
            avantTextes[k] == textes[i] &&
            !origines[t]!.contains(k)) {
          refuser(
            '${nomQuestion(t, i)} reprend le texte d\'une question supprimée : '
            'enregistre en deux fois.',
          );
        }
      }
      for (var j = 0; j < textes.length; j++) {
        final o = origines[t]![j];
        if (i != j &&
            o != null &&
            texteChange(j) &&
            avantTextes[o] == textes[i]) {
          refuser(
            '${nomQuestion(t, i)} reprend l\'ancien texte de '
            '${nomQuestion(t, j)} : enregistre en deux fois.',
          );
        }
      }
    }
  }
  return res;
}
