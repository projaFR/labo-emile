import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/models/lesson_model.dart';
import 'package:myapp/theme.dart';
import 'package:myapp/views/exercise_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _tap(WidgetTester tester, Key key) async {
  final f = find.byKey(key);
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('exercice à 2 trous : taper 10 puis 4 via le pavé maths', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    const lecon = LessonModel(
      titre: 'Multiplications',
      astuces: [],
      exercices: [
        ExerciseModel(
          question: '14 x 4 = ([?] x 4) + ([?] x 4)',
          consigne: 'Décompose 14 :',
          reponsesMultiples: ['10', '4'],
          astuceErreur: '14 = 10 + 4.',
        ),
      ],
      quiz: [],
    );

    var succes = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(LaboColors.light),
        home: Scaffold(
          body: ExerciseView(
            lesson: lecon,
            onSuccess: () => succes++,
            onFailure: () {},
            onPerfectScore: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final champs = find.byType(TextField);
    expect(champs, findsNWidgets(2));
    expect(find.byKey(const Key('pave_maths_exercice')), findsOneWidget);
    expect(tester.widget<TextField>(champs.first).readOnly, isTrue);
    expect(
      tester.widget<TextField>(champs.first).keyboardType,
      TextInputType.none,
    );

    await _tap(tester, const Key('touche_1'));
    await _tap(tester, const Key('touche_0'));
    await _tap(tester, const Key('pave_valider'));
    await _tap(tester, const Key('touche_4'));
    await _tap(tester, const Key('pave_valider'));

    expect(succes, 1);
    expect(find.text('Bravo ! 🎉'), findsOneWidget);
  });

  testWidgets('question numérique sans [?] : affiche 1 champ et valide au pavé', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    const lecon = LessonModel(
      titre: 'Solides',
      astuces: [],
      exercices: [
        ExerciseModel(
          question: 'Combien de faces possède un cube ?',
          consigne: 'Écris le nombre de faces.',
          reponseAttendue: '6',
          astuceErreur: 'Compte toutes les faces.',
        ),
      ],
      quiz: [],
    );

    var succes = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(LaboColors.light),
        home: Scaffold(
          body: ExerciseView(
            lesson: lecon,
            onSuccess: () => succes++,
            onFailure: () {},
            onPerfectScore: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final champs = find.byType(TextField);
    expect(champs, findsOneWidget);
    expect(find.byKey(const Key('pave_maths_exercice')), findsOneWidget);

    await _tap(tester, const Key('touche_6'));
    await _tap(tester, const Key('pave_valider'));

    expect(succes, 1);
    expect(find.text('Bravo ! 🎉'), findsOneWidget);
  });

  testWidgets('saisieMot : garde le clavier texte sans pavé maths', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    const lecon = LessonModel(
      titre: 'Pluriel -ou',
      astuces: [],
      exercices: [
        ExerciseModel(
          typeExplicite: 'saisieMot',
          question: 'Des [?] (hibou)',
          consigne: 'Écris le mot au pluriel :',
          reponseAttendue: 'hiboux',
          astuceErreur: 'Il prend un -x.',
        ),
      ],
      quiz: [],
    );

    var succes = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(LaboColors.light),
        home: Scaffold(
          body: ExerciseView(
            lesson: lecon,
            onSuccess: () => succes++,
            onFailure: () {},
            onPerfectScore: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final champs = find.byType(TextField);
    expect(champs, findsOneWidget);
    expect(find.byKey(const Key('pave_maths_exercice')), findsNothing);
    expect(tester.widget<TextField>(champs.first).readOnly, isFalse);

    await tester.enterText(champs.first, 'hiboux');
    await tester.tap(find.text('🚀 VALIDER MA RÉPONSE'));
    await tester.pumpAndSettle();

    expect(succes, 1);
    expect(find.text('Bravo ! 🎉'), findsOneWidget);
  });
}
