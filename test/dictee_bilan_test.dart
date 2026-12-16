import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myapp/logic/dictee_bilan.dart';
import 'package:myapp/logic/dictee_cahier_logic.dart';
import 'package:myapp/logic/dictee_chemin.dart';
import 'package:myapp/models/lesson_model.dart';
import 'package:myapp/services/dictee_bilan_service.dart';
import 'package:myapp/services/gemini_key_store.dart';
import 'package:myapp/services/settings_service.dart';
import 'package:myapp/services/voix_base.dart';
import 'package:myapp/theme.dart';
import 'package:myapp/views/dictee_bilan_view.dart';
import 'package:myapp/views/dictee_cahier_screen.dart';
import 'package:myapp/views/dictee_hub_screen.dart';
import 'package:myapp/logic/accueil_logic.dart';
import 'package:myapp/logic/memoire.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _bon =
    'Dans le désert, une cité très ancienne brillait sous le soleil du '
    'matin, et les voyageurs fatigués y arrivaient enfin. Un maçon '
    'courageux réparait chaque jour les hauts murs de terre, pendant que '
    'ses enfants jouaient près de la grande porte. Le soir, les habitants '
    'se réunissaient sur la place pour chanter de vieilles chansons. Puis '
    'le silence revenait doucement, et la cité s\'endormait jusqu\'au '
    'lever du jour.';

const _dictee = DicteeModel(
  mots: [
    MotDictee(mot: 'une cité', categorie: 'nom'),
    MotDictee(mot: 'un maçon', categorie: 'nom'),
    MotDictee(mot: 'le désert', categorie: 'nom'),
    MotDictee(
      mot: 'chanter',
      categorie: 'verbe',
      formes: ['je chante', 'tu chantes', 'il chante'],
    ),
  ],
  phrases: ['Le maçon chante.'],
);

class _Voix implements Voix {
  @override
  Future<EtatVoix> verifier(String langue) async => EtatVoix.ok;
  @override
  Future<EtatVoix> dire(String t, String l, {bool lent = false}) async =>
      EtatVoix.ok;
  @override
  Future<void> arreter() async {}
}

http.Response _reponse(String texte) => http.Response.bytes(
  utf8.encode(
    jsonEncode({
      'candidates': [
        {
          'content': {
            'parts': [
              {
                'text': jsonEncode({'texte': texte}),
              },
            ],
          },
        },
      ],
    }),
  ),
  200,
);

void main() {
  group('contrôle du texte', () {
    test('un bon texte : 4 phrases, environ 60 mots, tous les mots', () {
      final c = controlerBilan(_dictee, _bon);
      expect(c.phrases, 4);
      expect(c.mots, inInclusiveRange(kBilanMotsMin, kBilanMotsMax));
      expect(c.manquants, isEmpty);
      expect(c.ok, isTrue);
      expect(c.problemes, isEmpty);
    });

    test('mots manquants : dits un par un', () {
      final c = controlerBilan(_dictee, 'Le soleil brille. Une cité dort.');
      expect(c.manquants, ['un maçon', 'le désert', 'chanter']);
      expect(c.ok, isFalse);
      expect(c.problemes.join(), contains('un maçon'));
    });

    test('casse, déterminant et pluriel simples tolérés ; accents exigés', () {
      expect(
        motPresentDansTexte(
          const MotDictee(mot: 'un maçon', categorie: 'nom'),
          'Les MAÇONS travaillent.',
        ),
        isTrue,
      );
      expect(
        motPresentDansTexte(
          const MotDictee(mot: 'un maçon', categorie: 'nom'),
          'Le macon travaille.',
        ),
        isFalse,
      );
      expect(
        motPresentDansTexte(
          const MotDictee(mot: 'un cheval', categorie: 'nom'),
          'Les chevaux courent.',
        ),
        isTrue,
      );
      expect(
        motPresentDansTexte(
          const MotDictee(mot: 'tout à coup', categorie: 'mot'),
          'Tout à coup, il pleut.',
        ),
        isTrue,
      );
      expect(
        motPresentDansTexte(
          const MotDictee(mot: 'tout à coup', categorie: 'mot'),
          'Il pleut tout de suite.',
        ),
        isFalse,
      );
    });

    test('verbe conjugué accepté, texte trop court ou 3 phrases refusés', () {
      expect(
        controlerBilan(_dictee, 'Ils chantent fort.').manquants,
        isNot(contains('chanter')),
      );
      final court = controlerBilan(_dictee, 'Un maçon. Une cité. Le désert.');
      expect(court.phrasesOk, isFalse);
      expect(court.longueurOk, isFalse);
    });

    test('lecture de la réponse de Gemini (JSON ou texte brut)', () {
      expect(
        lireTexteBilan('{"texte": "Un   chat.\\nIl dort."}'),
        'Un chat. Il dort.',
      );
      expect(lireTexteBilan('```json\n{"texte":"A. B."}\n```'), 'A. B.');
      expect(lireTexteBilan('Juste du texte.'), 'Juste du texte.');
      expect(lireTexteBilan('{pas du json'), isNull);
      expect(lireTexteBilan('  '), isNull);
    });
  });

  group('état à relire / validé', () {
    test('jamais visible d\'Émile tant que non validé', () {
      final b = BilanDictee(texte: _bon, empreinte: empreinteListe(_dictee));
      expect(b.valide, isFalse);
      expect(bilanVisibleEmile(b), isFalse);
      expect(bilanDisponible(b), isFalse);
      expect(peutOuvrir(EtapeChemin.bilan, b), isFalse);
      final v = b.copieAvec(valide: true);
      expect(bilanDisponible(v), isTrue);
      expect(peutOuvrir(EtapeChemin.bilan, v), isTrue);
    });

    test('ancienne dictée sans bilan : le chemin s\'arrête à l\'étape 3', () {
      expect(bilanDisponible(null), isFalse);
      expect(peutOuvrir(EtapeChemin.bilan, null), isFalse);
      final trois = {
        EtapeChemin.decouvrir,
        EtapeChemin.dicteeMots,
        EtapeChemin.dicteePhrases,
      };
      // Pas de bilan conseillé : on passe à la chasse puis plus rien.
      expect(etapeConseillee(trois, null), EtapeChemin.chasse);
      expect(etapeConseillee({...trois, EtapeChemin.chasse}, null), isNull);
      // Avec un bilan non validé : pareil.
      final nv = BilanDictee(texte: _bon, empreinte: 1);
      expect(etapeConseillee(trois, nv), EtapeChemin.chasse);
      // Validé : le bilan est conseillé juste après l'étape 3.
      expect(
        etapeConseillee(trois, nv.copieAvec(valide: true)),
        EtapeChemin.bilan,
      );
    });

    test('écriture/lecture ; données abîmées ou autre liste : ignorées', () {
      final b = BilanDictee(
        texte: _bon,
        valide: true,
        empreinte: empreinteListe(_dictee),
      );
      final json = b.ecrire();
      expect(bilanActuel(json, _dictee)?.valide, isTrue);
      expect(bilanActuel(json, _dictee)?.texte, _bon);
      expect(bilanActuel(null, _dictee), isNull);
      expect(bilanActuel('', _dictee), isNull);
      expect(bilanActuel('pas du json', _dictee), isNull);
      expect(bilanActuel('{"texte": 3}', _dictee), isNull);
      // La liste de mots a changé : l'ancien bilan est ignoré.
      final autre = _dictee.copyWith(
        mots: [
          ..._dictee.mots,
          const MotDictee(mot: 'la nuit', categorie: 'nom'),
        ],
      );
      expect(bilanActuel(json, autre), isNull);
    });

    test('format ancien : une dictée sans champ bilan se lit comme avant', () {
      final d = DicteeModel.tryFromJson({
        'regle': 'r',
        'mots': [
          {'mot': 'un chat', 'categorie': 'nom'},
        ],
        'phrases': ['Le chat dort.'],
        'ajoutee': '2026-12-07',
      })!;
      expect(d.mots, hasLength(1));
      expect(d.phrases, ['Le chat dort.']);
      // Le bilan n'est jamais dans le JSON de la dictée (donnée locale).
      expect(d.toJson().containsKey('bilan'), isFalse);
      expect(d.toJson().keys, isNot(contains('bilanTexte')));
      expect(bilanActuel(null, d), isNull);
    });
  });

  group('fabrication par Gemini', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await enregistrerCleGemini('AIzaTest');
    });

    test('bon texte du 1er coup : une seule demande, état à relire', () async {
      var appels = 0;
      final r = await fabriquerBilan(
        _dictee,
        nouveauClient: () => MockClient((req) async {
          appels++;
          return _reponse(_bon);
        }),
      );
      expect(appels, 1);
      expect(r.bilan?.texte, _bon);
      expect(r.bilan?.valide, isFalse);
    });

    test(
      'texte défectueux : une seule relance, on garde le meilleur',
      () async {
        var appels = 0;
        final r = await fabriquerBilan(
          _dictee,
          nouveauClient: () => MockClient((req) async {
            appels++;
            return _reponse(appels == 1 ? 'Un maçon dort. Fin.' : _bon);
          }),
        );
        expect(appels, 2);
        expect(r.bilan?.texte, _bon);
      },
    );

    test(
      'toujours défectueux : 2 demandes au plus, texte gardé à relire',
      () async {
        var appels = 0;
        final r = await fabriquerBilan(
          _dictee,
          nouveauClient: () => MockClient((req) async {
            appels++;
            return _reponse('Un maçon dort. Fin.');
          }),
        );
        expect(appels, 2);
        expect(r.bilan, isNotNull);
        expect(r.bilan!.valide, isFalse);
      },
    );

    test('panne de Gemini : pas d\'exception, un message simple', () async {
      final r = await fabriquerBilan(
        _dictee,
        nouveauClient: () => MockClient((_) async => http.Response('{}', 500)),
      );
      expect(r.bilan, isNull);
      expect(r.message, isNotEmpty);
    });

    test('sans clé : message simple, aucune demande', () async {
      SharedPreferences.setMockInitialValues({});
      var appels = 0;
      final r = await fabriquerBilan(
        _dictee,
        nouveauClient: () => MockClient((_) async {
          appels++;
          return _reponse(_bon);
        }),
      );
      expect(appels, 0);
      expect(r.bilan, isNull);
      expect(r.message, contains('clé'));
    });

    test(
      'à l\'import : fabriqué une fois, sans écraser un bilan existant',
      () async {
        var appels = 0;
        http.Client faux() => MockClient((_) async {
          appels++;
          return _reponse(_bon);
        });
        await fabriquerBilanALImport('T', _dictee, nouveauClient: faux);
        final prefs = await SharedPreferences.getInstance();
        final b = bilanActuel(prefs.getString(cleBilanDictee('T')), _dictee);
        expect(b?.valide, isFalse);
        expect(appels, 1);
        // Validé par Papa, puis réimport de la même feuille : rien ne change.
        await prefs.setString(
          cleBilanDictee('T'),
          b!.copieAvec(valide: true).ecrire(),
        );
        await fabriquerBilanALImport('T', _dictee, nouveauClient: faux);
        expect(appels, 1);
        expect(
          bilanActuel(prefs.getString(cleBilanDictee('T')), _dictee)?.valide,
          isTrue,
        );
      },
    );

    test('l\'anglais n\'a pas de bilan', () async {
      var appels = 0;
      await fabriquerBilanALImport(
        'E',
        const DicteeModel(
          langue: 'en',
          mots: [MotDictee(mot: 'cat', categorie: 'nom')],
        ),
        nouveauClient: () => MockClient((_) async {
          appels++;
          return _reponse(_bon);
        }),
      );
      expect(appels, 0);
    });
  });

  group('relecture par Papa', () {
    Future<void> ouvrir(
      WidgetTester tester, {
      BilanDictee? depart,
      required List<BilanDictee?> sauves,
      Future<ResultatBilan> Function()? fabriquer,
    }) async {
      tester.view.physicalSize = const Size(900, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(LaboColors.light),
          home: DicteeBilanView(
            titre: 'T',
            dictee: _dictee,
            depart: depart,
            fabriquer: fabriquer,
            enregistrer: (b) async => sauves.add(b),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('à relire -> valider un bon texte', (tester) async {
      final sauves = <BilanDictee?>[];
      await ouvrir(
        tester,
        depart: BilanDictee(texte: _bon, empreinte: empreinteListe(_dictee)),
        sauves: sauves,
      );
      expect(find.textContaining('À relire'), findsOneWidget);
      await tester.tap(find.byKey(const Key('bilan_valider')));
      await tester.pumpAndSettle();
      expect(sauves.single!.valide, isTrue);
      expect(find.textContaining('Validé'), findsWidgets);
    });

    testWidgets('mots manquants : confirmation explicite demandée', (
      tester,
    ) async {
      final sauves = <BilanDictee?>[];
      await ouvrir(
        tester,
        depart: BilanDictee(
          texte: 'Une cité dort. Un chat joue. Le soir vient. Fin.',
          empreinte: empreinteListe(_dictee),
        ),
        sauves: sauves,
      );
      expect(find.textContaining('un maçon'), findsWidgets);
      await tester.tap(find.byKey(const Key('bilan_valider')));
      await tester.pumpAndSettle();
      expect(sauves, isEmpty);
      await tester.tap(find.byKey(const Key('bilan_corriger')));
      await tester.pumpAndSettle();
      expect(sauves, isEmpty);
      await tester.tap(find.byKey(const Key('bilan_valider')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('bilan_valider_quand_meme')));
      await tester.pumpAndSettle();
      expect(sauves.single!.valide, isTrue);
    });

    testWidgets('corriger le texte d\'un bilan validé le remet à relire', (
      tester,
    ) async {
      final sauves = <BilanDictee?>[];
      await ouvrir(
        tester,
        depart: BilanDictee(
          texte: _bon,
          valide: true,
          empreinte: empreinteListe(_dictee),
        ),
        sauves: sauves,
      );
      expect(find.textContaining('Validé : Émile voit'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('bilan_texte')),
        '$_bon Encore.',
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('À relire'), findsOneWidget);
      await tester.tap(find.byKey(const Key('bilan_enregistrer')));
      await tester.pumpAndSettle();
      expect(sauves.single!.valide, isFalse);
    });

    testWidgets('fabriquer : texte à relire ; panne : message, rien ne casse', (
      tester,
    ) async {
      final sauves = <BilanDictee?>[];
      var panne = true;
      await ouvrir(
        tester,
        sauves: sauves,
        fabriquer: () async => panne
            ? (bilan: null, message: 'Gemini est en panne.')
            : (
                bilan: BilanDictee(
                  texte: _bon,
                  empreinte: empreinteListe(_dictee),
                ),
                message: null,
              ),
      );
      await tester.tap(find.byKey(const Key('bilan_fabriquer')));
      await tester.pumpAndSettle();
      expect(find.text('Gemini est en panne.'), findsOneWidget);
      expect(sauves, isEmpty);
      panne = false;
      await tester.tap(find.byKey(const Key('bilan_fabriquer')));
      await tester.pumpAndSettle();
      expect(sauves.single!.valide, isFalse);
      expect(find.textContaining('À relire'), findsOneWidget);
    });
  });

  group('chemin d\'Émile', () {
    Future<void> hub(WidgetTester tester, BilanDictee? bilan) async {
      tester.view.physicalSize = const Size(900, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(LaboColors.light),
          home: DicteeHubScreen(
            lecon: LeconRef(
              'Français',
              const LessonModel(
                titre: 'T',
                astuces: [],
                exercices: [],
                quiz: [],
                dictee: _dictee,
              ),
            ),
            etoiles: () => const [false, false, false],
            memoire: Memoire.new,
            vus: () => const {},
            lancer: (_) async {},
            lancerCahier: () async {},
            lancerEtape: (_) async {},
            cheminFait: () => const {},
            bilan: () => bilan,
            relireBilan: () async {},
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('sans bilan : « Bientôt » ; non validé : Papa doit relire', (
      tester,
    ) async {
      await hub(tester, null);
      expect(find.textContaining('Bientôt'), findsOneWidget);
      expect(find.byKey(const Key('carte_bilan_papa')), findsOneWidget);
      await hub(
        tester,
        BilanDictee(texte: _bon, empreinte: empreinteListe(_dictee)),
      );
      expect(find.textContaining('Papa doit le relire'), findsOneWidget);
      expect(find.textContaining('Bientôt'), findsNothing);
    });

    testWidgets('validé : l\'étape s\'ouvre', (tester) async {
      await hub(
        tester,
        BilanDictee(
          texte: _bon,
          valide: true,
          empreinte: empreinteListe(_dictee),
        ),
      );
      expect(find.textContaining('jamais vu'), findsWidgets);
      expect(find.textContaining('Papa doit le relire'), findsNothing);
    });

    testWidgets('séance bilan : chemin marqué, aucune étoile ni mot rouge', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'reglage_sons': false,
        'reglage_vibrations': false,
      });
      await SettingsService().load();
      tester.view.physicalSize = const Size(900, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final etoiles = <int>[];
      final rouges = <List<String>>[];
      final finies = <List<String>>[];
      final d = _dictee.copyWith(phrases: phrasesDuBilan(_bon));
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(LaboColors.light),
          home: DicteeCahierScreen(
            dictee: d,
            titre: 'T',
            motsPieges: const [],
            voix: _Voix(),
            graine: 1,
            mode: ModeCahier.bilan,
            onEtoile: etoiles.add,
            onRouges: (r, _) => rouges.add(r),
            onEtapeFinie: finies.add,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Dictée bilan'), findsWidgets);
      expect(textesDuMode(d, 'T', ModeCahier.bilan), phrasesDuBilan(_bon));
      expect(etoiles, isEmpty);
      expect(rouges, isEmpty);
      expect(finies, isEmpty);
    });
  });
}
