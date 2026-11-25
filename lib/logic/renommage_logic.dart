/// Renommage d'une leçon (Dart pur) : tout ce qui dépend du titre doit suivre.
///
/// Chaque renommage est noté (ancien titre → nouveau, clés des questions) et
/// synchronisé : la progression restée sous l'ancien titre, sur Firestore ou
/// sur un autre appareil, rejoint le nouveau titre au lieu de revenir.
library;

import 'dart:convert';

import '../models/lesson_model.dart';
import 'memoire.dart';

/// Clé de stockage des renommages.
const String kCleRenommages = 'renommages_lecons_v1';

class Renommage {
  /// Nouveau titre ; vide si le renommage est annulé (une leçon porte de
  /// nouveau l'ancien titre).
  final String vers;

  /// Horodatage ISO-8601 UTC : le plus récent gagne.
  final String le;

  /// Clés de mémoire et de questions masquées : ancienne → nouvelle.
  final Map<String, String> cles;

  const Renommage(this.vers, this.le, [this.cles = const {}]);

  Map<String, dynamic> toJson() => {
    'vers': vers,
    'le': le,
    if (cles.isNotEmpty)
      'cles': {for (final k in cles.keys.toList()..sort()) k: cles[k]},
  };
}

/// Renommages indexés par ancien titre. Lecture tolérante.
Map<String, Renommage> renommagesDepuis(Object? json) {
  final res = <String, Renommage>{};
  if (json is! Map) return res;
  for (final e in json.entries) {
    final titre = e.key;
    final v = e.value;
    if (titre is! String || v is! Map) continue;
    final vers = v['vers'];
    final le = v['le'];
    if (vers is! String || le is! String) continue;
    final cles = v['cles'];
    res[titre] = Renommage(vers, le, {
      if (cles is Map)
        for (final c in cles.entries)
          if (c.key is String && c.value is String)
            c.key as String: c.value as String,
    });
  }
  return res;
}

Map<String, Renommage> lireRenommages(String? texte) {
  if (texte == null || texte.isEmpty) return {};
  try {
    return renommagesDepuis(jsonDecode(texte));
  } catch (_) {
    return {};
  }
}

Map<String, dynamic> renommagesEnJson(Map<String, Renommage> r) => {
  for (final k in r.keys.toList()..sort()) k: r[k]!.toJson(),
};

String ecrireRenommages(Map<String, Renommage> r) =>
    jsonEncode(renommagesEnJson(r));

Map<String, Renommage> fusionnerRenommages(
  Map<String, Renommage> a,
  Map<String, Renommage> b,
) {
  final res = Map<String, Renommage>.from(a);
  for (final e in b.entries) {
    final present = res[e.key];
    if (present == null || e.value.le.compareTo(present.le) > 0) {
      res[e.key] = e.value;
    }
  }
  return res;
}

/// Clés des questions de [l] avant et après son renommage en [nouveauTitre].
Map<String, String> clesRenommees(LessonModel l, String nouveauTitre) {
  final avant = questionsDeLecon(l);
  final apres = questionsDeLecon(l.copyWith(titre: nouveauTitre));
  return {for (var i = 0; i < avant.length; i++) avant[i].cle: apres[i].cle};
}
