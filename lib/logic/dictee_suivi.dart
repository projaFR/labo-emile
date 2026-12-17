/// Suivi d'une dictée de FRANÇAIS depuis 2.0.47 (Dart pur) : les 4 étoiles, la
/// chasse aux fautes réussie, les dictées bilan sans faute et les « mots de
/// retour » du diamant.
///
/// Tout est AJOUTÉ à `dictees.suivi` (champ facultatif de la progression
/// synchronisée) et ne retire jamais rien : la fusion est une union (étoiles :
/// « ou », jours : union, résultats des mots de retour : union). Les applis
/// 2.0.42 et avant ignorent ce champ (et le perdent si elles réécrivent le
/// document : l'appareil 2.0.47 le renvoie depuis son stockage local).
///
/// MOTS DE RETOUR : une dictée plus tard (la suivante dans l'ordre des dictées),
/// 4 ou 5 mots de l'ancienne dictée (ses mots rouges d'abord) sont glissés, sans
/// annonce, dans la dictée de mots ; deux dictées plus tard, 3 mots. Le choix
/// est déterministe et mémorisé (même résultat à chaque ouverture).
library;

import 'dart:convert';

import '../models/lesson_model.dart';

/// Les 4 étoiles : mots découverts, dictée de mots, dictée de phrases, dictée
/// bilan. (La chasse aux fautes est facultative : pas d'étoile propre.)
const int kNbEtoilesFr = 4;
const int kEtoileMots = 0;
const int kEtoileDicteeMots = 1;
const int kEtoilePhrases = 2;
const int kEtoileBilan = 3;

/// Nombre de mots rappelés : une dictée plus tard / deux dictées plus tard.
const int kMotsRetour1 = 5;
const int kMotsRetour2 = 3;

/// Mots de retour d'un seul rappel (rang 1 ou 2) d'une dictée source.
class RetourMots {
  /// Titre de la dictée dans laquelle ils sont glissés.
  final String hote;

  /// Les mots rappelés (texte de la feuille de la source, avec déterminant).
  final List<String> mots;

  /// Mots écrits justes du premier coup (minuscules), au moins une fois.
  final Set<String> ok;

  /// Le rappel a déjà été passé une fois : seuls les résultats de CE premier
  /// passage comptent (« juste du premier coup »), pas ceux d'un rejeu.
  final bool vu;

  const RetourMots({
    required this.hote,
    required this.mots,
    this.ok = const {},
    this.vu = false,
  });

  static String cle(String mot) => mot.trim().toLowerCase();

  /// Tous les mots rappelés ont été réussis.
  bool get complet =>
      mots.isNotEmpty && mots.every((m) => ok.contains(cle(m)));

  RetourMots avecOk(Iterable<String> nouveaux) => RetourMots(
    hote: hote,
    mots: mots,
    ok: {...ok, for (final m in nouveaux) cle(m)},
    vu: vu,
  );

  /// Enregistre le résultat du PREMIER passage (les mots écrits justes du
  /// premier coup) ; un rejeu ne change rien.
  RetourMots avecPremierPassage(Iterable<String> justes) => vu
      ? this
      : RetourMots(
          hote: hote,
          mots: mots,
          ok: {...ok, for (final m in justes) cle(m)},
          vu: true,
        );

  /// Clé de départage stable de deux choix différents (même rang).
  String get _departage => '$hote|${mots.join('|')}';

  /// Union de deux appareils : mêmes mots -> résultats réunis ; choix
  /// différents (rare) -> celui qui a le plus de réussites, puis le plus petit
  /// dans l'ordre alphabétique ; les réussites de l'autre qui concernent les
  /// mots gardés sont conservées.
  RetourMots fusion(RetourMots autre) {
    final memes = hote == autre.hote && _departage == autre._departage;
    RetourMots gardee = this;
    RetourMots perdue = autre;
    if (!memes) {
      final c = autre.ok.length.compareTo(ok.length);
      if (c > 0 || (c == 0 && autre._departage.compareTo(_departage) < 0)) {
        gardee = autre;
        perdue = this;
      }
    }
    final voulus = {for (final m in gardee.mots) cle(m)};
    return RetourMots(
      hote: gardee.hote,
      mots: gardee.mots,
      ok: {
        ...gardee.ok,
        for (final m in perdue.ok)
          if (voulus.contains(m)) m,
      },
      vu: gardee.vu || (memes && perdue.vu),
    );
  }

  Map<String, dynamic> toJson() => {
    'hote': hote,
    'mots': mots,
    if (ok.isNotEmpty) 'ok': (ok.toList()..sort()),
    if (vu) 'vu': 1,
  };

  static RetourMots? depuisJson(Object? v) {
    if (v is! Map || v['hote'] is! String || v['mots'] is! List) return null;
    final mots = [
      for (final m in v['mots'] as List)
        if (m is String && m.trim().isNotEmpty) m,
    ];
    if (mots.isEmpty) return null;
    return RetourMots(
      hote: v['hote'] as String,
      mots: mots,
      ok: {
        if (v['ok'] is List)
          for (final m in v['ok'] as List)
            if (m is String && m.isNotEmpty) m,
      },
      vu: v['vu'] == 1 || v['vu'] == true || (v['ok'] is List && (v['ok'] as List).isNotEmpty),
    );
  }
}

/// Le suivi d'une dictée de français.
class SuiviDictee {
  /// [mots, dictée de mots, dictée de phrases, dictée bilan].
  final List<bool> etoiles;

  /// Jours (AAAA-MM-JJ, ou « deja » venu de la conversion) où une chasse aux
  /// fautes a été réussie.
  final Set<String> chasse;

  /// Jours où une dictée bilan a été écrite et corrigée SANS FAUTE.
  final Set<String> bilanSansFaute;

  /// Mots de retour : rang 1 (dictée suivante) et rang 2 (celle d'après).
  final Map<int, RetourMots> retour;

  SuiviDictee({
    List<bool>? etoiles,
    this.chasse = const {},
    this.bilanSansFaute = const {},
    this.retour = const {},
  }) : etoiles = [
         for (var i = 0; i < kNbEtoilesFr; i++)
           etoiles != null && i < etoiles.length && etoiles[i],
       ];

  bool get estVide =>
      !etoiles.any((e) => e) &&
      chasse.isEmpty &&
      bilanSansFaute.isEmpty &&
      retour.isEmpty;

  bool get chasseReussie => chasse.isNotEmpty;

  /// Un rappel (une dictée plus tard, ou deux) a eu tous ses mots justes du
  /// premier coup : le second rappel est une deuxième chance.
  bool get retourComplet =>
      (retour[1]?.complet ?? false) || (retour[2]?.complet ?? false);

  SuiviDictee copie({
    List<bool>? etoiles,
    Set<String>? chasse,
    Set<String>? bilanSansFaute,
    Map<int, RetourMots>? retour,
  }) => SuiviDictee(
    etoiles: etoiles ?? this.etoiles,
    chasse: chasse ?? this.chasse,
    bilanSansFaute: bilanSansFaute ?? this.bilanSansFaute,
    retour: retour ?? this.retour,
  );

  SuiviDictee avecEtoile(int i) {
    if (i < 0 || i >= kNbEtoilesFr || etoiles[i]) return this;
    final e = List<bool>.of(etoiles)..[i] = true;
    return copie(etoiles: e);
  }

  SuiviDictee avecChasse(String jour) =>
      chasse.contains(jour) ? this : copie(chasse: {...chasse, jour});

  SuiviDictee avecBilanSansFaute(String jour) => bilanSansFaute.contains(jour)
      ? this
      : copie(bilanSansFaute: {...bilanSansFaute, jour});

  SuiviDictee avecRetour(int rang, RetourMots r) =>
      copie(retour: {...retour, rang: r});

  /// Union sans perte, commutative et idempotente.
  SuiviDictee fusion(SuiviDictee o) {
    final r = <int, RetourMots>{};
    for (final k in {...retour.keys, ...o.retour.keys}) {
      final a = retour[k];
      final b = o.retour[k];
      r[k] = a == null ? b! : (b == null ? a : a.fusion(b));
    }
    return SuiviDictee(
      etoiles: [for (var i = 0; i < kNbEtoilesFr; i++) etoiles[i] || o.etoiles[i]],
      chasse: {...chasse, ...o.chasse},
      bilanSansFaute: {...bilanSansFaute, ...o.bilanSansFaute},
      retour: r,
    );
  }

  Map<String, dynamic> toJson() => {
    'e': [for (final e in etoiles) e ? 1 : 0],
    if (chasse.isNotEmpty) 'chasse': (chasse.toList()..sort()),
    if (bilanSansFaute.isNotEmpty)
      'zero': (bilanSansFaute.toList()..sort()),
    if (retour.isNotEmpty)
      'retour': {
        for (final k in (retour.keys.toList()..sort()))
          '$k': retour[k]!.toJson(),
      },
  };

  static SuiviDictee depuisJson(Object? v) {
    if (v is! Map) return SuiviDictee();
    Set<String> jours(Object? l) => {
      if (l is List)
        for (final j in l)
          if (j is String && j.isNotEmpty) j,
    };
    final r = <int, RetourMots>{};
    if (v['retour'] is Map) {
      for (final e in (v['retour'] as Map).entries) {
        final k = int.tryParse('${e.key}');
        final m = RetourMots.depuisJson(e.value);
        if ((k == 1 || k == 2) && m != null) r[k!] = m;
      }
    }
    final e = v['e'];
    return SuiviDictee(
      etoiles: [
        if (e is List)
          for (final x in e) x == 1 || x == true,
      ],
      chasse: jours(v['chasse']),
      bilanSansFaute: jours(v['zero']),
      retour: r,
    );
  }

  /// Texte du stockage local.
  String ecrire() => jsonEncode({'v': 1, 's': toJson()});

  static SuiviDictee lire(String? texte) {
    if (texte == null || texte.isEmpty) return SuiviDictee();
    try {
      final v = jsonDecode(texte);
      return v is Map ? depuisJson(v['s']) : SuiviDictee();
    } catch (_) {
      return SuiviDictee();
    }
  }

  @override
  bool operator ==(Object other) =>
      other is SuiviDictee && jsonEncode(toJson()) == jsonEncode(other.toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}

/// Clé locale du suivi d'une dictée.
String cleSuiviDictee(String titre) => 'dictee_suivi_$titre';

// ── Mots de retour ───────────────────────────────────────────────────────────

/// Graine stable (identique sur tous les appareils).
int _graine(String texte) {
  var h = 17;
  for (final c in texte.codeUnits) {
    h = (h * 33 + c) & 0x7fffffff;
  }
  return h;
}

/// Les dictées de français dans l'ordre : par date d'ajout (la plus ancienne
/// d'abord), puis par titre. La « dictée précédente » est la voisine d'avant.
List<String> ordreDictees(Iterable<(String titre, String ajoutee)> dictees) {
  final l = dictees.toList()
    ..sort((a, b) {
      final c = a.$2.compareTo(b.$2);
      return c != 0 ? c : a.$1.compareTo(b.$1);
    });
  return [for (final e in l) e.$1];
}

/// Vrai si le mot de la feuille [mot] est « rouge » : une des entrées rouges
/// (mot ou groupe) est ce mot, ou contient son dernier mot (le nom, le verbe…).
bool motEstRouge(String mot, Set<String> rouges) {
  final m = mot.trim().toLowerCase();
  if (m.isEmpty) return false;
  if (rouges.contains(m)) return true;
  final dernier = m.split(RegExp(r"[\s']+")).last;
  if (dernier.length < 3) return false;
  for (final r in rouges) {
    if (r.split(RegExp(r"[\s']+")).contains(dernier)) return true;
  }
  return false;
}

/// Choisit [combien] mots de [mots] (la feuille de la source) à rappeler : ses
/// mots rouges d'abord, puis les autres ; ordre fixé par une graine stable
/// (titre de la source), jamais au hasard. [exclus] (déjà rappelés) passent en
/// dernier choix.
List<String> choisirMotsRetour({
  required String titreSource,
  required List<String> mots,
  required Set<String> rouges,
  required int combien,
  Set<String> exclus = const {},
}) {
  final vus = <String>{};
  final uniques = [
    for (final m in mots)
      if (m.trim().isNotEmpty && vus.add(RetourMots.cle(m))) m.trim(),
  ];
  int cle(String m) => _graine('$titreSource|${RetourMots.cle(m)}');
  int ordre(String a, String b) {
    final c = cle(a).compareTo(cle(b));
    return c != 0 ? c : a.compareTo(b);
  }

  final neufs = [
    for (final m in uniques)
      if (!exclus.contains(RetourMots.cle(m))) m,
  ];
  final reprises = [
    for (final m in uniques)
      if (exclus.contains(RetourMots.cle(m))) m,
  ];
  final rougesNeufs = [
    for (final m in neufs)
      if (motEstRouge(m, rouges)) m,
  ]..sort(ordre);
  final autres = [
    for (final m in neufs)
      if (!motEstRouge(m, rouges)) m,
  ]..sort(ordre);
  reprises.sort(ordre);
  return [...rougesNeufs, ...autres, ...reprises].take(combien).toList();
}

/// Un rappel à glisser dans la dictée de mots de l'hôte.
class RappelPrevu {
  /// Dictée dont viennent les mots, et rang du rappel (1 ou 2).
  final String source;
  final int rang;
  final RetourMots retour;

  /// Vrai si ce choix n'était pas encore mémorisé.
  final bool nouveau;
  const RappelPrevu(this.source, this.rang, this.retour, {this.nouveau = false});
}

/// Calcule les mots de retour à glisser dans la dictée de mots de [hote].
///
/// [ordre] : titres des dictées de français dans l'ordre (voir
/// [ordreDictees]). Rang 1 : la dictée juste avant [hote], 4 ou 5 mots ; rang 2 :
/// celle d'avant, 3 mots. Rien pour la première dictée ; une dictée supprimée
/// n'est plus dans [ordre] (la voisine existante prend sa place). Un rappel
/// déjà donné à une AUTRE dictée n'est pas redonné.
List<RappelPrevu> planRetour({
  required String hote,
  required List<String> ordre,
  required SuiviDictee Function(String titre) suiviDe,
  required List<String> Function(String titre) motsDe,
  required Set<String> Function(String titre) rougesDe,
}) {
  final i = ordre.indexOf(hote);
  if (i <= 0) return const [];
  final res = <RappelPrevu>[];
  for (final rang in [1, 2]) {
    final j = i - rang;
    if (j < 0) break;
    final source = ordre[j];
    final suivi = suiviDe(source);
    final deja = suivi.retour[rang];
    if (deja != null) {
      if (deja.hote == hote) res.add(RappelPrevu(source, rang, deja));
      continue;
    }
    final mots = motsDe(source);
    if (mots.isEmpty) continue;
    final exclus = {
      for (final m in suivi.retour[1]?.mots ?? const <String>[])
        RetourMots.cle(m),
    };
    final nb = rang == 1
        ? (mots.length >= kMotsRetour1 ? kMotsRetour1 : mots.length)
        : (mots.length >= kMotsRetour2 ? kMotsRetour2 : mots.length);
    final choisis = choisirMotsRetour(
      titreSource: source,
      mots: mots,
      rouges: rougesDe(source),
      combien: nb,
      exclus: rang == 2 ? exclus : const {},
    );
    if (choisis.isEmpty) continue;
    res.add(
      RappelPrevu(
        source,
        rang,
        RetourMots(hote: hote, mots: choisis),
        nouveau: true,
      ),
    );
  }
  return res;
}

/// Les mots de la feuille de [d] à rappeler (objets complets de la source).
List<MotDictee> motsDeRappel(
  List<RappelPrevu> plan,
  DicteeModel? Function(String titre) source,
  DicteeModel hote,
) {
  final vus = {for (final m in hote.mots) RetourMots.cle(m.mot)};
  final res = <MotDictee>[];
  for (final p in plan) {
    final d = source(p.source);
    if (d == null) continue;
    for (final mot in p.retour.mots) {
      final cle = RetourMots.cle(mot);
      if (!vus.add(cle)) continue;
      for (final m in d.mots) {
        if (RetourMots.cle(m.mot) == cle) {
          res.add(m);
          break;
        }
      }
    }
  }
  return res;
}

/// Forme comparable d'un mot (minuscules, sans espaces ni ponctuation) : « l'
/// oiseau » et « l'oiseau » se confondent.
String cleCompacte(String mot) =>
    mot.toLowerCase().replaceAll(RegExp(r"[\s'’\-.,;:!?«» ]"), '');

/// Parmi les [mots] dictés, ceux écrits JUSTES du premier coup : aucun mot
/// rouge ([rouges], marqués à la correction) ne leur correspond.
List<String> motsRetourJustes(Iterable<String> mots, Iterable<String> rouges) {
  final r = {for (final m in rouges) cleCompacte(m)};
  return [
    for (final m in mots)
      if (!r.contains(cleCompacte(m))) m,
  ];
}

/// Enregistre le PREMIER passage des rappels [plan] dans les suivis des dictées
/// sources, d'après les mots rouges [rouges] de la dictée de mots finie.
/// [dictes] : les mots réellement dictés dans la séance (les autres ne sont
/// pas comptés comme justes). Rend les suivis changés (titre -> suivi).
Map<String, SuiviDictee> enregistrerRetour({
  required List<RappelPrevu> plan,
  required SuiviDictee Function(String titre) suiviDe,
  required Iterable<String> dictes,
  required Iterable<String> rouges,
}) {
  final vus = {for (final m in dictes) cleCompacte(m)};
  final res = <String, SuiviDictee>{};
  for (final p in plan) {
    final s = res[p.source] ?? suiviDe(p.source);
    final cur = s.retour[p.rang] ?? p.retour;
    final dictesIci = [
      for (final m in cur.mots)
        if (vus.contains(cleCompacte(m))) m,
    ];
    final apres = cur.avecPremierPassage(motsRetourJustes(dictesIci, rouges));
    if (cur.vu && s.retour[p.rang] != null) continue;
    res[p.source] = s.avecRetour(p.rang, apres);
  }
  return res;
}
