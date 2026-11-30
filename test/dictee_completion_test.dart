// Complément des phrases de la dictée : relances, quota, échecs sans perte,
// bouton de l'écran de vérification et marge basse. Gemini est simulé.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myapp/logic/dictee_logic.dart';
import 'package:myapp/logic/lecon_json_logic.dart';
import 'package:myapp/models/lesson_model.dart';
import 'package:myapp/services/gemini_lecon_service.dart';
import 'package:myapp/services/gemini_quota_store.dart';
import 'package:myapp/services/settings_service.dart';
import 'package:myapp/theme.dart';
import 'package:myapp/views/dictee_edition_view.dart';
import 'package:myapp/views/import_lecon_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dictee_exemple.dart';

const _mots = [
  MotDictee(mot: 'la terre', categorie: 'nom'),
  MotDictee(mot: 'des bâtiments', categorie: 'nom'),
  MotDictee(mot: 'la musique', categorie: 'nom'),
  MotDictee(mot: 'consolider', categorie: 'verbe'),
  MotDictee(mot: 'il était', categorie: 'verbe'),
];

DicteeModel _dictee([
  List<String> phrases = const ['Il était sur la terre.'],
]) => DicteeModel(mots: _mots, phrases: phrases);

Map<String, dynamic> _json(DicteeModel d) => {
  'matiere': 'Français',
  'titre': 'Les villes',
  'astuces': <Object>[],
  'exercices': <Object>[],
  'quiz': <Object>[],
  'dictee': d.toJson(),
};

http.Response _reponse(String texte) => http.Response.bytes(
  utf8.encode(
    jsonEncode({
      'candidates': [
        {
          'content': {
            'parts': [
              {'text': texte},
            ],
          },
        },
      ],
    }),
  ),
  200,
);

http.Response _phrases(List<String> p) => _reponse(jsonEncode({'phrases': p}));

/// Faux Gemini : les réponses dans l'ordre, la dernière répétée.
class _Faux {
  final List<http.Response> reponses;
  final List<String> corps = [];
  final List<String> chemins = [];
  _Faux(this.reponses);

  MockClient client() => MockClient((req) async {
    corps.add(req.body);
    chemins.add(req.url.path);
    return reponses[corps.length <= reponses.length
        ? corps.length - 1
        : reponses.length - 1];
  });
}

Future<LeconImportee> _generer(_Faux faux, {void Function()? echec}) =>
    genererLeconDepuisPhotos(
      apiKey: 'cle-de-test',
      photos: [
        PhotoLecon(
          octets: Uint8ListVide.valeur,
          mimeType: 'image/jpeg',
          nom: 'a.jpg',
        ),
      ],
      feuilleDictee: true,
      client: faux.client(),
      surEchecCompletion: (_) => echec?.call(),
    );

void main() {
  group('couverture', () {
    bool emploie(String phrase, String mot) =>
        phraseEmploie(phrase, MotDictee(mot: mot, categorie: 'verbe'), 'fr');

    test('« il était », même à la forme négative', () {
      expect(emploie('Il était une fois un roi.', 'il était'), isTrue);
      expect(emploie("Il n'était pas là.", 'il était'), isTrue);
      expect(emploie('Il n’était pas là.', 'il était'), isTrue);
      expect(emploie('Il sera là.', 'il était'), isFalse);
      expect(emploie('Ils étaient là.', 'il était'), isFalse);
    });

    test('une forme figée ignore des formes ajoutées ; pas de futur', () {
      const fige = MotDictee(
        mot: 'il était',
        categorie: 'verbe',
        formes: ["j'étais", 'tu étais', 'il est'],
      );
      expect(phraseEmploie('Il est là.', fige, 'fr'), isFalse);
      expect(emploie('Le maire consolidera le pont.', 'consolider'), isFalse);
      expect(emploie('Le maire consolide le pont.', 'consolider'), isTrue);
    });

    test('phrases utiles : mot manquant, 12 mots au plus, pas de doublon', () {
      expect(
        phrasesUtiles(_dictee(), [
          'Il était sur la terre.',
          'La terre est ronde.',
          'La musique est belle.',
          'la musique est belle',
          'Un deux trois quatre cinq six sept huit neuf dix onze des '
              'bâtiments.',
          'Les bâtiments sont hauts.',
        ]),
        ['La musique est belle.', 'Les bâtiments sont hauts.'],
      );
    });
  });

  group('relances après la photo', () {
    test('couverture complète après une relance, en texte seul', () async {
      final faux = _Faux([
        _reponse(jsonEncode(_json(_dictee()))),
        _phrases([
          'Les bâtiments sont hauts.',
          'La musique est belle.',
          'Le maçon consolide le mur.',
        ]),
      ]);
      final d = (await _generer(faux)).lecon.dictee!;
      expect(faux.corps.length, 2);
      expect(faux.corps[0], contains('inlineData'));
      expect(faux.corps[1], isNot(contains('inlineData')));
      expect(faux.corps[1], contains('des bâtiments (nom)'));
      expect(faux.corps[1], isNot(contains('- la terre (nom)')));
      expect(faux.chemins[1], faux.chemins[0]);
      expect(d.phrases.first, 'Il était sur la terre.');
      expect(d.phrases.length, 4);
      expect(motsNonCouverts(d), isEmpty);
    });

    test('2 relances au maximum', () async {
      final faux = _Faux([
        _reponse(jsonEncode(_json(_dictee()))),
        _phrases(['La musique est belle.']),
        _phrases(['Les bâtiments sont hauts.']),
        _phrases(['Il consolide le mur.']),
      ]);
      final d = (await _generer(faux)).lecon.dictee!;
      expect(faux.corps.length, 3);
      expect(motsNonCouverts(d).map((m) => m.mot), ['consolider']);
      expect(d.phrases.length, 3);
    });

    test('quota atteint : la dictée obtenue est gardée', () async {
      final faux = _Faux([
        _reponse(jsonEncode(_json(_dictee()))),
        http.Response('{"error": {}}', 429),
      ]);
      var echecs = 0;
      final d = (await _generer(faux, echec: () => echecs++)).lecon.dictee!;
      expect(d.phrases, ['Il était sur la terre.']);
      expect(echecs, 1);
    });

    test('hors ligne après la 1re relance : ses phrases restent', () async {
      var appels = 0;
      final client = MockClient((_) async {
        appels++;
        if (appels == 1) return _phrases(['La musique est belle.']);
        throw http.ClientException('hors ligne');
      });
      final res = await completerPhrasesDictee(
        apiKey: 'cle',
        dictee: _dictee(),
        client: client,
      );
      expect(res.ajoutees, ['La musique est belle.']);
      expect(res.appelEchoue, isTrue);
      expect(res.erreur!.message, contains('Impossible de joindre'));
    });

    test('réponse illisible : rien n’est perdu', () async {
      final faux = _Faux([
        _reponse(jsonEncode(_json(_dictee()))),
        _reponse('pas du JSON'),
      ]);
      final d = (await _generer(faux)).lecon.dictee!;
      expect(faux.corps.length, 3);
      expect(d.phrases, ['Il était sur la terre.']);
    });

    test('annulation pendant le complément : la dictée est rendue', () async {
      var appels = 0;
      final controle = ControleGemini();
      final client = MockClient((_) async {
        appels++;
        if (appels == 1) return _reponse(jsonEncode(_json(_dictee())));
        controle.annuler();
        return Completer<http.Response>().future;
      });
      final res = await genererLeconDepuisPhotos(
        apiKey: 'cle',
        photos: [
          PhotoLecon(
            octets: Uint8ListVide.valeur,
            mimeType: 'image/jpeg',
            nom: 'a.jpg',
          ),
        ],
        client: client,
        controle: controle,
      );
      expect(res.lecon.dictee!.phrases, ['Il était sur la terre.']);
    });
  });

  group('écrans', () {
    Future<void> preparer(WidgetTester tester, {bool cle = true}) async {
      SharedPreferences.setMockInitialValues({
        if (cle) 'gemini_api_key': 'cle-de-test',
        'reglage_sons': false,
      });
      await SettingsService().load();
      tester.view.physicalSize = const Size(900, 2200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }

    Future<void> toucher(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    Future<List<LeconImportee?>> ouvrir(
      WidgetTester tester,
      http.Client Function() client,
    ) async {
      final recu = <LeconImportee?>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(LaboColors.light),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async => recu.add(
                  await Navigator.push<LeconImportee>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => DicteeEditionView(
                        initiale: analyserJsonLecon(
                          jsonEncode(_json(_dictee())),
                        ),
                        nouveauClient: client,
                      ),
                    ),
                  ),
                ),
                child: const Text('ouvrir'),
              ),
            ),
          ),
        ),
      );
      await toucher(tester, find.text('ouvrir'));
      return recu;
    }

    final bouton = find.byKey(const Key('completer_phrases'));
    final enregistrer = find.byKey(const Key('enregistrer_dictee'));

    testWidgets('bouton : un seul appel, saisie gardée, phrases ajoutées', (
      tester,
    ) async {
      await preparer(tester);
      final attente = Completer<http.Response>();
      var appels = 0;
      final recu = await ouvrir(
        tester,
        () => MockClient((_) {
          appels++;
          return attente.future;
        }),
      );
      await tester.ensureVisible(bouton);
      await tester.pumpAndSettle();
      await tester.tap(bouton);
      await tester.pump();
      await tester.tap(bouton, warnIfMissed: false);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Phrase 1'),
        'Il était loin de la terre.',
      );
      attente.complete(
        _phrases([
          'Les bâtiments sont hauts.',
          'La musique est belle.',
          'Il consolide le mur.',
        ]),
      );
      await tester.pumpAndSettle();
      expect(appels, 1);
      expect(
        find.textContaining('Tous les mots sont employés'),
        findsOneWidget,
      );
      expect(bouton, findsNothing);
      expect((await GeminiQuotaStore.charger()).appels, 1);
      await toucher(tester, enregistrer);
      expect(recu.single!.lecon.dictee!.phrases, [
        'Il était loin de la terre.',
        'Les bâtiments sont hauts.',
        'La musique est belle.',
        'Il consolide le mur.',
      ]);
    });

    testWidgets('bouton : erreur courte ; confirmation avant d’enregistrer', (
      tester,
    ) async {
      await preparer(tester);
      final recu = await ouvrir(
        tester,
        () => MockClient((_) async => http.Response('{"error": {}}', 429)),
      );
      await toucher(tester, bouton);
      expect(find.textContaining('Limite gratuite'), findsOneWidget);
      expect((await GeminiQuotaStore.charger()).limiteAtteinte, isTrue);
      await toucher(tester, enregistrer);
      expect(find.text('Enregistrer quand même ?'), findsOneWidget);
      await toucher(tester, find.text('RETOUR'));
      expect(recu, isEmpty);
      await toucher(tester, enregistrer);
      await toucher(tester, find.byKey(const Key('enregistrer_incomplet')));
      expect(recu.single!.lecon.dictee!.phrases.length, 1);
    });

    testWidgets('sans clé : pas de bouton', (tester) async {
      await preparer(tester, cle: false);
      await ouvrir(tester, () => throw StateError('aucun appel attendu'));
      expect(bouton, findsNothing);
    });

    testWidgets('le bouton reste au-dessus de la barre de navigation', (
      tester,
    ) async {
      await preparer(tester);
      tester.view.physicalSize = const Size(400, 800);
      tester.view.padding = const FakeViewPadding(bottom: 48);
      tester.view.viewPadding = const FakeViewPadding(bottom: 48);
      await ouvrir(tester, http.Client.new);
      await tester.drag(
        find.byType(SingleChildScrollView).first,
        const Offset(0, -20000),
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(enregistrer).bottom, lessThanOrEqualTo(800 - 48));
      expect(
        tester.getRect(find.byType(SingleChildScrollView).first).bottom,
        800 - 48,
      );
    });

    for (final cle in [true, false]) {
      testWidgets('code collé ${cle ? 'avec' : 'sans'} clé', (tester) async {
        await preparer(tester, cle: cle);
        final faux = _Faux([
          _phrases([
            'Les bâtiments sont hauts.',
            'La musique est belle.',
            'Il consolide le mur.',
          ]),
        ]);
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(LaboColors.light),
            home: Scaffold(
              body: ImportLeconView(
                onLessonImported: (_, _) {},
                nouveauClient: faux.client,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (find.byType(TextField).evaluate().length < 2) {
          await toucher(
            tester,
            find.text('📋 Ou coller un code JSON manuellement'),
          );
        }
        await tester.enterText(
          find.widgetWithText(TextField, 'Colle le code JSON de Claude ici...'),
          jsonEncode(_json(_dictee())),
        );
        await toucher(tester, find.text('Analyser 🚀'));
        expect(faux.corps.length, cle ? 1 : 0);
        expect(
          find.textContaining(
            cle ? 'Tous les mots sont employés' : 'Mots absents des phrases',
          ),
          findsOneWidget,
        );
      });
    }
  });
}
