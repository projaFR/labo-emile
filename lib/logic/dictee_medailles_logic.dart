/// Médailles d'une dictée (français et English test ; Dart pur, sans Flutter ni stockage).
///
/// Même système et même affichage que les tables : Bronze, Argent, Or,
/// Diamant (`NiveauBadge`, `MedailleTable`, `PastilleMedaille`).
///
///  - Bronze : dictée faite et corrigée, avec les 3 étoiles (ou « déjà faite »,
///    quand les anciennes étoiles ont été converties en 2.0.40).
///  - Argent : mots rouges retrouvés sur 2 jours différents (Révision du jour
///    ou chasse aux fautes sur ses mots rouges).
///  - Or : dictée refaite avant l'évaluation avec moins de mots rouges que la
///    première fois. C'est déclaré par Émile : un simple encouragement.
///  - Diamant : chaque mot rouge réussi [kReussitesVoulues] fois.
///
/// DICTÉE SANS AUCUN MOT ROUGE (toutes les séances sans faute) : il n'y a rien
/// à « retrouver ». Argent = la chasse aux fautes de niveau 2 réussie sur
/// 2 jours différents ; Diamant = sur 3 jours différents ; Or = refaite avant
/// l'évaluation, toujours sans mot rouge.
///
/// UNE MÉDAILLE N'EST JAMAIS PERDUE : [MedaillesDictee.avec] ajoute, ne
/// retire jamais, et la fusion entre appareils est une union.
library;

import 'dart:convert';

import 'chasse_jeu_logic.dart';
import 'dictee_cahier_logic.dart' show SeanceRouges;
import 'trophees_logic.dart' show BadgeLecon, NiveauBadge;

enum MedailleDictee {
  bronze('bronze', '🥉', 'Bronze', NiveauBadge.bronze),
  argent('argent', '🥈', 'Argent', NiveauBadge.argent),
  or('or', '🥇', 'Or', NiveauBadge.or),
  diamant('diamant', '💎', 'Diamant', NiveauBadge.diamant);

  final String code;
  final String emoji;
  final String libelle;
  final NiveauBadge niveau;
  const MedailleDictee(this.code, this.emoji, this.libelle, this.niveau);

  static MedailleDictee? depuisCode(Object? code) {
    for (final m in values) {
      if (m.code == code) return m;
    }
    return null;
  }
}

/// Valeur d'une médaille Bronze obtenue par la conversion des anciennes étoiles.
const String kDejaFaite = 'deja';

/// Clé locale des médailles d'une dictée.
String cleMedaillesDictee(String titre) => 'dictee_medailles_$titre';

/// Clé locale des jours où la chasse de niveau 2 a été réussie (liste de jours
/// AAAA-MM-JJ) : sert aux dictées sans mot rouge.
String cleChasseNiveau2Reussie(String titre) => 'chasse_niveau2ok_$titre';

/// Les médailles gagnées par une dictée : médaille -> jour (AAAA-MM-JJ) ou
/// [kDejaFaite].
class MedaillesDictee {
  final Map<MedailleDictee, String> obtenues;
  const MedaillesDictee([this.obtenues = const {}]);

  bool get estVide => obtenues.isEmpty;
  bool a(MedailleDictee m) => obtenues.containsKey(m);

  /// Bronze venu de la conversion des anciennes étoiles.
  bool get bronzeDejaFaite => obtenues[MedailleDictee.bronze] == kDejaFaite;

  /// La plus haute médaille (verrouillé sans médaille).
  NiveauBadge get niveau {
    var res = NiveauBadge.verrouille;
    for (final e in obtenues.keys) {
      if (e.niveau.rang > res.rang) res = e.niveau;
    }
    return res;
  }

  /// Ajoute [nouvelles] (au jour [jour]) sans jamais rien retirer.
  MedaillesDictee avec(Iterable<MedailleDictee> nouvelles, String jour) {
    final res = Map<MedailleDictee, String>.of(obtenues);
    for (final m in nouvelles) {
      res.putIfAbsent(m, () => jour);
    }
    return MedaillesDictee(res);
  }

  /// Union de deux appareils : on garde toute médaille gagnée d'un côté, avec
  /// le jour le plus ancien (une vraie date l'emporte sur « déjà faite »).
  MedaillesDictee fusion(MedaillesDictee autre) {
    final res = Map<MedailleDictee, String>.of(obtenues);
    for (final e in autre.obtenues.entries) {
      final la = res[e.key];
      res[e.key] = la == null ? e.value : _plusAncien(la, e.value);
    }
    return MedaillesDictee(res);
  }

  /// Les médailles de [this] qui ne sont pas dans [avant].
  List<MedailleDictee> nouvellesPar(MedaillesDictee avant) => [
    for (final m in MedailleDictee.values)
      if (a(m) && !avant.a(m)) m,
  ];

  Map<String, String> toJson() => {
    for (final m in MedailleDictee.values)
      if (obtenues.containsKey(m)) m.code: obtenues[m]!,
  };

  static MedaillesDictee depuisJson(Object? v) {
    if (v is! Map) return const MedaillesDictee();
    final res = <MedailleDictee, String>{};
    for (final e in v.entries) {
      final m = MedailleDictee.depuisCode(e.key);
      if (m != null && e.value is String && (e.value as String).isNotEmpty) {
        res[m] = e.value as String;
      }
    }
    return MedaillesDictee(res);
  }

  /// Texte du stockage local.
  String ecrire() => jsonEncode({'v': 1, 'm': toJson()});

  /// Lecture tolérante : un texte abîmé donne « aucune médaille ».
  static MedaillesDictee lire(String? texte) {
    if (texte == null || texte.isEmpty) return const MedaillesDictee();
    try {
      final v = jsonDecode(texte);
      return v is Map ? depuisJson(v['m']) : const MedaillesDictee();
    } catch (_) {
      return const MedaillesDictee();
    }
  }

  @override
  bool operator ==(Object other) =>
      other is MedaillesDictee && jsonEncode(toJson()) == jsonEncode(other.toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}

String _plusAncien(String a, String b) {
  if (a == kDejaFaite) return b;
  if (b == kDejaFaite) return a;
  return a.compareTo(b) <= 0 ? a : b;
}

/// Ce qu'il faut savoir d'une dictée pour décider de ses médailles.
class SituationDictee {
  /// Les 3 étoiles du nouveau système (dictée écrite, correction, chasse).
  final List<bool> etoiles;

  /// Séances (les plus anciennes d'abord).
  final List<SeanceRouges> historique;

  /// Essais par mot rouge (clé en minuscules).
  final Map<String, List<EssaiMotRouge>> reussites;

  /// Jours où la chasse de niveau 2 a été réussie.
  final Set<String> joursNiveau2;

  /// Jour de l'évaluation (AAAA-MM-JJ), s'il est connu.
  final String? jourBilan;

  const SituationDictee({
    required this.etoiles,
    this.historique = const [],
    this.reussites = const {},
    this.joursNiveau2 = const {},
    this.jourBilan,
  });

  /// Les mots rouges de toutes les séances gardées (minuscules, sans doublon).
  Set<String> get motsRouges => {
    for (final s in historique)
      for (final m in s.rouges) m.toLowerCase(),
  };

  /// Au moins une séance, et aucun mot rouge nulle part.
  bool get sansMotRouge => historique.isNotEmpty && motsRouges.isEmpty;
}

/// Les médailles que mérite la dictée dans cette situation (sans tenir compte
/// de celles déjà gagnées : voir [MedaillesDictee.avec]).
Set<MedailleDictee> medaillesMeritees(SituationDictee s) {
  final res = <MedailleDictee>{};
  if (s.etoiles.length >= 3 && s.etoiles.take(3).every((e) => e)) {
    res.add(MedailleDictee.bronze);
  }
  final rouges = s.motsRouges;
  if (s.sansMotRouge) {
    if (s.joursNiveau2.length >= 2) res.add(MedailleDictee.argent);
    if (s.joursNiveau2.length >= 3) res.add(MedailleDictee.diamant);
  } else if (rouges.isNotEmpty) {
    final jours = <String>{
      for (final m in rouges)
        for (final e in s.reussites[m] ?? const <EssaiMotRouge>[])
          if (e.reussi) e.jour,
    };
    if (jours.length >= 2) res.add(MedailleDictee.argent);
    if (rouges.every((m) => nbReussites(s.reussites[m]) >= kReussitesVoulues)) {
      res.add(MedailleDictee.diamant);
    }
  }
  if (s.historique.length >= 2) {
    final premiere = s.historique.first.rouges.length;
    for (final autre in s.historique.skip(1)) {
      final avant =
          s.jourBilan == null || autre.jour.compareTo(s.jourBilan!) <= 0;
      final mieux = premiere == 0
          ? autre.rouges.isEmpty
          : autre.rouges.length < premiere;
      if (avant && mieux) {
        res.add(MedailleDictee.or);
        break;
      }
    }
  }
  return res;
}

/// Petit conseil pour la prochaine médaille (page de la dictée).
String conseilMedailleDictee(
  MedaillesDictee m, {
  bool sansMotRouge = false,
  bool anglais = false,
}) {
  if (!m.a(MedailleDictee.bronze)) {
    if (anglais) {
      return 'Écris tous les mots, corrige-toi et réussis la chasse aux '
          'fautes pour gagner les 3 étoiles : médaille de Bronze.';
    }
    return 'Fais la dictée en entier, corrige-la et réussis la chasse aux '
        'fautes pour gagner les 3 étoiles : médaille de Bronze.';
  }
  if (!m.a(MedailleDictee.argent)) {
    return sansMotRouge
        ? 'Réussis la chasse aux fautes de niveau 2 sur 2 jours différents '
              'pour l\'Argent.'
        : 'Retrouve tes mots rouges dans la Révision du jour, sur 2 jours '
              'différents, pour l\'Argent.';
  }
  if (!m.a(MedailleDictee.diamant)) {
    return sansMotRouge
        ? 'Réussis la chasse aux fautes de niveau 2 sur 3 jours différents '
              'pour le Diamant.'
        : 'Réussis chaque mot rouge $kReussitesVoulues fois pour le Diamant.';
  }
  return 'Bravo, tu as presque toutes les médailles !';
}

/// Le badge de la leçon avec le niveau de la médaille de la dictée.
BadgeLecon badgeAvecNiveau(BadgeLecon b, NiveauBadge niveau) => BadgeLecon(
  titreLecon: b.titreLecon,
  matiere: b.matiere,
  emoji: b.emoji,
  nom: b.nom,
  cleIcone: b.cleIcone,
  niveau: niveau,
  etoiles: b.etoiles,
  partRevues: b.partRevues,
  maitrise: b.maitrise,
);
