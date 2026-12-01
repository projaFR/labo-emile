import '../models/lesson_model.dart';
import 'texte_maths.dart';

/// Logique pure (sans Flutter) du pavé mathématique partagé entre les tables
/// de multiplication et les exercices numériques / mathématiques.

const List<String> kSignesMathsCourants = [',', '/', '-', '+', '<', '>', '='];

const List<String> kSignesMathsAvancesLigne1 = [
  '×',
  '÷',
  '≤',
  '≥',
  '≠',
  '(',
  ')',
];

const List<String> kSignesMathsAvancesLigne2 = [
  '%',
  '°',
  '²',
  '³',
  '√',
  'π',
  ' ',
];

const Set<String> kSignesMathsAvancesSansEspace = {
  '×',
  '÷',
  '≤',
  '≥',
  '≠',
  '(',
  ')',
  '%',
  '°',
  '²',
  '³',
  '√',
  'π',
  '≈',
};

final RegExp _caractereMathAutorise = RegExp(
  r'^[0-9\s,\./+\-−×÷*<>=≤≥≠≈()%°²³√π]+$',
);

final RegExp _auMoinsUnChiffreOuSigne = RegExp(
  r'[0-9+\-−×÷/<>=≤≥≠≈%°²³√π]',
);

/// Vrai si [brut] (éventuellement écrit en LaTeX) représente une réponse
/// mathématique saisissable avec le pavé numérique et les signes maths.
bool estReponseMathematique(String brut) {
  final t = texteAffiche(brut).trim();
  if (t.isEmpty) return false;
  return _caractereMathAutorise.hasMatch(t) &&
      _auMoinsUnChiffreOuSigne.hasMatch(t);
}

/// Vrai si l'exercice [ex] doit utiliser le pavé mathématique plutôt que le
/// clavier texte du système.
bool exerciceUtilisePaveMaths(ExerciseModel ex) {
  switch (ex.type) {
    case ExerciseType.numericBlanks:
      return ex.reponsesMultiples.isEmpty ||
          ex.reponsesMultiples.every(
            (r) => r.trim().isEmpty || estReponseMathematique(r),
          );
    case ExerciseType.singleInput:
      return ex.typeExplicite != 'saisieMot' &&
          (ex.reponseAttendue.trim().isEmpty ||
              estReponseMathematique(ex.reponseAttendue));
    case ExerciseType.textQcm:
    case ExerciseType.ordre:
    case ExerciseType.association:
    case ExerciseType.classement:
      return false;
  }
}

/// Vrai si une des réponses attendues de [ex] contient un signe de la rangée
/// avancée (`×`, `÷`, `≤`, `≥`, `≠`, `(`, `)`, `%`, `°`, `²`, `³`, `√`, `π`, `≈`).
bool exerciceNecessiteSignesAvances(ExerciseModel ex) {
  final cibles = [
    ex.reponseAttendue,
    ...ex.reponsesMultiples,
    ...ex.reponsesAcceptees,
  ];
  for (final brut in cibles) {
    final t = texteAffiche(brut);
    for (final rune in t.runes) {
      if (kSignesMathsAvancesSansEspace.contains(String.fromCharCode(rune))) {
        return true;
      }
    }
  }
  return false;
}

/// Normalise une réponse mathématique pour la comparaison (virgule/point
/// décimal, espaces autour des signes, alias clavier `*`, `<=`, `>=`, `!=`,
/// signe moins Unicode `−`, espaces de milliers hors fractions mixtes).
String normaliserReponseMath(String s) {
  var t = reponseNormalisee(s)
      .replaceAll('−', '-')
      .replaceAll('*', '×')
      .replaceAll('<=', '≤')
      .replaceAll('>=', '≥')
      .replaceAll('!=', '≠');

  final pointDecimal = RegExp(r'(\d)\.(\d)');
  while (pointDecimal.hasMatch(t)) {
    t = t.replaceAllMapped(pointDecimal, (m) => '${m[1]},${m[2]}');
  }

  t = t
      .replaceAllMapped(
        RegExp(r'\s*([+\-×÷/<>=≤≥≠≈()])\s*'),
        (m) => m[1]!,
      )
      .replaceAllMapped(RegExp(r'\s+([%°²³])'), (m) => m[1]!)
      .replaceAllMapped(RegExp(r'√\s+'), (_) => '√');

  if (!t.contains('/')) {
    final milliers = RegExp(r'(\d)\s+(\d{3})(?!\d)');
    while (milliers.hasMatch(t)) {
      t = t.replaceAllMapped(milliers, (m) => '${m[1]}${m[2]}');
    }
  }

  return t.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Vrai si [saisie] et [attendu] sont mathématiquement équivalents après
/// normalisation (et si [attendu] n'est pas vide).
bool memeReponseMath(String saisie, String attendu) {
  final a = normaliserReponseMath(attendu);
  if (a.isEmpty) return false;
  return normaliserReponseMath(saisie) == a;
}

/// Indice du prochain champ vide après [actif] (en boucle), ou `-1` si tous
/// les champs contiennent du texte (hors espaces).
int prochainChampVide(List<String> valeurs, int actif) {
  if (valeurs.isEmpty) return -1;
  for (var step = 1; step < valeurs.length; step++) {
    final idx = (actif + step) % valeurs.length;
    if (valeurs[idx].trim().isEmpty) return idx;
  }
  return -1;
}

/// Insère [ajout] à la position [curseur] dans [texte] sans dépasser [maxLen].
({String texte, int curseur}) insererDansTexte(
  String texte,
  int curseur,
  String ajout, {
  int maxLen = 24,
}) {
  final pos = (curseur < 0 || curseur > texte.length) ? texte.length : curseur;
  if (ajout.isEmpty || texte.length + ajout.length > maxLen) {
    return (texte: texte, curseur: pos);
  }
  return (
    texte: '${texte.substring(0, pos)}$ajout${texte.substring(pos)}',
    curseur: pos + ajout.length,
  );
}

/// Supprime un caractère (point de code Unicode) juste avant [curseur].
({String texte, int curseur}) effacerDansTexte(String texte, int curseur) {
  final pos = (curseur < 0 || curseur > texte.length) ? texte.length : curseur;
  if (pos == 0) return (texte: texte, curseur: 0);
  var debut = pos - 1;
  if (debut > 0 &&
      texte.codeUnitAt(debut) >= 0xDC00 &&
      texte.codeUnitAt(debut) <= 0xDFFF &&
      texte.codeUnitAt(debut - 1) >= 0xD800 &&
      texte.codeUnitAt(debut - 1) <= 0xDBFF) {
    debut--;
  }
  return (
    texte: '${texte.substring(0, debut)}${texte.substring(pos)}',
    curseur: debut,
  );
}
