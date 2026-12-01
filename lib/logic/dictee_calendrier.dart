/// Calendrier d'une dictée, calculé depuis la date de la dictée bilan
/// (Dart pur). Les dates sont des jours « AAAA-MM-JJ », sans heure.
library;

import '../models/lesson_model.dart';

/// Jour écrit « AAAA-MM-JJ », ou null s'il n'est pas valide.
DateTime? lireJour(String texte) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(texte.trim());
  if (m == null) return null;
  final a = int.parse(m[1]!), mois = int.parse(m[2]!), j = int.parse(m[3]!);
  final d = DateTime(a, mois, j);
  return d.year == a && d.month == mois && d.day == j ? d : null;
}

/// Nombre de jours de calendrier de [de] à [a] (insensible au changement
/// d'heure).
int ecartJours(DateTime de, DateTime a) => DateTime.utc(
  a.year,
  a.month,
  a.day,
).difference(DateTime.utc(de.year, de.month, de.day)).inDays;

/// Le lundi strictement après [d].
DateTime lundiSuivant(DateTime d) =>
    DateTime(d.year, d.month, d.day + 8 - d.weekday);

/// Le vendredi strictement après [d].
DateTime vendrediSuivant(DateTime d) {
  final diff = (DateTime.friday - d.weekday + 7) % 7;
  return DateTime(d.year, d.month, d.day + (diff == 0 ? 7 : diff));
}

/// Jour de la dictée bilan : celui choisi par le parent, sinon le lundi qui
/// suit l'ajout de la feuille (ou le vendredi suivant en anglais). null pour
/// une ancienne dictée sans date.
DateTime? dateDuBilan(DicteeModel d) {
  final choisie = lireJour(d.dateBilan);
  if (choisie != null) return choisie;
  final ajout = lireJour(d.ajoutee);
  if (ajout == null) return null;
  return d.langue == 'en' ? vendrediSuivant(ajout) : lundiSuivant(ajout);
}

const List<String> _jours = [
  'lundi',
  'mardi',
  'mercredi',
  'jeudi',
  'vendredi',
  'samedi',
  'dimanche',
];

const List<String> _mois = [
  'janvier',
  'février',
  'mars',
  'avril',
  'mai',
  'juin',
  'juillet',
  'août',
  'septembre',
  'octobre',
  'novembre',
  'décembre',
];

/// « lundi 30 novembre ».
String libelleJour(DateTime d) =>
    '${_jours[d.weekday - 1]} ${d.day == 1 ? '1er' : d.day} '
    '${_mois[d.month - 1]}';
