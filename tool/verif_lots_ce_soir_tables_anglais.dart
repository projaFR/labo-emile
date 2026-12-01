// Sans Flutter : dart --enable-asserts --packages=.dart_tool/package_config.json tool/verif_lots_ce_soir_tables_anglais.dart
import 'dart:io';
import 'dart:math';

import 'package:myapp/logic/accueil_logic.dart';
import 'package:myapp/logic/ce_soir_logic.dart';
import 'package:myapp/logic/dictee_logic.dart';
import 'package:myapp/logic/memoire.dart';
import 'package:myapp/logic/renommage_logic.dart';
import 'package:myapp/logic/sync_logic.dart';
import 'package:myapp/logic/tables_logic.dart';
import 'package:myapp/models/lesson_model.dart';

LessonModel _lecon(
  String titre, {
  String? code,
  List<String> questions = const ['Q1'],
}) => LessonModel(
  titre: titre,
  code: code,
  astuces: [
    for (final q in questions) FlashcardModel(question: q, reponse: 'R'),
  ],
  exercices: const [],
  quiz: const [],
);

ProgressionSync _syncBase({
  List<EvaluationProgramme> evaluations = const [],
  ConfigTables? tablesConfig,
  String? resetLe,
  String modifieLe = '2026-12-01T10:00:00Z',
  Map<String, Renommage> renommages = const {},
}) => ProgressionSync(
  diamants: 10,
  diamantsModifieLe: modifieLe,
  resetLe: resetLe,
  etoiles: const {},
  cartesDiamant: const {},
  seanceVus: const {},
  memoireJson: Memoire().toJsonString(),
  evaluations: evaluations,
  tablesConfig: tablesConfig,
  renommages: renommages,
);

void main() {
  // ── Lot 1 : Ce soir & évaluations ──────────────────────────────────────────
  final plages = parserCodesCibles('G3-G5, Num 1-4 ; G4');
  assert(plages.length == 7);
  assert(plages.join(',') == 'G3,G4,G5,Num1,Num2,Num3,Num4');

  assert(extraireCodeDeLecon(_lecon('Les noms', code: 'G3')) == 'G3');
  assert(extraireCodeDeLecon(_lecon('Num 4 - Fractions')) == 'Num 4');
  assert(extraireCodeDeLecon(_lecon('Sans code')) == null);

  final auj = DateTime(2026, 12, 1);
  final lecons = [
    LeconRef('Français', _lecon('G3 - Les noms', questions: ['Nom ?'])),
    LeconRef(
      'Maths',
      _lecon('Num4 - Fractions', code: 'Num4', questions: ['Frac ?']),
    ),
    LeconRef('Histoire', _lecon('H1 - La Gaule', questions: ['Gaule ?'])),
  ];

  final evImminente = EvaluationProgramme(
    id: 'e1',
    date: '2026-12-03', // J+2
    cibles: const ['G3', 'Num4'],
    modifieLe: '2026-12-01T08:00:00Z',
  );
  final evLointaine = EvaluationProgramme(
    id: 'e2',
    date: '2026-12-05', // J+4
    cibles: const ['H1'],
    modifieLe: '2026-12-01T08:00:00Z',
  );
  final evPassee = EvaluationProgramme(
    id: 'e3',
    date: '2026-11-30', // J-1
    cibles: const ['H1'],
    modifieLe: '2026-12-01T08:00:00Z',
  );
  final evSupprimee = EvaluationProgramme(
    id: 'e4',
    date: '2026-12-02',
    cibles: const ['H1'],
    modifieLe: '2026-12-01T09:00:00Z',
    supprimee: true,
  );

  final imminentes = evaluationsImminentes(
    [evImminente, evLointaine, evPassee, evSupprimee],
    lecons,
    auj,
  );
  assert(imminentes.length == 1);
  assert(imminentes.first.evaluation.id == 'e1');
  assert(imminentes.first.joursRestants == 2);
  assert(imminentes.first.lecons.length == 2);

  final mem = Memoire(horloge: () => auj);
  final toutesQ = [for (final r in lecons) ...questionsDeLecon(r.lecon)];
  // Seule H1 est due ; G3 et Num4 ne sont pas encore vues (boîte 0) mais en
  // évaluation imminente.
  final qH1 = toutesQ.firstWhere((q) => q.lecon.titre == 'H1 - La Gaule');
  mem.enregistrer(qH1.cle, Resultat.rate); // retour = demain -> non due auj
  final memJ2 = Memoire(
    horloge: () => DateTime(2026, 12, 2),
    etats: mem.etats,
  );
  assert(
    choisirQuestionsRevisionAvecEvaluations(
          memoire: memJ2,
          toutesQuestions: toutesQ,
          lecons: lecons,
          evaluations: const [],
          aujourdhui: auj,
        ).length ==
        memJ2.dues(toutesQ).length,
  );
  final priorite = choisirQuestionsRevisionAvecEvaluations(
    memoire: memJ2,
    toutesQuestions: toutesQ,
    lecons: lecons,
    evaluations: [evImminente],
    aujourdhui: auj,
  );
  assert(priorite.length == 3);
  assert(priorite[0].lecon.titre != 'H1 - La Gaule');
  assert(priorite[1].lecon.titre != 'H1 - La Gaule');
  assert(priorite[2].lecon.titre == 'H1 - La Gaule');

  final evPlusRecente = evImminente.copyWith(
    date: '2026-12-04',
    modifieLe: '2026-12-01T10:00:00Z',
  );
  final evSupprEgalite = evPlusRecente.copyWith(supprimee: true);
  final fusEv = fusionnerEvaluations(
    [evImminente],
    [evPlusRecente, evSupprEgalite],
  );
  assert(fusEv.length == 1 && fusEv.first.supprimee == true);

  final evPourRenommage = EvaluationProgramme(
    id: 'e-ren',
    date: '2026-12-02',
    cibles: const ['Ancien nom'],
    modifieLe: '2026-12-01T08:00:00Z',
  );
  final resSyncEval = fusionnerProgression(
    _syncBase(
      evaluations: [evPourRenommage],
      renommages: {
        'Ancien nom': const Renommage('Nouveau nom', '2026-12-01T09:00:00Z'),
      },
    ),
    _syncBase(resetLe: '2026-12-01T12:00:00Z', modifieLe: '2026-12-01T12:00:00Z'),
    titresLecons: {'Nouveau nom'},
  );
  assert(resSyncEval.fusionnee.evaluations.single.cibles.single == 'Nouveau nom');

  // ── Lot 3 : Tables de multiplication ───────────────────────────────────────
  assert(cleFaitTable(3, 4) == cleFaitTable(4, 3));
  assert(cleFaitTable(7, 8) == cleFaitTable(8, 7));

  final seanceTables = composerSeanceTables(
    tablesPrincipales: [4],
    tablesRevision: [2, 3],
    memoire: Memoire(horloge: () => auj),
    rng: Random(42),
  );
  assert(seanceTables.length == 10);
  assert({for (final q in seanceTables) q.cle}.length == 10);
  assert(seanceTables.where((q) => !q.revision).length == 7);
  assert(seanceTables.where((q) => q.revision).length == 3);
  for (final q in seanceTables) {
    assert(q.reponse == q.a * q.b);
  }

  assert(indiceTable(2, 7).contains('double'));
  assert(indiceTable(4, 7).contains('double du double'));
  assert(indiceTable(5, 6).contains('0 ou par 5'));
  assert(indiceTable(9, 6).contains('10 × 6'));
  assert(indiceTable(10, 8).contains('0 à la fin'));
  assert(indiceTable(7, 8).contains('7 × 7 = 49'));

  final etatsTable3 = <String, EtatQuestion>{
    for (var i = 1; i <= 5; i++)
      cleFaitTable(3, i): const EtatQuestion(boite: 3, retour: '2026-12-10'),
  };
  final memTables = Memoire(horloge: () => auj, etats: etatsTable3);
  assert((maitriseTable(memTables, 3) - 0.5).abs() < 1e-9);
  assert(maitriseTable(memTables, 6) == 0);

  const cfgActive = ConfigTables(
    tableDuMoment: 4,
    tablesApprises: [2, 3],
    modifieLe: '2026-12-01T09:00:00Z',
  );
  const cfgEffacee = ConfigTables(
    tableDuMoment: 0,
    tablesApprises: [],
    modifieLe: '2026-12-01T10:00:00Z',
  );
  assert(!_syncBase(tablesConfig: const ConfigTables()).toJsonString().contains('tablesConfig'));
  assert(_syncBase(tablesConfig: cfgEffacee).toJsonString().contains('tablesConfig'));
  final resEff = fusionnerProgression(
    _syncBase(tablesConfig: cfgEffacee),
    _syncBase(tablesConfig: cfgActive),
  );
  assert(resEff.fusionnee.tablesConfig?.tableDuMoment == 0);
  assert(resEff.fusionnee.tablesConfig?.tablesApprises.isEmpty ?? false);

  // ── Lot 4 : English test du vendredi ───────────────────────────────────────
  assert(vendrediSuivant(DateTime(2026, 12, 1)) == DateTime(2026, 12, 4));
  assert(vendrediSuivant(DateTime(2026, 12, 4)) == DateTime(2026, 12, 11));

  final dFr = DicteeModel(
    langue: 'fr',
    ajoutee: '2026-12-01',
    mots: const [MotDictee(mot: 'le château', categorie: 'nom')],
  );
  final dEn = DicteeModel(
    langue: 'en',
    ajoutee: '2026-12-01',
    mots: const [
      MotDictee(
        mot: 'a bus',
        categorie: 'nom',
        traduction: 'un bus',
        emoji: '🚌',
      ),
    ],
  );
  assert(dateDuBilan(dFr) == DateTime(2026, 12, 7));
  assert(dateDuBilan(dEn) == DateTime(2026, 12, 4));

  const ancienMot = MotDictee(mot: 'a train', categorie: 'nom');
  assert(!ancienMot.toJson().containsKey('traduction'));
  assert(!ancienMot.toJson().containsKey('emoji'));
  final reluMot = MotDictee.tryFromJson({'mot': 'a train', 'categorie': 'nom'})!;
  assert(reluMot.traduction == '' && reluMot.emoji == '');

  final leconLocale = LessonModel(
    titre: 'Transports',
    dictee: dEn,
    astuces: const [],
    exercices: const [],
    quiz: const [],
  );
  final leconDistanteSansTrad = LessonModel(
    titre: 'Transports',
    dictee: const DicteeModel(
      langue: 'en',
      ajoutee: '2026-12-01',
      mots: [MotDictee(mot: 'a bus', categorie: 'nom')],
    ),
    astuces: const [],
    exercices: const [],
    quiz: const [],
  );
  final reprise = reprendreChampsDictee(leconLocale, leconDistanteSansTrad);
  assert(reprise.dictee!.mots.single.traduction == 'un bus');
  assert(reprise.dictee!.mots.single.emoji == '🚌');

  final refs = [
    LeconRef(
      'Français',
      LessonModel(
        titre: 'Dictée FR',
        dictee: dFr,
        astuces: const [],
        exercices: const [],
        quiz: const [],
      ),
    ),
    LeconRef('Anglais', leconLocale),
  ];
  assert(dicteeCouranteParLangue(refs, 'fr')!.lecon.titre == 'Dictée FR');
  assert(dicteeCouranteParLangue(refs, 'en')!.lecon.titre == 'Transports');

  stdout.writeln(
    'OK: toutes les assertions des lots 1, 3 et 4 ont reussi.',
  );
}
