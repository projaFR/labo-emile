import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../data/database.dart';
import '../logic/chasse_jeu_logic.dart';
import '../logic/dictee_calendrier.dart';
import '../logic/dictee_cahier_logic.dart';
import '../logic/dictee_chemin.dart';
import '../logic/dictee_medailles_logic.dart';
import '../logic/dictee_suivi.dart';
import '../logic/dictee_sync_logic.dart';
import '../logic/memoire.dart';
import '../models/lesson_model.dart';

/// Marqueur local de la conversion des anciennes étoiles de dictée (2.0.40).
/// Sa valeur est l'horodatage de la conversion ; il voyage dans `dictees`.
const String kCleConversionDictees = 'dictee_conversion_v2';

/// Même marqueur pour l'anglais (2.0.41).
const String kCleConversionAnglais = 'dictee_conversion_en_v1';

/// Marqueur de la conversion des anciennes étoiles de français vers les 4
/// étoiles (2.0.47) ; il voyage dans `dictees.convertieEtoilesLe`.
const String kCleConversionEtoiles = 'dictee_conversion_v3';

const String _pSuivi = 'dictee_suivi_';
const String _pRouges = 'dictee_rouges_';
const String _pReussites = 'dictee_reussites_';
const String _pNiveau2 = 'chasse_niveau2_';
const String _pNiveau2Ok = 'chasse_niveau2ok_';
const String _pMedailles = 'dictee_medailles_';

/// Les clés d'étoiles d'une leçon (emplacements 0, 1, 2).
const List<String> _suffixesEtoiles = ['_star_astuces', '_star_train', '_star_quiz'];

/// Lit les données de dictée du stockage local.
DonneesDictees lireDonneesDictees(SharedPreferences prefs) {
  final medailles = <String, MedaillesDictee>{};
  final rouges = <String, List<SeanceRouges>>{};
  final reussites = <String, Map<String, List<EssaiMotRouge>>>{};
  final niveau2 = <String>{};
  final niveau2Reussi = <String, Set<String>>{};
  final suivi = <String, SuiviDictee>{};
  for (final cle in prefs.getKeys()) {
    if (cle.startsWith(_pSuivi)) {
      final x = SuiviDictee.lire(prefs.getString(cle));
      if (!x.estVide) suivi[cle.substring(_pSuivi.length)] = x;
    } else if (cle.startsWith(_pRouges)) {
      final h = lireHistoriqueRouges(prefs.getString(cle));
      if (h.isNotEmpty) rouges[cle.substring(_pRouges.length)] = h;
    } else if (cle.startsWith(_pReussites)) {
      final t = lireReussitesRouges(prefs.getString(cle));
      if (t.isNotEmpty) reussites[cle.substring(_pReussites.length)] = t;
    } else if (cle.startsWith(_pNiveau2Ok)) {
      final l = prefs.getStringList(cle);
      if (l != null && l.isNotEmpty) {
        niveau2Reussi[cle.substring(_pNiveau2Ok.length)] = l.toSet();
      }
    } else if (cle.startsWith(_pNiveau2)) {
      if (prefs.getBool(cle) == true) {
        niveau2.add(cle.substring(_pNiveau2.length));
      }
    } else if (cle.startsWith(_pMedailles)) {
      final m = MedaillesDictee.lire(prefs.getString(cle));
      if (!m.estVide) medailles[cle.substring(_pMedailles.length)] = m;
    }
  }
  final marqueur = prefs.getString(kCleConversionDictees);
  final marqueurEn = prefs.getString(kCleConversionAnglais);
  final marqueurEt = prefs.getString(kCleConversionEtoiles);
  return DonneesDictees(
    suivi: suivi,
    convertieEtoilesLe: marqueurEt == null || marqueurEt.isEmpty
        ? null
        : marqueurEt,
    convertieLe: marqueur == null || marqueur.isEmpty ? null : marqueur,
    convertieEnLe: marqueurEn == null || marqueurEn.isEmpty ? null : marqueurEn,
    medailles: medailles,
    rouges: rouges,
    reussites: reussites,
    niveau2: niveau2,
    niveau2Reussi: niveau2Reussi,
  );
}

/// Écrit [d] dans le stockage local : remplace exactement les clés de dictée
/// (celles qui n'y sont plus sont retirées), en ne touchant qu'à ce qui change.
Future<void> ecrireDonneesDictees(
  SharedPreferences prefs,
  DonneesDictees d,
) async {
  final voulues = <String, Object>{
    for (final e in d.rouges.entries)
      if (e.value.isNotEmpty)
        '$_pRouges${e.key}': ecrireHistoriqueRouges(e.value),
    for (final e in d.reussites.entries)
      if (e.value.isNotEmpty)
        '$_pReussites${e.key}': ecrireReussitesRouges(e.value),
    for (final t in d.niveau2) '$_pNiveau2$t': true,
    for (final e in d.niveau2Reussi.entries)
      if (e.value.isNotEmpty)
        '$_pNiveau2Ok${e.key}': (e.value.toList()..sort()),
    for (final e in d.medailles.entries)
      if (!e.value.estVide) '$_pMedailles${e.key}': e.value.ecrire(),
    for (final e in d.suivi.entries)
      if (!e.value.estVide) '$_pSuivi${e.key}': e.value.ecrire(),
  };
  for (final cle in prefs.getKeys().toList()) {
    final concernee =
        cle.startsWith(_pRouges) ||
        cle.startsWith(_pReussites) ||
        cle.startsWith(_pNiveau2) ||
        cle.startsWith(_pNiveau2Ok) ||
        cle.startsWith(_pMedailles) ||
        cle.startsWith(_pSuivi);
    if (concernee && !voulues.containsKey(cle)) await prefs.remove(cle);
  }
  for (final e in voulues.entries) {
    final v = e.value;
    if (v is String) {
      if (prefs.getString(e.key) != v) await prefs.setString(e.key, v);
    } else if (v is bool) {
      if (prefs.getBool(e.key) != v) await prefs.setBool(e.key, v);
    } else if (v is List<String>) {
      final actuel = prefs.getStringList(e.key);
      if (actuel == null || jsonEncode(actuel) != jsonEncode(v)) {
        await prefs.setStringList(e.key, v);
      }
    }
  }
  for (final (cle, marqueur) in [
    (kCleConversionDictees, d.convertieLe),
    (kCleConversionAnglais, d.convertieEnLe),
    (kCleConversionEtoiles, d.convertieEtoilesLe),
  ]) {
    if (marqueur == null) {
      if (prefs.containsKey(cle)) await prefs.remove(cle);
    } else if (prefs.getString(cle) != marqueur) {
      await prefs.setString(cle, marqueur);
    }
  }
}

/// Une dictée de français (l'anglais a son propre marqueur de conversion).
bool estDicteeFrancais(LessonModel l) => l.estDictee && l.dictee!.langue != 'en';

bool _estListeAnglais(LessonModel l) => l.estDictee && l.dictee!.langue == 'en';

/// Les titres des dictées voulues connues sur cet appareil (leçons importées et
/// leçons de base).
Set<String> _titresDictees(
  SharedPreferences prefs,
  bool Function(LessonModel) voulue,
) {
  final res = <String>{
    for (final liste in InitialDatabase.data.values)
      for (final l in liste)
        if (voulue(l)) l.titre,
  };
  final raw = prefs.getString('custom_lessons');
  if (raw != null && raw.isNotEmpty) {
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      for (final liste in m.values) {
        if (liste is! List) continue;
        for (final j in liste) {
          final l = LessonModel.fromJson(j as Map<String, dynamic>);
          if (voulue(l)) res.add(l.titre);
        }
      }
    } catch (_) {}
  }
  return res;
}

/// Convertit UNE fois les anciennes étoiles de dictée de cet appareil (français
/// depuis 2.0.40, anglais depuis 2.0.41, un marqueur chacun) : médaille Bronze
/// « déjà faite », étoiles 0/1/2 remises à zéro. Sans effet si les marqueurs
/// sont déjà là. Rend vrai si quelque chose a changé.
Future<bool> convertirDicteesSiBesoin(
  SharedPreferences prefs, {
  Horloge? horloge,
}) async {
  final fr = (prefs.getString(kCleConversionDictees) ?? '').isEmpty;
  final en = (prefs.getString(kCleConversionAnglais) ?? '').isEmpty;
  final maintenant = (horloge?.call() ?? DateTime.now())
      .toUtc()
      .toIso8601String();
  var change = false;
  if (fr || en) {
    await _convertirV2(prefs, fr, en, maintenant);
    change = true;
  }
  // 2.0.47 : les anciennes étoiles de français deviennent les 4 étoiles.
  if ((prefs.getString(kCleConversionEtoiles) ?? '').isEmpty) {
    await _convertirEtoilesQuatre(prefs, maintenant);
    change = true;
  }
  return change;
}

/// Anciennes étoiles de français -> suivi à 4 étoiles (une seule fois par
/// appareil, marqueur `dictee_conversion_v3`) : voir [convertirEtoilesVersQuatre].
Future<void> _convertirEtoilesQuatre(
  SharedPreferences prefs,
  String maintenant,
) async {
  final titres = _titresDictees(prefs, estDicteeFrancais);
  final etoiles = <String, List<bool>>{
    for (final t in titres)
      t: [for (final s in _suffixesEtoiles) prefs.getBool('$t$s') ?? false],
  };
  final d = lireDonneesDictees(prefs);
  final r = convertirEtoilesVersQuatre(
    etoiles: etoiles,
    suivi: d.suivi,
    medailles: d.medailles,
    titres: titres,
    chemin: {
      for (final t in titres) t: lireChemin(prefs.getString(cleCheminDictee(t))),
    },
  );
  for (final t in titres) {
    if (!etoiles[t]!.any((x) => x)) continue;
    for (final s in _suffixesEtoiles) {
      if (prefs.containsKey('$t$s')) await prefs.remove('$t$s');
    }
  }
  await ecrireDonneesDictees(
    prefs,
    d.copieAvec(convertieEtoilesLe: maintenant, suivi: r.suivi),
  );
}

Future<void> _convertirV2(
  SharedPreferences prefs,
  bool fr,
  bool en,
  String maintenant,
) async {
  final titres = {
    if (fr) ..._titresDictees(prefs, estDicteeFrancais),
    if (en) ..._titresDictees(prefs, _estListeAnglais),
  };
  final etoiles = <String, List<bool>>{};
  for (final t in titres) {
    etoiles[t] = [
      for (final s in _suffixesEtoiles) prefs.getBool('$t$s') ?? false,
    ];
  }
  final d = lireDonneesDictees(prefs);
  final r = convertirAnciennesEtoiles(
    etoiles: etoiles,
    medailles: d.medailles,
    titres: titres,
  );
  for (final t in titres) {
    if (!etoiles[t]!.any((x) => x)) continue;
    for (final s in _suffixesEtoiles) {
      if (prefs.containsKey('$t$s')) await prefs.remove('$t$s');
    }
  }
  await ecrireDonneesDictees(
    prefs,
    d.copieAvec(
      convertieLe: fr ? maintenant : null,
      convertieEnLe: en ? maintenant : null,
      medailles: r.medailles,
    ),
  );
}

// ── Médailles ────────────────────────────────────────────────────────────────

/// La situation d'une dictée d'après le stockage local.
SituationDictee situationDictee(
  SharedPreferences prefs,
  String titre,
  List<bool> etoiles, {
  String? jourBilan,
}) => SituationDictee(
  etoiles: etoiles,
  historique: lireHistoriqueRouges(prefs.getString(cleMotsRouges(titre))),
  reussites: lireReussitesRouges(prefs.getString(cleReussitesRouges(titre))),
  joursNiveau2: (prefs.getStringList(cleChasseNiveau2Reussie(titre)) ?? const [])
      .toSet(),
  jourBilan: jourBilan,
);

/// Le jour de l'évaluation d'une dictée (AAAA-MM-JJ), s'il est connu.
String? jourBilanDe(DicteeModel d) {
  final j = dateDuBilan(d);
  return j == null ? null : jourLocal(j);
}

/// Les médailles gagnées jusqu'ici par la dictée.
MedaillesDictee medaillesStockees(SharedPreferences prefs, String titre) =>
    MedaillesDictee.lire(prefs.getString(cleMedaillesDictee(titre)));

/// Calcule les médailles d'une dictée (celles déjà gagnées ne sont jamais
/// perdues) et les enregistre. Le calcul est immédiat ; l'écriture sur disque
/// suit.
MedaillesDictee majMedaillesDictee(
  SharedPreferences prefs,
  String titre,
  List<bool> etoiles, {
  required String jour,
  String? jourBilan,
}) {
  final avant = medaillesStockees(prefs, titre);
  final apres = avant.avec(
    medaillesMeritees(
      situationDictee(prefs, titre, etoiles, jourBilan: jourBilan),
    ),
    jour,
  );
  if (apres != avant) {
    unawaited(prefs.setString(cleMedaillesDictee(titre), apres.ecrire()));
  }
  return apres;
}

/// Note un jour de chasse de niveau 2 réussie (dictées sans mot rouge).
Future<void> noterNiveau2Reussi(
  SharedPreferences prefs,
  String titre,
  String jour,
) async {
  final cle = cleChasseNiveau2Reussie(titre);
  final jours = {...?prefs.getStringList(cle), jour}.toList()..sort();
  await prefs.setStringList(
    cle,
    jours.length > 30 ? jours.sublist(jours.length - 30) : jours,
  );
}

// ── Dictée de français (2.0.47) : 4 étoiles, médailles en échelle ────────────

SuiviDictee suiviStocke(SharedPreferences prefs, String titre) =>
    SuiviDictee.lire(prefs.getString(cleSuiviDictee(titre)));

/// Enregistre le suivi (écriture immédiate en mémoire, disque ensuite).
void ecrireSuivi(SharedPreferences prefs, String titre, SuiviDictee s) {
  unawaited(prefs.setString(cleSuiviDictee(titre), s.ecrire()));
}

/// Recalcule les médailles d'une dictée de français d'après son suivi (celles
/// déjà gagnées ne sont jamais perdues) et les enregistre.
MedaillesDictee majMedaillesDicteeFr(
  SharedPreferences prefs,
  String titre, {
  required String jour,
}) {
  final avant = medaillesStockees(prefs, titre);
  final apres = avant.avec(
    medaillesMeriteesFr(suiviStocke(prefs, titre), acquises: avant),
    jour,
  );
  if (apres != avant) {
    unawaited(prefs.setString(cleMedaillesDictee(titre), apres.ecrire()));
  }
  return apres;
}
