/// Le chemin de la dictée (Dart pur) : les étapes dans l'ordre conseillé, mais
/// RIEN n'est verrouillé : on peut ouvrir n'importe quelle étape, un jour
/// loupé ne coûte rien.
///
///  1. Découvrir les mots (je regarde, je cache, j'écris, je vérifie) ;
///  2. Dictée de mots (la voix dit le mot, il l'écrit, puis correction) ;
///  3. Dictée de phrases (par groupes, puis correction) ;
///  4. Chasse aux fautes (facultative) ;
///  5. Dictée bilan (texte relu et validé par Papa, voir `dictee_bilan.dart` ;
///     « bientôt » tant qu'il n'est pas validé).
///
/// La progression du chemin reste LOCALE à l'appareil (aucun champ synchronisé).
library;

import 'dart:convert';
import 'dart:math';

import '../models/lesson_model.dart';
import 'anglais_cahier_logic.dart';
import 'dictee_bilan.dart';
import 'dictee_cahier_logic.dart';

enum EtapeChemin {
  decouvrir('Découvrir les mots', '👀'),
  dicteeMots('Dictée de mots', '👂'),
  dicteePhrases('Dictée de phrases', '📓'),
  chasse('Chasse aux fautes', '🔍'),
  bilan('Dictée bilan', '📝'),

  /// English test (chemin court : apprendre, écrire, chasse facultative).
  apprendre('Apprendre les mots', '👀'),
  ecrire('Écrire et me corriger', '✏️');

  final String nom;
  final String icone;
  const EtapeChemin(this.nom, this.icone);

  /// Seule la chasse aux fautes peut être sautée.
  bool get facultative => this == chasse;
}

/// La dictée bilan est fabriquée une seule fois, puis relue par Papa. Tant
/// qu'elle n'existe pas ou n'est pas VALIDÉE, Émile ne la voit pas (`null` :
/// pas de bilan, le chemin s'arrête à l'étape 3).
bool bilanDisponible(BilanDictee? bilan) => bilanVisibleEmile(bilan);

/// Une étape s'ouvre toujours, sauf le bilan tant qu'il n'est pas validé.
/// Jamais verrouillée par l'ordre ni par une étape manquée.
bool peutOuvrir(EtapeChemin e, BilanDictee? bilan) =>
    e != EtapeChemin.bilan || bilanDisponible(bilan);

/// L'étape conseillée maintenant : la première pas faite, dans l'ordre. La
/// chasse (facultative) passe après le bilan quand il existe. Null : tout est
/// fait (ou le chemin s'arrête là).
EtapeChemin? etapeConseillee(Set<EtapeChemin> faites, BilanDictee? bilan) {
  for (final e in const [
    EtapeChemin.decouvrir,
    EtapeChemin.dicteeMots,
    EtapeChemin.dicteePhrases,
  ]) {
    if (!faites.contains(e)) return e;
  }
  if (bilanDisponible(bilan) && !faites.contains(EtapeChemin.bilan)) {
    return EtapeChemin.bilan;
  }
  if (!faites.contains(EtapeChemin.chasse)) return EtapeChemin.chasse;
  return null;
}

/// Le chemin de l'English test : apprendre, écrire (dans les 2 sens, puis
/// correction), chasse facultative. Rien n'est verrouillé non plus.
const List<EtapeChemin> kCheminAnglais = [
  EtapeChemin.apprendre,
  EtapeChemin.ecrire,
  EtapeChemin.chasse,
];

/// L'étape conseillée à l'English test : la première pas faite (la chasse,
/// facultative, en dernier). Null : tout est fait.
EtapeChemin? etapeConseilleeAnglais(Set<EtapeChemin> faites) {
  for (final e in kCheminAnglais) {
    if (!faites.contains(e)) return e;
  }
  return null;
}

/// Clé locale de la progression du chemin : ni synchronisée ni sauvegardée.
String cleCheminDictee(String titre) => 'dictee_chemin_$titre';

Set<EtapeChemin> lireChemin(String? json) {
  if (json == null || json.isEmpty) return {};
  try {
    final v = jsonDecode(json);
    if (v is! List) return {};
    return {
      for (final n in v)
        for (final e in EtapeChemin.values)
          if (e.name == n) e,
    };
  } catch (_) {
    return {};
  }
}

String ecrireChemin(Set<EtapeChemin> faites) => jsonEncode([
  for (final e in EtapeChemin.values)
    if (faites.contains(e)) e.name,
]);

/// L'étape du chemin que fait la séance sur cahier.
EtapeChemin etapeDuMode(ModeCahier mode) => switch (mode) {
  ModeCahier.decouverte => EtapeChemin.decouvrir,
  ModeCahier.motsDictes => EtapeChemin.dicteeMots,
  ModeCahier.complet => EtapeChemin.dicteePhrases,
  ModeCahier.bilan => EtapeChemin.bilan,
};

// ── Les mots de la feuille ──────────────────────────────────────────────────

/// Tous les mots de la feuille, sans doublon, dans l'ordre de la feuille.
List<MotDictee> motsDeLaFeuille(DicteeModel d) {
  final vus = <String>{};
  return [
    for (final m in d.mots)
      if (m.mot.trim().isNotEmpty && vus.add(m.mot.trim().toLowerCase())) m,
  ];
}

/// Graine stable (même titre, même ordre à chaque séance : sans cela une
/// reprise ne retrouverait pas son mot).
int graineStable(String texte) {
  var h = 7;
  for (final c in texte.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return h;
}

/// Les mots de la dictée de mots : ceux de la feuille, dans le désordre (le
/// même à chaque séance). [rappels] : les « mots de retour » d'anciennes
/// dictées, glissés SANS annonce dans le même désordre (un mot déjà sur la
/// feuille n'est pas répété).
List<MotDictee> motsPourDicteeDeMots(
  DicteeModel d,
  String titre, {
  List<MotDictee> rappels = const [],
}) {
  final liste = motsDeLaFeuille(d);
  final vus = {for (final m in liste) m.mot.trim().toLowerCase()};
  for (final m in rappels) {
    if (m.mot.trim().isNotEmpty && vus.add(m.mot.trim().toLowerCase())) {
      liste.add(m);
    }
  }
  liste.shuffle(Random(graineStable(titre)));
  return liste;
}

/// Les textes de la séance, tels que la reprise les retient : sert à oublier
/// la reprise si la feuille change.
List<String> textesDuMode(
  DicteeModel d,
  String titre,
  ModeCahier mode, {
  List<MotDictee> rappels = const [],
}) => d.langue == 'en'
    ? textesAnglais(
        d,
        graineStable(titre),
        apprendre: mode == ModeCahier.decouverte,
      )
    : switch (mode) {
      // Bilan : [d] porte déjà les phrases du texte validé.
      ModeCahier.complet || ModeCahier.bilan => phrasesDeLaDictee(d),
      ModeCahier.decouverte => [for (final m in motsDeLaFeuille(d)) m.mot],
      ModeCahier.motsDictes => [
        for (final m in motsPourDicteeDeMots(d, titre, rappels: rappels))
          m.mot.trim(),
      ],
    };

List<List<int>> _toutEnUnGroupe(String mot) => [
  [for (var i = 0; i < motsDeLaPhrase(mot).length; i++) i],
];

/// Dictée de mots : chaque mot est un « groupe » dicté ; la voix dit le mot,
/// puis sa petite phrase s'il en a une (utile pour les homophones). Pas de
/// relecture ; à la correction, le mot (avec son déterminant) se touche d'un
/// coup et se recopie 2 fois s'il est raté.
class SeanceDicteeMots extends SeanceCahier {
  final List<String> _dits;

  SeanceDicteeMots(List<MotDictee> mots, {super.reprise})
    : _dits = [
        for (final m in mots)
          m.contexte.trim().isEmpty
              ? m.mot.trim()
              : '${m.mot.trim()}. ${m.contexte.trim()}',
      ],
      super(
        motsPieges: const [],
        phrases: [for (final m in mots) m.mot.trim()],
        grouper: _toutEnUnGroupe,
        groupesDictes: [
          for (final m in mots) [m.mot.trim()],
        ],
      );

  @override
  String get groupeDit => _dits[phrase];

  /// « Suivant » : le mot suivant ; après le dernier, la correction.
  @override
  void dicterSuivant() {
    if (etape != EtapeCahier.dictee) return;
    if (phrase + 1 < phrases.length) {
      phrase++;
    } else {
      dicteeEcrite = true;
      etape = EtapeCahier.correction;
    }
  }

  @override
  EtapeCahier get apresArret => EtapeCahier.correction;

  @override
  String get aLUnite => 'au mot';
}

/// Découvrir les mots : tous les mots de la feuille, un par un (étape « mots »
/// de la séance sur cahier, sans dictée après).
SeanceCahier seanceDecouverte(DicteeModel d, {RepriseDictee? reprise}) =>
    SeanceCahier(
      motsPieges: motsDeLaFeuille(d),
      phrases: const [],
      reprise: reprise,
    );
