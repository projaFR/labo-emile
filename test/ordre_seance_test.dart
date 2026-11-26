import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/logic/seance_logic.dart';
import 'package:myapp/models/lesson_model.dart';
import 'package:myapp/services/ordre_seance_service.dart';
import 'package:myapp/theme.dart';
import 'package:myapp/views/exercise_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final dix = List<int>.generate(10, (i) => i);
  String id(int i) => 'q$i';
  int palier(int i) => palierExercice(i, 10);

  test('trois paliers : 4, 3 et 3 exercices sur 10', () {
    expect([for (final i in dix) palier(i)], [0, 0, 0, 0, 1, 1, 1, 2, 2, 2]);
  });

  test("copie mélangée par palier, les faciles d'abord", () {
    final rng = Random(1);
    final ordres = <String>{};
    for (var n = 0; n < 50; n++) {
      final res = melangerSeance(dix, id: id, palier: palier, rng: rng);
      expect(res.toSet(), dix.toSet());
      final paliers = [for (final i in res) palier(i)];
      expect(paliers, [...paliers]..sort());
      ordres.add(res.join(','));
    }
    expect(ordres.length, greaterThan(40));
    expect(dix, [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]); // l'original ne bouge pas
  });

  test('autre premier élément à chaque séance', () {
    final rng = Random(2);
    for (final taille in [2, 3, 5, 10]) {
      final liste = List<int>.generate(taille, (i) => i);
      var avant = <String>[];
      for (var n = 0; n < 200; n++) {
        final ordre = melangerSeance(
          liste,
          id: id,
          precedent: avant,
          rng: rng,
        ).map(id).toList();
        if (avant.isNotEmpty) expect(ordre.first, isNot(avant.first));
        avant = ordre;
      }
    }
  });

  test('premier palier à un seul élément : la suite change quand même', () {
    final rng = Random(3);
    var avant = <String>[];
    for (var n = 0; n < 100; n++) {
      final ordre = melangerSeance(
        [0, 4, 5],
        id: id,
        palier: palier,
        precedent: avant,
        rng: rng,
      ).map(id).toList();
      expect(ordre.first, 'q0');
      expect(ordre, isNot(avant));
      avant = ordre;
    }
  });

  test('rien à changer : 0 ou 1 élément, ou un seul par palier', () {
    expect(melangerSeance(<int>[], id: id, precedent: ['q0']), isEmpty);
    expect(melangerSeance([0], id: id, precedent: ['q0']), [0]);
    expect(
      melangerSeance(
        [0, 4, 7],
        id: id,
        palier: palier,
        precedent: ['q0', 'q4', 'q7'],
      ),
      [0, 4, 7],
    );
  });

  test('le dernier ordre est retenu après un redémarrage', () async {
    SharedPreferences.setMockInitialValues({
      'ordre_dernier_essai': ['q1', 'q0'],
    });
    await OrdreSeance.charger();
    expect(OrdreSeance.melanger('essai', [0, 1], id: id, rng: Random(4)), [
      0,
      1,
    ]);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('ordre_dernier_essai'), ['q0', 'q1']);
  });

  testWidgets("l'ordre ne change pas quand l'écran est reconstruit", (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final lecon = LessonModel(
      titre: 'Ordre',
      astuces: const [],
      exercices: [
        for (var i = 0; i < 10; i++)
          ExerciseModel(
            question: 'Question $i',
            consigne: 'Réponds.',
            reponseAttendue: '$i',
            astuceErreur: 'Cherche.',
          ),
      ],
      quiz: const [],
    );
    Widget ecran(Color fond) => MaterialApp(
      theme: buildTheme(LaboColors.light),
      home: Scaffold(
        backgroundColor: fond,
        body: ExerciseView(
          lesson: lecon,
          onSuccess: () {},
          onFailure: () {},
          onPerfectScore: () {},
        ),
      ),
    );
    String affichee() => tester
        .widgetList<Text>(find.textContaining(RegExp(r'Question \d$')))
        .map((t) => t.data!)
        .join();

    await tester.pumpWidget(ecran(Colors.white));
    await tester.pumpAndSettle();
    final avant = affichee();
    // Le premier exercice vient du premier palier (les 4 premiers).
    expect(avant, matches(RegExp(r'^Question [0-3]$')));
    await tester.pumpWidget(ecran(Colors.black));
    await tester.pumpAndSettle();
    expect(affichee(), avant);
    expect(lecon.exercices.first.question, 'Question 0');
  });
}
