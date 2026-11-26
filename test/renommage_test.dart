import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/logic/correction_logic.dart';
import 'package:myapp/logic/dictee_logic.dart';
import 'package:myapp/logic/lecon_json_logic.dart';
import 'package:myapp/logic/memoire.dart';
import 'package:myapp/logic/renommage_logic.dart';
import 'package:myapp/logic/sauvegarde.dart';
import 'package:myapp/logic/sync_logic.dart';
import 'package:myapp/models/lesson_model.dart';
import 'package:myapp/services/memoire_service.dart';
import 'package:myapp/services/questions_masquees_service.dart';
import 'package:myapp/services/settings_service.dart';
import 'package:myapp/services/voix_base.dart';
import 'package:myapp/theme.dart';
import 'package:myapp/views/dictee_edition_view.dart';
import 'package:myapp/views/home_screen.dart';
import 'package:myapp/views/import_lecon_view.dart';
import 'package:myapp/views/parent_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dictee_exemple.dart';

const String kBase = 'Pluriel en -OU';

class _Voix implements Voix {
  @override
  Future<EtatVoix> verifier(String langue) async => EtatVoix.ok;
  @override
  Future<EtatVoix> dire(
    String texte,
    String langue, {
    bool lent = false,
  }) async => EtatVoix.ok;
  @override
  Future<void> arreter() async {}
}

LessonModel _lecon(String titre, [String question = 'Q']) => LessonModel(
  titre: titre,
  astuces: [FlashcardModel(question: question, reponse: 'R')],
  exercices: const [],
  quiz: const [],
);

String _cle(String titre, [String q = 'Q']) =>
    cleQuestion(titre, TypeQuestion.astuce, q);

String _memoire(Map<String, int> boites) => Memoire(
  etats: {
    for (final e in boites.entries)
      e.key: EtatQuestion(boite: e.value, retour: '2026-12-01', reps: e.value),
  },
).toJsonString();

ProgressionSync _prog({
  Map<String, List<bool>> etoiles = const {},
  Map<String, List<String>> vus = const {},
  Map<String, int> memoire = const {},
  List<String> masquees = const [],
  List<String> baseSupprimees = const [],
  Map<String, Renommage> renommages = const {},
  String modifie = '2026-11-20T10:00:00.000Z',
  String? reset,
}) => ProgressionSync(
  diamants: 10,
  diamantsModifieLe: modifie,
  resetLe: reset,
  etoiles: etoiles,
  cartesDiamant: const {},
  seanceVus: vus,
  memoireJson: _memoire(memoire),
  questionsMasquees: masquees,
  leconsBaseSupprimees: baseSupprimees,
  renommages: renommages,
);

Future<void> _preparer(
  WidgetTester tester,
  Map<String, Object> valeurs,
) async {
  SharedPreferences.setMockInitialValues({
    'parent_pin': '1234',
    'reglage_sons': false,
    'reglage_vibrations': false,
    ...valeurs,
  });
  await SettingsService().load();
  await MemoireService().charger(forcer: true);
  await QuestionsMasqueesService().charger(forcer: true);
  tester.view.physicalSize = const Size(900, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Widget _appli(Widget w) =>
    MaterialApp(theme: buildTheme(LaboColors.light), home: w);

Future<void> _lancer(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    _appli(HomeScreen(voix: _Voix(), horloge: () => DateTime(2026, 11, 24))),
  );
  await tester.pumpAndSettle();
}

Future<ParentView> _espaceParent(WidgetTester tester) async {
  await tester.tap(find.text('Leçons'));
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('Espace Parent'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField).last, '1234');
  await tester.tap(find.text('VALIDER'));
  await tester.pumpAndSettle();
  return tester.widget<ParentView>(find.byType(ParentView));
}

Future<void> _fermer(WidgetTester tester) async {
  tester
      .state<NavigatorState>(find.byType(Navigator))
      .popUntil((r) => r.isFirst);
  await tester.pumpAndSettle(const Duration(seconds: 5));
}

void main() {
  testWidgets('renommer une leçon de base : rien ne revient, rien n\'est perdu', (
    tester,
  ) async {
    const nouveau = 'O4 - Les pluriels';
    await _preparer(tester, {
      '${kBase}_star_astuces': true,
      'seance_vus_$kBase': ['0'],
      'memoire_v1': _memoire({_cle(kBase, 'Hibou'): 4}),
      'questions_masquees_v1': [_cle(kBase, 'Hibou')],
    });
    await _lancer(tester);
    final parent = await _espaceParent(tester);
    parent.onModifyLesson!(kBase);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('titre_lecon')), nouveau);
    await tester.tap(find.byKey(const Key('enregistrer_lecon')));
    await tester.pumpAndSettle();
    await _fermer(tester);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('deleted_initial_lessons'), [kBase]);
    expect(prefs.getBool('${nouveau}_star_astuces'), isTrue);
    expect(prefs.getBool('${kBase}_star_astuces'), isNull);
    expect(prefs.getStringList('seance_vus_$nouveau'), ['0']);
    final memoire = Memoire.lire(prefs.getString('memoire_v1')).memoire;
    expect(memoire.etat(_cle(nouveau, 'Hibou'))!.boite, 4);
    expect(memoire.etat(_cle(kBase, 'Hibou')), isNull);
    expect(prefs.getStringList('questions_masquees_v1'), [
      _cle(nouveau, 'Hibou'),
    ]);
    final r = lireRenommages(prefs.getString(kCleRenommages));
    expect(r[kBase]!.vers, nouveau);

    await _lancer(tester);
    await tester.tap(find.text('Leçons'));
    await tester.pumpAndSettle();
    expect(find.text(nouveau), findsOneWidget);
    expect(find.text(kBase), findsNothing);
    await _fermer(tester);
  });

  testWidgets('remplacer une leçon de base : le contenu reste au relancement', (
    tester,
  ) async {
    await _preparer(tester, {'${kBase}_star_train': true});
    await _lancer(tester);
    final parent = await _espaceParent(tester);
    parent.onReplaceLesson!(kBase);
    await tester.pumpAndSettle();
    tester
        .widget<ImportLeconView>(find.byType(ImportLeconView))
        .onLessonImported('Français', _lecon(kBase, 'Nouveau contenu'));
    await tester.pumpAndSettle();
    await _fermer(tester);

    await _lancer(tester);
    final apres = await _espaceParent(tester);
    final lecons = [
      for (final r in apres.lecons)
        if (r.lecon.titre == kBase) r.lecon,
    ];
    expect(lecons.single.astuces.single.question, 'Nouveau contenu');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('custom_lessons'), contains('Nouveau contenu'));
    expect(prefs.getBool('${kBase}_star_train'), isTrue);
    await _fermer(tester);
  });

  testWidgets('dictée réimportée : étoiles et mots découverts relus', (
    tester,
  ) async {
    final d = leconSintra().dictee!;
    final dejaVu = cleMot('fr', d.mots.first.mot);
    await _preparer(tester, {
      'seance_vus_$kTitreSintra': [dejaVu],
      '${kTitreSintra}_star_astuces': true,
    });
    await _lancer(tester);
    final parent = await _espaceParent(tester);
    parent.onReplaceLesson!(kBase);
    await tester.pumpAndSettle();
    tester
        .widget<ImportLeconView>(find.byType(ImportLeconView))
        .onLessonImported('Français', leconSintra());
    await tester.pumpAndSettle();
    await _fermer(tester);
    await tester.tap(find.text('Aujourd\'hui'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('commencer_dictee')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Commencer'));
    await tester.pumpAndSettle();
    // Ordre au hasard : on lit le mot proposé.
    final propose = d.mots
        .map((m) => m.mot)
        .firstWhere((m) => find.text(m).evaluate().isNotEmpty);
    await tester.tap(find.text('Je le cache et j\'écris'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('saisie_dictee')), propose);
    await tester.tap(find.text('Vérifier'));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('seance_vus_$kTitreSintra')!.toSet(), {
      dejaVu,
      cleMot('fr', propose),
    });
    expect(prefs.getBool('${kTitreSintra}_star_astuces'), isTrue);
    await _fermer(tester);
  });

  testWidgets('corriger une dictée : le titre d\'une autre leçon est refusé', (
    tester,
  ) async {
    await _preparer(tester, {});
    LeconImportee? recu;
    await tester.pumpWidget(
      _appli(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                recu = await Navigator.push<LeconImportee>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => DicteeEditionView(
                      initiale: LeconImportee('Français', leconSintra()),
                      titresInterdits: const {kBase},
                    ),
                  ),
                );
              },
              child: const Text('ouvrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, kBase.toLowerCase());
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    final bouton = find.byKey(const Key('enregistrer_dictee'));
    await tester.ensureVisible(bouton);
    await tester.pumpAndSettle();
    await tester.tap(bouton);
    await tester.pumpAndSettle();
    expect(find.text('Une autre leçon porte déjà ce titre.'), findsOneWidget);
    expect(find.text('REMPLACER'), findsNothing);
    expect(recu, isNull);
  });

  testWidgets('remplacer par code collé : titre et niveau gardés', (
    tester,
  ) async {
    await _preparer(tester, {});
    LessonModel? recue;
    await tester.pumpWidget(
      _appli(
        Scaffold(
          body: ImportLeconView(
            onLessonImported: (_, l) => recue = l,
            titreForce: 'Ma leçon',
            niveauForce: 'CM1',
            titresExistants: const {'Ma leçon', 'Autre leçon'},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    if (find.byType(TextField).evaluate().length < 2) {
      await tester.tap(find.textContaining('coller un code JSON'));
      await tester.pumpAndSettle();
    }
    await tester.enterText(
      find.byType(TextField).last,
      jsonEncode({
        'matiere': 'Français',
        'titre': 'Autre leçon',
        'astuces': [
          {'question': 'Q', 'reponse': 'R'},
        ],
        'exercices': <Object>[],
        'quiz': <Object>[],
      }),
    );
    await tester.ensureVisible(find.text('Analyser 🚀'));
    await tester.tap(find.text('Analyser 🚀'));
    await tester.pumpAndSettle();
    expect(recue!.titre, 'Ma leçon');
    expect(recue!.niveau, 'CM1');
  });

  group('synchro après renommage', () {
    final renommages = {
      'A': Renommage('B', '2026-11-21T10:00:00.000Z', {_cle('A'): _cle('B')}),
    };
    final ancienne = _prog(
      etoiles: {
        'A': [true, true, false],
      },
      vus: {
        'A': ['0', '1'],
      },
      memoire: {_cle('A'): 5},
      masquees: [_cle('A')],
    );
    final migree = _prog(
      etoiles: {
        'B': [true, false, true],
      },
      vus: {
        'B': ['2'],
      },
      memoire: {_cle('B'): 2},
      masquees: [_cle('B')],
      renommages: renommages,
      modifie: '2026-11-21T10:00:00.000Z',
    );

    void verifier(ProgressionSync p) {
      expect(p.etoiles.keys, ['B']);
      expect(p.etoiles['B'], [true, true, true]);
      expect(p.seanceVus.keys, ['B']);
      expect(p.seanceVus['B'], ['0', '1', '2']);
      final m = Memoire.lire(p.memoireJson).memoire;
      expect(m.etat(_cle('A')), isNull);
      expect(m.etat(_cle('B'))!.boite, 5);
      expect(p.questionsMasquees, [_cle('B')]);
    }

    test('l\'ancien titre sur Firestore ne revient pas', () {
      final res = fusionnerProgression(
        migree,
        ancienne,
        titresLecons: {'B'},
      );
      verifier(res.fusionnee);
      expect(res.doitEnvoyer, isTrue);
    });

    test('un appareil en retard rejoint le nouveau titre', () {
      final res = fusionnerProgression(
        ancienne,
        migree,
        titresLecons: {'B'},
      );
      verifier(res.fusionnee);
      expect(res.modifieLocalement, isTrue);
      // Aller-retour JSON : les renommages sont conservés et la fusion stable.
      final relu = ProgressionSync.tryFromJsonString(
        res.fusionnee.toJsonString(),
      )!;
      final encore = fusionnerProgression(relu, relu, titresLecons: {'B'});
      expect(encore.doitEnvoyer, isFalse);
      expect(encore.modifieLocalement, isFalse);
    });

    test('même après une remise à zéro de l\'autre côté', () {
      final res = fusionnerProgression(
        _prog(reset: '2026-11-25T10:00:00.000Z', etoiles: ancienne.etoiles),
        migree,
        titresLecons: {'B'},
      );
      expect(res.fusionnee.etoiles.keys, ['B']);
      expect(res.fusionnee.renommages.keys, ['A']);
    });

    test('une leçon qui porte de nouveau l\'ancien titre n\'est pas vidée', () {
      final res = fusionnerProgression(
        ancienne,
        migree,
        titresLecons: {'A', 'B'},
      );
      expect(res.fusionnee.etoiles['A'], [true, true, false]);
      final base = fusionnerProgression(
        ancienne,
        migree,
        titresBase: {'A'},
      );
      expect(base.fusionnee.etoiles.containsKey('A'), isTrue);
    });

    test('le renommage le plus récent gagne, annulation comprise', () {
      final f = fusionnerRenommages(renommages, {
        'A': const Renommage('', '2026-11-22T10:00:00.000Z'),
      });
      expect(f['A']!.vers, isEmpty);
    });

    test('leçon de base remplacée : synchronisée une fois notée retirée', () {
      final res = fusionnerLecons(
        localesCustom: {
          'Français': [_lecon(kBase)],
        },
        distantes: const {},
        suppressionsLocales: const {},
        titresBase: {kBase}.difference({kBase}),
      );
      expect(res.aEnvoyer.single.lecon!.titre, kBase);
      expect(res.localesFusionnees['Français']!.single.titre, kBase);
    });

    test('la sauvegarde garde les renommages', () {
      expect(cleSauvegardee(kCleRenommages), isTrue);
    });
  });

  test('verbes : mauvais pronom ou élision oubliée corrigés', () {
    final d = leconSintra().dictee!;
    ItemDictee item(String forme) =>
        itemForme('fr', formesDe(d).firstWhere((f) => f.forme == forme));
    bool juste(String forme, String saisi) {
      final i = item(forme);
      final s = SaisieDictee(i.attendu);
      return s.valider(saisieForme(i, saisi)) == EvenementSaisie.juste;
    }

    expect(juste("j'admire", 'admire'), isTrue);
    expect(juste("j'admire", 'j’admire'), isTrue);
    expect(juste("j'admire", 'je admire'), isFalse);
    expect(juste("j'admire", 'il admire'), isFalse);
    expect(juste('tu admires', 'tu admires'), isTrue);
    expect(juste('tu admires', 'admires'), isTrue);
    expect(juste('tu admires', 'il admires'), isFalse);
    expect(juste('il admire', 'elle admire'), isTrue);
    expect(juste('ils admirent', 'elles admirent'), isTrue);
    expect(juste('ils admirent', 'il admirent'), isFalse);
  });
}
