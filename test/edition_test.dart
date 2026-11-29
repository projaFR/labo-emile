import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/data/database.dart';
import 'package:myapp/logic/edition_logic.dart';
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
import 'package:shared_preferences/shared_preferences.dart';

import 'dictee_exemple.dart';

const _titre = 'Num6';

LessonModel _lecon({
  String titre = _titre,
  List<String> astuces = const ['Le hibou', 'Le genou'],
}) => LessonModel(
  titre: titre,
  succes: '🦉 Hibou savant',
  astuces: [for (final a in astuces) FlashcardModel(question: a, reponse: 'R')],
  exercices: const [
    ExerciseModel(
      question: '2 x 3 = [?]',
      consigne: 'Calcule',
      reponseAttendue: '6',
      astuceErreur: 'Compte',
      reponsesAcceptees: ['six'],
      explication: 'Deux fois trois.',
    ),
  ],
  quiz: const [
    QuizModel(question: '5 x 5 ?', options: ['20', '25'], indexCorrect: 1),
  ],
);

String _cle(String texte, {String titre = _titre}) =>
    cleQuestion(titre, TypeQuestion.astuce, texte);

String _memoire(Map<String, int> boites) => Memoire(
  etats: {
    for (final e in boites.entries)
      e.key: EtatQuestion(boite: e.value, retour: '2026-12-01', reps: e.value),
  },
).toJsonString();

Map<String, dynamic> _json(LessonModel l) => {
  'matiere': 'Français',
  ...l.toJson(),
};

Map<TypeQuestion, List<int?>> _memesRangs(LessonModel l) => {
  TypeQuestion.astuce: [for (var i = 0; i < l.astuces.length; i++) i],
  TypeQuestion.exercice: [for (var i = 0; i < l.exercices.length; i++) i],
  TypeQuestion.quiz: [for (var i = 0; i < l.quiz.length; i++) i],
};

ProgressionSync _prog({
  Map<String, int> memoire = const {},
  List<String> masquees = const [],
  List<String> baseSupprimees = const [],
  Map<String, Correction> corrections = const {},
}) => ProgressionSync(
  diamants: 3,
  diamantsModifieLe: '2026-11-20T10:00:00.000Z',
  etoiles: const {},
  cartesDiamant: const {},
  seanceVus: const {},
  memoireJson: _memoire(memoire),
  questionsMasquees: masquees,
  leconsBaseSupprimees: baseSupprimees,
  corrections: corrections,
);

Memoire _lue(ProgressionSync p) => Memoire.lire(p.memoireJson).memoire;

Future<void> _preparer(WidgetTester tester, LessonModel l) async {
  SharedPreferences.setMockInitialValues({
    'parent_pin': '1234',
    'reglage_sons': false,
    'reglage_vibrations': false,
    'custom_lessons': jsonEncode({
      'Français': [l.toJson()],
    }),
    '${l.titre}_star_quiz': true,
    'memoire_v1': _memoire({_cle('Le hibou'): 4, _cle('Le genou'): 3}),
    'questions_masquees_v1': [_cle('Le hibou')],
  });
  await SettingsService().load();
  MemoireService().viderFileEcriture();
  await MemoireService().charger(forcer: true);
  await QuestionsMasqueesService().charger(forcer: true);
  tester.view.physicalSize = const Size(420, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(theme: buildTheme(LaboColors.light), home: const HomeScreen()),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Leçons'));
  await tester.pumpAndSettle();
}

Future<void> _toucher(WidgetTester tester, Finder f) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> _code(WidgetTester tester) async {
  await tester.enterText(find.byType(TextField).last, '1234');
  await tester.tap(find.text('VALIDER'));
  await tester.pumpAndSettle();
}

Future<void> _ouvrir(WidgetTester tester, String titre) async {
  final ligne = find.ancestor(
    of: find.text(titre),
    matching: find.byType(Card),
  );
  await _toucher(
    tester,
    find.descendant(of: ligne, matching: find.byTooltip('Modifier la leçon')),
  );
  await _code(tester);
}

Future<void> _saisir(WidgetTester tester, String cle, String texte) async {
  await tester.ensureVisible(find.byKey(Key(cle)));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(Key(cle)), texte);
  await tester.pumpAndSettle();
}

Future<void> _fin(WidgetTester tester) async {
  tester
      .state<NavigatorState>(find.byType(Navigator))
      .popUntil((r) => r.isFirst);
  await tester.pumpAndSettle(const Duration(seconds: 5));
}

void main() {
  group('clés des questions', () {
    test('faute corrigée et déplacement : la progression suit', () {
      final avant = _lecon();
      final apres = _lecon(astuces: ['Le genou', 'Le hibou !']);
      final c = changementsDeCles(
        avant,
        apres,
        origines: {
          ..._memesRangs(avant),
          TypeQuestion.astuce: [1, 0],
        },
      );
      expect(c, [(_cle('Le hibou'), _cle('Le hibou !'))]);
      final m = Memoire.lire(_memoire({_cle('Le hibou'): 4})).memoire;
      m.appliquerCorrections(c, clesDesLecons([apres]));
      expect(m.etat(_cle('Le hibou !'))!.boite, 4);
      expect(m.etat(_cle('Le hibou')), isNull);
    });

    test('repartir à zéro : ni progression ni masquage', () {
      final avant = _lecon();
      final apres = _lecon(astuces: ['Autre chose', 'Le genou']);
      final c = changementsDeCles(avant, apres, aZero: {_cle('Le hibou')});
      expect(c, [(_cle('Le hibou'), '')]);
      final presentes = clesDesLecons([apres]);
      final m = Memoire.lire(_memoire({_cle('Le hibou'): 4})).memoire;
      m.appliquerCorrections(c, presentes);
      expect(m.etats, isEmpty);
      expect(corrigerMasquees({_cle('Le hibou')}, c, presentes), isEmpty);
    });

    test('changement important : nombres ou texte très différent', () {
      expect(changementImportant('Le hibou', 'Le hibou.'), isFalse);
      expect(changementImportant('Un hibboux', 'Un hiboux'), isFalse);
      expect(changementImportant('2 x 3 = [?]', '2 x 4 = [?]'), isTrue);
      expect(changementImportant('Le hibou', 'La mer monte'), isTrue);
    });
  });

  group('validation', () {
    String? refus(Map<String, dynamic> j, [LessonModel? avant]) {
      final a = avant ?? _lecon();
      try {
        validerModification(j, a, _memesRangs(a));
        return null;
      } on FormatException catch (e) {
        return e.message;
      }
    }

    test('les leçons de base et une leçon inchangée passent', () {
      for (final liste in InitialDatabase.data.values) {
        for (final l in liste) {
          expect(refus(_json(l), l), isNull, reason: l.titre);
        }
      }
      expect(refus(_json(_lecon())), isNull);
    });

    test('tous les champs sont gardés', () {
      final res = validerModification(
        _json(_lecon()),
        _lecon(),
        _memesRangs(_lecon()),
      );
      expect(res.lecon.toJson(), _lecon().toJson());
    });

    test('messages désignant la question et le champ', () {
      Map<String, dynamic> j() =>
          jsonDecode(jsonEncode(_json(_lecon()))) as Map<String, dynamic>;
      final trous = j();
      trous['exercices'][0]['question'] = '[?] + [?]';
      expect(refus(trous), contains('Exercice n°1'));
      final reponse = j();
      reponse['exercices'][0]['reponseAttendue'] = '';
      expect(refus(reponse), contains('Réponse attendue'));
      final index = j();
      index['quiz'][0]['indexCorrect'] = -1;
      expect(refus(index), contains('Quiz n°1 : coche'));
      final qcm = j();
      qcm['exercices'][0]['options'] = ['4', '5'];
      expect(refus(qcm), contains('Options'));
      final vide = j();
      vide['astuces'][1]['reponse'] = ' ';
      expect(refus(vide), contains('Astuce n°2 : le champ « Verso »'));
    });

    test('deux questions identiques ou textes échangés : refusé', () {
      final identiques = _json(_lecon(astuces: ['Le hibou', 'Le hibou']));
      expect(refus(identiques), contains('même texte'));
      final echange = _json(_lecon(astuces: ['Le genou', 'Le hibou']));
      expect(refus(echange), contains('en deux fois'));
      // Supprimer une question et donner son texte à une autre.
      final avant = _lecon();
      expect(
        () => validerModification(
          _json(_lecon(astuces: ['Le hibou'])),
          avant,
          {
            ..._memesRangs(avant),
            TypeQuestion.astuce: [1],
          },
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('question supprimée'),
          ),
        ),
      );
      // Doublon déjà là à l'import : il ne bloque pas.
      final doublon = _lecon(astuces: ['A', 'A']);
      expect(refus(_json(doublon), doublon), isNull);
    });
  });

  group('synchro des questions corrigées', () {
    final apres = _lecon(astuces: ['Le hibou !', 'Le genou']);
    final corrections = {
      _cle('Le hibou'): Correction(
        _cle('Le hibou !'),
        '2026-11-25T10:00:00.000Z',
      ),
    };

    test('ancienne appli et autre appareil : migré, sans retour', () {
      // Firestore réécrit par une ancienne appli : sans `corrections`, avec
      // l'ancienne clé.
      final ancienne = _prog(
        memoire: {_cle('Le hibou'): 5},
        masquees: [_cle('Le hibou')],
      );
      final ici = _prog(
        memoire: {_cle('Le hibou !'): 2},
        corrections: corrections,
      );
      final res = fusionnerProgression(ici, ancienne, lecons: [apres]);
      expect(_lue(res.fusionnee).etat(_cle('Le hibou !'))!.boite, 5);
      expect(_lue(res.fusionnee).etat(_cle('Le hibou')), isNull);
      expect(res.fusionnee.questionsMasquees, [_cle('Le hibou !')]);
      expect(res.doitEnvoyer, isTrue);
      // Appareil qui n'a rien noté : il suit les corrections reçues.
      final relu = ProgressionSync.tryFromJsonString(
        res.fusionnee.toJsonString(),
      )!;
      final autre = fusionnerProgression(
        _prog(memoire: {_cle('Le hibou'): 3}),
        relu,
        lecons: [apres],
      );
      expect(_lue(autre.fusionnee).etats.keys, [_cle('Le hibou !')]);
      final encore = fusionnerProgression(
        autre.fusionnee,
        autre.fusionnee,
        lecons: [apres],
      );
      expect(encore.doitEnvoyer, isFalse);
      expect(encore.modifieLocalement, isFalse);
    });

    test('ancienne clé encore portée : rien ne bouge', () {
      final p = _prog(
        memoire: {_cle('Le hibou'): 3},
        corrections: corrections,
      );
      final res = fusionnerProgression(p, p, lecons: [_lecon()]);
      expect(_lue(res.fusionnee).etats.keys, [_cle('Le hibou')]);
    });

    test('chaîne A, B, C et retour à l\'ancien texte', () {
      const t1 = '2026-11-25T10:00:00.000Z';
      const t2 = '2026-11-25T11:00:00.000Z';
      expect(
        deplacementsSelon(
          const {'a': Correction('b', t1), 'b': Correction('c', t2)},
          {'c'},
        ),
        [('a', 'c'), ('b', 'c')],
      );
      const retour = {'a': Correction('b', t1), 'b': Correction('a', t2)};
      expect(deplacementsSelon(retour, {'a'}), [('b', 'a')]);
      // Leçon disparue : aucun aller-retour.
      expect(deplacementsSelon(retour, {}), [('b', 'a')]);
    });

    test('deux appareils : A en B ici, A en C là-bas', () {
      final f = fusionnerCorrections(
        const {'a': Correction('b', '2026-11-25T10:00:00.000Z')},
        const {'a': Correction('c', '2026-11-25T11:00:00.000Z')},
      );
      expect(f['a']!.vers, 'c');
      expect(f['b']!.vers, 'c');
      expect(deplacementsSelon(f, {'c'}), [('a', 'c'), ('b', 'c')]);
      // Une correction annulée n'entraîne rien.
      final annulee = fusionnerCorrections(
        const {'a': Correction('b', '2026-11-25T10:00:00.000Z')},
        const {'a': Correction('a', '2026-11-25T11:00:00.000Z')},
      );
      expect(annulee.keys, ['a']);
      expect(deplacementsSelon(annulee, {}), isEmpty);
    });

    test('leçon de base corrigée : l\'ancienne clé est suivie', () {
      final base = InitialDatabase.data['Français']!.single;
      final ancien = cleQuestion(base.titre, TypeQuestion.astuce, 'Hibou');
      final nouveau = cleQuestion(base.titre, TypeQuestion.astuce, 'Le hibou');
      final modifiee = LessonModel(
        titre: base.titre,
        astuces: const [FlashcardModel(question: 'Le hibou', reponse: 'R')],
        exercices: const [],
        quiz: const [],
      );
      final res = fusionnerProgression(
        _prog(memoire: {ancien: 4}),
        _prog(
          baseSupprimees: [base.titre],
          corrections: {
            ancien: Correction(nouveau, '2026-11-25T10:00:00.000Z'),
          },
        ),
        lecons: [modifiee],
        leconsBase: [base],
        titresBase: {base.titre},
      );
      expect(_lue(res.fusionnee).etat(nouveau)!.boite, 4);
      expect(_lue(res.fusionnee).etat(ancien), isNull);
    });

    test('renommage et nouvelle matière : un seul document actif', () {
      final ancienId = identifiantLeconSync('Maths', 'Num6');
      final neuf = _lecon(titre: 'Num7');
      final neufId = identifiantLeconSync('Mathématiques', 'Num7');
      // L'autre appareil a encore l'ancienne version.
      final res = fusionnerLecons(
        localesCustom: {
          'Maths': [_lecon()],
        },
        distantes: {
          ancienId: LeconSyncDistante(
            id: ancienId,
            matiere: 'Maths',
            lecon: null,
            modifieLe: '2026-11-25T10:00:00.000Z',
            supprimee: true,
          ),
          neufId: LeconSyncDistante(
            id: neufId,
            matiere: 'Mathématiques',
            lecon: neuf,
            modifieLe: '2026-11-25T10:00:00.000Z',
          ),
        },
        suppressionsLocales: const {},
        titresBase: const {},
      );
      expect(res.localesFusionnees.keys, ['Mathématiques']);
      expect(res.localesFusionnees.values.single.single.titre, 'Num7');
      expect(res.aEnvoyer, isEmpty);
    });

    test('la sauvegarde garde les corrections', () {
      final s = validerSauvegarde(
        construireSauvegarde({
          kCleCorrections: ecrireCorrections(corrections),
        }),
      );
      expect(lireCorrections(s.valeurs[kCleCorrections] as String).keys, [
        _cle('Le hibou'),
      ]);
    });
  });

  group('écran de modification', () {
    testWidgets('titre, faute et ordre : tout suit', (tester) async {
      await _preparer(tester, _lecon());
      await _ouvrir(tester, _titre);
      await _saisir(tester, 'titre_lecon', 'Num7');
      await _toucher(tester, find.byKey(const Key('section_astuce')));
      await _toucher(tester, find.text('Astuce n°1'));
      await _saisir(tester, 'astuce_0_question', 'Le hibou.');
      await _toucher(tester, find.byKey(const Key('descendre_astuce_0')));
      await _toucher(tester, find.byKey(const Key('enregistrer_lecon')));
      await _fin(tester);

      final prefs = await SharedPreferences.getInstance();
      final custom = jsonDecode(prefs.getString('custom_lessons')!) as Map;
      final l = [
        for (final j in custom['Français'] as List)
          LessonModel.fromJson(j as Map<String, dynamic>),
      ].singleWhere((l) => l.titre.startsWith('Num'));
      expect(l.titre, 'Num7');
      expect(
        [for (final a in l.astuces) a.question],
        ['Le genou', 'Le hibou.'],
      );
      expect(l.exercices.single.toJson(), _lecon().exercices.single.toJson());
      expect(l.succes, '🦉 Hibou savant');
      final m = Memoire.lire(prefs.getString('memoire_v1')).memoire;
      expect(m.etat(_cle('Le hibou.', titre: 'Num7'))!.boite, 4);
      expect(m.etat(_cle('Le genou', titre: 'Num7'))!.boite, 3);
      expect(m.etats.length, 2);
      expect(prefs.getStringList('questions_masquees_v1'), [
        _cle('Le hibou.', titre: 'Num7'),
      ]);
      expect(prefs.getBool('Num7_star_quiz'), isTrue);
      expect(prefs.getBool('${_titre}_star_quiz'), isNull);
      expect(
        lireRenommages(prefs.getString(kCleRenommages))[_titre]!.vers,
        'Num7',
      );
      expect(
        lireCorrections(
          prefs.getString(kCleCorrections),
        )[_cle('Le hibou')]!.vers,
        _cle('Le hibou.', titre: 'Num7'),
      );
    });

    testWidgets('ajouter une question de quiz et en supprimer une', (
      tester,
    ) async {
      await _preparer(tester, _lecon());
      await _ouvrir(tester, _titre);
      await _toucher(tester, find.byKey(const Key('section_quiz')));
      await _toucher(tester, find.byKey(const Key('ajouter_quiz')));
      await _saisir(tester, 'quiz_1_question', '2 + 2 ?');
      await _saisir(tester, 'quiz_1_options_0', '4');
      await _saisir(tester, 'quiz_1_options_1', '5');
      await _toucher(tester, find.byKey(const Key('quiz_1_correct_0')));
      await _toucher(tester, find.text('Quiz n°1'));
      await _toucher(tester, find.byKey(const Key('supprimer_quiz_0')));
      await _toucher(tester, find.byKey(const Key('enregistrer_lecon')));
      await _fin(tester);
      final prefs = await SharedPreferences.getInstance();
      final custom = jsonDecode(prefs.getString('custom_lessons')!) as Map;
      final quiz = (custom['Français'] as List).single['quiz'] as List;
      expect(quiz.single, {
        'question': '2 + 2 ?',
        'options': ['4', '5'],
        'indexCorrect': 0,
      });
    });

    testWidgets('LaTeX : enregistrer sans rien changer ne touche à rien', (
      tester,
    ) async {
      const phrase = r'Pour comparer $\frac{4}{7}$ et $\frac{2}{7}$ ?';
      const lecon = LessonModel(
        titre: _titre,
        astuces: [FlashcardModel(question: phrase, reponse: r'$\frac12$')],
        exercices: [
          ExerciseModel(
            question: phrase,
            consigne: 'Calcule',
            reponseAttendue: r'$\frac{4}{7}$',
            astuceErreur: r'\(\frac{1}{7}\)',
          ),
        ],
        quiz: [],
      );
      await _preparer(tester, lecon);
      final prefs = await SharedPreferences.getInstance();
      List<Object?> etat() => [
        jsonDecode(prefs.getString('custom_lessons')!)['Français']
            .where((l) => l['titre'] == _titre)
            .map((l) => LessonModel.fromJson(l).toJson())
            .toList()
            .toString(),
        prefs.getString('memoire_v1'),
        prefs.getString(kCleCorrections),
        prefs.getStringList('questions_masquees_v1'),
      ];
      final avant = etat();
      await _ouvrir(tester, _titre);
      await _toucher(tester, find.byKey(const Key('section_astuce')));
      await _toucher(tester, find.text('Astuce n°1'));
      // Le champ garde le texte enregistré.
      final champ = tester.widget<TextField>(
        find.byKey(const Key('astuce_0_question')),
      );
      expect(champ.controller!.text, phrase);
      await _toucher(tester, find.byKey(const Key('enregistrer_lecon')));
      expect(find.text('Repartir à zéro'), findsNothing);
      await _fin(tester);
      expect(etat(), avant);
    });

    testWidgets('annuler ne change rien et demande confirmation', (
      tester,
    ) async {
      await _preparer(tester, _lecon());
      final prefs = await SharedPreferences.getInstance();
      final avant = prefs.getString('custom_lessons');
      await _ouvrir(tester, _titre);
      await tester.tap(find.text('Annuler'));
      await tester.pumpAndSettle();
      expect(find.text('QUITTER'), findsNothing);
      await _ouvrir(tester, _titre);
      await _saisir(tester, 'titre_lecon', 'Num7');
      await tester.tap(find.text('Annuler'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('QUITTER'));
      await tester.pumpAndSettle();
      expect(find.text(_titre), findsOneWidget);
      expect(prefs.getString('custom_lessons'), avant);
      await _fin(tester);
    });

    testWidgets('titre pris refusé, champ vide, puis remise à zéro', (
      tester,
    ) async {
      await _preparer(tester, _lecon());
      await _ouvrir(tester, _titre);
      await _saisir(tester, 'titre_lecon', 'pluriel en -ou');
      await _toucher(tester, find.byKey(const Key('enregistrer_lecon')));
      expect(find.textContaining('porte déjà ce titre'), findsOneWidget);
      await _saisir(tester, 'titre_lecon', _titre);
      await _toucher(tester, find.byKey(const Key('section_astuce')));
      await _toucher(tester, find.text('Astuce n°1'));
      await _saisir(tester, 'astuce_0_question', '');
      await _toucher(tester, find.byKey(const Key('enregistrer_lecon')));
      expect(find.textContaining('Astuce n°1 : le champ'), findsOneWidget);
      await _saisir(tester, 'astuce_0_question', 'La mer monte vite');
      await _toucher(tester, find.byKey(const Key('enregistrer_lecon')));
      await _toucher(tester, find.text('Repartir à zéro'));
      await tester.tap(find.text('CONTINUER'));
      await tester.pumpAndSettle();
      await _fin(tester);
      final prefs = await SharedPreferences.getInstance();
      final m = Memoire.lire(prefs.getString('memoire_v1')).memoire;
      expect(m.etats.keys, [_cle('Le genou')]);
      expect(prefs.getStringList('questions_masquees_v1'), isNull);
    });

    testWidgets('page d\'une leçon : modifier la met à jour', (tester) async {
      await _preparer(tester, _lecon());
      await _toucher(tester, find.text(_titre));
      await _toucher(tester, find.byTooltip('Modifier la leçon'));
      await _code(tester);
      await _saisir(tester, 'titre_lecon', 'Num7');
      await _toucher(tester, find.byKey(const Key('enregistrer_lecon')));
      expect(find.text('Num7'), findsOneWidget);
      await _fin(tester);
    });

    testWidgets('dictée : matière, niveau et badge modifiables', (
      tester,
    ) async {
      await _preparer(tester, leconSintra());
      await _ouvrir(tester, kTitreSintra);
      expect(find.text('Modifier la dictée'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Badge : emoji puis nom'),
        '🏰 Château',
      );
      await _toucher(tester, find.byKey(const Key('enregistrer_dictee')));
      await _fin(tester);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('custom_lessons'), contains('🏰 Château'));
    });
  });
}
