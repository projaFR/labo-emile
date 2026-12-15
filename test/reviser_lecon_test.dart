import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/logic/accueil_logic.dart';
import 'package:myapp/logic/memoire.dart';
import 'package:myapp/logic/reviser_lecon_logic.dart';
import 'package:myapp/models/lesson_model.dart';
import 'package:myapp/views/lecon_hub_screen.dart';

LessonModel lecon(int nbQuiz, {int nbCartes = 0, String titre = 'Leçon'}) =>
    LessonModel(
      titre: titre,
      astuces: [
        for (var i = 0; i < nbCartes; i++)
          FlashcardModel(question: 'c$i', reponse: 'r'),
      ],
      exercices: const [],
      quiz: [
        for (var i = 0; i < nbQuiz; i++)
          QuizModel(
            question: 'q$i',
            options: const ['a', 'b'],
            indexCorrect: 0,
          ),
      ],
    );

void main() {
  late DateTime maintenant;
  Memoire neuve() => Memoire(horloge: () => maintenant);
  setUp(() => maintenant = DateTime(2026, 12, 15, 9));

  test('priorité : ratées, puis jamais vues, puis le reste', () {
    final l = lecon(12);
    final qs = questionsDeLecon(l);
    final m = neuve();
    m.enregistrer(qs[5].cle, Resultat.rate);
    m.enregistrer(qs[9].cle, Resultat.rate);
    m.enregistrer(qs[0].cle, Resultat.premierCoup);
    final manche = choisirManche(memoire: m, lecon: l);
    expect(manche.length, 8);
    expect(manche[0].cle, isIn([qs[5].cle, qs[9].cle]));
    expect(manche[1].cle, isIn([qs[5].cle, qs[9].cle]));
    // Ensuite des questions jamais vues, pas celle déjà réussie.
    expect(manche.map((r) => r.cle), isNot(contains(qs[0].cle)));
  });

  test('sans doublon, même avec deux questions identiques', () {
    final l = LessonModel(
      titre: 'T',
      astuces: const [],
      exercices: const [],
      quiz: [
        for (var i = 0; i < 10; i++)
          QuizModel(
            question: 'q${i % 9}',
            options: const ['a', 'b'],
            indexCorrect: 0,
          ),
      ],
    );
    final m = neuve();
    for (final r in questionsDeLecon(l).take(4)) {
      m.enregistrer(r.cle, Resultat.rate);
    }
    final manche = choisirManche(memoire: m, lecon: l);
    expect(manche.map((r) => r.cle).toSet().length, manche.length);
    expect(manche.length, 8);
  });

  test('leçon courte : manche plus courte', () {
    final manche = choisirManche(memoire: neuve(), lecon: lecon(3));
    expect(manche.length, 3);
  });

  test('dues en retard avant les questions réussies pas encore dues', () {
    final l = lecon(10);
    final qs = questionsDeLecon(l);
    final m = neuve();
    for (final r in qs) {
      m.enregistrer(r.cle, Resultat.premierCoup);
    }
    maintenant = DateTime(2026, 12, 16, 9); // boîte 1 : tout est dû
    m.enregistrer(qs[0].cle, Resultat.premierCoup); // boîte 2, plus due
    final manche = choisirManche(memoire: m, lecon: l);
    expect(manche.length, 8);
    expect(manche.map((r) => r.cle), isNot(contains(qs[0].cle)));
  });

  test('enchaînement : « Encore 8 » prend d\'abord les pas encore revues', () {
    final l = lecon(20);
    final m = neuve();
    final vues = <String>{};
    final m1 = choisirManche(memoire: m, lecon: l, dejaVues: vues);
    vues.addAll(m1.map((r) => r.cle));
    for (final r in m1) {
      m.enregistrer(r.cle, Resultat.rate);
    }
    final m2 = choisirManche(memoire: m, lecon: l, dejaVues: vues);
    expect(m2.length, 8);
    expect(m2.map((r) => r.cle).toSet().intersection(vues), isEmpty);
    vues.addAll(m2.map((r) => r.cle));
    final m3 = choisirManche(memoire: m, lecon: l, dejaVues: vues);
    expect(m3.length, 8);
    final neuves = m3.where((r) => !vues.contains(r.cle)).length;
    expect(neuves, 4); // les 4 restantes d'abord, puis des déjà revues
    expect(m3.take(4).every((r) => !vues.contains(r.cle)), isTrue);
  });

  test('on peut toujours continuer quand tout a été revu', () {
    final l = lecon(10);
    final m = neuve();
    final vues = {for (final r in questionsDeLecon(l)) r.cle};
    expect(choisirManche(memoire: m, lecon: l, dejaVues: vues).length, 8);
  });

  test('bilan : compte les questions non ratées pendant la manche', () {
    final l = lecon(8);
    final m = neuve();
    final manche = choisirManche(memoire: m, lecon: l);
    final avant = {for (final r in manche) r.cle: 0};
    for (final r in manche.take(3)) {
      m.enregistrer(r.cle, Resultat.rate);
    }
    for (final r in manche.skip(3)) {
      m.enregistrer(r.cle, Resultat.premierCoup);
    }
    expect(compterBonnes(m, manche, avant), 5);
    expect(phraseBilan(0, 8), isNot(contains('rat')));
  });

  testWidgets('la page de la leçon a un gros bouton Réviser', (tester) async {
    final l = lecon(3);
    await tester.pumpWidget(
      MaterialApp(
        home: LeconHubScreen(
          lecon: LeconRef('Maths', l),
          etoiles: () => [false, false, false],
          maitrise: () => 0,
          nbARevoir: () => 0,
          lancer: (_, {required complet}) async {},
          memoire: neuve(),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('bouton_reviser')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('bouton_reviser')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('Question 1 / 3'), findsOneWidget);
  });
}
