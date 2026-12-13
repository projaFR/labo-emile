/// Déroulé d'une chasse aux fautes, étoile 3, niveau 2 et mots rouges retrouvés
/// (Dart pur, sans Flutter ni stockage).
///
/// Données LOCALES (SharedPreferences) : elles ne sont ni synchronisées ni
/// sauvegardées avant le lot « médailles ».
library;

import 'dart:convert';

import 'chasse_fautes_logic.dart';
import 'dictee_cahier_logic.dart' show SeanceRouges, occurrencesDans;

/// Ce qui se passe quand Émile touche un mot.
enum Touche {
  /// Le mot est bien écrit : « Ce mot est bien écrit », sans pénalité lourde.
  motJuste,

  /// C'est une faute : il doit choisir la bonne orthographe.
  faute,

  /// Faute déjà corrigée.
  dejaCorrigee,

  /// La chasse est finie, plus rien à toucher.
  fini,
}

/// Une chasse aux fautes : niveau 1 (nombre annoncé) ou niveau 2 (bouton
/// « J'ai fini », fautes oubliées montrées à la fin).
class ChasseFautes {
  final TexteAvecFautes texte;
  final int niveau;

  final Set<Faute> _corrigees = {};
  final Map<Faute, int> _mauvaisParFaute = {};
  final Set<(int, int)> _motsJustes = {};
  int mauvaisChoix = 0;
  bool abandonnee = false;
  bool _finie = false;

  ChasseFautes(this.texte, {this.niveau = 1});

  int get nbFautes => texte.fautes.length;
  int get nbTrouvees => _corrigees.length;

  /// Mots justes touchés par erreur (chaque mot compte une fois).
  int get motsJustesTouches => _motsJustes.length;

  bool estCorrigee(Faute f) => _corrigees.contains(f);

  bool get toutesTrouvees => _corrigees.length == texte.fautes.length;

  /// Les fautes pas encore corrigées (montrées à « J'abandonne » ou à la fin
  /// du niveau 2).
  List<Faute> get restantes => [
    for (final f in texte.fautes)
      if (!_corrigees.contains(f)) f,
  ];

  /// Terminée : toutes corrigées, ou « J'abandonne », ou « J'ai fini ».
  bool get terminee => _finie || toutesTrouvees;

  Touche toucher(int phrase, int mot) {
    if (terminee) return Touche.fini;
    final f = texte.fauteA(phrase, mot);
    if (f == null) {
      _motsJustes.add((phrase, mot));
      return Touche.motJuste;
    }
    return _corrigees.contains(f) ? Touche.dejaCorrigee : Touche.faute;
  }

  /// Émile choisit une orthographe pour la faute [f]. Vrai si c'est la bonne.
  bool choisir(Faute f, String choix) {
    if (terminee || _corrigees.contains(f)) return false;
    if (choix == f.correct) {
      _corrigees.add(f);
      return true;
    }
    mauvaisChoix++;
    _mauvaisParFaute[f] = (_mauvaisParFaute[f] ?? 0) + 1;
    return false;
  }

  /// « J'abandonne / montre-moi » : les fautes restantes sont montrées.
  void abandonner() {
    if (terminee) return;
    abandonnee = true;
    _finie = true;
  }

  /// « J'ai fini » (niveau 2).
  void jaiFini() {
    if (terminee) return;
    _finie = true;
  }

  /// Chasse réussie : toutes les fautes trouvées et corrigées, sans abandon,
  /// au plus [kMauvaisChoixMax] mauvais choix d'orthographe (et, au niveau 2,
  /// au plus [kMotsJustesMaxNiveau2] mots justes touchés). Toucher des mots
  /// justes au niveau 1 est toléré. S'il n'y a aucune faute, rien à réussir.
  bool get reussie =>
      nbFautes > 0 &&
      toutesTrouvees &&
      !abandonnee &&
      mauvaisChoix <= kMauvaisChoixMax &&
      (niveau == 1 || motsJustesTouches <= kMotsJustesMaxNiveau2);

  /// Pour chaque faute, vrai si elle a été corrigée du premier coup (sans
  /// mauvais choix) : sert à noter les mots rouges retrouvés.
  List<(Faute, bool)> get resultatsParFaute => [
    for (final f in texte.fautes)
      (f, _corrigees.contains(f) && (_mauvaisParFaute[f] ?? 0) == 0),
  ];
}

/// Les mots et groupes rouges touchés par une faute de la chasse, avec leur
/// résultat : réussi si toutes leurs fautes sont corrigées du premier coup.
List<(String, bool)> resultatsRouges(ChasseFautes c, List<String> rouges) {
  final res = <(String, bool)>[];
  for (final r in rouges) {
    final places = occurrencesDans(c.texte.phrases, r);
    final ok = [
      for (final (f, ok) in c.resultatsParFaute)
        // « a bus » (English test) : la faute porte sur l'entrée entière.
        if (f.correct.toLowerCase() == r.toLowerCase() ||
            places.any((o) => o.$1 == f.phrase && o.$2.contains(f.mot)))
          ok,
    ];
    if (ok.isNotEmpty) res.add((r, ok.every((x) => x)));
  }
  return res;
}

// ── Niveau 2 débloqué ───────────────────────────────────────────────────────

/// Clé locale : le niveau 2 est débloqué après une réussite au niveau 1.
String cleChasseNiveau2(String titre) => 'chasse_niveau2_$titre';

/// Cette chasse débloque-t-elle le niveau 2 ? Oui si c'est une chasse de
/// niveau 1 réussie (étape 5 de la dictée ou module seul).
bool debloqueNiveau2(ChasseFautes c) => c.niveau == 1 && c.reussie;

// ── Mots rouges retrouvés ───────────────────────────────────────────────────

/// Clé locale des essais sur les mots rouges d'une dictée.
String cleReussitesRouges(String titre) => 'dictee_reussites_$titre';

/// Une petite chasse sur un mot rouge : le jour et le résultat.
class EssaiMotRouge {
  /// Jour (AAAA-MM-JJ).
  final String jour;

  /// Mot retrouvé et corrigé du premier coup.
  final bool reussi;
  const EssaiMotRouge(this.jour, this.reussi);
}

/// Au plus ce nombre d'essais gardés par mot.
const int kEssaisGardesParMot = 20;

/// Nombre de réussites à obtenir pour qu'un mot rouge ne revienne plus dans la
/// Révision du jour (Diamant du lot suivant : chaque mot réussi 3 fois).
const int kReussitesVoulues = 3;

/// Nombre de jours pendant lesquels un mot rouge peut revenir.
const int kJoursMotsRouges = 30;

/// Au plus ce nombre de petites chasses de mots rouges par jour.
const int kMotsRougesParJour = 3;

/// Lecture tolérante : un texte abîmé donne une table vide.
Map<String, List<EssaiMotRouge>> lireReussitesRouges(String? json) {
  if (json == null || json.isEmpty) return {};
  try {
    final v = jsonDecode(json);
    final mots = v is Map ? v['mots'] : null;
    if (mots is! Map) return {};
    final res = <String, List<EssaiMotRouge>>{};
    for (final e in mots.entries) {
      if (e.key is! String || e.value is! List) continue;
      res[e.key as String] = [
        for (final x in e.value as List)
          if (x is Map && x['jour'] is String)
            EssaiMotRouge(x['jour'] as String, x['ok'] == true),
      ];
    }
    return res;
  } catch (_) {
    return {};
  }
}

String ecrireReussitesRouges(Map<String, List<EssaiMotRouge>> table) =>
    jsonEncode({
      'v': 1,
      'mots': {
        for (final e in table.entries)
          e.key: [
            for (final x in e.value) {'jour': x.jour, 'ok': x.reussi},
          ],
      },
    });

/// Ajoute un essai sur [mot] (clé en minuscules).
String ajouterEssaiMotRouge(
  String? json,
  String mot,
  String jour, {
  required bool reussi,
}) {
  final table = lireReussitesRouges(json);
  final cle = mot.toLowerCase();
  final liste = [...?table[cle], EssaiMotRouge(jour, reussi)];
  table[cle] = liste.length > kEssaisGardesParMot
      ? liste.sublist(liste.length - kEssaisGardesParMot)
      : liste;
  return ecrireReussitesRouges(table);
}

int nbReussites(List<EssaiMotRouge>? essais) =>
    essais == null ? 0 : essais.where((e) => e.reussi).length;

/// Nombre de jours différents où le mot a été réussi (médaille d'argent).
int nbJoursReussis(List<EssaiMotRouge>? essais) => essais == null
    ? 0
    : {
        for (final e in essais)
          if (e.reussi) e.jour,
      }.length;

/// Un mot rouge à retrouver dans la Révision du jour.
class MotRougeDu {
  final String titre;
  final String mot;
  const MotRougeDu(this.titre, this.mot);
}

/// Les mots rouges qui doivent revenir aujourd'hui : rouges d'une des séances
/// des [kJoursMotsRouges] derniers jours, pas encore réussis
/// [kReussitesVoulues] fois, et pas déjà essayés aujourd'hui. Les moins
/// réussis d'abord, puis les plus récents ; au plus [max].
///
/// [historiques] : titre de la dictée -> séances (jour, mots rouges) ;
/// [reussites] : titre -> table des essais ; [aujourdhui] et [seuil] sont des
/// jours AAAA-MM-JJ (le seuil est le plus ancien jour gardé).
List<MotRougeDu> motsRougesDus({
  required Map<String, List<SeanceRouges>> historiques,
  required Map<String, Map<String, List<EssaiMotRouge>>> reussites,
  required String aujourdhui,
  required String seuil,
  int max = kMotsRougesParJour,
}) {
  final candidats = <(MotRougeDu, int, String)>[];
  for (final e in historiques.entries) {
    final table = reussites[e.key] ?? const {};
    final vus = <String>{};
    for (final s in e.value.reversed) {
      if (s.jour.compareTo(seuil) < 0) continue;
      for (final m in s.rouges) {
        final cle = m.toLowerCase();
        if (!vus.add(cle)) continue;
        final essais = table[cle];
        if (nbReussites(essais) >= kReussitesVoulues) continue;
        if (essais != null && essais.any((x) => x.jour == aujourdhui)) continue;
        candidats.add((MotRougeDu(e.key, m), nbReussites(essais), s.jour));
      }
    }
  }
  candidats.sort((a, b) {
    final c = a.$2.compareTo(b.$2);
    return c != 0 ? c : b.$3.compareTo(a.$3);
  });
  return [for (final c in candidats.take(max)) c.$1];
}
