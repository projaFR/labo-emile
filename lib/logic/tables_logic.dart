/// Logique pure des tables de multiplication (Dart pur, sans Flutter ni
/// stockage). Réutilise la mémoire par question existante (`Memoire`).
library;

import 'dart:convert';
import 'dart:math';

import 'memoire.dart';
import 'trophees_logic.dart';

/// Clé SharedPreferences de la configuration des tables (table du moment +
/// tables apprises).
const String kCleConfigTables = 'tables_config_v1';

/// Tables travaillées au primaire (2 à 10).
const List<int> kTablesDisponibles = [2, 3, 4, 5, 6, 7, 8, 9, 10];

/// Taille standard d'une séance de tables.
const int kTailleSeanceTables = 10;

/// Clé de mémoire canonique et commutative : `3 × 4` et `4 × 3` partagent la
/// même clé.
String cleFaitTable(int a, int b) {
  final lo = min(a, b);
  final hi = max(a, b);
  return empreinte('table\u0001$lo\u0001$hi');
}

/// Les 10 clés de la table de [table] (de `table × 1` à `table × 10`).
List<String> clesPourTable(int table) => [
  for (var i = 1; i <= 10; i++) cleFaitTable(table, i),
];

/// Maîtrise (0 à 1) d'une table donnée.
double maitriseTable(Memoire memoire, int table) =>
    memoire.partClesEnBoiteAuMoins(clesPourTable(table), kBoiteMaitrisee);

/// Maîtrise globale (0 à 1) sur l'ensemble des [tables] données.
double maitriseGlobaleTables(Memoire memoire, Iterable<int> tables) {
  final cles = <String>{
    for (final t in tables)
      if (kTablesDisponibles.contains(t)) ...clesPourTable(t),
  };
  return memoire.partClesEnBoiteAuMoins(cles, kBoiteMaitrisee);
}

/// Palier de médaille d'une table de multiplication (2 à 10) :
/// - Verrouillé : moins de 8 calculs sur 10 réussis au moins une fois
/// - Bronze : >= 80 % réussis dès la 1re séance (boîte >= 2 ou reps > ratees)
/// - Argent : >= 50 % revus un autre jour (boîte >= 2)
/// - Or : >= 50 % maîtrisés (boîte >= 3)
/// - Diamant : >= 85 % maîtrisés (boîte >= 3)
NiveauBadge niveauBadgeTable(Memoire memoire, int table) {
  final cles = clesPourTable(table);
  var reussies = 0;
  for (final c in cles) {
    final e = memoire.etat(c);
    if (e != null && (e.boite >= 2 || e.reps > e.ratees)) {
      reussies++;
    }
  }
  final partReussies = reussies / cles.length;
  if (partReussies < 0.80) return NiveauBadge.verrouille;
  final partRevues = memoire.partClesEnBoiteAuMoins(cles, 2);
  final partMaitrise = memoire.partClesEnBoiteAuMoins(cles, kBoiteMaitrisee);
  if (partMaitrise >= 0.85) return NiveauBadge.diamant;
  if (partMaitrise >= 0.50) return NiveauBadge.or;
  if (partRevues >= 0.50) return NiveauBadge.argent;
  return NiveauBadge.bronze;
}

/// Libellé lisible d'un palier de médaille pour une table.
String libellePalierTable(NiveauBadge niveau) => switch (niveau) {
  NiveauBadge.verrouille => 'À découvrir',
  NiveauBadge.bronze => 'Bronze',
  NiveauBadge.argent => 'Argent',
  NiveauBadge.or => 'Or',
  NiveauBadge.diamant => 'Diamant',
};

/// Résumé court des tables affiché dans « Mes leçons ».
String libelleResumeTables(Memoire memoire, ConfigTables config) {
  if (config.tableDuMoment > 0) {
    final palier = libellePalierTable(
      niveauBadgeTable(memoire, config.tableDuMoment),
    );
    return 'Table de ${config.tableDuMoment} · $palier';
  }
  var debloques = 0;
  for (final t in kTablesDisponibles) {
    if (niveauBadgeTable(memoire, t) != NiveauBadge.verrouille) {
      debloques++;
    }
  }
  if (debloques > 0) {
    return '$debloques/${kTablesDisponibles.length} médailles (Bronze → Diamant)';
  }
  return 'Tables de 2 à 10 · Bronze → Diamant';
}

/// Réglage parent des tables : table de la semaine et tables déjà apprises.
class ConfigTables {
  /// 0 = aucune table du moment, sinon 2..10.
  final int tableDuMoment;

  /// Liste triée, sans doublon, des tables travaillées (2..10).
  final List<int> tablesApprises;

  /// Horodatage ISO-8601 UTC pour la synchronisation.
  final String modifieLe;

  const ConfigTables({
    this.tableDuMoment = 0,
    this.tablesApprises = const [],
    this.modifieLe = '',
  });

  bool get estConfigure => tableDuMoment > 0 || tablesApprises.isNotEmpty;

  /// Vrai si cette configuration doit être écrite localement et synchronisée
  /// (configurée, ou explicitement effacée avec un horodatage).
  bool get aSynchroniser => estConfigure || modifieLe.isNotEmpty;

  ConfigTables copyWith({
    int? tableDuMoment,
    List<int>? tablesApprises,
    String? modifieLe,
  }) => ConfigTables(
    tableDuMoment: tableDuMoment ?? this.tableDuMoment,
    tablesApprises: tablesApprises ?? this.tablesApprises,
    modifieLe: modifieLe ?? this.modifieLe,
  );

  Map<String, dynamic> toJson() => {
    'tableDuMoment': tableDuMoment,
    'tablesApprises': tablesApprises,
    'modifieLe': modifieLe,
  };

  String toJsonString() => jsonEncode(toJson());

  static int _normaliserTable(Object? v) =>
      v is int && kTablesDisponibles.contains(v) ? v : 0;

  static List<int> _normaliserListe(Object? v) {
    if (v is! List) return const [];
    final set = <int>{
      for (final x in v)
        if (x is int && kTablesDisponibles.contains(x)) x,
    };
    final res = set.toList()..sort();
    return res;
  }

  /// Lecture tolérante : renvoie `null` si l'objet est invalide.
  static ConfigTables? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final rawMoment = json['tableDuMoment'];
    final rawApprises = json['tablesApprises'];
    if (rawMoment != null && rawMoment is! int) return null;
    if (rawApprises != null && rawApprises is! List) return null;
    final moment = _normaliserTable(rawMoment);
    final apprises = _normaliserListe(rawApprises);
    final rawModif = json['modifieLe'];
    final modifieLe = rawModif is String ? rawModif.trim() : '';
    return ConfigTables(
      tableDuMoment: moment,
      tablesApprises: apprises,
      modifieLe: modifieLe,
    );
  }

  /// Lit la configuration stockée ; renvoie une configuration vide si absente
  /// ou illisible.
  static ConfigTables lire(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const ConfigTables();
    try {
      return tryFromJson(jsonDecode(raw)) ?? const ConfigTables();
    } catch (_) {
      return const ConfigTables();
    }
  }
}

/// Fusionne la configuration des tables entre deux appareils.
ConfigTables? fusionnerConfigTables(
  ConfigTables? locale,
  ConfigTables? distante,
) {
  if (locale == null && distante == null) return null;
  if (locale == null) return distante;
  if (distante == null) return locale;

  final cmp = locale.modifieLe.compareTo(distante.modifieLe);
  if (cmp > 0) return locale;
  if (cmp < 0) return distante;

  final apprises = {...locale.tablesApprises, ...distante.tablesApprises}
      .toList()
    ..sort();
  return ConfigTables(
    tableDuMoment: locale.tableDuMoment > 0
        ? locale.tableDuMoment
        : distante.tableDuMoment,
    tablesApprises: apprises,
    modifieLe: locale.modifieLe,
  );
}

/// Question de multiplication générée pour une séance.
class QuestionTable {
  final int a;
  final int b;
  final int reponse;
  final String cle;

  /// Vrai si le calcul provient des tables de révision d'avant.
  final bool revision;

  const QuestionTable({
    required this.a,
    required this.b,
    required this.reponse,
    required this.cle,
    this.revision = false,
  });
}

/// Indice pédagogique adapté à un élève de CE2 après une première erreur.
String indiceTable(int a, int b) {
  if (a == 1 || b == 1) {
    final grand = max(a, b);
    return 'Multiplier par 1 ne change pas le nombre : $grand × 1 = $grand.';
  }
  if (a == 2 || b == 2) {
    final autre = a == 2 ? b : a;
    return 'La table de 2, c\'est le double : $autre + $autre.';
  }
  if (a == 4 || b == 4) {
    final autre = a == 4 ? b : a;
    return 'La table de 4, c\'est le double du double : '
        'double de $autre = ${autre * 2}, puis encore le double.';
  }
  if (a == 5 || b == 5) {
    return 'Dans la table de 5, le résultat finit toujours par 0 ou par 5 : '
        'compte de 5 en 5.';
  }
  if (a == 9 || b == 9) {
    final autre = a == 9 ? b : a;
    return 'Astuce du 9 : calcule 10 × $autre = ${10 * autre}, '
        'puis enlève $autre.';
  }
  if (a == 10 || b == 10) {
    final autre = a == 10 ? b : a;
    return 'Astuce du 10 : écris $autre et ajoute un 0 à la fin.';
  }
  return 'Appuie-toi sur un calcul juste avant : '
      '$a × ${b - 1} = ${a * (b - 1)}, puis ajoute $a.';
}

int _prioriteFait(Memoire m, String cle) {
  final e = m.etat(cle);
  if (e == null) return 1; // jamais vu
  if (m.estDue(cle)) return 0; // à revoir en priorité
  return 2; // déjà programmé plus tard
}

List<({int a, int b, String cle})> _candidatsTries(
  Iterable<int> tables,
  Memoire memoire,
  Random random,
) {
  final parCle = <String, ({int a, int b, String cle, int bruit})>{};
  for (final t in tables) {
    if (t < 1 || t > 10) continue;
    for (var i = 1; i <= 10; i++) {
      final cle = cleFaitTable(t, i);
      parCle.putIfAbsent(
        cle,
        () => (a: t, b: i, cle: cle, bruit: random.nextInt(100000)),
      );
    }
  }
  final liste = parCle.values.toList();
  liste.sort((x, y) {
    final px = _prioriteFait(memoire, x.cle);
    final py = _prioriteFait(memoire, y.cle);
    if (px != py) return px.compareTo(py);
    final bx = memoire.etat(x.cle)?.boite ?? 0;
    final by = memoire.etat(y.cle)?.boite ?? 0;
    if (bx != by) return bx.compareTo(by);
    final rx = memoire.etat(x.cle)?.retour ?? '';
    final ry = memoire.etat(y.cle)?.retour ?? '';
    final cr = rx.compareTo(ry);
    if (cr != 0) return cr;
    return x.bruit.compareTo(y.bruit);
  });
  return [for (final e in liste) (a: e.a, b: e.b, cle: e.cle)];
}

/// Compose une séance de [taille] multiplications sans doublon de fait
/// commutatif.
/// - Si [tablesRevision] contient d'autres tables que [tablesPrincipales],
///   environ 70 % des questions viennent de [tablesPrincipales] et 30 % de
///   [tablesRevision].
/// - Quand un fait est déjà en boîte >= 2, l'ordre `(b, a)` est proposé dans
///   ~30 % des cas pour travailler la commutativité.
List<QuestionTable> composerSeanceTables({
  required List<int> tablesPrincipales,
  List<int> tablesRevision = const [],
  required Memoire memoire,
  int taille = kTailleSeanceTables,
  Random? rng,
}) {
  if (taille <= 0) return const [];
  final random = rng ?? Random();
  final principales = tablesPrincipales.where((t) => t >= 1 && t <= 10).toSet();
  final revisionDistinctes = tablesRevision
      .where((t) => t >= 1 && t <= 10 && !principales.contains(t))
      .toSet();

  final candPrincipales = _candidatsTries(principales, memoire, random);
  final candRevision = _candidatsTries(revisionDistinctes, memoire, random);

  final choisis = <({int a, int b, String cle, bool revision})>[];
  final clesPrises = <String>{};

  final nbRevCible = (candPrincipales.isNotEmpty && candRevision.isNotEmpty)
      ? (taille * 0.3).round().clamp(1, taille - 1)
      : 0;
  final nbPrincCible = taille - nbRevCible;

  for (final c in candPrincipales) {
    if (choisis.length >= nbPrincCible) break;
    if (clesPrises.add(c.cle)) {
      choisis.add((a: c.a, b: c.b, cle: c.cle, revision: false));
    }
  }

  for (final c in candRevision) {
    if (choisis.length >= taille) break;
    if (clesPrises.add(c.cle)) {
      choisis.add((a: c.a, b: c.b, cle: c.cle, revision: true));
    }
  }

  // Compléter si l'un des deux réservoirs avait moins de faits que prévu.
  for (final c in candPrincipales) {
    if (choisis.length >= taille) break;
    if (clesPrises.add(c.cle)) {
      choisis.add((a: c.a, b: c.b, cle: c.cle, revision: false));
    }
  }
  for (final c in candRevision) {
    if (choisis.length >= taille) break;
    if (clesPrises.add(c.cle)) {
      choisis.add((a: c.a, b: c.b, cle: c.cle, revision: true));
    }
  }

  final questions = <QuestionTable>[
    for (final c in choisis)
      () {
        final boite = memoire.etat(c.cle)?.boite ?? 0;
        final inverser =
            boite >= 2 && c.a != c.b && random.nextDouble() < 0.3;
        final gauche = inverser ? c.b : c.a;
        final droite = inverser ? c.a : c.b;
        return QuestionTable(
          a: gauche,
          b: droite,
          reponse: c.a * c.b,
          cle: c.cle,
          revision: c.revision,
        );
      }(),
  ];
  questions.shuffle(random);
  return questions;
}
