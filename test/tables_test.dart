import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/logic/memoire.dart';
import 'package:myapp/logic/sauvegarde.dart';
import 'package:myapp/logic/sync_logic.dart';
import 'package:myapp/logic/tables_logic.dart';
import 'package:myapp/logic/trophees_logic.dart';
import 'package:myapp/services/memoire_service.dart';
import 'package:myapp/services/questions_masquees_service.dart';
import 'package:myapp/services/settings_service.dart';
import 'package:myapp/theme.dart';
import 'package:myapp/views/home_screen.dart';
import 'package:myapp/views/parent_view.dart';
import 'package:myapp/views/tables_hub_screen.dart';
import 'package:myapp/views/tables_seance_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

ProgressionSync _syncBase({
  ConfigTables? tablesConfig,
  String? resetLe,
  String modifieLe = '2026-12-01T10:00:00Z',
}) => ProgressionSync(
  diamants: 10,
  diamantsModifieLe: modifieLe,
  resetLe: resetLe,
  etoiles: const {},
  cartesDiamant: const {},
  seanceVus: const {},
  memoireJson: Memoire().toJsonString(),
  tablesConfig: tablesConfig,
);

void main() {
  group('logique pure des tables', () {
    test('cleFaitTable est commutative et maitriseTable calcule sur 10 faits', () {
      expect(cleFaitTable(3, 4), cleFaitTable(4, 3));
      expect(cleFaitTable(3, 4), isNot(cleFaitTable(3, 5)));
      expect(clesPourTable(4).length, 10);

      var now = DateTime(2026, 12, 1);
      final mem = Memoire(horloge: () => now);
      // Enregistré 3 × 4 en boîte 3 -> compte aussi pour la table de 4
      for (var i = 0; i < 3; i++) {
        mem.enregistrer(cleFaitTable(3, 4), Resultat.premierCoup);
        now = now.add(const Duration(days: 5));
      }
      expect(maitriseTable(mem, 4), closeTo(0.1, 0.001));
      expect(maitriseTable(mem, 3), closeTo(0.1, 0.001));
      expect(maitriseGlobaleTables(mem, [3, 4]), greaterThan(0));
    });

    test('composerSeanceTables mélange 70 % principale et 30 % révision sans doublon', () {
      var now = DateTime(2026, 12, 1);
      final mem = Memoire(horloge: () => now);
      final q = composerSeanceTables(
        tablesPrincipales: const [4],
        tablesRevision: const [2, 3],
        memoire: mem,
        rng: Random(42),
      );
      expect(q.length, 10);
      expect(q.where((x) => !x.revision).length, 7);
      expect(q.where((x) => x.revision).length, 3);
      // Aucun doublon de fait commutatif
      expect(q.map((x) => x.cle).toSet().length, 10);
      for (final item in q) {
        expect(item.reponse, item.a * item.b);
      }
    });

    test('commutativité : jamais inversé en boîte < 2, parfois inversé en boîte >= 2', () {
      var now = DateTime(2026, 12, 1);
      final memBoite0 = Memoire(horloge: () => now);
      final q0 = composerSeanceTables(
        tablesPrincipales: const [7],
        memoire: memBoite0,
        rng: Random(1),
      );
      expect(q0.every((x) => x.a == 7), isTrue);

      final memBoite2 = Memoire(horloge: () => now);
      for (var i = 1; i <= 10; i++) {
        memBoite2.enregistrer(cleFaitTable(7, i), Resultat.premierCoup);
      }
      now = now.add(const Duration(days: 2));
      for (var i = 1; i <= 10; i++) {
        memBoite2.enregistrer(cleFaitTable(7, i), Resultat.premierCoup);
      }
      final q2 = composerSeanceTables(
        tablesPrincipales: const [7],
        memoire: memBoite2,
        rng: Random(7),
      );
      expect(q2.any((x) => x.b == 7 && x.a != 7), isTrue);
    });

    test('indices pédagogiques adaptés aux tables', () {
      expect(indiceTable(2, 6), contains('double'));
      expect(indiceTable(4, 6), contains('double du double'));
      expect(indiceTable(5, 7), contains('0 ou par 5'));
      expect(indiceTable(9, 6), contains('10 × 6'));
      expect(indiceTable(10, 8), contains('0 à la fin'));
      expect(indiceTable(7, 6), contains('7 × 5 = 35'));
    });

    test('niveauBadgeTable évolue de Verrouillé à Diamant et libelleResumeTables', () {
      var now = DateTime(2026, 12, 1);
      final mem = Memoire(horloge: () => now);
      expect(niveauBadgeTable(mem, 6), NiveauBadge.verrouille);
      expect(
        libelleResumeTables(mem, const ConfigTables()),
        'Tables de 2 à 10 · Bronze → Diamant',
      );
      expect(
        libelleResumeTables(mem, const ConfigTables(tableDuMoment: 6)),
        'Table de 6 · À découvrir',
      );

      // Ratés ne débloquent pas le Bronze
      for (var i = 1; i <= 10; i++) {
        mem.enregistrer(cleFaitTable(6, i), Resultat.rate);
      }
      expect(niveauBadgeTable(mem, 6), NiveauBadge.verrouille);

      // 7 réussis sur 10 -> encore verrouillé ; 8e réussi -> Bronze dès le 1er jour
      final mem2 = Memoire(horloge: () => now);
      for (var i = 1; i <= 7; i++) {
        mem2.enregistrer(cleFaitTable(6, i), Resultat.premierCoup);
      }
      expect(niveauBadgeTable(mem2, 6), NiveauBadge.verrouille);
      mem2.enregistrer(cleFaitTable(6, 8), Resultat.premierCoup);
      expect(niveauBadgeTable(mem2, 6), NiveauBadge.bronze);
      expect(
        libelleResumeTables(mem2, const ConfigTables(tableDuMoment: 6)),
        'Table de 6 · Bronze',
      );

      // 5/10 revus un autre jour -> Argent
      now = now.add(const Duration(days: 2));
      for (var i = 1; i <= 5; i++) {
        mem2.enregistrer(cleFaitTable(6, i), Resultat.premierCoup);
      }
      expect(niveauBadgeTable(mem2, 6), NiveauBadge.argent);

      // 5/10 en boîte 3 -> Or
      now = now.add(const Duration(days: 3));
      for (var i = 1; i <= 5; i++) {
        mem2.enregistrer(cleFaitTable(6, i), Resultat.premierCoup);
      }
      expect(niveauBadgeTable(mem2, 6), NiveauBadge.or);

      // 9/10 en boîte 3 -> Diamant
      for (var i = 6; i <= 10; i++) {
        mem2.enregistrer(cleFaitTable(6, i), Resultat.premierCoup);
      }
      now = now.add(const Duration(days: 3));
      for (var i = 6; i <= 9; i++) {
        mem2.enregistrer(cleFaitTable(6, i), Resultat.premierCoup);
      }
      now = now.add(const Duration(days: 3));
      for (var i = 6; i <= 9; i++) {
        mem2.enregistrer(cleFaitTable(6, i), Resultat.premierCoup);
      }
      expect(niveauBadgeTable(mem2, 6), NiveauBadge.diamant);
    });
  });

  group('synchro et sauvegarde des tables', () {
    test('ConfigTables fusionne au plus récent et survit au reset', () {
      const a = ConfigTables(
        tableDuMoment: 3,
        tablesApprises: [2],
        modifieLe: '2026-12-01T08:00:00Z',
      );
      const b = ConfigTables(
        tableDuMoment: 4,
        tablesApprises: [2, 3],
        modifieLe: '2026-12-01T09:00:00Z',
      );
      expect(fusionnerConfigTables(a, b)!.tableDuMoment, 4);

      final loc = _syncBase(tablesConfig: b);
      final resetDist = _syncBase(
        resetLe: '2026-12-01T12:00:00Z',
        modifieLe: '2026-12-01T12:00:00Z',
      );
      final res = fusionnerProgression(loc, resetDist);
      expect(res.fusionnee.tablesConfig?.tableDuMoment, 4);
      expect(res.fusionnee.tablesConfig?.tablesApprises, [2, 3]);

      expect(_syncBase().toJsonString().contains('tablesConfig'), isFalse);
      expect(
        _syncBase(tablesConfig: const ConfigTables())
            .toJsonString()
            .contains('tablesConfig'),
        isFalse,
      );

      // Effacement explicite avec horodatage plus récent : propagé au sync.
      const effacee = ConfigTables(
        tableDuMoment: 0,
        tablesApprises: [],
        modifieLe: '2026-12-01T10:00:00Z',
      );
      final locEff = _syncBase(tablesConfig: effacee);
      expect(locEff.toJsonString().contains('tablesConfig'), isTrue);
      final resEff = fusionnerProgression(locEff, _syncBase(tablesConfig: b));
      expect(resEff.fusionnee.tablesConfig?.tableDuMoment, 0);
      expect(resEff.fusionnee.tablesConfig?.tablesApprises, isEmpty);
      expect(resEff.fusionnee.tablesConfig?.modifieLe, '2026-12-01T10:00:00Z');
    });

    test('sauvegarde inclut tables_config_v1 et refuse JSON invalide', () async {
      const cfg = ConfigTables(
        tableDuMoment: 6,
        tablesApprises: [2, 3, 5],
        modifieLe: '2026-12-01T09:00:00Z',
      );
      SharedPreferences.setMockInitialValues({
        kCleConfigTables: cfg.toJsonString(),
      });
      final prefs = await SharedPreferences.getInstance();
      final t = await sauvegardeActuelle(prefs);
      final v = validerSauvegarde(t);
      final relue = ConfigTables.lire(v.valeurs[kCleConfigTables] as String);
      expect(relue.tableDuMoment, 6);
      expect(relue.tablesApprises, [2, 3, 5]);

      expect(
        () => validerSauvegarde(
          jsonEncode({
            'sauvegardeVersion': 1,
            'prefs': {kCleConfigTables: '[1,2]'},
          }),
        ),
        throwsFormatException,
      );
    });
  });

  group('widgets tables', () {
    testWidgets('TablesSeanceScreen : pavé numérique, 1er coup, indice puis 2e essai', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'reglage_sons': false,
        'reglage_vibrations': false,
      });
      await SettingsService().load();
      await MemoireService().charger(forcer: true);

      var succes = 0;
      var echecs = 0;
      final questions = [
        QuestionTable(a: 3, b: 4, reponse: 12, cle: cleFaitTable(3, 4)),
        QuestionTable(a: 5, b: 6, reponse: 30, cle: cleFaitTable(5, 6)),
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(LaboColors.light),
          home: TablesSeanceScreen(
            titre: 'Table de 3',
            questions: questions,
            onSuccess: () => succes++,
            onFailure: () => echecs++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Question 1 : 3 × 4 = 12 du premier coup
      await tester.tap(find.byKey(const Key('touche_1')));
      await tester.tap(find.byKey(const Key('touche_2')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('table_valider')));
      await tester.pumpAndSettle();
      expect(succes, 1);
      expect(echecs, 0);
      expect(find.textContaining('Bravo'), findsOneWidget);

      await tester.tap(find.byKey(const Key('table_suivant')));
      await tester.pumpAndSettle();

      // Question 2 : 5 × 6 -> erreur (29) puis indice puis juste (30)
      await tester.tap(find.byKey(const Key('touche_2')));
      await tester.tap(find.byKey(const Key('touche_9')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('table_valider')));
      await tester.pumpAndSettle();
      expect(echecs, 1);
      expect(find.byKey(const Key('indice_table')), findsOneWidget);

      await tester.tap(find.byKey(const Key('touche_3')));
      await tester.tap(find.byKey(const Key('touche_0')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('table_valider')));
      await tester.pumpAndSettle();
      expect(succes, 2);

      await tester.tap(find.byKey(const Key('table_suivant')));
      await tester.pumpAndSettle();
      expect(find.text('Séance de tables terminée !'), findsOneWidget);
      expect(MemoireService().memoire.etat(questions[0].cle)!.boite, 1);
    });

    testWidgets('TablesSeanceScreen : chrono écoulé sans pénalité', (tester) async {
      SharedPreferences.setMockInitialValues({
        'reglage_sons': false,
        'reglage_vibrations': false,
      });
      await SettingsService().load();
      await MemoireService().charger(forcer: true);

      var echecs = 0;
      final q = QuestionTable(a: 4, b: 7, reponse: 28, cle: cleFaitTable(4, 7));

      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(LaboColors.light),
          home: TablesSeanceScreen(
            titre: 'Table de 4',
            questions: [q],
            chronoActif: true,
            dureeChronoSecondes: 2,
            onSuccess: () {},
            onFailure: () => echecs++,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();

      expect(echecs, 0);
      expect(find.textContaining('Temps écoulé'), findsOneWidget);
    });

    testWidgets('TablesHubScreen : lire une table et mélanger', (tester) async {
      SharedPreferences.setMockInitialValues({
        'reglage_sons': false,
        'reglage_vibrations': false,
      });
      await SettingsService().load();
      await MemoireService().charger(forcer: true);
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(LaboColors.light),
          home: TablesHubScreen(
            config: const ConfigTables(
              tableDuMoment: 4,
              tablesApprises: [2, 3],
            ),
            memoire: () => MemoireService().memoire,
            onSuccess: () {},
            onFailure: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('tables_seance_soir')), findsOneWidget);
      expect(find.byKey(const Key('tables_melanger')), findsOneWidget);

      await tester.tap(find.byKey(const Key('carte_table_3')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('table_lire_3')));
      await tester.pumpAndSettle();
      expect(find.text('👀 Table de 3'), findsOneWidget);
      expect(find.text('3 × 7 = '), findsOneWidget);
      await tester.tap(find.text('Fermer'));
      await tester.pumpAndSettle();
    });

    testWidgets('ParentView règle la table du moment et HomeScreen l\'affiche', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'parent_pin': '1234',
        'reglage_sons': false,
        'reglage_vibrations': false,
      });
      await SettingsService().load();
      await MemoireService().charger(forcer: true);
      await QuestionsMasqueesService().charger(forcer: true);
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(theme: buildTheme(LaboColors.light), home: const HomeScreen()),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Leçons'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ouvrir_tables')), findsOneWidget);

      await tester.tap(find.byTooltip('Espace Parent'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '1234');
      await tester.tap(find.text('VALIDER'));
      await tester.pumpAndSettle();

      final chip4 = find.byKey(const Key('table_moment_4'));
      await tester.ensureVisible(chip4);
      await tester.tap(chip4);
      await tester.pumpAndSettle();

      final chip2 = find.byKey(const Key('table_apprise_2'));
      await tester.ensureVisible(chip2);
      await tester.tap(chip2);
      await tester.pumpAndSettle();

      Navigator.of(tester.element(find.byType(ParentView))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Aujourd\'hui'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('carte_tables_accueil')), findsOneWidget);
      expect(find.text('✖️ Table de 4'), findsOneWidget);

      await tester.tap(find.byKey(const Key('lancer_tables')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('calcul_table')), findsOneWidget);

      // Revenir à l'accueil avant la fin du test (comme dans la vraie appli).
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .popUntil((r) => r.isFirst);
      await tester.pumpAndSettle();
    });
  });
}
