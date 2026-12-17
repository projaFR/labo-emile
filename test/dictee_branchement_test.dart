// M3 etape B : etoiles et mots de retour branches sur les ecrans.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/logic/dictee_chemin.dart';
import 'package:myapp/logic/dictee_cahier_logic.dart';
import 'package:myapp/logic/dictee_medailles_logic.dart';
import 'package:myapp/logic/dictee_suivi.dart';
import 'package:myapp/models/lesson_model.dart';
import 'package:myapp/services/settings_service.dart';
import 'package:myapp/services/voix_base.dart';
import 'package:myapp/theme.dart';
import 'package:myapp/views/dictee_cahier_screen.dart';
import 'package:myapp/views/dictee_hub_screen.dart';
import 'package:myapp/logic/accueil_logic.dart';
import 'package:myapp/logic/memoire.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Voix implements Voix {
  final List<String> lus = [];
  @override
  Future<EtatVoix> verifier(String langue) async => EtatVoix.ok;
  @override
  Future<EtatVoix> dire(String t, String l, {bool lent = false}) async {
    lus.add(t);
    return EtatVoix.ok;
  }

  @override
  Future<void> arreter() async {}
}

const _dictee = DicteeModel(
  mots: [
    MotDictee(mot: 'le chat', categorie: 'nom'),
    MotDictee(mot: 'les oiseaux', categorie: 'nom'),
  ],
  phrases: ['Le chat dort.'],
);

const _ancien = MotDictee(mot: "l'oiseau", categorie: 'nom');

Future<void> _toucher(WidgetTester tester, String cle) async {
  final f = find.byKey(Key(cle));
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  group('mots de retour : suivi', () {
    test('un rappel complet suffit pour le diamant (une deuxieme chance)', () {
      final s = SuiviDictee(
        retour: {
          1: const RetourMots(hote: 'B', mots: ['a', 'b'], ok: {'a'}),
          2: const RetourMots(hote: 'C', mots: ['c'], ok: {'c'}),
        },
      );
      expect(s.retourComplet, isTrue);
      expect(
        SuiviDictee(
          retour: {1: const RetourMots(hote: 'B', mots: ['a', 'b'], ok: {'a'})},
        ).retourComplet,
        isFalse,
      );
    });

    test('seul le PREMIER passage compte (un rejeu ne change rien)', () {
      const r = RetourMots(hote: 'B', mots: ['a', 'b']);
      final un = r.avecPremierPassage(['a']);
      expect(un.vu, isTrue);
      expect(un.ok, {'a'});
      final deux = un.avecPremierPassage(['a', 'b']);
      expect(deux.ok, {'a'});
      expect(deux.complet, isFalse);
      // Aller-retour JSON et fusion : « vu » ne se perd pas.
      final j = RetourMots.depuisJson(un.toJson())!;
      expect(j.vu, isTrue);
      expect(r.fusion(un).vu, isTrue);
      expect(un.fusion(r).vu, isTrue);
    });

    test('mots justes : « l\' oiseau » et « l\'oiseau » se confondent', () {
      expect(
        motsRetourJustes(["l'oiseau", 'le chat'], ["l' oiseau"]),
        ['le chat'],
      );
    });

    test('enregistrerRetour : justes / rates, mot jamais dicte non compte', () {
      final plan = [
        RappelPrevu(
          'A',
          1,
          const RetourMots(hote: 'B', mots: ['le chat', 'ces', 'absent']),
          nouveau: true,
        ),
      ];
      final res = enregistrerRetour(
        plan: plan,
        suiviDe: (_) => SuiviDictee(),
        dictes: ['le chat', 'ces', 'autre'],
        rouges: ['ces'],
      );
      final r = res['A']!.retour[1]!;
      expect(r.ok, {'le chat'});
      expect(r.vu, isTrue);
      expect(r.complet, isFalse);
      // Rejeu : rien ne change.
      final res2 = enregistrerRetour(
        plan: plan,
        suiviDe: (t) => res[t]!,
        dictes: ['le chat', 'ces'],
        rouges: const [],
      );
      expect(res2, isEmpty);
    });

    test('dictee de mots : les mots de retour sont melanges aux nouveaux', () {
      final sans = motsPourDicteeDeMots(_dictee, 'B');
      final avec = motsPourDicteeDeMots(_dictee, 'B', rappels: [_ancien]);
      expect(avec.length, sans.length + 1);
      expect(avec.map((m) => m.mot), contains("l'oiseau"));
      // Meme resultat a chaque ouverture (la reprise retrouve son mot).
      expect(
        motsPourDicteeDeMots(_dictee, 'B', rappels: [_ancien]).map((m) => m.mot),
        avec.map((m) => m.mot),
      );
      expect(
        textesDuMode(_dictee, 'B', ModeCahier.motsDictes, rappels: [_ancien]),
        [for (final m in avec) m.mot.trim()],
      );
      // Un mot deja sur la feuille n'est pas repete.
      expect(
        motsPourDicteeDeMots(
          _dictee,
          'B',
          rappels: const [MotDictee(mot: 'Le Chat', categorie: 'nom')],
        ).length,
        sans.length,
      );
    });
  });

  group('ecrans', () {
    Future<List<List<String>>> ouvrirMots(
      WidgetTester tester,
      _Voix voix,
    ) async {
      SharedPreferences.setMockInitialValues({
        'reglage_sons': false,
        'reglage_vibrations': false,
      });
      await SettingsService().load();
      tester.view.physicalSize = const Size(900, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final finies = <List<String>>[];
      final etoiles = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(LaboColors.light),
          home: DicteeCahierScreen(
            dictee: _dictee,
            titre: 'B',
            motsPieges: const [],
            voix: voix,
            graine: 1,
            mode: ModeCahier.motsDictes,
            motsRappel: const [_ancien],
            onEtoile: etoiles.add,
            onRouges: (_, _) {},
            onEtapeFinie: finies.add,
            medaillesFin: (e) => const MedaillesDictee(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return finies;
    }

    testWidgets('mot de retour dicte sans annonce, rate = signale a la fin', (
      tester,
    ) async {
      final voix = _Voix();
      final finies = await ouvrirMots(tester, voix);
      await _toucher(tester, 'cahier_commencer');
      final mots = motsPourDicteeDeMots(_dictee, 'B', rappels: [_ancien]);
      expect(mots, hasLength(3));
      for (var i = 1; i < mots.length; i++) {
        await _toucher(tester, 'cahier_suivant');
      }
      await _toucher(tester, 'cahier_suivant');
      // Rien ne dit que c'est un mot de retour.
      expect(find.textContaining('retour'), findsNothing);
      expect(find.textContaining('rappel'), findsNothing);
      expect(voix.lus.any((t) => t.contains("l'oiseau")), isTrue);
      // Il rate le premier mot.
      await _toucher(tester, 'cahier_puce_0');
      for (var i = 0; i < 3; i++) {
        await _toucher(tester, 'cahier_phrase_suivante');
      }
      await _toucher(tester, 'cahier_reecrit');
      expect(finies.single, [mots[0].mot.trim()]);
      // Fin de seance francaise : 4 etoiles, dictee de mots faite.
      for (var i = 1; i <= 4; i++) {
        expect(find.byKey(Key('cahier_etoile_$i')), findsOneWidget);
      }
      expect(find.text('Dictée de mots'), findsOneWidget);
    });

    Widget hub({
      required List<bool> etoiles,
      required MedaillesDictee med,
      required SuiviDictee suivi,
      bool pret = false,
    }) => MaterialApp(
      theme: buildTheme(LaboColors.light),
      home: DicteeHubScreen(
        lecon: LeconRef(
          'Français',
          const LessonModel(
            titre: 'B',
            dictee: _dictee,
            astuces: [],
            exercices: [],
            quiz: [],
          ),
        ),
        etoiles: () => etoiles,
        memoire: () => Memoire(),
        vus: () => const {},
        lancer: (_) async {},
        lancerCahier: () async {},
        lancerEtape: (_) async {},
        medailles: () => med,
        diamantPret: () => pret,
        suivi: () => suivi,
        horloge: () => DateTime(2026, 11, 24),
      ),
    );

    testWidgets('page de la dictee : 4 etoiles, echelle et Diamant pret', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(900, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        hub(
          etoiles: [true, true, true, true],
          med: const MedaillesDictee({
            MedailleDictee.bronze: '2026-11-24',
            MedailleDictee.argent: '2026-11-25',
          }),
          suivi: SuiviDictee(),
          pret: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('⭐ bilan'), findsOneWidget);
      expect(find.textContaining('☆'), findsNothing);
      expect(find.byKey(const Key('diamant_pret')), findsOneWidget);
      expect(find.text('Diamant prêt'), findsOneWidget);
      expect(
        find.textContaining('Pour l\'Or : une dictée bilan sans aucune faute'),
        findsOneWidget,
      );
    });

    testWidgets('page de la dictee : pas de Diamant pret par defaut', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(900, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        hub(
          etoiles: [true, false, false, false],
          med: const MedaillesDictee(),
          suivi: SuiviDictee(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('diamant_pret')), findsNothing);
      expect(find.textContaining('☆ dictée de mots'), findsOneWidget);
    });
  });
}
