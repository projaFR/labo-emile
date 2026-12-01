import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/logic/lecon_json_logic.dart';
import 'package:myapp/logic/parcours_logic.dart';
import 'package:myapp/logic/texte_maths.dart';
import 'package:myapp/models/lesson_model.dart';
import 'package:myapp/services/gemini_lecon_service.dart';
import 'package:myapp/theme.dart';
import 'package:myapp/views/exercise_view.dart';
import 'package:myapp/views/flashcards_view.dart';
import 'package:myapp/views/quiz_view.dart';
import 'package:myapp/widgets/texte_maths_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _phrase =
    r'Pour comparer $\frac{4}{7}$ et $\frac{2}{7}$, je regarde uniquement '
    'les numérateurs.';
const _a = r'$\frac{4}{7}$';
const _b = r'$\frac{2}{7}$';

/// Petit téléphone.
void _petitEcran(WidgetTester tester) {
  tester.view.physicalSize = const Size(320, 568);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> _montrer(WidgetTester tester, Widget vue) async {
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(LaboColors.light),
      home: Scaffold(body: vue),
    ),
  );
  await tester.pumpAndSettle();
}

Widget _exercice(ExerciseModel ex, void Function() succes) => ExerciseView(
  lesson: LessonModel(
    titre: 'Num 8',
    astuces: const [],
    exercices: [ex],
    quiz: const [],
  ),
  onSuccess: succes,
  onFailure: () {},
  onPerfectScore: () {},
);

Future<void> _toucher(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

/// Le widget qui affiche exactement [texte] (texte enregistré).
Finder _texte(String texte) =>
    find.byWidgetPredicate((w) => w is TexteMaths && w.texte == texte);

const _valider = '🚀 VALIDER MA RÉPONSE';

void main() {
  group('texte', () {
    test('la phrase de l\'iPad', () {
      expect(
        texteAffiche(_phrase),
        'Pour comparer 4/7 et 2/7, je regarde uniquement les numérateurs.',
      );
      expect(
        [
          for (final m in decouperFormules(_phrase))
            if (m.formule) m.texte,
        ],
        [r'\frac{4}{7}', r'\frac{2}{7}'],
      );
    });

    test('variantes', () {
      final cas = {
        r'\(\frac{4}{7}\)': '4/7',
        r'$\\frac{4}{7}$': '4/7',
        r'\frac{4}{7}': '4/7',
        r'$$\dfrac{4}{7}$$': '4/7',
        '\$\x0Crac{4}{7}\$': '4/7',
        '\$3 \times 4\$': '3 × 4',
        r'$12 \div 3$': '12 ÷ 3',
        r'$2 \le 3 \ge 1 \cdot 4$': '2 ≤ 3 ≥ 1 × 4',
        r'$\frac{\text{4}}{7}$': '4/7',
        r'$\frac{2+3}{7}$': '(2+3)/7',
        r'$2\frac{1}{3}$': '2 1/3',
        r'$\sqrt{9}$ et $3^2$': '√9 et 3²',
      };
      cas.forEach((brut, attendu) => expect(texteAffiche(brut), attendu));
    });

    test('un texte normal et un vrai dollar restent intacts', () {
      for (final t in [
        'Il a 5 \$ et elle a 3 \$.',
        r'Prix : $5 pour toi et $3 pour moi',
        '  Deux  espaces\net une ligne ',
        r'C:\dossier',
      ]) {
        expect(texteAffiche(t), t);
        expect(contientFormule(t), isFalse);
      }
      expect(
        texteAffiche(r'J’ai 3 $. Calcule $\frac{1}{2}$.'),
        r'J’ai 3 $. Calcule 1/2.',
      );
    });

    test('réponses en fraction', () {
      for (final saisi in ['4/7', ' 4 / 7 ', _a]) {
        expect(memeReponse(saisi, _a), isTrue, reason: saisi);
        expect(memeReponse(saisi, '4/7'), isTrue, reason: saisi);
      }
      expect(memeReponse('2/7', _a), isFalse);
    });

    test('trou dans une formule, récapitulatif', () {
      expect(
        sansTrouDansFormule(r'$\frac{[?]}{7}$ puis $\frac{1}{2}$'),
        r'[?]/7 puis $\frac{1}{2}$',
      );
      expect(texteCourt(_phrase), startsWith('Pour comparer 4/7 et 2/7'));
    });

    test('Gemini : barres obliques simples ou doublées dans le JSON', () {
      for (final barre in [r'\', r'\\']) {
        final json =
            '{"matiere":"Mathématiques","titre":"T","astuces":[{"question":'
            '"\$${barre}frac{4}{7} ${barre}times 2 ${barre}div 3 '
            '${barre}le 4 ${barre}cdot 5\$","reponse":"Ligne\\nsuite \\"x\\""}],'
            '"exercices":[],"quiz":[]}';
        final l = analyserJsonLecon(reparerEchappementsLatex(json)).lecon;
        expect(
          l.astuces.single.question,
          r'$\frac{4}{7} \times 2 \div 3 \le 4 \cdot 5$',
        );
        expect(l.astuces.single.reponse, 'Ligne\nsuite "x"');
      }
      final correct = jsonEncode({'a': 'é\t\n/ \\ "'});
      expect(reparerEchappementsLatex(correct), correct);
    });

    test('virgule {,} : affichée et tapée « 3,5 »', () {
      for (final t in [r'$3{,}5$', '3{,}5']) {
        expect(texteAffiche(t), '3,5');
        expect(memeReponse('3,5', t), isTrue);
      }
    });

    test('commandes à barre simple, vrais sauts de ligne gardés', () {
      for (final c in [
        'ne',
        'neq',
        'theta',
        'triangle',
        'textit',
        'notin',
        'underline',
        'uparrow',
        'tfrac',
        'boxed',
        'forall',
        'rho',
      ]) {
        final json = '{"a":"\$\\$c 2\$"}';
        expect(
          (jsonDecode(reparerEchappementsLatex(json)) as Map)['a'],
          '\$\\$c 2\$',
          reason: c,
        );
      }
      final correct = jsonEncode({
        'a':
            'un\nne pas\nnon\nnotre\néléphant\tton\ttexte\nOn\r\nfin '
            r'\frac \ne' '\u0001',
      });
      expect(reparerEchappementsLatex(correct), correct);
      const unicode = r'{"a":"é"}';
      expect(reparerEchappementsLatex(unicode), unicode);
    });

    test('dollars ordinaires', () {
      for (final t in ['5\$, 3\$', 'Prix : 5\$. Puis 3\$']) {
        expect(texteAffiche(t), t);
        expect(contientFormule(t), isFalse);
      }
    });

    test('la consigne Gemini demande des formules et des réponses simples', () {
      expect(kPromptSystemeGeminiLecon, contains(r'$\\frac{4}{7}$'));
      expect(kPromptSystemeGeminiLecon, contains('"4/7"'));
    });
  });

  group('affichage', () {
    testWidgets('sans formule : un Text ordinaire', (tester) async {
      await _montrer(tester, const TexteMaths('Il a 5 \$.'));
      final t = tester.widget<Text>(find.byType(Text));
      expect(t.data, 'Il a 5 \$.');
      expect(find.byType(Math), findsNothing);
    });

    testWidgets('la phrase de l\'iPad est dessinée', (tester) async {
      _petitEcran(tester);
      await _montrer(tester, const TexteMaths(_phrase));
      expect(find.byType(Math), findsNWidgets(2));
      expect(find.textContaining(r'\frac', findRichText: true), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('formule fausse ou trop longue : rien ne casse', (
      tester,
    ) async {
      _petitEcran(tester);
      await _montrer(
        tester,
        TexteMaths(
          'A \$\\frac{4}{\$ B \$\\inconnue{2}\$ '
          'C \$${List.filled(30, '12345').join('+')}\$',
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.textContaining(r'\inconnue'), findsOneWidget);
    });

    testWidgets('vrai/faux', (tester) async {
      _petitEcran(tester);
      var succes = 0;
      await _montrer(
        tester,
        _exercice(
          const ExerciseModel(
            question: _phrase,
            consigne: 'Vrai ou faux ?',
            typeExplicite: 'vraiFaux',
            options: ['Vrai', 'Faux'],
            reponseAttendue: 'Vrai',
            astuceErreur: 'Compare $_a',
            explication: '$_a > $_b',
          ),
          () => succes++,
        ),
      );
      expect(find.byType(Math), findsNWidgets(2));
      await _toucher(tester, find.text('Vrai'));
      await _toucher(tester, find.text(_valider));
      expect(succes, 1);
      expect(find.byType(Math), findsNWidgets(4));
      expect(tester.takeException(), isNull);
    });

    testWidgets('réponse à taper : « 4/7 » au pavé maths pour une réponse en LaTeX', (
      tester,
    ) async {
      for (final ex in const [
        ExerciseModel(
          question: '$_b + $_b = [?]',
          consigne: 'Calcule',
          reponseAttendue: _a,
          astuceErreur: '',
        ),
        ExerciseModel(
          question: '[?] et [?]',
          consigne: 'Écris',
          reponsesMultiples: [_a, _b],
          astuceErreur: '',
        ),
      ]) {
        var succes = 0;
        await _montrer(tester, _exercice(ex, () => succes++));
        final champs = find.byType(TextField);
        expect(find.byKey(const Key('pave_maths_exercice')), findsOneWidget);
        expect(tester.widget<TextField>(champs.first).readOnly, isTrue);
        expect(
          tester.widget<TextField>(champs.first).keyboardType,
          TextInputType.none,
        );
        await _toucher(tester, find.byKey(const Key('touche_4')));
        await _toucher(tester, find.byKey(const Key('touche_signe_/')));
        await _toucher(tester, find.byKey(const Key('touche_7')));
        await _toucher(tester, find.byKey(const Key('pave_valider')));
        if (ex.reponsesMultiples.isNotEmpty) {
          await _toucher(tester, find.byKey(const Key('touche_2')));
          await _toucher(tester, find.byKey(const Key('touche_signe_/')));
          await _toucher(tester, find.byKey(const Key('touche_7')));
          await _toucher(tester, find.byKey(const Key('pave_valider')));
        }
        expect(succes, 1);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('QCM : options dessinées, bonne réponse reconnue', (
      tester,
    ) async {
      _petitEcran(tester);
      var succes = 0;
      await _montrer(
        tester,
        _exercice(
          const ExerciseModel(
            question: 'La plus grande ? [?]',
            consigne: 'Choisis',
            options: [_a, _b, r'$\frac{1}{7}$', r'$\frac{3}{7}$'],
            reponseAttendue: '4/7',
            astuceErreur: '',
          ),
          () => succes++,
        ),
      );
      await _toucher(tester, _texte(_a));
      await _toucher(tester, find.text(_valider));
      expect(succes, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ordre', (tester) async {
      _petitEcran(tester);
      var succes = 0;
      await _montrer(
        tester,
        _exercice(
          const ExerciseModel(
            question: 'Du plus petit au plus grand',
            consigne: 'Range',
            typeExplicite: 'ordre',
            reponsesMultiples: [r'$\frac{1}{7}$', _b, _a],
            astuceErreur: '',
          ),
          () => succes++,
        ),
      );
      for (final t in [r'$\frac{1}{7}$', _b, _a]) {
        await _toucher(tester, _texte(t).last);
      }
      await _toucher(tester, find.text(_valider));
      expect(succes, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('relier', (tester) async {
      _petitEcran(tester);
      var succes = 0;
      await _montrer(
        tester,
        _exercice(
          const ExerciseModel(
            question: 'Relie',
            consigne: 'Relie',
            typeExplicite: 'association',
            options: [_a, _b],
            reponsesMultiples: ['quatre septièmes', 'deux septièmes'],
            astuceErreur: '',
          ),
          () => succes++,
        ),
      );
      await _toucher(tester, _texte(_a));
      await _toucher(tester, find.text('quatre septièmes'));
      await _toucher(tester, _texte(_b));
      await _toucher(tester, find.text('deux septièmes'));
      await _toucher(tester, find.text(_valider));
      expect(succes, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('classer', (tester) async {
      _petitEcran(tester);
      var succes = 0;
      const grand = r'plus de $\frac{1}{2}$';
      const petit = r'moins de $\frac{1}{2}$';
      await _montrer(
        tester,
        _exercice(
          const ExerciseModel(
            question: 'Classe',
            consigne: 'Range',
            typeExplicite: 'classement',
            options: [_a, _b],
            reponsesMultiples: [grand, petit],
            astuceErreur: '',
          ),
          () => succes++,
        ),
      );
      await _toucher(tester, _texte(_a));
      await _toucher(tester, _texte(grand));
      await _toucher(tester, _texte(_b));
      await _toucher(tester, _texte(petit));
      await _toucher(tester, find.text(_valider));
      expect(succes, 1);
      expect(tester.takeException(), isNull);
    });

    const risques = [
      r'$\widehat{ABC}$',
      r'$\overline{AB}$',
      r'$\boxed{12}$',
      r'$\vec{u}$',
      r'$\underline{mot}$',
      r'$\cancel{3}$',
      r'$\sqrt{9}$',
      r'$\left(\frac{1}{2}\right)$',
      r'$\xrightarrow{+2}$',
      r'$\frac{\overline{AB}}{2}$',
    ];

    for (final type in ['ordre', 'classement']) {
      testWidgets('$type : aucune formule ne casse les puces', (tester) async {
        for (final f in [...risques, _a]) {
          var succes = 0;
          const autre = r'$\frac{1}{7}$';
          final ordre = type == 'ordre';
          await _montrer(
            tester,
            _exercice(
              ExerciseModel(
                question: 'Range $f',
                consigne: 'Range $f',
                typeExplicite: type,
                options: ordre ? const [] : [f, autre],
                reponsesMultiples: ordre ? [f, autre] : [f, 'autre'],
                astuceErreur: '',
              ),
              () => succes++,
            ),
          );
          expect(tester.takeException(), isNull, reason: f);
          if (ordre) {
            await _toucher(tester, _texte(f).last);
            // La puce placée.
            expect(tester.getSize(_texte(f).first).width, greaterThan(5));
            await _toucher(tester, _texte(autre).last);
          } else {
            expect(tester.getSize(_texte(f).last).width, greaterThan(5));
            await _toucher(tester, _texte(f).last);
            await _toucher(tester, _texte(f).first);
            await _toucher(tester, _texte(autre).last);
            await _toucher(tester, _texte('autre'));
          }
          expect(tester.takeException(), isNull, reason: f);
          await _toucher(tester, find.text(_valider));
          expect(succes, 1, reason: f);
          expect(tester.takeException(), isNull, reason: f);
          await tester.pumpWidget(const SizedBox());
        }
      });
    }

    testWidgets('taille intrinsèque : puces et boutons', (tester) async {
      for (final f in [
        ...risques,
        _a,
        r'$2\frac{1}{3} \times 3{,}5 \ne 4^2 \neq x_1 \notin \triangle$',
        r'$\theta \le \pi \approx \text{été} \to \cdots 90^\circ \angle$',
        r'$\binom{4}{2} \begin{matrix}1&2\\3&4\end{matrix}$',
        r'$é \dot{a} \hat{b} \overbrace{ab} \fbox{a} \not= \dfrac{1}{2}$',
      ]) {
        await _montrer(
          tester,
          Center(
            child: IntrinsicWidth(
              child: IntrinsicHeight(
                child: Column(
                  children: [
                    ActionChip(label: TexteMaths(f), onPressed: () {}),
                    InputChip(label: TexteMaths(f), onPressed: () {}),
                    ChoiceChip(label: TexteMaths(f), selected: true),
                    OutlinedButton(onPressed: () {}, child: TexteMaths(f)),
                  ],
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull, reason: f);
        expect(
          tester.getSize(find.byType(TexteMaths).first).width,
          greaterThan(5),
          reason: f,
        );
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('hors des puces, tout reste dessiné', (tester) async {
      await _montrer(
        tester,
        const TexteMaths(r'$\widehat{ABC}$ $\sqrt{9}$', dessinerTout: true),
      );
      expect(find.byType(Math), findsNWidgets(2));
      expect(tester.takeException(), isNull);
      await _montrer(tester, const TexteMaths(r'$\widehat{ABC}$'));
      expect(find.byType(Math), findsNothing);
      expect(find.textContaining('∠ABC', findRichText: true), findsOneWidget);
    });

    testWidgets('leçon collée à la main : réparée', (tester) async {
      LeconImportee? res;
      res = analyserJsonLecon(
        reparerEchappementsLatex(
          r'{"matiere":"M","titre":"T","astuces":[{"question":"$1 \ne 2$",'
          r'"reponse":"Oui\nnon"}],"exercices":[],"quiz":[]}',
        ),
      );
      expect(res.lecon.astuces.single.question, r'$1 \ne 2$');
      expect(res.lecon.astuces.single.reponse, 'Oui\nnon');
    });

    testWidgets('cartes et quiz', (tester) async {
      _petitEcran(tester);
      const lecon = LessonModel(
        titre: 'Num 8',
        astuces: [FlashcardModel(question: _phrase, reponse: _a)],
        exercices: [],
        quiz: [
          QuizModel(question: _phrase, options: [_a, _b], indexCorrect: 0),
        ],
      );
      await _montrer(
        tester,
        FlashcardsView(
          lesson: lecon,
          onDiamondEarned: () {},
          onLessonCompleted: () {},
        ),
      );
      expect(find.byType(Math), findsNWidgets(2));
      expect(tester.takeException(), isNull);
      await _montrer(
        tester,
        QuizView(
          lesson: lecon,
          surFin: () {},
          onSuccess: (_) {},
          onFailure: () {},
          onPerfectQuiz: () {},
        ),
      );
      expect(find.byType(Math), findsNWidgets(4));
      await _toucher(tester, _texte(_a));
      expect(find.text('✅ Bonne réponse !'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
