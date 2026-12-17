// Sans Flutter : dart --enable-asserts --packages=.dart_tool/package_config.json tool/verif_medailles_dictee.dart
// Lot C (2.0.40) : médailles par dictée, « Papa vérifie », conversion des
// anciennes étoiles (une seule fois, partout) et fusion de synchro.
import 'dart:convert';
import 'dart:io';

import 'package:myapp/logic/chasse_jeu_logic.dart';
import 'package:myapp/logic/dictee_cahier_logic.dart';
import 'package:myapp/logic/dictee_medailles_logic.dart';
import 'package:myapp/logic/dictee_sync_logic.dart';
import 'package:myapp/logic/memoire.dart';
import 'package:myapp/logic/sync_logic.dart';
import 'package:myapp/models/lesson_model.dart';

int _n = 0;
void ok(bool c, String msg) {
  if (!c) {
    stderr.writeln('ECHEC : $msg');
    exit(1);
  }
  _n++;
}

const String fr = 'Sintra';
const String fr2 = 'Pluriel';
const String en = 'English week';

LessonModel _dictee(String titre, String langue) => LessonModel(
  titre: titre,
  astuces: const [],
  exercices: const [],
  quiz: const [],
  dictee: DicteeModel(langue: langue, mots: const []),
);

final List<LessonModel> lecons = [
  _dictee(fr, 'fr'),
  _dictee(fr2, 'fr'),
  _dictee(en, 'en'),
];

SeanceRouges s(String jour, List<String> rouges, {String? id}) =>
    SeanceRouges(jour: jour, rouges: rouges, id: id ?? '${jour}T10');

ProgressionSync prog({
  Map<String, List<bool>> etoiles = const {},
  DonneesDictees dictees = const DonneesDictees(),
}) => ProgressionSync(
  diamants: 10,
  diamantsModifieLe: '2026-12-10T10:00:00.000Z',
  etoiles: etoiles,
  cartesDiamant: const {},
  seanceVus: const {},
  memoireJson: Memoire().toJsonString(),
  // Ces scénarios testent les règles de 2.0.40/2.0.41 : la conversion vers les
  // 4 étoiles (2.0.47, voir test/dictee_etoiles_test.dart) est déjà faite.
  dictees: dictees.convertieEtoilesLe == null
      ? dictees.copieAvec(convertieEtoilesLe: 'T0')
      : dictees,
);

/// Ce que fait une ancienne appli (2.0.37) : elle lit le document, ne connaît
/// pas `dictees`, et réécrit seulement ses champs.
String ancienneVersionRelit(String json) {
  final m = jsonDecode(json) as Map<String, dynamic>;
  m.remove('dictees');
  return jsonEncode(m);
}

ResultatFusionProgression fusion(
  ProgressionSync locale,
  ProgressionSync? distante, {
  DateTime? maintenant,
}) => fusionnerProgression(
  locale,
  distante,
  lecons: lecons,
  horloge: () => maintenant ?? DateTime.utc(2026, 12, 14, 8),
);

void main() {
  // ── 1. Chaque médaille ───────────────────────────────────────────────────
  const trois = [true, true, true];
  const deux = [true, true, false];
  ok(medaillesMeritees(const SituationDictee(etoiles: deux)).isEmpty,
      'pas de Bronze sans les 3 étoiles');
  ok(medaillesMeritees(const SituationDictee(etoiles: trois))
          .contains(MedailleDictee.bronze),
      'Bronze avec 3 étoiles');

  var reu = <String, List<EssaiMotRouge>>{};
  final h1 = [s('2026-12-08', ['jardins', 'fées'])];
  Set<MedailleDictee> m(Map<String, List<EssaiMotRouge>> r, List<SeanceRouges> h,
      {Set<String> n2 = const {}, String? bilan}) =>
      medaillesMeritees(SituationDictee(
        etoiles: deux,
        historique: h,
        reussites: r,
        joursNiveau2: n2,
        jourBilan: bilan,
      ));
  reu = {
    'jardins': [const EssaiMotRouge('2026-12-09', true)],
  };
  ok(!m(reu, h1).contains(MedailleDictee.argent), 'Argent : un seul jour');
  reu = {
    'jardins': [
      const EssaiMotRouge('2026-12-09', true),
      const EssaiMotRouge('2026-12-10', true),
    ],
  };
  ok(m(reu, h1).contains(MedailleDictee.argent), 'Argent : 2 jours');
  reu = {
    'jardins': [
      const EssaiMotRouge('2026-12-09', true),
      const EssaiMotRouge('2026-12-09', true),
    ],
  };
  ok(!m(reu, h1).contains(MedailleDictee.argent),
      'Argent : 2 réussites le même jour ne suffisent pas');
  reu = {
    'jardins': [
      for (final j in ['09', '10', '11']) EssaiMotRouge('2026-12-$j', true),
    ],
    'fées': [
      const EssaiMotRouge('2026-12-09', true),
      const EssaiMotRouge('2026-12-10', false),
      const EssaiMotRouge('2026-12-11', true),
    ],
  };
  ok(!m(reu, h1).contains(MedailleDictee.diamant),
      'Diamant : un mot rouge réussi seulement 2 fois');
  reu['fées']!.add(const EssaiMotRouge('2026-12-12', true));
  ok(m(reu, h1).contains(MedailleDictee.diamant),
      'Diamant : tous les mots rouges réussis 3 fois');
  // Or : refaite avant l'évaluation avec moins de mots rouges.
  final h2 = [
    s('2026-12-08', ['jardins', 'fées', 'ruines']),
    s('2026-12-10', ['fées']),
  ];
  ok(m({}, h2, bilan: '2026-12-14').contains(MedailleDictee.or),
      'Or : moins de mots rouges avant l\'évaluation');
  ok(!m({}, h2, bilan: '2026-12-09').contains(MedailleDictee.or),
      'Or : refaite après l\'évaluation, pas d\'Or');
  ok(!m({}, [
    s('2026-12-08', ['a', 'b']),
    s('2026-12-10', ['a', 'b']),
  ]).contains(MedailleDictee.or), 'Or : autant de mots rouges, pas d\'Or');
  ok(!m({}, h1).contains(MedailleDictee.or), 'Or : une seule séance');

  // Dictée sans aucun mot rouge : la chasse de niveau 2.
  final h0 = [s('2026-12-08', []), s('2026-12-10', [])];
  ok(!m({}, h0).contains(MedailleDictee.argent), 'sans rouge : pas d\'Argent offert');
  ok(m({}, h0, n2: {'2026-12-11', '2026-12-12'}).contains(MedailleDictee.argent),
      'sans rouge : Argent = niveau 2 sur 2 jours');
  ok(!m({}, h0, n2: {'2026-12-11', '2026-12-12'}).contains(MedailleDictee.diamant),
      'sans rouge : pas de Diamant à 2 jours');
  ok(m({}, h0, n2: {'2026-12-11', '2026-12-12', '2026-12-13'})
          .contains(MedailleDictee.diamant),
      'sans rouge : Diamant = niveau 2 sur 3 jours');
  ok(m({}, h0, bilan: '2026-12-14').contains(MedailleDictee.or),
      'sans rouge : Or si refaite avant l\'évaluation, toujours sans rouge');
  ok(medaillesMeritees(const SituationDictee(etoiles: deux)).isEmpty,
      'aucune séance : aucune médaille d\'Argent/Diamant par défaut');

  // ── 2. Jamais perdue ─────────────────────────────────────────────────────
  var med = const MedaillesDictee().avec([MedailleDictee.bronze, MedailleDictee.or], '2026-12-08');
  final apres = med.avec(const [], '2026-12-20');
  ok(apres.a(MedailleDictee.bronze) && apres.a(MedailleDictee.or),
      'avec() ne retire rien');
  ok(apres.obtenues[MedailleDictee.bronze] == '2026-12-08',
      'une médaille garde son jour d\'origine');
  // Papa enlève tous les mots rouges : la médaille de Diamant gagnée reste.
  med = med.avec([MedailleDictee.diamant], '2026-12-12');
  final apresPapa = med.avec(
    medaillesMeritees(SituationDictee(etoiles: deux, historique: [s('x', ['a'])])),
    '2026-12-13',
  );
  ok(apresPapa.a(MedailleDictee.diamant) && apresPapa.a(MedailleDictee.bronze),
      'médailles conservées quand les données changent');
  ok(med.niveau.rang == MedailleDictee.diamant.niveau.rang,
      'niveau affiché = la plus haute');
  // Fusion de deux appareils : union, jour le plus ancien.
  final a = const MedaillesDictee().avec([MedailleDictee.bronze], '2026-12-10');
  final b = const MedaillesDictee({MedailleDictee.argent: '2026-12-11', MedailleDictee.bronze: kDejaFaite});
  final ab = a.fusion(b);
  ok(ab.a(MedailleDictee.bronze) && ab.a(MedailleDictee.argent), 'union des médailles');
  ok(ab.obtenues[MedailleDictee.bronze] == '2026-12-10', 'une date l\'emporte sur « déjà faite »');
  ok(ab == b.fusion(a), 'fusion commutative');
  ok(ab.fusion(ab) == ab, 'fusion idempotente');
  ok(MedaillesDictee.lire(ab.ecrire()) == ab, 'écriture / lecture locale');
  ok(MedaillesDictee.lire('{pas du json').estVide, 'texte abîmé : aucune médaille');

  // ── 3. Papa vérifie ──────────────────────────────────────────────────────
  final phrases = ['Les jardins sont beaux.', 'Les fées dansent, les jardins brillent.'];
  ok(basculerRouge(phrases, const [], 0, 1).single == 'Les jardins',
      'toucher un mot ajoute son groupe');
  ok(basculerRouge(phrases, const ['jardins'], 1, 4).isEmpty,
      'un mot rouge seul (ancien) s\'enlève en le touchant');
  var hist = ajouterSeanceRouges(null, s('2026-12-13', ['jardins']));
  hist = remplacerRougesDerniereSeance(hist, ['jardins', 'fées'],
      jour: '2026-12-13', maj: '2026-12-13T11:00:00Z');
  var lu = lireHistoriqueRouges(hist);
  ok(lu.length == 1 && lu.single.rouges.length == 2 && lu.single.maj != null,
      'Papa vérifie remplace les mots rouges de la dernière séance');
  ok(lu.single.id == '2026-12-13T10', 'l\'identité de la séance est gardée');
  hist = remplacerRougesDerniereSeance(null, ['a'], jour: '2026-12-13', maj: 'm');
  ok(lireHistoriqueRouges(hist).length == 1, 'sans séance : une séance est créée');
  // Une retouche de Papa gagne sur l'ancienne version de la même séance.
  final avantPapa = [s('2026-12-13', ['jardins', 'fées'])];
  final apresPapaS = [avantPapa.single.avecRouges(['jardins'], '2026-12-13T11:00:00Z')];
  final fus = fusionnerSeances(avantPapa, apresPapaS);
  ok(fus.length == 1 && fus.single.rouges.length == 1,
      'la retouche de Papa se propage entre appareils');
  ok(fusionnerSeances(apresPapaS, avantPapa).single.rouges.length == 1,
      'dans les deux sens');

  // ── 4. Conversion ────────────────────────────────────────────────────────
  final anciennes = {
    fr: [true, false, false],
    fr2: [false, false, false],
    en: [true, true, true],
    'Maths': [true, true, true],
  };
  final conv = convertirAnciennesEtoiles(
    etoiles: anciennes,
    medailles: const {},
    titres: {fr, fr2},
  );
  ok(conv.nb == 1, 'une seule dictée avait une étoile');
  ok(conv.etoiles[fr]!.every((x) => !x), 'étoiles de la dictée remises à zéro');
  ok(conv.medailles[fr]!.a(MedailleDictee.bronze) && conv.medailles[fr]!.bronzeDejaFaite,
      'Bronze « déjà faite »');
  ok(conv.medailles[fr2] == null, 'dictée sans étoile : pas de médaille');
  ok(conv.etoiles[en]!.every((x) => x), 'anglais intact');
  ok(conv.etoiles['Maths']!.every((x) => x), 'leçon ordinaire intacte');
  final conv2 = convertirAnciennesEtoiles(
    etoiles: conv.etoiles,
    medailles: conv.medailles,
    titres: {fr, fr2},
  );
  ok(conv2.nb == 0 && conv2.medailles[fr] == conv.medailles[fr], 'idempotente');

  // Conversion dans la progression, une seule fois.
  final ancienne = prog(etoiles: anciennes);
  final c1 = convertirProgressionDictees(ancienne, {fr, fr2}, 'T1');
  ok(c1.dictees.convertieLe == 'T1', 'marqueur posé');
  ok(c1.etoiles[en]!.every((x) => x), 'anglais intact (progression)');
  final c2 = convertirProgressionDictees(c1, {fr, fr2}, 'T2');
  ok(identical(c1, c2), 'ne reconvertit jamais une progression convertie');
  // Les étoiles du nouveau système ne sont pas converties par un autre appareil.
  final nouveau = prog(
    etoiles: {fr: [true, true, false]},
    dictees: c1.dictees,
  );
  ok(convertirProgressionDictees(nouveau, {fr}, 'T3').etoiles[fr]![0],
      'étoiles du nouveau système intactes');

  // Appareil A (converti) + appareil B (ancien, pas encore converti) :
  // les anciennes étoiles de B ne reviennent pas, les nouvelles de A restent.
  final appA = prog(
    etoiles: {fr: [true, false, false], en: [true, false, false]}, // ⭐1 nouveau
    dictees: c1.dictees.copieAvec(convertieEnLe: 'T1'),
  );
  final appB = prog(etoiles: {fr: [true, true, true], fr2: [true, false, false], en: [false, true, false]});
  final r1 = fusion(appA, appB);
  ok(r1.fusionnee.etoiles[fr]!.toString() == '[true, false, false]',
      'ancien ⭐⭐⭐ de B ne ressuscite pas : ${r1.fusionnee.etoiles[fr]}');
  ok(r1.fusionnee.etoiles[fr2]!.every((x) => !x), 'ancienne étoile de B convertie');
  ok(r1.fusionnee.dictees.medailles[fr2]!.bronzeDejaFaite, 'B : Bronze déjà faite');
  ok(r1.fusionnee.dictees.medailles[fr]!.a(MedailleDictee.bronze), 'A et B : Bronze');
  ok(r1.fusionnee.etoiles[en]!.toString() == '[true, false, false]',
      'anglais : l\'ancienne étoile de B ne revient pas (2.0.41)');
  ok(r1.fusionnee.dictees.medailles[en]!.bronzeDejaFaite, 'anglais : Bronze');
  ok(r1.doitEnvoyer, 'le résultat est renvoyé dans Firestore');
  // Même résultat dans l'autre sens (commutatif).
  final r1b = fusion(appB, appA);
  ok(r1b.fusionnee.toJsonString() == r1.fusionnee.toJsonString(),
      'même résultat quel que soit l\'appareil qui synchronise');

  // Deux appareils qui se convertissent en même temps (marqueurs différents).
  final x = convertirProgressionDictees(prog(etoiles: {fr: [true, true, false]}), {fr, fr2}, 'TA');
  final y = convertirProgressionDictees(prog(etoiles: {fr: [false, true, true]}), {fr, fr2}, 'TB');
  final xy = fusion(x, y).fusionnee;
  ok(xy.etoiles[fr]!.every((e) => !e), 'double conversion : étoiles à zéro');
  ok(xy.dictees.convertieLe == 'TA', 'double conversion : un seul marqueur (le plus ancien)');
  ok(xy.dictees.medailles[fr]!.bronzeDejaFaite, 'double conversion : Bronze');
  ok(fusion(xy, x).fusionnee.toJsonString() == xy.toJsonString(), 'fusion stable (idempotente)');
  ok(!fusion(xy, ProgressionSync.tryFromJsonString(xy.toJsonString())).doitEnvoyer,
      'rien à renvoyer quand tout est déjà pareil');

  // Une étoile gagnée APRÈS la conversion n'est plus effacée par personne.
  final apresConv = ProgressionSync(
    diamants: xy.diamants,
    diamantsModifieLe: xy.diamantsModifieLe,
    etoiles: {fr: [true, false, false]},
    cartesDiamant: const {},
    seanceVus: const {},
    memoireJson: xy.memoireJson,
    dictees: xy.dictees,
  );
  final r2 = fusion(apresConv, xy);
  ok(r2.fusionnee.etoiles[fr]![0], 'étoile du nouveau système gardée après fusion');
  final r3 = fusion(xy, apresConv);
  ok(r3.fusionnee.etoiles[fr]![0], 'étoile du nouveau système gardée dans l\'autre sens');

  // Ancienne version (2.0.37) qui réécrit le document : elle perd `dictees` et
  // renvoie ses anciennes étoiles. L'appareil neuf ne les reprend pas.
  final json = apresConv.toJsonString();
  ok(json.contains('"dictees"'), 'le nouveau document porte `dictees`');
  final docAncien = ProgressionSync.tryFromJsonString(ancienneVersionRelit(json));
  ok(docAncien != null, 'une ancienne appli lit le document sans erreur');
  ok(docAncien!.dictees.estVide, 'elle ignore `dictees`');
  final docAncienEtoiles = ProgressionSync(
    diamants: docAncien.diamants,
    diamantsModifieLe: docAncien.diamantsModifieLe,
    etoiles: {fr: [true, true, true], fr2: [false, true, false]}, // ses vieilles étoiles
    cartesDiamant: const {},
    seanceVus: const {},
    memoireJson: docAncien.memoireJson,
  );
  final r4 = fusion(apresConv, docAncienEtoiles);
  ok(r4.fusionnee.etoiles[fr]!.toString() == '[true, false, false]',
      'étoiles d\'une ancienne appli ignorées : ${r4.fusionnee.etoiles[fr]}');
  ok(r4.fusionnee.dictees.convertieLe != null && r4.doitEnvoyer,
      'le marqueur et les données sont rétablis dans Firestore');
  ok(r4.fusionnee.dictees.medailles[fr2]!.bronzeDejaFaite,
      'la dictée qui n\'avait qu\'une ancienne étoile sur l\'ancienne appli : Bronze');

  // Une 2.0.37 qui réécrit le document avec nos propres étoiles neuves : pas
  // de Bronze offert.
  final neuve = prog(
    etoiles: {fr: [true, false, false]},
    dictees: const DonneesDictees(convertieLe: 'T1', convertieEnLe: 'T1'),
  );
  final echo = fusion(
    neuve,
    ProgressionSync.tryFromJsonString(
      ancienneVersionRelit(neuve.toJsonString()),
    ),
  );
  ok(echo.fusionnee.etoiles[fr]![0], 'étoile neuve gardée après aller-retour');
  ok(echo.fusionnee.dictees.medailles[fr] == null,
      'aller-retour par une 2.0.37 : aucun Bronze offert');

  // Nouvelle appli qui lit un document d'ancienne appli (sans `dictees`).
  ok(ProgressionSync.tryFromJsonString(ancienneVersionRelit(json))!.etoiles.containsKey(fr),
      'format ancien lu');
  ok(ProgressionSync.tryFromJsonString('{"v":1,"dictees":"abîmé"}')!.dictees.estVide,
      'champ `dictees` abîmé ignoré');
  ok(ProgressionSync.tryFromJsonString(
          '{"v":1,"dictees":{"medailles":{"x":{"bronze":3}},"rouges":{"y":"?"},"niveau2":[1,"a"]}}')!
          .dictees.niveau2.length == 1,
      'valeurs abîmées ignorées une à une');

  // ── 5. Fusion des données de dictée ──────────────────────────────────────
  final d1 = DonneesDictees(
    convertieLe: 'T1',
    rouges: {fr: [s('2026-12-08', ['a'])]},
    reussites: {fr: {'a': [const EssaiMotRouge('2026-12-09', true)]}},
    niveau2: {fr},
    niveau2Reussi: {fr: {'2026-12-10'}},
    medailles: {fr: const MedaillesDictee({MedailleDictee.bronze: '2026-12-08'})},
  );
  final d2 = DonneesDictees(
    convertieLe: 'T0',
    rouges: {fr: [s('2026-12-12', ['b'])]},
    reussites: {fr: {'a': [const EssaiMotRouge('2026-12-10', true), const EssaiMotRouge('2026-12-09', true)]}},
    niveau2Reussi: {fr: {'2026-12-11'}},
    medailles: {fr: const MedaillesDictee({MedailleDictee.argent: '2026-12-11'})},
  );
  final dd = DonneesDictees.fusionner(d1, d2);
  ok(dd.rouges[fr]!.length == 2, 'séances réunies');
  ok(dd.reussites[fr]!['a']!.length == 2, 'essais réunis sans doublon');
  ok(dd.niveau2.contains(fr) && dd.niveau2Reussi[fr]!.length == 2, 'niveau 2 réuni');
  ok(dd.medailles[fr]!.a(MedailleDictee.bronze) && dd.medailles[fr]!.a(MedailleDictee.argent),
      'médailles réunies');
  ok(dd.convertieLe == 'T0', 'marqueur le plus ancien');
  ok(DonneesDictees.fusionner(dd, d1).toJson().toString() == dd.toJson().toString(),
      'fusion idempotente');
  ok(DonneesDictees.fusionner(d1, d2).toJson().toString() ==
      DonneesDictees.fusionner(d2, d1).toJson().toString(), 'fusion commutative');
  ok(DonneesDictees.tryFromJson(jsonDecode(jsonEncode(dd.toJson()))).toJson().toString() ==
      dd.toJson().toString(), 'JSON aller-retour');
  // Deux réussites le même jour (légitimes) ne sont pas réduites à une.
  final deux1 = fusionnerEssais(
    [const EssaiMotRouge('2026-12-09', true), const EssaiMotRouge('2026-12-09', true)],
    [const EssaiMotRouge('2026-12-09', true)],
  );
  ok(deux1.length == 2, 'deux réussites du même jour gardées');
  // Plus de 20 essais : les plus récents sont gardés.
  final beaucoup = [for (var i = 0; i < 25; i++) EssaiMotRouge('2026-11-${(i + 1).toString().padLeft(2, '0')}', true)];
  ok(fusionnerEssais(beaucoup, const []).length == kEssaisGardesParMot, 'au plus 20 essais');
  // Plus de 30 séances.
  final seances = [for (var i = 0; i < 35; i++) s('2026-11-${(i % 28 + 1).toString().padLeft(2, '0')}', ['m$i'], id: 'id$i')];
  ok(fusionnerSeances(seances, const []).length == kSeancesGardees, 'au plus 30 séances');

  // Renommage : les données suivent la dictée.
  final rn = d1.renommer(fr, 'Sintra 2');
  ok(rn.medailles.containsKey('Sintra 2') && !rn.medailles.containsKey(fr) &&
      rn.rouges.containsKey('Sintra 2') && rn.niveau2.contains('Sintra 2') &&
      rn.reussites.containsKey('Sintra 2') && rn.niveau2Reussi.containsKey('Sintra 2'),
      'renommage : toutes les données suivent');

  // Remise à zéro : les données de dictée sont quand même réunies.
  final locReset = ProgressionSync(
    diamants: 0,
    diamantsModifieLe: '2026-12-13T10:00:00.000Z',
    resetLe: '2026-12-13T10:00:00.000Z',
    etoiles: const {},
    cartesDiamant: const {},
    seanceVus: const {},
    memoireJson: Memoire().toJsonString(),
    dictees: d1,
  );
  final rr = fusion(locReset, prog(dictees: d2));
  ok(rr.fusionnee.dictees.medailles[fr]!.a(MedailleDictee.argent) &&
      rr.fusionnee.dictees.medailles[fr]!.a(MedailleDictee.bronze),
      'remise à zéro : les médailles ne se perdent pas');

  // Sauvegarde : une dictée sans donnée ne change pas le document.
  ok(!ProgressionSync(
        diamants: 10,
        diamantsModifieLe: '2026-12-10T10:00:00.000Z',
        etoiles: const {},
        cartesDiamant: const {},
        seanceVus: const {},
        memoireJson: Memoire().toJsonString(),
      ).toJsonString().contains('dictees'),
      'document sans `dictees` quand il n\'y a rien (identique à avant)');

  stdout.writeln('OK : $_n vérifications');
}
