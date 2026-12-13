import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/logic/chasse_fautes_logic.dart';
import 'package:myapp/logic/chasse_jeu_logic.dart';
import 'package:myapp/logic/dictee_cahier_logic.dart';
import 'package:myapp/logic/memoire.dart';
import 'package:myapp/services/memoire_service.dart';
import 'package:myapp/services/settings_service.dart';
import 'package:myapp/services/voix_base.dart';
import 'package:myapp/theme.dart';
import 'package:myapp/views/aujourdhui_view.dart';
import 'package:myapp/views/chasse_fautes_screen.dart';
import 'package:myapp/views/dictee_cahier_screen.dart';
import 'package:myapp/views/dictee_hub_screen.dart';
import 'package:myapp/logic/accueil_logic.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dictee_exemple.dart';

class _Voix implements Voix {
  @override
  Future<EtatVoix> verifier(String langue) async => EtatVoix.ok;
  @override
  Future<EtatVoix> dire(String t, String l, {bool lent = false}) async =>
      EtatVoix.ok;
  @override
  Future<void> arreter() async {}
}

const _phrases = [
  'Les gens admirent les ruines.',
  'Tous les jardins ont des couleurs éclatantes.',
  'Les fées visitent leurs grottes depuis le château.',
];

Future<void> _preparer(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({
    'reglage_sons': false,
    'reglage_vibrations': false,
  });
  await SettingsService().load();
  await MemoireService().charger(forcer: true);
  tester.view.physicalSize = const Size(900, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Widget _appli(Widget w) =>
    MaterialApp(theme: buildTheme(LaboColors.light), home: w);

/// Touche la faute, puis la bonne orthographe.
Future<void> _corriger(WidgetTester tester, Faute f) async {
  await tester.tap(find.byKey(Key('chasse_mot_${f.phrase}_${f.mot}')));
  await tester.pumpAndSettle();
  await tester.tap(
    find.byKey(Key('chasse_choix_${f.choix.indexOf(f.correct)}')),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('fabrication des fautes', () {
    test('sûres, reproductibles, sans nom propre', () {
      const textes = [
        _phrases,
        [
          'Émile et Léa mangent des pommes après la classe.',
          'Les enfants jouent dans la cour de récréation.',
          'Elle pense à Paul et on part demain matin.',
        ],
      ];
      for (final phrases in textes) {
        for (var seed = 0; seed < 40; seed++) {
          final t = fabriquerFautes(phrases, seed: seed);
          expect(
            t.affiches.toString(),
            fabriquerFautes(phrases, seed: seed).affiches.toString(),
          );
          expect(
            t.fautes.length,
            lessThanOrEqualTo(nbFautesPourTexte(phrases)),
          );
          expect(t.fautes, isNotEmpty);
          final places = <(int, int)>{};
          for (final f in t.fautes) {
            expect(f.correct, nettoyerMot(t.originaux[f.phrase][f.mot]));
            expect(f.fautif.toLowerCase(), isNot(f.correct.toLowerCase()));
            expect(f.choix.length, inInclusiveRange(2, 3));
            expect(f.choix, containsAll([f.correct, f.fautif]));
            expect(['Émile', 'Léa', 'Paul'], isNot(contains(f.correct)));
            expect(places.add((f.phrase, f.mot)), isTrue);
            expect(places.contains((f.phrase, f.mot + 1)), isFalse);
          }
        }
      }
    });

    test('priorité aux mots rouges, puis aux mots difficiles', () {
      for (var seed = 0; seed < 15; seed++) {
        final r = fabriquerFautes(
          _phrases,
          n: 2,
          seed: seed,
          rouges: ['jardins'],
        );
        expect(r.fautes.any((f) => f.correct == 'jardins'), isTrue);
        final d = fabriquerFautes(
          _phrases,
          n: 1,
          seed: seed,
          difficiles: ['les ruines'],
        );
        expect(d.fautes.single.correct, 'ruines');
      }
    });

    test('moins de fautes plutôt qu\'une faute douteuse', () {
      expect(fabriquerFautes(['Paul dort.'], n: 5).fautes, isEmpty);
    });

    test('petite chasse d\'un mot rouge', () {
      final t = miniChasse(_phrases, 'jardins', seed: 2)!;
      expect(t.phrases, hasLength(1));
      expect(t.fautes.single.correct, 'jardins');
      expect(miniChasse(_phrases, 'absent'), isNull);
    });
  });

  group('déroulé et étoile 3', () {
    test('réussie : tout trouvé, au plus 2 mauvais choix', () {
      final t = fabriquerFautes(_phrases, seed: 4);
      final c = ChasseFautes(t);
      expect(c.reussie, isFalse);
      // Un mot juste touché : retour doux, rien de grave.
      final juste = [
        for (var m = 0; m < t.originaux[0].length; m++)
          if (t.fauteA(0, m) == null) m,
      ].first;
      expect(c.toucher(0, juste), Touche.motJuste);
      for (final f in t.fautes) {
        expect(c.toucher(f.phrase, f.mot), Touche.faute);
        expect(
          c.choisir(f, f.choix.firstWhere((x) => x != f.correct)),
          isFalse,
        );
        expect(c.choisir(f, f.correct), isTrue);
        expect(
          c.toucher(f.phrase, f.mot),
          anyOf(Touche.dejaCorrigee, Touche.fini),
        );
      }
      expect(c.terminee, isTrue);
      expect(c.reussie, c.mauvaisChoix <= kMauvaisChoixMax);
    });

    test('abandon, trop de mauvais choix, niveau 2', () {
      final t = fabriquerFautes(_phrases, seed: 4);
      final f0 = t.fautes.first;
      final mauvais = f0.choix.firstWhere((x) => x != f0.correct);
      final c = ChasseFautes(t);
      for (var i = 0; i < 3; i++) {
        c.choisir(f0, mauvais);
      }
      for (final f in t.fautes) {
        c.choisir(f, f.correct);
      }
      expect(c.toutesTrouvees, isTrue);
      expect(c.reussie, isFalse);

      final a = ChasseFautes(t)..abandonner();
      expect(a.reussie, isFalse);
      expect(a.restantes, hasLength(t.fautes.length));

      final n2 = ChasseFautes(t, niveau: 2);
      n2.choisir(f0, f0.correct);
      n2.jaiFini();
      expect(n2.terminee && !n2.reussie, isTrue);
      expect(n2.restantes, hasLength(t.fautes.length - 1));
    });

    test('étape 5 de la séance et étoile 3', () {
      final d = dicteeSintra();
      final s = SeanceCahier(
        motsPieges: const [],
        phrases: phrasesDeLaDictee(d),
      );
      expect(s.etoile3, isFalse);
      s.passerALaChasse(); // rien tant que la correction n'est pas faite
      expect(s.etape, EtapeCahier.dictee);
      while (s.etape == EtapeCahier.dictee) {
        s.dicterSuivant();
      }
      for (var i = 0; i < kQuestionsRelecture.length; i++) {
        s.questionSuivante();
      }
      while (s.etape == EtapeCahier.correction) {
        s.phraseCorrectionSuivante();
      }
      expect(s.etape, EtapeCahier.fin);
      s.passerALaChasse();
      expect(s.etape, EtapeCahier.chasse);
      s.chasseTerminee(reussie: true);
      expect(s.etape, EtapeCahier.fin);
      expect(s.etoile3, isTrue);
    });
  });

  group('mots rouges retrouvés', () {
    test('essais gardés en local, jours différents, retour dû', () {
      var j = ajouterEssaiMotRouge(null, 'Jardins', '2026-12-10', reussi: true);
      j = ajouterEssaiMotRouge(j, 'jardins', '2026-12-11', reussi: false);
      j = ajouterEssaiMotRouge(j, 'jardins', '2026-12-12', reussi: true);
      final table = lireReussitesRouges(j);
      expect(nbReussites(table['jardins']), 2);
      expect(nbJoursReussis(table['jardins']), 2);
      expect(lireReussitesRouges('abîmé'), isEmpty);

      final hist = {
        'Sintra': [
          const SeanceRouges(jour: '2026-10-01', rouges: ['vieux']),
          const SeanceRouges(jour: '2026-12-12', rouges: ['fées', 'jardins']),
        ],
      };
      final dus = motsRougesDus(
        historiques: hist,
        reussites: {'Sintra': table},
        aujourdhui: '2026-12-13',
        seuil: '2026-11-13',
      );
      expect(dus.map((d) => d.mot), ['fées', 'jardins']);
      final trois = ajouterEssaiMotRouge(
        j,
        'jardins',
        '2026-12-12',
        reussi: true,
      );
      final auj = ajouterEssaiMotRouge(
        trois,
        'fées',
        '2026-12-13',
        reussi: false,
      );
      expect(
        motsRougesDus(
          historiques: hist,
          reussites: {'Sintra': lireReussitesRouges(auj)},
          aujourdhui: '2026-12-13',
          seuil: '2026-11-13',
        ),
        isEmpty,
      );
    });
  });

  group('écrans', () {
    testWidgets('chasse : mot juste, mauvais choix, bonne réponse, bilan', (
      tester,
    ) async {
      await _preparer(tester);
      final t = fabriquerFautes(_phrases, seed: 4);
      final c = ChasseFautes(t);
      var fin = 0;
      await tester.pumpWidget(
        _appli(
          Scaffold(
            body: SingleChildScrollView(
              child: ChasseFautesPanneau(chasse: c, onFin: () => fin++),
            ),
          ),
        ),
      );
      expect(find.byType(TextField), findsNothing);
      expect(
        find.textContaining('Il y a ${t.fautes.length} fautes'),
        findsOneWidget,
      );
      // Un mot juste : retour doux.
      final m = [
        for (var i = 0; i < t.originaux[0].length; i++)
          if (t.fauteA(0, i) == null) i,
      ].first;
      await tester.tap(find.byKey(Key('chasse_mot_0_$m')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Ce mot est bien écrit'), findsOneWidget);
      expect(c.mauvaisChoix, 0);
      // Une faute : un mauvais choix, puis le bon.
      final f = t.fautes.first;
      await tester.tap(find.byKey(Key('chasse_mot_${f.phrase}_${f.mot}')));
      await tester.pumpAndSettle();
      final mauvais = f.choix.indexWhere((x) => x != f.correct);
      await tester.tap(find.byKey(Key('chasse_choix_$mauvais')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chasse_choix_aide')), findsOneWidget);
      await tester.tap(
        find.byKey(Key('chasse_choix_${f.choix.indexOf(f.correct)}')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chasse_choix_titre')), findsNothing);
      expect(find.textContaining('Trouvées : 1 sur'), findsOneWidget);
      for (final x in t.fautes.skip(1)) {
        await _corriger(tester, x);
      }
      expect(find.byKey(const Key('chasse_bilan')), findsOneWidget);
      expect(c.reussie, isTrue);
      await tester.tap(find.byKey(const Key('chasse_continuer')));
      expect(fin, 1);
    });

    testWidgets('niveau 2 : J\'ai fini montre les fautes oubliées', (
      tester,
    ) async {
      await _preparer(tester);
      final t = fabriquerFautes(_phrases, seed: 4);
      final c = ChasseFautes(t, niveau: 2);
      await tester.pumpWidget(
        _appli(
          Scaffold(
            body: SingleChildScrollView(
              child: ChasseFautesPanneau(chasse: c, onFin: () {}),
            ),
          ),
        ),
      );
      expect(find.textContaining('Il y a des fautes'), findsOneWidget);
      expect(find.textContaining(' sur '), findsNothing);
      await tester.tap(find.byKey(const Key('chasse_fini')));
      await tester.pumpAndSettle();
      expect(c.reussie, isFalse);
      final f = t.fautes.first;
      expect(
        find.byKey(Key('chasse_solution_${f.phrase}_${f.mot}')),
        findsOneWidget,
      );
    });

    testWidgets('séance : étape 5, étoile 3 gagnée', (tester) async {
      await _preparer(tester);
      final d = dicteeSintra();
      final phrases = phrasesDeLaDictee(d);
      // Mêmes fautes que celles de l'écran (même graine, aucun mot rouge).
      final t = fabriquerFautes(
        phrases,
        seed: 9,
        motsRegle: motsDeLaRegle(d),
        regle: d.regle,
      );
      final etoiles = <int>[];
      ChasseFautes? vue;
      await tester.pumpWidget(
        _appli(
          DicteeCahierScreen(
            dictee: d,
            titre: kTitreSintra,
            motsPieges: const [],
            voix: _Voix(),
            graine: 9,
            onEtoile: etoiles.add,
            onRouges: (_, _) {},
            onChasse: (c, r) => vue = c,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('cahier_commencer')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('cahier_ecouter_texte')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('cahier_commencer_dictee')));
      await tester.pumpAndSettle();
      while (find.byKey(const Key('cahier_suivant')).evaluate().isNotEmpty) {
        await tester.tap(find.byKey(const Key('cahier_suivant')));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const Key('cahier_relu')));
      await tester.pumpAndSettle();
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byKey(const Key('cahier_question_ok')));
        await tester.pumpAndSettle();
      }
      for (var i = 0; i < phrases.length; i++) {
        await tester.tap(find.byKey(const Key('cahier_phrase_suivante')));
        await tester.pumpAndSettle();
      }
      // Sans mot rouge : on arrive directement à la chasse.
      expect(find.text('5. Chasse aux fautes'), findsOneWidget);
      expect(etoiles, [0, 1]);
      for (final f in t.fautes) {
        await _corriger(tester, f);
      }
      await tester.tap(find.byKey(const Key('chasse_continuer')));
      await tester.pumpAndSettle();
      expect(etoiles, [0, 1, 2]);
      expect(vue!.reussie, isTrue);
      expect(find.byKey(const Key('cahier_etoile_3')), findsOneWidget);
      expect(find.textContaining('bientôt'), findsNothing);
    });

    testWidgets('page de la dictée : niveau 2 verrouillé puis débloqué', (
      tester,
    ) async {
      await _preparer(tester);
      var debloque = false;
      final niveaux = <int>[];
      Widget hub() => _appli(
        DicteeHubScreen(
          lecon: LeconRef('Français', leconSintra()),
          etoiles: () => [true, true, false],
          memoire: () => Memoire(),
          vus: () => const {},
          lancer: (_) async {},
          lancerCahier: () async {},
          lancerChasse: (n) async => niveaux.add(n),
          niveau2Debloque: () => debloque,
          horloge: () => DateTime(2026, 11, 24),
        ),
      );
      await tester.pumpWidget(hub());
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('carte_chasse')), findsOneWidget);
      expect(find.textContaining('☆ chasse aux fautes'), findsOneWidget);
      await tester.tap(find.byKey(const Key('activite_chasse_2')));
      await tester.pumpAndSettle();
      expect(niveaux, isEmpty);
      await tester.tap(find.byKey(const Key('activite_chasse_1')));
      await tester.pumpAndSettle();
      expect(niveaux, [1]);
      debloque = true;
      await tester.pumpWidget(hub());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('activite_chasse_2')));
      await tester.pumpAndSettle();
      expect(niveaux, [1, 2]);
    });

    testWidgets('mots rouges : petites chasses et résultats', (tester) async {
      await _preparer(tester);
      final a = miniChasse(_phrases, 'jardins', seed: 1)!;
      final b = miniChasse(_phrases, 'ruines', seed: 1)!;
      final res = <(String, bool)>[];
      await tester.pumpWidget(
        _appli(
          ChasseMotsRougesScreen(
            chasses: [
              (const MotRougeDu('Sintra', 'jardins'), a),
              (const MotRougeDu('Sintra', 'ruines'), b),
            ],
            onResultat: (m, ok) => res.add((m.mot, ok)),
          ),
        ),
      );
      expect(find.text('Mot rouge 1 sur 2'), findsOneWidget);
      await _corriger(tester, a.fautes.single);
      await tester.tap(find.byKey(const Key('chasse_continuer')));
      await tester.pumpAndSettle();
      expect(find.text('Mot rouge 2 sur 2'), findsOneWidget);
      await tester.tap(find.byKey(const Key('chasse_abandon')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chasse_continuer')));
      await tester.pumpAndSettle();
      expect(res, [('jardins', true), ('ruines', false)]);
      expect(find.byKey(const Key('chasse_rouges_bilan')), findsOneWidget);
    });

    testWidgets('Aujourd\'hui : la carte des mots rouges', (tester) async {
      await _preparer(tester);
      var ouvert = 0;
      await tester.pumpWidget(
        _appli(
          Scaffold(
            body: AujourdhuiView(
              diamants: 0,
              leconDuSoir: null,
              etoiles: const [false, false, false],
              nbARevoir: 0,
              nbSuivies: 0,
              onContinuer: () {},
              onRevision: () {},
              onRevisionLibre: () {},
              nbMotsRouges: 2,
              onMotsRouges: () => ouvert++,
            ),
          ),
        ),
      );
      expect(find.textContaining('2 mots rouges à retrouver'), findsOneWidget);
      await tester.tap(find.byKey(const Key('bouton_mots_rouges')));
      expect(ouvert, 1);
    });
  });
}
