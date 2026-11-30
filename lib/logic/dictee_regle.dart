/// La règle de la semaine (Dart pur) : classement des mots de la liste, formes
/// de verbes où la règle compte, formes figées, et protection d'une dictée
/// importée. Rien ici ne touche aux clés de mémoire.
///
/// L'exercice « classer » est un exercice ordinaire de la leçon (champ
/// `exercices`, type `classement`) : le format ne change pas.
library;

import '../models/lesson_model.dart';
import 'correction_logic.dart';
import 'dictee_logic.dart';

/// Mots au plus dans une série à classer.
const int kMaxMotsParSerie = 8;

const String kSonCedille = 'ç fait [s]';
const String kSonCDoux = 'c fait [s]';
const String kSonQu = 'qu fait [k]';
const String kSonCDur = 'c fait [k]';

const String _questionClassement =
    'Range les mots selon la règle de la semaine';

/// La lettre ou le groupe [g] est cité seul dans [texte] (« j'écris ç »).
bool _cite(String texte, String g) =>
    RegExp('(?<!\\p{L})$g(?![\\p{L}\'’])', unicode: true).hasMatch(texte);

/// Les boîtes d'une règle sur c, ç et qu, ou null si la règle parle d'autre
/// chose.
Set<String>? sonsDeLaRegle(String regle, String langue) {
  if (langue != 'fr') return null;
  final r = regle.toLowerCase();
  if (!_cite(r, 'c')) return null;
  final cedille = _cite(r, 'ç');
  final qu = _cite(r, 'qu');
  if (!cedille && !(qu && (r.contains('[k]') || r.contains('son')))) {
    return null;
  }
  return {if (cedille) kSonCedille, kSonCDoux, if (qu) kSonQu, kSonCDur};
}

final RegExp _determinant = RegExp(
  r"^(?:(?:le|la|les|un|une|des|du|de|mon|ma|mes|ton|ta|tes|son|sa|ses|notre|nos|votre|vos|leur|leurs|ce|cet|cette|ces)\s+|(?:l|d)['’])",
);

/// Le mot sans son déterminant, normalisé : sert à reconnaître un même mot.
String noyauMot(String mot) =>
    normaliserSaisie(mot).texte.replaceFirst(_determinant, '');

/// Les façons d'écrire [s] ou [k] avec c, ç et qu dans [mot] ; « ? » pour un
/// cas incertain (c final ou muet, q sans u).
Set<String> _sonsDuMot(String mot) {
  final res = <String>{};
  for (final t in noyauMot(mot).split(RegExp(r"[^\p{L}]+", unicode: true))) {
    for (var i = 0; i < t.length; i++) {
      final suite = t.substring(i + 1);
      switch (t[i]) {
        case 'ç':
          res.add(kSonCedille);
        case 'q':
          res.add(suite.startsWith('u') ? kSonQu : '?');
        case 'c':
          if (suite.isEmpty ||
              RegExp(r'^(?:s|t|ts|d|ds|p|ps)$').hasMatch(suite) ||
              t.startsWith('second')) {
            res.add('?');
          } else if ('eiyéèêëîï'.contains(suite[0])) {
            res.add(kSonCDoux);
          } else if (suite[0] != 'h') {
            res.add(kSonCDur);
          }
      }
    }
  }
  return res;
}

/// La boîte de [mot] pour la règle sur c, ç et qu ; null si la règle est autre,
/// si le mot n'a aucune de ces écritures ou s'il en a plusieurs.
String? categorieSelonRegle(String regle, String langue, String mot) {
  final boites = sonsDeLaRegle(regle, langue);
  if (boites == null) return null;
  final sons = _sonsDuMot(mot);
  return sons.length == 1 && boites.contains(sons.single) ? sons.single : null;
}

/// Les mots déjà classés par les exercices de la leçon : noyau du mot → boîte.
/// Un mot rangé dans deux boîtes différentes est écarté.
Map<String, String> classementDe(Iterable<ExerciseModel> exercices) {
  final res = <String, String>{};
  final ambigus = <String>{};
  final boites = <String, String>{};
  for (final e in exercices) {
    if (e.type != ExerciseType.classement) continue;
    for (
      var i = 0;
      i < e.options.length && i < e.reponsesMultiples.length;
      i++
    ) {
      final mot = noyauMot(e.options[i]);
      final brut = e.reponsesMultiples[i].trim();
      if (mot.isEmpty || brut.isEmpty) continue;
      // Une même boîte écrite avec ou sans majuscule n'en fait qu'une.
      final boite = boites.putIfAbsent(brut.toLowerCase(), () => brut);
      if (res.putIfAbsent(mot, () => boite) != boite) ambigus.add(mot);
    }
  }
  res.removeWhere((mot, _) => ambigus.contains(mot));
  return res;
}

/// Les exercices à classer pour [rangement] (mot de la liste, boîte), en séries
/// d'au plus [kMaxMotsParSerie] mots qui mêlent les boîtes. Vide s'il n'y a pas
/// au moins deux boîtes remplies. [modele] : textes à reprendre.
List<ExerciseModel> exercicesRegle(
  List<(String, String)> rangement, {
  ExerciseModel? modele,
}) {
  final vus = <String>{};
  final mots = [
    for (final (mot, boite) in rangement)
      if (boite.isNotEmpty && vus.add(noyauMot(mot))) (mot, boite),
  ];
  final tailles = <String, int>{};
  for (final (_, boite) in mots) {
    tailles[boite] = (tailles[boite] ?? 0) + 1;
  }
  if (tailles.length < 2) return const [];
  final boites = tailles.keys.toList()
    ..sort((a, b) => tailles[b]!.compareTo(tailles[a]!));
  var series = (mots.length / kMaxMotsParSerie).ceil();
  // Chaque série doit garder au moins deux boîtes.
  final autres = mots.length - tailles[boites.first]!;
  if (series > autres) series = autres;
  final groupes = [
    for (final b in boites)
      for (var i = 0; i < mots.length; i++)
        if (mots[i].$2 == b) i,
  ];
  String ou(String? texte, String defaut) =>
      texte == null || texte.trim().isEmpty ? defaut : texte;
  return [
    for (var s = 0; s < series; s++)
      () {
        // Dans la série, l'ordre de la feuille (il ne donne pas la réponse).
        final rangs = [
          for (var j = s; j < groupes.length; j += series) groupes[j],
        ]..sort();
        return ExerciseModel(
          question: series == 1
              ? '$_questionClassement.'
              : '$_questionClassement (${s + 1}/$series).',
          consigne: ou(modele?.consigne, 'Touche un mot, puis sa boîte.'),
          options: [for (final i in rangs) mots[i].$1],
          reponsesMultiples: [for (final i in rangs) mots[i].$2],
          astuceErreur: ou(
            modele?.astuceErreur,
            'Dis le mot et regarde la lettre qui suit.',
          ),
          typeExplicite: 'classement',
          explication: modele?.explication,
        );
      }(),
  ];
}

/// Une forme déjà conjuguée dans la colonne des verbes (« il était ») : un mot
/// à apprendre tel quel, sans tableau.
bool formeFigee(String mot, String langue) {
  if (langue != 'fr') return false;
  final m = normaliserSaisie(mot).texte;
  if (m.isEmpty) return false;
  if (decomposerForme(m).pronom.isNotEmpty || m.startsWith("c'")) return true;
  return !m
      .split(RegExp(r"[ '\-]"))
      .any((t) => RegExp(r'(?:er|ir|ïr|re)$').hasMatch(t));
}

/// Vrai si l'écriture de [forme] applique la règle de la semaine de façon
/// visible (« nous menaçons », « nous évoquons », « nous mangeons »).
bool regleCompte(String regle, String langue, String forme) {
  if (langue != 'fr') return false;
  final verbe = decomposerForme(forme).verbe.toLowerCase();
  if (sonsDeLaRegle(regle, langue) != null) {
    return RegExp('ç|qu[aoâô]').hasMatch(verbe);
  }
  final r = regle.toLowerCase();
  if (_cite(r, 'g') && (_cite(r, 'ge') || _cite(r, 'gu'))) {
    return RegExp('g[eu][aoâô]').hasMatch(verbe);
  }
  return false;
}

/// Protège une dictée qui vient d'être importée (réponse de Gemini ou code
/// collé), avant la vérification par le parent : une forme figée perd ses
/// conjugaisons, et l'exercice à classer ne garde que des mots de la liste.
/// Pour la règle sur c, ç et qu, l'appli classe elle-même les mots.
LessonModel preparerDicteeImportee(LessonModel lecon) {
  final d = lecon.dictee;
  if (d == null) return lecon;
  final mots = [
    for (final m in d.mots)
      m.estVerbe && formeFigee(m.mot, d.langue)
          ? MotDictee(mot: m.mot, categorie: m.categorie, contexte: m.contexte)
          : m,
  ];
  final proposes = [
    for (final e in lecon.exercices)
      if (e.type == ExerciseType.classement) e,
  ];
  final calcule = sonsDeLaRegle(d.regle, d.langue) != null;
  final lus = classementDe(proposes);
  final exercices = exercicesRegle([
    for (final m in mots)
      (
        m.mot,
        (calcule
                ? categorieSelonRegle(d.regle, d.langue, m.mot)
                : lus[noyauMot(m.mot)]) ??
            '',
      ),
  ], modele: calcule ? null : proposes.firstOrNull);
  return lecon.copyWith(
    dictee: d.copyWith(mots: mots),
    exercices: exercices,
  );
}
