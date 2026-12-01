import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/logic/accueil_logic.dart';
import 'package:myapp/logic/ce_soir_logic.dart';
import 'package:myapp/logic/memoire.dart';
import 'package:myapp/logic/renommage_logic.dart';
import 'package:myapp/logic/sauvegarde.dart';
import 'package:myapp/logic/sync_logic.dart';
import 'package:myapp/models/lesson_model.dart';
import 'package:myapp/services/memoire_service.dart';
import 'package:myapp/services/questions_masquees_service.dart';
import 'package:myapp/services/settings_service.dart';
import 'package:myapp/theme.dart';
import 'package:myapp/views/home_screen.dart';
import 'package:myapp/views/parent_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  renommages: renommages,
);

void main() {
  group('codes et plages', () {
    test('parserCodesCibles étend les plages et nettoie les doublons', () {
      expect(parserCodesCibles('G3-G5'), ['G3', 'G4', 'G5']);
      expect(parserCodesCibles('Num 1-4, G6'), [
        'Num1',
        'Num2',
        'Num3',
        'Num4',
        'G6',
      ]);
      expect(parserCodesCibles('G3 ; G4 + G3'), ['G3', 'G4']);
      expect(parserCodesCibles('G3 Num4'), ['G3', 'Num4']);
      // Garde contre les plages inversées ou trop grandes
      expect(parserCodesCibles('G5-G3'), ['G5-G3']);
      expect(parserCodesCibles('G1-G25'), ['G1-G25']);
      expect(parserCodesCibles('Le pluriel des noms'), [
        'Le pluriel des noms',
      ]);
    });

    test('extraireCodeDeLecon et rapprochement', () {
      final l1 = _lecon('Les déterminants', code: 'G 3');
      final l2 = _lecon('G4 - Les pronoms');
      final l3 = _lecon('Les fractions');
      expect(extraireCodeDeLecon(l1), 'G 3');
      expect(extraireCodeDeLecon(l2), 'G4');
      expect(extraireCodeDeLecon(l3), isNull);

      final refs = [
        LeconRef('Français', l1),
        LeconRef('Français', l2),
        LeconRef('Maths', l3),
      ];
      const eval = EvaluationProgramme(
        id: 'e1',
        date: '2026-12-03',
        cibles: ['G3', 'G4', 'G5'],
        modifieLe: '2026-12-01T10:00:00Z',
      );
      expect(
        leconsPourEvaluation(eval, refs).map((r) => r.lecon.titre),
        ['Les déterminants', 'G4 - Les pronoms'],
      );
      expect(codesManquantsEvaluation(eval, refs), ['G5']);
    });
  });

  group('fenêtre J-3..J-0 et priorisation révision', () {
    final auj = DateTime(2026, 12, 1);

    test('evaluationsImminentes ne garde que J-0 à J-3', () {
      final evals = [
        const EvaluationProgramme(
          id: 'passee',
          date: '2026-11-30',
          cibles: ['G3'],
          modifieLe: 't',
        ),
        const EvaluationProgramme(
          id: 'loin',
          date: '2026-12-06',
          cibles: ['G3'],
          modifieLe: 't',
        ),
        const EvaluationProgramme(
          id: 'demain',
          date: '2026-12-02',
          cibles: ['G4'],
          modifieLe: 't',
        ),
        const EvaluationProgramme(
          id: 'aujourdhui',
          date: '2026-12-01',
          cibles: ['G3'],
          modifieLe: 't',
        ),
        const EvaluationProgramme(
          id: 'suppr',
          date: '2026-12-02',
          cibles: ['G3'],
          modifieLe: 't',
          supprimee: true,
        ),
      ];
      final im = evaluationsImminentes(evals, const [], auj);
      expect(im.map((e) => e.evaluation.id), ['aujourdhui', 'demain']);
      expect(im[0].joursRestants, 0);
      expect(im[1].joursRestants, 1);
      expect(libelleEcheance(0), "Aujourd'hui !");
      expect(libelleEcheance(1), 'Demain');
      expect(libelleEcheance(3), 'Dans 3 jours');
    });

    test('choisirQuestionsRevisionAvecEvaluations priorise les évaluations', () {
      var now = auj;
      final mem = Memoire(horloge: () => now);
      final lEval = _lecon('G3 - Le nom', code: 'G3', questions: ['EvalQ1', 'EvalQ2']);
      final lAutre = _lecon('Num1 - Les nombres', code: 'Num1', questions: ['AutreQ1']);
      final refs = [LeconRef('Français', lEval), LeconRef('Maths', lAutre)];
      final questions = [...questionsDeLecon(lEval), ...questionsDeLecon(lAutre)];

      // AutreQ1 est due aujourd'hui ; EvalQ1 est en boîte 1 mais pas encore due ;
      // EvalQ2 est jamais vue.
      mem.enregistrer(questions[2].cle, Resultat.rate); // AutreQ1 retour = demain
      now = DateTime(2026, 12, 2);
      mem.enregistrer(questions[0].cle, Resultat.premierCoup); // EvalQ1 retour = 2026-12-03

      // Sans évaluation imminente : uniquement les dues (AutreQ1).
      final sansEval = choisirQuestionsRevisionAvecEvaluations(
        memoire: mem,
        toutesQuestions: questions,
        lecons: refs,
        evaluations: const [],
        aujourdhui: now,
      );
      expect(sansEval.map((q) => q.cle), [questions[2].cle]);

      // Avec évaluation sur G3 le 2026-12-04 : EvalQ2 (jamais vue) + EvalQ1
      // passent avant AutreQ1.
      const eval = EvaluationProgramme(
        id: 'e1',
        date: '2026-12-04',
        cibles: ['G3'],
        modifieLe: 't',
      );
      final avecEval = choisirQuestionsRevisionAvecEvaluations(
        memoire: mem,
        toutesQuestions: questions,
        lecons: refs,
        evaluations: const [eval],
        aujourdhui: now,
      );
      expect(
        avecEval.map((q) => q.cle).toList(),
        [questions[1].cle, questions[0].cle, questions[2].cle],
      );
    });
  });

  group('sauvegarde et synchronisation des évaluations', () {
    test('fusionnerEvaluations garde la plus récente et propage suppression', () {
      const a = EvaluationProgramme(
        id: 'e1',
        date: '2026-12-04',
        cibles: ['G3'],
        modifieLe: '2026-12-01T08:00:00Z',
      );
      const b = EvaluationProgramme(
        id: 'e1',
        date: '2026-12-04',
        cibles: ['G3'],
        modifieLe: '2026-12-01T09:00:00Z',
        supprimee: true,
      );
      const c = EvaluationProgramme(
        id: 'e2',
        date: '2026-12-05',
        cibles: ['Num4'],
        modifieLe: '2026-12-01T08:30:00Z',
      );
      final f = fusionnerEvaluations([a], [b, c]);
      expect(f.length, 2);
      expect(f.first.id, 'e1');
      expect(f.first.supprimee, isTrue);
      expect(f.last.id, 'e2');
    });

    test('fusionnerProgression conserve évaluations sur reset et suit renommage', () {
      const e = EvaluationProgramme(
        id: 'e1',
        date: '2026-12-04',
        cibles: ['AncienTitre'],
        modifieLe: '2026-12-01T08:00:00Z',
      );
      final loc = _syncBase(
        evaluations: const [e],
        renommages: {
          'AncienTitre': const Renommage('NouveauTitre', '2026-12-01T10:00:00Z'),
        },
      );
      final resetDist = _syncBase(
        resetLe: '2026-12-01T12:00:00Z',
        modifieLe: '2026-12-01T12:00:00Z',
      );
      final res = fusionnerProgression(loc, resetDist);
      expect(res.fusionnee.evaluations.single.cibles, ['NouveauTitre']);
      // Sans évaluation, le JSON est identique (rétrocompatible).
      final vide = _syncBase();
      expect(vide.toJsonString().contains('evaluations'), isFalse);
    });

    test('sauvegarde inclut evaluations_v1 et refuse un JSON corrompu', () async {
      final evals = ecrireEvaluations(const [
        EvaluationProgramme(
          id: 'e1',
          date: '2026-12-04',
          cibles: ['G3'],
          modifieLe: '2026-12-01T08:00:00Z',
        ),
      ]);
      SharedPreferences.setMockInitialValues({
        kCleEvaluations: evals,
      });
      final prefs = await SharedPreferences.getInstance();
      final sauve = await sauvegardeActuelle(prefs);
      final valide = validerSauvegarde(sauve);
      expect(lireEvaluations(valide.valeurs[kCleEvaluations] as String).length, 1);

      expect(
        () => validerSauvegarde(
          jsonEncode({
            'sauvegardeVersion': 1,
            'prefs': {kCleEvaluations: '{"pas":"liste"}'},
          }),
        ),
        throwsFormatException,
      );
    });
  });

  group('widgets Ce soir et évaluations', () {
    testWidgets('ParentView ajoute et supprime une évaluation, HomeScreen l\'affiche', (
      tester,
    ) async {
      final auj = DateTime(2026, 12, 1);
      final l = _lecon('G3 - Les noms', code: 'G3', questions: ['Un nom ?']);
      SharedPreferences.setMockInitialValues({
        'parent_pin': '1234',
        'reglage_sons': false,
        'reglage_vibrations': false,
        'custom_lessons': jsonEncode({
          'Français': [l.toJson()],
        }),
      });
      await SettingsService().load();
      await MemoireService().charger(forcer: true);
      await QuestionsMasqueesService().charger(forcer: true);
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(LaboColors.light),
          home: HomeScreen(horloge: () => auj),
        ),
      );
      await tester.pumpAndSettle();

      // Aller dans Leçons -> Espace Parent
      await tester.tap(find.text('Leçons'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Espace Parent'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '1234');
      await tester.tap(find.text('VALIDER'));
      await tester.pumpAndSettle();

      expect(find.byType(ParentView), findsOneWidget);
      final btnAjouter = find.byKey(const Key('ajouter_evaluation'));
      await tester.ensureVisible(btnAjouter);
      await tester.tap(btnAjouter);
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('eval_codes')), 'G3');
      await tester.tap(find.byKey(const Key('eval_enregistrer')));
      await tester.pumpAndSettle();

      expect(find.text('Leçons : G3 - Les noms'), findsOneWidget);

      // Fermer le panneau parent et revenir à Aujourd'hui
      Navigator.of(tester.element(find.byType(ParentView))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Aujourd\'hui'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('bandeau_ce_soir')), findsOneWidget);
      expect(find.textContaining('Évaluation'), findsOneWidget);
      expect(find.text('Réviser pour l\'évaluation'), findsOneWidget);

      // Lancer la révision dédiée à l'évaluation puis revenir
      await tester.tap(find.text('Réviser pour l\'évaluation'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Un nom ?'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Supprimer l'évaluation depuis l'Espace Parent et vérifier sa disparition
      await tester.tap(find.text('Leçons'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Espace Parent'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '1234');
      await tester.tap(find.text('VALIDER'));
      await tester.pumpAndSettle();

      final btnSuppr = find.byTooltip('Supprimer cette évaluation');
      await tester.ensureVisible(btnSuppr);
      await tester.tap(btnSuppr);
      await tester.pumpAndSettle();
      expect(find.text('Aucune évaluation programmée.'), findsOneWidget);

      Navigator.of(tester.element(find.byType(ParentView))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Aujourd\'hui'));
      await tester.pumpAndSettle();
      expect(find.text('Réviser pour l\'évaluation'), findsNothing);
    });
  });
}
