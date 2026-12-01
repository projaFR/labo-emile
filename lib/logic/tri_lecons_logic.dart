import '../models/lesson_model.dart';
import 'accueil_logic.dart';
import 'ce_soir_logic.dart';

/// Modes de tri disponibles dans « Mes leçons ».
enum TriLecons {
  recent('recent', 'Plus récentes'),
  numero('numero', 'Numéro / code'),
  matiere('matiere', 'Matière'),
  titre('titre', 'Titre (A → Z)'),
  aRevoir('a_revoir', 'À revoir d\'abord');

  final String code;
  final String libelle;

  const TriLecons(this.code, this.libelle);

  static TriLecons depuisCode(String? code) {
    for (final t in TriLecons.values) {
      if (t.code == code) return t;
    }
    return TriLecons.titre;
  }
}

const Map<String, String> _accentsTri = {
  'à': 'a',
  'â': 'a',
  'ä': 'a',
  'é': 'e',
  'è': 'e',
  'ê': 'e',
  'ë': 'e',
  'î': 'i',
  'ï': 'i',
  'ô': 'o',
  'ö': 'o',
  'ù': 'u',
  'û': 'u',
  'ü': 'u',
  'ç': 'c',
  'ÿ': 'y',
  'œ': 'oe',
  'æ': 'ae',
};

String _normaliserTri(String s) {
  final buf = StringBuffer();
  for (final rune in s.trim().toLowerCase().runes) {
    final c = String.fromCharCode(rune);
    buf.write(_accentsTri[c] ?? c);
  }
  return buf.toString();
}

final RegExp _segNaturel = RegExp(r'(\d+|\D+)');

/// Compare deux textes avec tri numérique naturel (`G2` avant `G10`) et
/// sans tenir compte des accents ni de la casse.
int comparerTexteNaturel(String a, String b) {
  final na = _normaliserTri(a);
  final nb = _normaliserTri(b);
  final ma = _segNaturel.allMatches(na).map((m) => m.group(0)!).toList();
  final mb = _segNaturel.allMatches(nb).map((m) => m.group(0)!).toList();
  final len = ma.length < mb.length ? ma.length : mb.length;
  for (var i = 0; i < len; i++) {
    final ia = int.tryParse(ma[i]);
    final ib = int.tryParse(mb[i]);
    final cmp = (ia != null && ib != null)
        ? ia.compareTo(ib)
        : ma[i].compareTo(mb[i]);
    if (cmp != 0) return cmp;
  }
  final cmpLen = ma.length.compareTo(mb.length);
  if (cmpLen != 0) return cmpLen;
  return a.toLowerCase().compareTo(b.toLowerCase());
}

/// Date retenue pour le tri chronologique d'une leçon (`dateAjout`, sinon
/// `dictee.ajoutee`, sinon chaîne vide).
String dateEffectiveLecon(LessonModel l) {
  final ajout = l.dateAjout?.trim();
  if (ajout != null && ajout.isNotEmpty) return ajout;
  final dictee = l.dictee?.ajoutee.trim();
  if (dictee != null && dictee.isNotEmpty) return dictee;
  return '';
}

int _comparerCodes(LessonModel a, LessonModel b) {
  final ca = extraireCodeDeLecon(a);
  final cb = extraireCodeDeLecon(b);
  if (ca == null && cb == null) return 0;
  if (ca == null) return 1;
  if (cb == null) return -1;
  return comparerTexteNaturel(normaliserCodeLecon(ca), normaliserCodeLecon(cb));
}

/// Trie [source] sans la muter selon le mode [tri].
List<LeconRef> trierLecons(
  List<LeconRef> source,
  TriLecons tri, {
  required int Function(LeconRef) nbARevoirDe,
  required double Function(LeconRef) maitriseDe,
}) {
  final liste = <(int, LeconRef)>[
    for (var i = 0; i < source.length; i++) (i, source[i]),
  ];
  liste.sort((pa, pb) {
    final ai = pa.$1;
    final bi = pb.$1;
    final a = pa.$2;
    final b = pb.$2;
    switch (tri) {
      case TriLecons.recent:
        final da = dateEffectiveLecon(a.lecon);
        final db = dateEffectiveLecon(b.lecon);
        if (da.isEmpty != db.isEmpty) return da.isEmpty ? 1 : -1;
        final cmpDate = db.compareTo(da);
        if (cmpDate != 0) return cmpDate;
        return bi.compareTo(ai);
      case TriLecons.numero:
        final cmpCode = _comparerCodes(a.lecon, b.lecon);
        if (cmpCode != 0) return cmpCode;
        return comparerTexteNaturel(a.lecon.titre, b.lecon.titre);
      case TriLecons.matiere:
        final cmpMat = comparerTexteNaturel(a.matiere, b.matiere);
        if (cmpMat != 0) return cmpMat;
        final cmpCode = _comparerCodes(a.lecon, b.lecon);
        if (cmpCode != 0) return cmpCode;
        return comparerTexteNaturel(a.lecon.titre, b.lecon.titre);
      case TriLecons.titre:
        return comparerTexteNaturel(a.lecon.titre, b.lecon.titre);
      case TriLecons.aRevoir:
        final cmpRevoir = nbARevoirDe(b).compareTo(nbARevoirDe(a));
        if (cmpRevoir != 0) return cmpRevoir;
        final cmpMaitrise = maitriseDe(a).compareTo(maitriseDe(b));
        if (cmpMaitrise != 0) return cmpMaitrise;
        return comparerTexteNaturel(a.lecon.titre, b.lecon.titre);
    }
  });
  return [for (final p in liste) p.$2];
}
