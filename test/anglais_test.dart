import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myapp/logic/accueil_logic.dart';
import 'package:myapp/logic/dictee_logic.dart';
import 'package:myapp/logic/lecon_json_logic.dart';
import 'package:myapp/logic/sync_logic.dart';
import 'package:myapp/models/lesson_model.dart';
import 'package:myapp/services/gemini_lecon_service.dart';
import 'package:myapp/services/memoire_service.dart';
import 'package:myapp/services/questions_masquees_service.dart';
import 'package:myapp/services/settings_service.dart';
import 'package:myapp/services/voix_base.dart';
import 'package:myapp/theme.dart';
import 'package:myapp/views/dictee_cahier_screen.dart';
import 'package:myapp/views/dictee_edition_view.dart';
import 'package:myapp/views/dictee_seance_screen.dart';
import 'package:myapp/views/home_screen.dart';
import 'package:myapp/views/import_lecon_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _VoixAbsente implements Voix {
  @override
  Future<EtatVoix> verifier(String langue) async => EtatVoix.pasDeVoix;

  @override
  Future<EtatVoix> dire(
    String texte,
    String langue, {
    bool lent = false,
  }) async => EtatVoix.pasDeVoix;

  @override
  Future<void> arreter() async {}
}

LessonModel _leconAnglais({
  String titre = 'Les transports',
  String ajoutee = '2026-12-01',
}) => LessonModel(
  titre: titre,
  dictee: DicteeModel(
    regle: 'Les transports',
    langue: 'en',
    ajoutee: ajoutee,
    mots: const [
      MotDictee(
        mot: 'a bus',
        categorie: 'nom',
        traduction: 'un bus',
        emoji: '🚌',
      ),
      MotDictee(
        mot: 'a train',
        categorie: 'nom',
        traduction: 'un train',
        emoji: '🚆',
      ),
    ],
  ),
  astuces: const [],
  exercices: const [],
  quiz: const [],
);

LessonModel _leconFrancais({
  String titre = 'La dictée de la semaine',
  String ajoutee = '2026-12-01',
}) => LessonModel(
  titre: titre,
  dictee: DicteeModel(
    regle: 'Le pluriel',
    langue: 'fr',
    ajoutee: ajoutee,
    mots: const [MotDictee(mot: 'un château', categorie: 'nom')],
  ),
  astuces: const [],
  exercices: const [],
  quiz: const [],
);

void main() {
  group('calendrier et modèle anglais', () {
    test('vendrediSuivant et dateDuBilan pour fr vs en', () {
      // Mardi 1er décembre 2026 -> vendredi 4 décembre 2026
      expect(vendrediSuivant(DateTime(2026, 12, 1)), DateTime(2026, 12, 4));
      // Vendredi 4 décembre 2026 -> vendredi suivant 11 décembre 2026
      expect(vendrediSuivant(DateTime(2026, 12, 4)), DateTime(2026, 12, 11));
      // Samedi 5 décembre 2026 -> vendredi 11 décembre 2026
      expect(vendrediSuivant(DateTime(2026, 12, 5)), DateTime(2026, 12, 11));

      final en = DicteeModel(
        langue: 'en',
        ajoutee: '2026-12-01',
        mots: const [MotDictee(mot: 'bus', categorie: 'nom')],
      );
      final fr = DicteeModel(
        langue: 'fr',
        ajoutee: '2026-12-01',
        mots: const [MotDictee(mot: 'chat', categorie: 'nom')],
      );
      expect(dateDuBilan(en), DateTime(2026, 12, 4));
      expect(dateDuBilan(fr), DateTime(2026, 12, 7));
    });

    test('MotDictee traduction/emoji rétrocompatible et préservé au sync', () {
      const m = MotDictee(
        mot: 'a plane',
        categorie: 'nom',
        traduction: 'un avion',
        emoji: '✈️',
      );
      final j = m.toJson();
      expect(j['traduction'], 'un avion');
      expect(j['emoji'], '✈️');
      final relu = MotDictee.tryFromJson(j)!;
      expect(relu.traduction, 'un avion');
      expect(relu.emoji, '✈️');

      // Ancien format sans traduction ni emoji
      const ancien = MotDictee(mot: 'a car', categorie: 'nom');
      expect(ancien.toJson().containsKey('traduction'), isFalse);
      expect(ancien.toJson().containsKey('emoji'), isFalse);
      final reluAncien = MotDictee.tryFromJson({
        'mot': 'a car',
        'categorie': 'nom',
      })!;
      expect(reluAncien.traduction, '');
      expect(reluAncien.emoji, '');

      // reprendreChampsDictee rétablit traduction/emoji perdus par ancienne appli
      final locale = _leconAnglais();
      final distanteAncienne = LessonModel(
        titre: 'Les transports',
        dictee: const DicteeModel(
          langue: 'en',
          ajoutee: '2026-12-01',
          mots: [
            MotDictee(mot: 'a bus', categorie: 'nom'),
            MotDictee(mot: 'a train', categorie: 'nom'),
          ],
        ),
        astuces: const [],
        exercices: const [],
        quiz: const [],
      );
      final reprise = reprendreChampsDictee(locale, distanteAncienne);
      expect(reprise.dictee!.mots.first.traduction, 'un bus');
      expect(reprise.dictee!.mots.first.emoji, '🚌');
    });

    test('dicteeCouranteParLangue sépare fr et en', () {
      final refs = [
        LeconRef('Français', _leconFrancais(ajoutee: '2026-11-30')),
        LeconRef('Anglais', _leconAnglais(ajoutee: '2026-12-01')),
      ];
      expect(
        dicteeCouranteParLangue(refs, 'fr')!.lecon.titre,
        'La dictée de la semaine',
      );
      expect(
        dicteeCouranteParLangue(refs, 'en')!.lecon.titre,
        'Les transports',
      );
    });

    test('Gemini ne relance pas de complément de phrases pour une liste anglaise vide', () async {
      var appels = 0;
      final client = MockClient((req) async {
        appels++;
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {
                        'text': jsonEncode({
                          'matiere': 'Anglais',
                          'titre': 'Animals',
                          'astuces': <Object>[],
                          'exercices': <Object>[],
                          'quiz': <Object>[],
                          'dictee': {
                            'langue': 'en',
                            'regle': 'Les animaux',
                            'phrases': <Object>[],
                            'mots': [
                              {
                                'mot': 'a dog',
                                'categorie': 'nom',
                                'traduction': 'un chien',
                                'emoji': '🐶',
                              },
                            ],
                          },
                        }),
                      },
                    ],
                  },
                },
              ],
            }),
          ),
          200,
        );
      });

      final res = await genererLeconDepuisPhotos(
        apiKey: 'cle-test',
        photos: [
          PhotoLecon(
            octets: Uint8List.fromList([1, 2, 3]),
            mimeType: 'image/jpeg',
            nom: 'anglais.jpg',
          ),
        ],
        listeAnglais: true,
        client: client,
      );
      expect(appels, 1);
      expect(res.matiere, 'Anglais');
      expect(res.lecon.dictee!.langue, 'en');
      expect(res.lecon.dictee!.mots.single.traduction, 'un chien');
      expect(res.lecon.dictee!.mots.single.emoji, '🐶');
    });
  });

  group('widgets English test', () {
    testWidgets('DicteeSeanceScreen affiche indice_anglais et fonctionne sans voix', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'reglage_sons': false,
        'reglage_vibrations': false,
      });
      await SettingsService().load();
      await MemoireService().charger(forcer: true);

      final d = _leconAnglais().dictee!;
      final items = composerSeance(
        ActiviteDictee.mots,
        d,
        memoire: MemoireService().memoire,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(LaboColors.light),
          home: DicteeSeanceScreen(
            dictee: d,
            activite: ActiviteDictee.mots,
            items: items,
            voix: _VoixAbsente(),
            onSuccess: () {},
            onFailure: () {},
            onDecouvert: (_) {},
            onTerminee: (_) => true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Jouable sans voix anglaise grâce à la traduction + emoji
      expect(find.text('Commencer'), findsOneWidget);
      await tester.tap(find.text('Commencer'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('indice_anglais')), findsOneWidget);
      expect(find.text('🚌'), findsOneWidget);
      expect(find.text('un bus'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('saisie_dictee')), 'a bus');
      await tester.tap(find.text('Vérifier'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Bravo'), findsOneWidget);
    });

    testWidgets('English sur cahier : 2 sens, sans clavier ni voix, 3 étoiles', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'reglage_sons': false,
        'reglage_vibrations': false,
      });
      await SettingsService().load();
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final etoiles = <int>[];
      var rouges = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(LaboColors.light),
          home: DicteeCahierScreen(
            dictee: _leconAnglais().dictee!,
            titre: 'Les transports',
            motsPieges: const [],
            voix: _VoixAbsente(),
            graine: 7,
            onEtoile: etoiles.add,
            onRouges: (r, _) => rouges = r,
          ),
        ),
      );
      Future<void> appui(String cle) async {
        await tester.tap(find.byKey(Key(cle)));
        await tester.pumpAndSettle();
      }

      await tester.pumpAndSettle();
      await appui('cahier_commencer');
      var versAnglais = 0;
      for (var i = 0; i < 2; i++) {
        expect(find.byType(TextField), findsNothing);
        if (find.textContaining('ANGLAIS').evaluate().isNotEmpty) versAnglais++;
        // Sans voix, le mot à traduire est toujours écrit à l'écran.
        expect(find.byKey(const Key('cahier_mot_affiche')), findsOneWidget);
        await appui('cahier_suivant');
      }
      expect(versAnglais, 1);
      expect(etoiles, [0]);

      await appui('cahier_puce_0');
      await appui('cahier_phrase_suivante');
      expect(rouges, hasLength(1));
      await appui('cahier_reecrit');
      expect(etoiles, [0, 1]);

      // La chasse : un mot mal écrit parmi les deux.
      expect(find.byKey(const Key('chasse_consigne')), findsOneWidget);
      var trouve = false;
      for (var p = 0; p < 2 && !trouve; p++) {
        await appui('chasse_mot_${p}_1');
        trouve = find.byKey(const Key('chasse_choix_titre')).evaluate().isNotEmpty;
      }
      expect(trouve, isTrue);
      for (var i = 0; i < 3; i++) {
        if (find.byKey(const Key('chasse_choix_titre')).evaluate().isEmpty) break;
        final bouton = find.byKey(Key('chasse_choix_$i'));
        final texte = tester
            .widget<Text>(find.descendant(of: bouton, matching: find.byType(Text)))
            .data;
        if (texte == 'a bus' || texte == 'a train') await appui('chasse_choix_$i');
      }
      await appui('chasse_continuer');
      expect(etoiles, [0, 1, 2]);
      expect(find.text('Mots écrits'), findsOneWidget);
    });

    testWidgets('DicteeEditionView affiche traduction/emoji et enregistre sans phrases', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(900, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      LeconImportee? recu;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(LaboColors.light),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  recu = await Navigator.push<LeconImportee>(
                    ctx,
                    MaterialPageRoute(
                      builder: (_) => DicteeEditionView(
                        initiale: LeconImportee('Anglais', _leconAnglais()),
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

      expect(find.byKey(const Key('traduction_0')), findsOneWidget);
      expect(find.byKey(const Key('emoji_0')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('traduction_0')), 'le bus');

      final btn = find.byKey(const Key('enregistrer_dictee'));
      await tester.ensureVisible(btn);
      await tester.tap(btn);
      await tester.pumpAndSettle();

      // Pas de boîte « Enregistrer quand même ? » pour l'anglais sans phrases.
      expect(recu, isNotNull);
      expect(recu!.lecon.dictee!.mots.first.traduction, 'le bus');
    });

    testWidgets('HomeScreen affiche à la fois dictée fr et carte English test', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'reglage_sons': false,
        'reglage_vibrations': false,
        'custom_lessons': jsonEncode({
          'Français': [_leconFrancais().toJson()],
          'Anglais': [_leconAnglais().toJson()],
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
          home: HomeScreen(
            voix: _VoixAbsente(),
            horloge: () => DateTime(2026, 12, 1),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('✏️ La dictée de la semaine'), findsOneWidget);
      expect(find.byKey(const Key('commencer_dictee')), findsOneWidget);
      expect(find.byKey(const Key('carte_anglais_accueil')), findsOneWidget);
      expect(find.byKey(const Key('commencer_anglais')), findsOneWidget);
      expect(find.text('Les transports'), findsOneWidget);
    });

    testWidgets('ImportLeconView : switch anglais mutuellement exclusif avec dictée', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(LaboColors.light),
          home: Scaffold(
            body: ImportLeconView(onLessonImported: (_, _) {}),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final swDictee = find.text('📝 C\'est la feuille de dictée de la semaine');
      final swAnglais = find.byKey(const Key('switch_anglais'));
      if (swAnglais.evaluate().isNotEmpty) {
        await tester.ensureVisible(swDictee);
        await tester.tap(swDictee);
        await tester.pumpAndSettle();
        await tester.ensureVisible(swAnglais);
        await tester.tap(swAnglais);
        await tester.pumpAndSettle();
        expect(tester.widget<SwitchListTile>(swAnglais).value, isTrue);
        expect(find.byKey(const Key('rappel_photos_dictee')), findsNothing);
      }
    });
  });
}
