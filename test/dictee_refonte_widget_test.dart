import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/logic/dictee_logic.dart';
import 'package:myapp/logic/edition_logic.dart';
import 'package:myapp/logic/lecon_json_logic.dart';
import 'package:myapp/models/lesson_model.dart';
import 'package:myapp/services/memoire_service.dart';
import 'package:myapp/services/settings_service.dart';
import 'package:myapp/services/voix_base.dart';
import 'package:myapp/theme.dart';
import 'package:myapp/views/dictee_edition_view.dart';
import 'package:myapp/views/dictee_seance_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dictee_exemple.dart';
import 'dictee_refonte_test.dart' show complete, jsonSintraComplet;

class _Voix implements Voix {
  @override
  Future<EtatVoix> verifier(String langue) async => EtatVoix.ok;
  @override
  Future<EtatVoix> dire(String t, String l, {bool lent = false}) async =>
      EtatVoix.ok;
  @override
  Future<void> arreter() async {}
}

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

Future<void> _toucher(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  const champ = Key('saisie_dictee');

  testWidgets('dictée de mots : les ratés reviennent jusqu\'à être justes', (
    tester,
  ) async {
    await _preparer(tester);
    final d = complete();
    final items = [for (final m in d.mots.take(2)) itemMot(MotChoisi(m, 'fr'))];
    final fins = <int>[];
    var reussites = 0;
    await tester.pumpWidget(
      _appli(
        DicteeSeanceScreen(
          dictee: d,
          activite: ActiviteDictee.mots,
          items: items,
          voix: _Voix(),
          onSuccess: () => reussites++,
          onFailure: () {},
          onDecouvert: (_) {},
          onTerminee: (r) {
            fins.add(r);
            return r == 0;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _toucher(tester, find.text('Commencer'));
    Future<void> ecrire(String t) async {
      await tester.enterText(find.byKey(champ), t);
      await _toucher(tester, find.text('Vérifier'));
    }

    Future<void> rater(String juste) async {
      await ecrire('zzz');
      await ecrire('zzzz');
      await ecrire(juste);
    }

    await rater(items[0].attendu);
    await _toucher(tester, find.text('Suivant'));
    await ecrire(items[1].attendu);
    expect(fins, isEmpty);
    await _toucher(tester, find.text('Suivant'));
    expect(fins, [1]);
    expect(find.textContaining('Rattrapage'), findsOneWidget);
    expect(find.byKey(const Key('arreter_rattrapage')), findsOneWidget);
    // Raté de nouveau : il revient encore.
    await rater(items[0].attendu);
    await _toucher(tester, find.text('Suivant'));
    await ecrire(items[0].attendu);
    await _toucher(tester, find.text('Voir le résultat'));
    expect(find.text('Séance terminée, bravo !'), findsOneWidget);
    expect(fins, [1]);
    expect(reussites, 1, reason: 'aucune récompense au rattrapage');
    // La mémoire garde le résultat de la liste, pas du rattrapage.
    final etat = MemoireService().memoire.etat(items[0].cle)!;
    expect((etat.boite, etat.reps, etat.ratees), (1, 1, 1));
  });

  testWidgets('rattrapage : on peut s\'arrêter', (tester) async {
    await _preparer(tester);
    final d = complete();
    final items = [itemMot(MotChoisi(d.mots.first, 'fr'))];
    await tester.pumpWidget(
      _appli(
        DicteeSeanceScreen(
          dictee: d,
          activite: ActiviteDictee.mots,
          items: items,
          voix: _Voix(),
          onSuccess: () {},
          onFailure: () {},
          onDecouvert: (_) {},
          onTerminee: (_) => false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _toucher(tester, find.text('Commencer'));
    for (final t in ['zz', 'zzz', items[0].attendu]) {
      await tester.enterText(find.byKey(champ), t);
      await _toucher(tester, find.text('Vérifier'));
    }
    await _toucher(tester, find.text('Suivant'));
    await _toucher(tester, find.byKey(const Key('arreter_rattrapage')));
    expect(find.text('Séance terminée, bravo !'), findsOneWidget);
  });

  testWidgets('découverte : le tableau se lit, rien à écrire', (tester) async {
    await _preparer(tester);
    final d = complete();
    final admirer = d.mots.firstWhere((m) => m.mot == 'admirer');
    final decouverts = <String>[];
    await tester.pumpWidget(
      _appli(
        DicteeSeanceScreen(
          dictee: d,
          activite: ActiviteDictee.decouvrir,
          items: [itemTableau('fr', admirer)],
          voix: _Voix(),
          onSuccess: () => fail('aucune récompense pour une lecture'),
          onFailure: () {},
          onDecouvert: decouverts.add,
          onTerminee: (r) => r == 0 && decouverts.isNotEmpty,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _toucher(tester, find.text('Commencer'));
    expect(find.text('Verbes en -er : e, es, e, ons, ez, ent'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(decouverts, isEmpty);
    await _toucher(tester, find.text('J\'ai lu'));
    expect(decouverts, [cleMot('fr', 'admirer')]);
    expect(MemoireService().memoire.nombreSuivies, 0);
    expect(find.text('⭐ Étoile gagnée !'), findsOneWidget);
  });

  testWidgets('une forme posée est notée pour la rotation', (tester) async {
    await _preparer(tester);
    final d = complete();
    final admirer = d.mots.firstWhere((m) => m.mot == 'admirer');
    final item = itemForme('fr', formeAvecNom(admirer, 5)!);
    final poses = <String>[];
    await tester.pumpWidget(
      _appli(
        DicteeSeanceScreen(
          dictee: d,
          activite: ActiviteDictee.mots,
          items: [item],
          voix: _Voix(),
          onSuccess: () {},
          onFailure: () {},
          onDecouvert: poses.add,
          onTerminee: (_) => false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _toucher(tester, find.text('Commencer'));
    await tester.enterText(find.byKey(champ), item.attendu);
    await _toucher(tester, find.text('Vérifier'));
    expect(poses, [item.cle]);
    expect(MemoireService().memoire.etat(item.cle), isNotNull);
  });

  testWidgets('vérification : date du bilan et mots absents des phrases', (
    tester,
  ) async {
    await _preparer(tester);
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
    await _toucher(tester, find.text('ouvrir'));
    expect(find.byKey(const Key('date_bilan')), findsOneWidget);
    expect(find.textContaining('Mots absents des phrases'), findsOneWidget);
    expect(find.textContaining('les palais,'), findsOneWidget);
    final manquants = motsNonCouverts(dicteeSintra()).map((m) => m.mot);
    await _toucher(tester, find.text('Ajouter une phrase'));
    await tester.enterText(
      find.widgetWithText(TextField, 'Phrase 4'),
      '${manquants.where((m) => m != 'pouvoir').join(', ')}, nous pouvons.',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Tous les mots sont employés'), findsOneWidget);
    await _toucher(tester, find.byKey(const Key('enregistrer_dictee')));
    final d = recu!.lecon.dictee!;
    expect(lireJour(d.dateBilan)!.weekday, DateTime.monday);
    expect(d.phrases.length, 4);
  });

  testWidgets('modification : les nouveaux champs sont gardés', (tester) async {
    await _preparer(tester);
    final lecon = LessonModel.fromJson(
      jsonSintraComplet(dateBilan: '2026-11-27'),
    );
    for (final (origine, modifier) in [
      (lecon, true),
      (leconSintra(ajoutee: '2026-11-23'), false),
    ]) {
      ResultatEdition? recu;
      await tester.pumpWidget(
        _appli(
          Builder(
            key: UniqueKey(),
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  recu = await Navigator.push<ResultatEdition>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => DicteeEditionView(
                        initiale: LeconImportee('Français', origine),
                        complet: true,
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
      await _toucher(tester, find.text('ouvrir'));
      if (modifier) {
        await tester.enterText(find.byKey(const Key('mot_0')), 'les gens');
        await tester.pumpAndSettle();
      }
      await _toucher(tester, find.byKey(const Key('enregistrer_dictee')));
      // La feuille sans modification a des mots hors des phrases.
      if (!modifier) {
        await _toucher(tester, find.byKey(const Key('enregistrer_incomplet')));
      }
      final d = recu!.importee.lecon.dictee!;
      final avant = origine.dictee!;
      expect(d.dateBilan, avant.dateBilan);
      expect(
        d.mots.skip(1).map((m) => m.toJson()),
        avant.mots.skip(1).map((m) => m.toJson()),
      );
    }
  });
}
