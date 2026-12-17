// Sans Flutter : dart --enable-asserts --packages=.dart_tool/package_config.json tool/verif_anglais_cahier.dart
// Lot D (2.0.41) : English test sur cahier (2 sens), fautes anglaises sûres,
// chasse, mots rouges, conversion des anciennes étoiles d'anglais.
import 'dart:io';
import 'dart:math';

import 'package:myapp/logic/anglais_cahier_logic.dart';
import 'package:myapp/logic/anglais_fautes_logic.dart';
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

MotDictee mot(String en, [String fr = '', String emoji = '']) =>
    MotDictee(mot: en, categorie: 'nom', traduction: fr, emoji: emoji);

final List<MotDictee> mots = [
  mot('a bus', 'un bus', '🚌'),
  mot('a train', 'un train', '🚆'),
  mot('a boat', 'un bateau', '⛵'),
  mot('a plane', 'un avion', '✈️'),
  mot('a bike', 'un vélo'),
  mot('ice cream', 'une glace', '🍦'),
];

LessonModel lecon(String titre, String langue) => LessonModel(
  titre: titre,
  astuces: const [],
  exercices: const [],
  quiz: const [],
  dictee: DicteeModel(langue: langue, mots: const []),
);

const String fr = 'Sintra';
const String en = 'English week';
final List<LessonModel> lecons = [lecon(fr, 'fr'), lecon(en, 'en')];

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

ResultatFusionProgression fusion(ProgressionSync a, ProgressionSync? b) =>
    fusionnerProgression(
      a,
      b,
      lecons: lecons,
      horloge: () => DateTime.utc(2026, 12, 14, 8),
    );

void main() {
  // ── 1. Les 2 sens ────────────────────────────────────────────────────────
  final d = DicteeModel(langue: 'en', mots: mots);
  for (var g = 0; g < 30; g++) {
    final q = composerAnglais(d, Random(g));
    ok(q.length == mots.length, 'tous les mots demandés une fois');
    ok(q.where((x) => x.versAnglais).length == 3, 'moitié dans chaque sens');
  }
  final sansTrad = composerAnglais(
    DicteeModel(langue: 'en', mots: [mot('dog'), mot('cat')]),
    Random(1),
  );
  ok(sansTrad.every((x) => x.versAnglais), 'sans traduction : vers l\'anglais');

  // ── 2. Fautes sûres ──────────────────────────────────────────────────────
  final justes = {...kFautesAnglaises.keys};
  for (final e in kFautesAnglaises.entries) {
    ok(e.value.length == 2, '${e.key} : 2 fautes');
    ok(e.value[0] != e.value[1], '${e.key} : fautes différentes');
    for (final f in e.value) {
      ok(!justes.contains(f), '${e.key} : « $f » est un mot de la table');
      ok(f != e.key, '${e.key} : faute identique');
    }
  }
  for (final w in [
    'mouth', 'bath', 'angle', 'mantle', 'see', 'zoo', 'butterflies', 'knight',
    'whistle', 'cupboard', 'wardrobe', 'ox', 'on', 'i', 'lighthouse',
  ]) {
    final f = fautesDuMot(w);
    ok(f.isNotEmpty, '$w : au moins une faute');
    ok(!f.contains(w) && !f.any(justes.contains), '$w : $f');
    ok(!f.any(const {'baht', 'angel', 'mantel'}.contains), '$w : mot réel $f');
  }
  ok(fautesAnglais('a bus').every((x) => x.startsWith('a ')),
      'la faute porte sur le mot, pas sur « a »');
  ok(fautesAnglais('Monday').every((x) => x.startsWith('M')), 'majuscule gardée');
  ok(fautesAnglais('123').isEmpty, 'rien à déformer');

  // ── 3. La chasse ─────────────────────────────────────────────────────────
  for (var g = 0; g < 100; g++) {
    final t = fabriquerFautesAnglais(mots, rouges: ['a boat'], seed: g);
    ok(t.fautes.length == 3, '3 fautes pour 6 mots');
    ok(t.fautes.any((f) => f.correct == 'a boat'), 'le mot rouge en priorité');
    for (final f in t.fautes) {
      ok(t.affiches[f.phrase][f.mot] == f.fautif, 'faute affichée');
      ok(t.originaux[f.phrase][f.mot] == f.correct, 'mot juste retrouvé');
      ok(f.choix.length >= 2 && f.choix.length <= 3, '2 ou 3 propositions');
      ok(f.choix.toSet().length == f.choix.length, 'propositions différentes');
      ok(f.choix.where((c) => t.phrases.contains(c)).single == f.correct,
          'une seule bonne réponse');
    }
  }
  final c = ChasseFautes(fabriquerFautesAnglais(mots, seed: 3));
  for (final f in c.texte.fautes) {
    ok(c.toucher(f.phrase, f.mot) == Touche.faute, 'faute touchable');
    c.choisir(f, f.correct);
  }
  ok(c.reussie, 'chasse réussie');

  final mini = miniChasseAnglais(mots, 'a train', seed: 4)!;
  ok(mini.fautes.single.correct == 'a train', 'petite chasse sur le mot rouge');
  ok(mini.phrases.length == 3, 'parmi 2 autres mots');
  ok(miniChasseAnglais([mot('dog')], 'dog')!.fautes.length == 1, 'un seul mot');
  ok(miniChasseAnglais(mots, 'a rocket') == null, 'mot retiré de la liste');

  // ── 4. La séance ─────────────────────────────────────────────────────────
  final q = composerAnglais(d, Random(5));
  final s = SeanceAnglais(q);
  ok(s.etape == EtapeCahier.dictee, 'commence par écrire');
  for (var i = 0; i < q.length; i++) {
    ok(!s.etoile1, 'pas d\'étoile avant la fin');
    s.motEcrit();
  }
  ok(s.etoile1 && s.etape == EtapeCahier.correction, 'étoile 1');
  s.basculerEntree(1);
  s.basculerEntree(2);
  s.basculerEntree(2);
  ok(s.rouges.length == 1 && s.rouges.single == q[1].ecrit,
      'l\'entrée entière devient rouge, dans la langue de l\'erreur : ${s.rouges}');
  s.correctionTerminee();
  ok(s.etape == EtapeCahier.aReecrire && !s.etoile2, 'réécriture');
  s.motReecrit();
  ok(s.etoile2, 'étoile 2');
  final sans = SeanceAnglais(q);
  for (var i = 0; i < q.length; i++) {
    sans.motEcrit();
  }
  sans.correctionTerminee();
  ok(sans.etoile2 && sans.rouges.isEmpty, 'sans mot rouge : étoile 2 aussi');
  final iceCream = s.phrases.indexWhere((p) => p.contains(' '));
  ok(iceCream >= 0 &&
          basculerRouge(s.phrases, const [], iceCream, 0,
                  decouper: s.decouper, grouper: s.grouper)
              .single == s.phrases[iceCream],
      'Papa vérifie : entrée entière');

  // ── 5. Conversion des anciennes étoiles d'anglais ────────────────────────
  final francais = DonneesDictees(convertieLe: 'T0');
  // Appareil 2.0.40 mis à jour : français déjà converti, anglais non.
  final avant = prog(
    etoiles: {fr: [true, false, false], en: [true, true, false]},
    dictees: francais,
  );
  final r1 = fusion(avant, null).fusionnee;
  ok(r1.etoiles[en]!.every((x) => !x), 'anglais converti');
  ok(r1.dictees.medailles[en]!.bronzeDejaFaite, 'Bronze « déjà faite »');
  ok(r1.etoiles[fr]![0], 'français jamais reconverti');
  ok(r1.dictees.medailles[fr] == null, 'pas de médaille offerte en français');
  ok(r1.dictees.estConvertieEn && r1.dictees.convertieLe == 'T0', 'marqueurs');

  // Une nouvelle étoile d'anglais n'est plus jamais reconvertie.
  final apres = prog(etoiles: {en: [true, false, false]}, dictees: r1.dictees);
  final r2 = fusion(apres, r1).fusionnee;
  ok(r2.etoiles[en]![0], 'nouvelle étoile gardée');

  // Appareil pas à jour (2.0.37 ou 2.0.40) qui renvoie d'anciennes étoiles :
  // le marqueur d'anglais est absent de son document.
  final ancien = prog(
    etoiles: {en: [true, true, true]},
    dictees: francais,
  );
  final r3 = fusion(apres, ancien).fusionnee;
  ok(r3.etoiles[en]!.toString() == '[true, false, false]',
      'les anciennes étoiles ne reviennent pas : ${r3.etoiles[en]}');
  ok(r3.dictees.estConvertieEn, 'marqueur rétabli');
  ok(fusion(apres, ancien).doitEnvoyer, 'document remis à jour');

  // Une 2.0.40 qui réécrit le document avec nos propres étoiles : pas de
  // Bronze offert.
  final echo = fusion(apres, prog(etoiles: apres.etoiles, dictees: francais));
  ok(echo.fusionnee.etoiles[en]![0], 'étoile gardée après un aller-retour');
  ok(echo.fusionnee.dictees.medailles[en]!.bronzeDejaFaite, 'Bronze conservé');
  final neuf = prog(
    etoiles: {en: [true, false, false]},
    dictees: const DonneesDictees(convertieLe: 'T0', convertieEnLe: 'T1'),
  );
  ok(
    fusion(neuf, prog(etoiles: neuf.etoiles, dictees: francais))
            .fusionnee
            .dictees
            .medailles[en] ==
        null,
    'aller-retour sans ancienne étoile : aucune médaille',
  );

  // Format : champ facultatif de plus, relu à l'identique et stable.
  final json = r3.toJsonString();
  ok(json.contains('"convertieEnLe"'), 'marqueur dans `dictees`');
  final relu = ProgressionSync.tryFromJsonString(json)!;
  ok(relu.toJsonString() == json, 'relu à l\'identique');
  ok(!fusion(relu, ProgressionSync.tryFromJsonString(json)).doitEnvoyer,
      'rien à renvoyer quand tout est pareil');
  ok(
    MedaillesDictee.lire(r3.dictees.medailles[en]!.ecrire())
        .a(MedailleDictee.bronze),
    'médaille relue',
  );

  stdout.writeln('OK : English test sur cahier ($_n vérifications)');
}
