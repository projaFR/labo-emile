/// La dictée bilan blanche emploie-t-elle tous les mots de la feuille ?
/// (Dart pur.) Les accents comptent ; pluriels, féminins, formes conjuguées,
/// élisions et mots composés sont reconnus.
library;

import '../models/lesson_model.dart';
import 'correction_logic.dart';
import 'dictee_logic.dart';

String _norme(String s) =>
    normaliserSaisie(s.replaceAll(RegExp('[‐‑–]'), '-')).texte;

/// Terminaisons qui changent au féminin ou au pluriel.
const List<(String, List<String>)> _accords = [
  ('al', ['aux', 'ale', 'ales']),
  ('ail', ['aux']),
  ('eau', ['elle', 'elles']),
  ('eux', ['euse', 'euses']),
  ('er', ['ère', 'ères']),
  ('f', ['ve', 'ves']),
  ('el', ['elle', 'elles']),
  ('en', ['enne', 'ennes']),
  ('on', ['onne', 'onnes']),
  ('et', ['ette', 'ettes', 'ète', 'ètes']),
  ('c', ['che', 'ches']),
];

/// Singulier et pluriel, masculin et féminin d'un mot écrit sur la feuille.
Set<String> _variantes(String mot, String categorie, String langue) {
  final res = {mot};
  final nom = categorie == 'nom';
  if ((!nom && categorie != 'adjectif') || mot.length < 2) return res;
  // Le singulier possible d'un mot écrit au pluriel.
  final bases = {mot};
  if (langue == 'en') {
    if (mot.endsWith('es')) bases.add(mot.substring(0, mot.length - 2));
    if (mot.endsWith('s')) bases.add(mot.substring(0, mot.length - 1));
    for (final b in bases) {
      res.addAll([b, '${b}s', '${b}es']);
    }
    return res;
  }
  if (mot.endsWith('s') || mot.endsWith('x')) {
    bases.add(mot.substring(0, mot.length - 1));
  }
  if (mot.endsWith('aux')) {
    final r = mot.substring(0, mot.length - 3);
    bases.addAll(['${r}al', '${r}ail']);
  }
  if (!nom) {
    // Féminin écrit sur la feuille : retrouver le masculin.
    for (final b in bases.toList()) {
      if (b.endsWith('e')) bases.add(b.substring(0, b.length - 1));
      for (final (masculin, autres) in _accords) {
        for (final a in autres) {
          if (b.endsWith(a)) {
            bases.add('${b.substring(0, b.length - a.length)}$masculin');
          }
        }
      }
    }
  }
  for (final b in bases) {
    res.addAll([b, '${b}s']);
    if (b.endsWith('au') || b.endsWith('eu') || b.endsWith('ou')) {
      res.add('${b}x');
    }
    if (b.endsWith('al')) res.add('${b.substring(0, b.length - 2)}aux');
    if (nom) continue;
    res.addAll(['${b}e', '${b}es']);
    for (final (masculin, autres) in _accords) {
      if (b.endsWith(masculin)) {
        final r = b.substring(0, b.length - masculin.length);
        res.addAll([for (final a in autres) '$r$a']);
      }
    }
  }
  return res;
}

final RegExp _determinant = RegExp(
  r"^(?:(?:le|la|les|un|une|des|du|mon|ma|mes|ton|ta|tes|son|sa|ses|notre|nos|votre|vos|leur|leurs|ce|cet|cette|ces|the|a|an|my|your)\s+|(?:l|d)')",
);

final RegExp _separateurs = RegExp(r"([ '\-])");

/// Pronom sujet en tête d'une expression figée (motif).
final RegExp _sujetFige = RegExp(r'^\(\?:(il|elle|on|ils|elles)\) ');

/// Motifs (mots entiers) qui prouvent que [m] est employé.
Iterable<String> _motifs(MotDictee m, String langue) sync* {
  // « beau / belle » : une des écritures suffit.
  final ecritures = m.mot
      .replaceAll(RegExp(r'\([^)]*\)'), ' ')
      .split(RegExp(r'[/,;]'));
  for (final ecriture in ecritures) {
    var noyau = _norme(ecriture);
    noyau = noyau.replaceFirst(_determinant, '');
    if (m.estVerbe) noyau = noyau.replaceFirst(RegExp(r"^(?:se |s')"), '');
    if (noyau.isEmpty) continue;
    final morceaux = <String>[];
    var debut = 0;
    for (final s in _separateurs.allMatches(noyau)) {
      morceaux.add(noyau.substring(debut, s.start));
      morceaux.add(s[0]!);
      debut = s.end;
    }
    morceaux.add(noyau.substring(debut));
    final motif = StringBuffer();
    for (final (i, t) in morceaux.indexed) {
      if (i.isOdd) {
        motif.write(RegExp.escape(t));
      } else {
        final v = _variantes(t, m.categorie, langue);
        motif.write('(?:${v.map(RegExp.escape).join('|')})');
      }
    }
    // « il était » est aussi employé dans « il n'était ».
    yield m.estVerbe
        ? motif.toString().replaceFirstMapped(
            _sujetFige,
            (s) => "${s[0]}(?:ne |n')?",
          )
        : motif.toString();
    // « lorsque » devant une voyelle : « lorsqu'il ».
    if (!m.estVerbe &&
        m.categorie == 'mot outil' &&
        (noyau.endsWith('que') || noyau == 'de' || noyau == 'si')) {
      yield "${RegExp.escape(noyau.substring(0, noyau.length - 1))}(?=')";
    }
  }
  // Une forme figée n'a pas d'autre écriture que celle de la feuille.
  if (m.estVerbe && !formeFigee(m.mot, langue)) {
    for (final (i, f) in m.formes.indexed) {
      var v = _norme(decomposerForme(f).verbe);
      v = v.replaceFirst(RegExp(r"^(?:(?:me|te|se|nous|vous) |[mts]')"), '');
      if (v.isNotEmpty && i < kNbPersonnes) yield RegExp.escape(v);
    }
    // Verbe en -er sans formes : le présent régulier.
    final inf = _norme(m.mot).replaceFirst(RegExp(r"^(?:se |s')"), '');
    if (langue == 'fr' &&
        m.formes.every((f) => f.trim().isEmpty) &&
        inf.endsWith('er') &&
        inf != 'aller') {
      final r = RegExp.escape(inf.substring(0, inf.length - 2));
      yield '$r(?:e|es|ons|ez|ent)';
    }
  }
}

/// Vrai si [phrase] emploie le mot [m].
bool phraseEmploie(String phrase, MotDictee m, String langue) {
  final texte = _norme(phrase);
  return _motifs(m, langue).any(
    (motif) => RegExp(
      '(?<!\\p{L})(?:$motif)(?!\\p{L})',
      unicode: true,
    ).hasMatch(texte),
  );
}

/// Mots de la feuille qu'aucune phrase de la dictée bilan n'emploie.
List<MotDictee> motsNonCouverts(DicteeModel d) {
  final phrases = phrasesBilan(d);
  return [
    for (final m in d.mots)
      if (!phrases.any((p) => phraseEmploie(p, m, d.langue))) m,
  ];
}

/// Longueur maximale d'une phrase ajoutée à une dictée.
const int kMaxMotsPhraseDictee = 12;

final RegExp _motEcrit = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// Parmi les phrases [proposees], celles à ajouter à [d] : chacune place au
/// moins un mot encore absent, compte [kMaxMotsPhraseDictee] mots au plus et
/// n'est pas un doublon.
List<String> phrasesUtiles(DicteeModel d, Iterable<String> proposees) {
  var manquants = motsNonCouverts(d);
  final vues = {for (final p in phrasesBilan(d)) _norme(p)};
  final res = <String>[];
  for (final brute in proposees) {
    final p = brute.trim();
    final longueur = p.split(RegExp(r'\s+')).where(_motEcrit.hasMatch).length;
    if (longueur == 0 || longueur > kMaxMotsPhraseDictee) continue;
    final restants = [
      for (final m in manquants)
        if (!phraseEmploie(p, m, d.langue)) m,
    ];
    if (restants.length == manquants.length || !vues.add(_norme(p))) continue;
    manquants = restants;
    res.add(p);
  }
  return res;
}
