/// Données de la dictée synchronisées entre appareils (Dart pur), depuis
/// 2.0.40 : champ facultatif `dictees` de `labo_progression/emile`.
///
/// ```json
/// "dictees": {
///   "v": 1,
///   "convertieLe": "2026-12-13T10:00:00.000Z",
///   "medailles": {"<titre>": {"bronze": "2026-12-13" ou "deja", "argent": "..."}},
///   "rouges": {"<titre>": [{"jour": "...", "rouges": [...], "difficiles": [...],
///                            "id": "...", "maj": "..."}]},
///   "reussites": {"<titre>": {"<mot>": [{"jour": "...", "ok": true}]}},
///   "niveau2": ["<titre>"],
///   "niveau2Reussi": {"<titre>": ["2026-12-13"]}
/// }
/// ```
///
/// Tout est fusionné sans perte : union des médailles (le jour le plus ancien),
/// des séances (par identité, la retouche la plus récente gagne), des essais
/// (le plus grand nombre de chaque sorte), des niveaux 2 débloqués et réussis.
/// `convertieLe` est le marqueur de la conversion des anciennes étoiles : il est
/// posé une seule fois, et les étoiles de dictée d'un côté qui ne l'a pas sont
/// celles de l'ANCIEN système.
library;

import 'dart:convert';

import 'chasse_jeu_logic.dart';
import 'dictee_cahier_logic.dart';
import 'dictee_chemin.dart' show EtapeChemin;
import 'dictee_medailles_logic.dart';
import 'dictee_suivi.dart';

class DonneesDictees {
  /// Marqueur de la conversion (horodatage ISO) ; null = pas encore convertie.
  final String? convertieLe;

  /// Même marqueur pour les anciennes étoiles d'anglais (2.0.41).
  final String? convertieEnLe;
  final Map<String, MedaillesDictee> medailles;
  final Map<String, List<SeanceRouges>> rouges;
  final Map<String, Map<String, List<EssaiMotRouge>>> reussites;
  final Set<String> niveau2;
  final Map<String, Set<String>> niveau2Reussi;

  /// 2.0.47, facultatif : marqueur de la conversion des anciennes étoiles de
  /// français vers les 4 étoiles (horodatage ISO ; le plus ancien gagne).
  final String? convertieEtoilesLe;

  /// 2.0.47, facultatif : étoiles, chasse, bilan sans faute et mots de retour
  /// des dictées de français, par titre (voir `dictee_suivi.dart`).
  final Map<String, SuiviDictee> suivi;

  const DonneesDictees({
    this.convertieLe,
    this.convertieEnLe,
    this.medailles = const {},
    this.rouges = const {},
    this.reussites = const {},
    this.niveau2 = const {},
    this.niveau2Reussi = const {},
    this.convertieEtoilesLe,
    this.suivi = const {},
  });

  bool get estConvertieEtoiles => convertieEtoilesLe != null;
  bool get estConvertie => convertieLe != null;
  bool get estConvertieEn => convertieEnLe != null;

  bool get estVide =>
      convertieLe == null &&
      convertieEnLe == null &&
      medailles.isEmpty &&
      rouges.isEmpty &&
      reussites.isEmpty &&
      niveau2.isEmpty &&
      niveau2Reussi.isEmpty &&
      convertieEtoilesLe == null &&
      suivi.values.every((s) => s.estVide);

  DonneesDictees copieAvec({
    String? convertieLe,
    String? convertieEnLe,
    String? convertieEtoilesLe,
    Map<String, MedaillesDictee>? medailles,
    Map<String, SuiviDictee>? suivi,
  }) => DonneesDictees(
    convertieEtoilesLe: convertieEtoilesLe ?? this.convertieEtoilesLe,
    suivi: suivi ?? this.suivi,
    convertieLe: convertieLe ?? this.convertieLe,
    convertieEnLe: convertieEnLe ?? this.convertieEnLe,
    medailles: medailles ?? this.medailles,
    rouges: rouges,
    reussites: reussites,
    niveau2: niveau2,
    niveau2Reussi: niveau2Reussi,
  );

  // ── JSON ───────────────────────────────────────────────────────────────────
  Map<String, dynamic> toJson() {
    final titresMed = medailles.keys.where((t) => !medailles[t]!.estVide).toList()
      ..sort();
    final titresRouges = rouges.keys.where((t) => rouges[t]!.isNotEmpty).toList()
      ..sort();
    final titresReu = reussites.keys.where((t) => reussites[t]!.isNotEmpty).toList()
      ..sort();
    final titresSuivi = suivi.keys.where((t) => !suivi[t]!.estVide).toList()
      ..sort();
    final titresN2 = niveau2.toList()..sort();
    final titresN2R = niveau2Reussi.keys
        .where((t) => niveau2Reussi[t]!.isNotEmpty)
        .toList()
      ..sort();
    return {
      'v': 1,
      if (convertieLe != null) 'convertieLe': convertieLe,
      if (convertieEnLe != null) 'convertieEnLe': convertieEnLe,
      if (convertieEtoilesLe != null) 'convertieEtoilesLe': convertieEtoilesLe,
      if (titresSuivi.isNotEmpty)
        'suivi': {for (final t in titresSuivi) t: suivi[t]!.toJson()},
      if (titresMed.isNotEmpty)
        'medailles': {for (final t in titresMed) t: medailles[t]!.toJson()},
      if (titresRouges.isNotEmpty)
        'rouges': {
          for (final t in titresRouges)
            t: [for (final s in rouges[t]!) s.toJson()],
        },
      if (titresReu.isNotEmpty)
        'reussites': {
          for (final t in titresReu)
            t: {
              for (final m in (reussites[t]!.keys.toList()..sort()))
                m: [
                  for (final e in reussites[t]![m]!)
                    {'jour': e.jour, 'ok': e.reussi},
                ],
            },
        },
      if (titresN2.isNotEmpty) 'niveau2': titresN2,
      if (titresN2R.isNotEmpty)
        'niveau2Reussi': {
          for (final t in titresN2R) t: (niveau2Reussi[t]!.toList()..sort()),
        },
    };
  }

  /// Lecture tolérante : tout ce qui est abîmé est ignoré.
  static DonneesDictees tryFromJson(Object? v) {
    if (v is! Map) return const DonneesDictees();
    try {
      final medailles = <String, MedaillesDictee>{};
      if (v['medailles'] is Map) {
        for (final e in (v['medailles'] as Map).entries) {
          if (e.key is! String) continue;
          final m = MedaillesDictee.depuisJson(e.value);
          if (!m.estVide) medailles[e.key as String] = m;
        }
      }
      final rouges = <String, List<SeanceRouges>>{};
      if (v['rouges'] is Map) {
        for (final e in (v['rouges'] as Map).entries) {
          if (e.key is! String || e.value is! List) continue;
          final liste = lireHistoriqueRouges(
            jsonEncode({'seances': e.value}),
          );
          if (liste.isNotEmpty) rouges[e.key as String] = liste;
        }
      }
      final reussites = <String, Map<String, List<EssaiMotRouge>>>{};
      if (v['reussites'] is Map) {
        for (final e in (v['reussites'] as Map).entries) {
          if (e.key is! String) continue;
          final table = lireReussitesRouges(jsonEncode({'mots': e.value}));
          if (table.isNotEmpty) reussites[e.key as String] = table;
        }
      }
      final n2 = <String>{
        if (v['niveau2'] is List)
          for (final t in v['niveau2'] as List)
            if (t is String) t,
      };
      final n2r = <String, Set<String>>{};
      if (v['niveau2Reussi'] is Map) {
        for (final e in (v['niveau2Reussi'] as Map).entries) {
          if (e.key is! String || e.value is! List) continue;
          final jours = {
            for (final j in e.value as List)
              if (j is String && j.isNotEmpty) j,
          };
          if (jours.isNotEmpty) n2r[e.key as String] = jours;
        }
      }
      final suivi = <String, SuiviDictee>{};
      if (v['suivi'] is Map) {
        for (final e in (v['suivi'] as Map).entries) {
          if (e.key is! String) continue;
          final x = SuiviDictee.depuisJson(e.value);
          if (!x.estVide) suivi[e.key as String] = x;
        }
      }
      return DonneesDictees(
        suivi: suivi,
        convertieEtoilesLe: v['convertieEtoilesLe'] is String &&
                (v['convertieEtoilesLe'] as String).isNotEmpty
            ? v['convertieEtoilesLe'] as String
            : null,
        convertieLe: v['convertieLe'] is String &&
                (v['convertieLe'] as String).isNotEmpty
            ? v['convertieLe'] as String
            : null,
        convertieEnLe: v['convertieEnLe'] is String &&
                (v['convertieEnLe'] as String).isNotEmpty
            ? v['convertieEnLe'] as String
            : null,
        medailles: medailles,
        rouges: rouges,
        reussites: reussites,
        niveau2: n2,
        niveau2Reussi: n2r,
      );
    } catch (_) {
      return const DonneesDictees();
    }
  }

  // ── Fusion ─────────────────────────────────────────────────────────────────
  /// Union de deux appareils (aucune perte, commutative, idempotente).
  static DonneesDictees fusionner(DonneesDictees a, DonneesDictees b) {
    final marqueurs = [
      ?a.convertieLe,
      ?b.convertieLe,
    ]..sort();
    final marqueursEn = [?a.convertieEnLe, ?b.convertieEnLe]..sort();
    final marqueursEt = [?a.convertieEtoilesLe, ?b.convertieEtoilesLe]..sort();
    final suivi = <String, SuiviDictee>{};
    for (final t in {...a.suivi.keys, ...b.suivi.keys}) {
      suivi[t] = (a.suivi[t] ?? SuiviDictee()).fusion(
        b.suivi[t] ?? SuiviDictee(),
      );
    }
    final medailles = <String, MedaillesDictee>{};
    for (final t in {...a.medailles.keys, ...b.medailles.keys}) {
      medailles[t] = (a.medailles[t] ?? const MedaillesDictee()).fusion(
        b.medailles[t] ?? const MedaillesDictee(),
      );
    }
    final rouges = <String, List<SeanceRouges>>{};
    for (final t in {...a.rouges.keys, ...b.rouges.keys}) {
      rouges[t] = fusionnerSeances(
        a.rouges[t] ?? const [],
        b.rouges[t] ?? const [],
      );
    }
    final reussites = <String, Map<String, List<EssaiMotRouge>>>{};
    for (final t in {...a.reussites.keys, ...b.reussites.keys}) {
      final ta = a.reussites[t] ?? const <String, List<EssaiMotRouge>>{};
      final tb = b.reussites[t] ?? const <String, List<EssaiMotRouge>>{};
      reussites[t] = {
        for (final m in {...ta.keys, ...tb.keys})
          m: fusionnerEssais(ta[m] ?? const [], tb[m] ?? const []),
      };
    }
    final n2r = <String, Set<String>>{};
    for (final t in {...a.niveau2Reussi.keys, ...b.niveau2Reussi.keys}) {
      n2r[t] = {...?a.niveau2Reussi[t], ...?b.niveau2Reussi[t]};
    }
    return DonneesDictees(
      convertieLe: marqueurs.isEmpty ? null : marqueurs.first,
      convertieEnLe: marqueursEn.isEmpty ? null : marqueursEn.first,
      convertieEtoilesLe: marqueursEt.isEmpty ? null : marqueursEt.first,
      suivi: suivi,
      medailles: medailles,
      rouges: rouges,
      reussites: reussites,
      niveau2: {...a.niveau2, ...b.niveau2},
      niveau2Reussi: n2r,
    );
  }

  /// La leçon [de] a été renommée en [vers] : ses données la suivent.
  DonneesDictees renommer(String de, String vers) {
    if (de == vers) return this;
    final possede =
        medailles.containsKey(de) ||
        rouges.containsKey(de) ||
        reussites.containsKey(de) ||
        niveau2.contains(de) ||
        niveau2Reussi.containsKey(de) ||
        suivi.containsKey(de);
    if (!possede) return this;
    Map<String, T> deplacer<T>(Map<String, T> m, T Function(T, T) union) {
      final res = Map<String, T>.of(m);
      final v = res.remove(de);
      if (v != null) res[vers] = res[vers] == null ? v : union(v, res[vers] as T);
      return res;
    }

    return DonneesDictees(
      convertieLe: convertieLe,
      convertieEnLe: convertieEnLe,
      convertieEtoilesLe: convertieEtoilesLe,
      suivi: deplacer(suivi, (x, y) => x.fusion(y)),
      medailles: deplacer(medailles, (x, y) => x.fusion(y)),
      rouges: deplacer(rouges, (x, y) => fusionnerSeances(x, y)),
      reussites: deplacer(reussites, (x, y) {
        return {
          for (final m in {...x.keys, ...y.keys})
            m: fusionnerEssais(x[m] ?? const [], y[m] ?? const []),
        };
      }),
      niveau2: {for (final t in niveau2) t == de ? vers : t},
      niveau2Reussi: deplacer(niveau2Reussi, (x, y) => {...x, ...y}),
    );
  }
}

/// Fusionne les séances de deux appareils : même séance reconnue par son
/// identité (la retouche la plus récente gagne), tri par jour, les [max]
/// dernières gardées.
List<SeanceRouges> fusionnerSeances(
  List<SeanceRouges> a,
  List<SeanceRouges> b, {
  int max = kSeancesGardees,
}) {
  final parIdentite = <String, SeanceRouges>{};
  for (final s in [...a, ...b]) {
    final la = parIdentite[s.identite];
    if (la == null || (s.maj ?? '').compareTo(la.maj ?? '') > 0) {
      parIdentite[s.identite] = s;
    }
  }
  final liste = parIdentite.values.toList()
    ..sort((x, y) {
      final c = x.jour.compareTo(y.jour);
      return c != 0 ? c : x.identite.compareTo(y.identite);
    });
  return liste.length > max ? liste.sublist(liste.length - max) : liste;
}

/// Fusionne les essais d'un mot : pour chaque (jour, résultat) le plus grand
/// nombre vu d'un côté ou de l'autre (aucun essai compté deux fois, aucun
/// perdu), les [kEssaisGardesParMot] derniers gardés.
List<EssaiMotRouge> fusionnerEssais(
  List<EssaiMotRouge> a,
  List<EssaiMotRouge> b,
) {
  Map<String, int> compter(List<EssaiMotRouge> l) {
    final c = <String, int>{};
    for (final e in l) {
      final k = '${e.jour}|${e.reussi ? 1 : 0}';
      c[k] = (c[k] ?? 0) + 1;
    }
    return c;
  }

  final ca = compter(a);
  final cb = compter(b);
  final liste = <EssaiMotRouge>[];
  for (final k in {...ca.keys, ...cb.keys}) {
    final n = (ca[k] ?? 0) > (cb[k] ?? 0) ? ca[k]! : cb[k]!;
    final p = k.split('|');
    for (var i = 0; i < n; i++) {
      liste.add(EssaiMotRouge(p[0], p[1] == '1'));
    }
  }
  liste.sort((x, y) {
    final c = x.jour.compareTo(y.jour);
    if (c != 0) return c;
    return (x.reussi ? 1 : 0).compareTo(y.reussi ? 1 : 0);
  });
  return liste.length > kEssaisGardesParMot
      ? liste.sublist(liste.length - kEssaisGardesParMot)
      : liste;
}

// ── Conversion des anciennes étoiles ─────────────────────────────────────────

/// Résultat d'une conversion.
class ResultatConversion {
  final Map<String, List<bool>> etoiles;
  final Map<String, MedaillesDictee> medailles;

  /// Nombre de dictées converties.
  final int nb;
  const ResultatConversion(this.etoiles, this.medailles, this.nb);
}

/// Chaque dictée de [titres] qui a au moins une ancienne étoile reçoit la médaille Bronze « déjà faite » et ses étoiles repartent à zéro.
/// Les autres titres ne sont pas touchés. Le français (2.0.40) et l'anglais
/// (2.0.41) ont chacun leur marqueur. Idempotente : sur
/// des étoiles déjà remises à zéro, elle ne change rien.
ResultatConversion convertirAnciennesEtoiles({
  required Map<String, List<bool>> etoiles,
  required Map<String, MedaillesDictee> medailles,
  required Set<String> titres,
}) {
  final e = {for (final x in etoiles.entries) x.key: List<bool>.of(x.value)};
  final m = Map<String, MedaillesDictee>.of(medailles);
  var nb = 0;
  for (final t in titres) {
    final v = e[t];
    if (v == null || !v.any((x) => x)) continue;
    e[t] = [false, false, false];
    final deja = m[t] ?? const MedaillesDictee();
    m[t] = deja.a(MedailleDictee.bronze)
        ? deja
        : deja.avec([MedailleDictee.bronze], kDejaFaite);
    nb++;
  }
  return ResultatConversion(e, m, nb);
}

// ── Conversion des étoiles de français vers les 4 étoiles (2.0.47) ───────────

/// Résultat de la conversion vers les 4 étoiles.
class ResultatConversionEtoiles {
  /// Anciennes étoiles (3 emplacements) : remises à zéro pour les titres traités.
  final Map<String, List<bool>> etoiles;
  final Map<String, SuiviDictee> suivi;
  const ResultatConversionEtoiles(this.etoiles, this.suivi);
}

/// Convertit UNE fois (marqueur `convertieEtoilesLe`) les anciennes étoiles des
/// dictées de français [titres] vers le suivi à 4 étoiles. N'ajoute que, ne
/// retire jamais une médaille ni une étoile du nouveau système.
///
///  - ancienne étoile « correction faite » (dictée écrite et corrigée) ou
///    Bronze gagné pour de vrai (3 anciennes étoiles) : étoile « dictée de
///    phrases » ;
///  - ancienne étoile « chasse aux fautes » ou Bronze gagné pour de vrai :
///    chasse réussie (jour « deja ») : elle sert à l'Argent ;
///  - ancienne étoile « dictée écrite » seule (correction pas faite) : pas
///    terminée, donc pas d'étoile ;
///  - le chemin LOCAL (étapes déjà faites sur cet appareil) donne les étoiles
///    « mots », « dictée de mots » et « dictée bilan » correspondantes ;
///  - la chasse n'ouvre jamais l'étoile « bilan » (une vraie dictée bilan est
///    nécessaire) ;
///  - les médailles ne sont pas touchées (Bronze « déjà faite », Argent, Or,
///    Diamant de 2.0.42 restent gagnées).
/// Idempotente : sur des étoiles déjà remises à zéro, elle ne change rien.
ResultatConversionEtoiles convertirEtoilesVersQuatre({
  required Map<String, List<bool>> etoiles,
  required Map<String, SuiviDictee> suivi,
  required Map<String, MedaillesDictee> medailles,
  required Set<String> titres,
  Map<String, Set<EtapeChemin>> chemin = const {},
  String jourDeja = kDejaFaite,
}) {
  final e = {for (final x in etoiles.entries) x.key: List<bool>.of(x.value)};
  final s = Map<String, SuiviDictee>.of(suivi);
  for (final t in titres) {
    final l = e[t] ?? const [false, false, false];
    final ch = chemin[t] ?? const <EtapeChemin>{};
    final bronze = (medailles[t] ?? const MedaillesDictee()).obtenues[
        MedailleDictee.bronze];
    final bronzeReel = bronze != null && bronze != kDejaFaite;
    var x = s[t] ?? SuiviDictee();
    if (ch.contains(EtapeChemin.decouvrir)) x = x.avecEtoile(kEtoileMots);
    if (ch.contains(EtapeChemin.dicteeMots)) x = x.avecEtoile(kEtoileDicteeMots);
    if ((l.length > 1 && l[1]) ||
        ch.contains(EtapeChemin.dicteePhrases) ||
        bronzeReel) {
      x = x.avecEtoile(kEtoilePhrases);
    }
    if ((l.length > 2 && l[2]) || bronzeReel) x = x.avecChasse(jourDeja);
    if (ch.contains(EtapeChemin.bilan)) x = x.avecEtoile(kEtoileBilan);
    if (!x.estVide) s[t] = x;
    if (l.any((v) => v)) e[t] = [false, false, false];
  }
  return ResultatConversionEtoiles(e, s);
}
