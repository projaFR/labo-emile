import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/logic/dictee_logic.dart';
import 'package:myapp/logic/lecon_json_logic.dart';
import 'package:myapp/services/memoire_service.dart';
import 'package:myapp/services/settings_service.dart';
import 'package:myapp/services/voix_base.dart';
import 'package:myapp/theme.dart';
import 'package:myapp/views/dictee_edition_view.dart';
import 'package:myapp/views/home_screen.dart';
import 'package:myapp/views/import_lecon_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dictee_exemple.dart';

class FausseVoix implements Voix {
  EtatVoix reponse;
  final List<String> lus = [];
  FausseVoix([this.reponse = EtatVoix.ok]);

  @override
  Future<EtatVoix> verifier(String langue) async => reponse;

  @override
  Future<EtatVoix> dire(
    String texte,
    String langue, {
    bool lent = false,
  }) async {
    lus.add(texte);
    return reponse;
  }

  @override
  Future<void> arreter() async {}
}

Future<void> _preparer(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({
    'custom_lessons': jsonEncode({
      'Français': [leconSintra().toJson()],
    }),
    'reglage_sons': false,
    'reglage_vibrations': false,
  });
  await SettingsService().load();
  await MemoireService().charger(forcer: true);
  tester.view.physicalSize = const Size(900, 2200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Revient à l'accueil avant la fin du test, comme dans la vraie appli.
Future<void> _fermer(WidgetTester tester) async {
  tester
      .state<NavigatorState>(find.byType(Navigator))
      .popUntil((r) => r.isFirst);
  await tester.pumpAndSettle(const Duration(seconds: 5));
}

Widget _appli(Widget w) =>
    MaterialApp(theme: buildTheme(LaboColors.light), home: w);

void main() {
  testWidgets('découvrir : regarder, cacher, écrire, faute, recopie', (
    tester,
  ) async {
    await _preparer(tester);
    final voix = FausseVoix();
    await tester.pumpWidget(
      _appli(HomeScreen(voix: voix, horloge: () => DateTime(2026, 11, 24))),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('La dictée de la semaine'), findsOneWidget);
    expect(find.textContaining('Découvrir les mots'), findsOneWidget);
    expect(find.textContaining('Leçon du soir'), findsOneWidget);

    await tester.tap(find.byKey(const Key('commencer_dictee')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Au pluriel'), findsOneWidget);
    await tester.tap(find.text('Commencer'));
    await tester.pumpAndSettle();
    expect(find.text('des gens'), findsOneWidget);
    expect(voix.lus.single, contains('des gens'));

    await tester.tap(find.text('Je le cache et j\'écris'));
    await tester.pumpAndSettle();
    expect(find.text('des gens'), findsNothing);
    final champ = tester.widget<TextField>(
      find.byKey(const Key('saisie_dictee')),
    );
    expect(champ.autocorrect, isFalse);
    expect(champ.enableSuggestions, isFalse);
    expect(champ.spellCheckConfiguration!.spellCheckEnabled, isFalse);

    Future<void> ecrire(String t) async {
      await tester.enterText(find.byKey(const Key('saisie_dictee')), t);
      await tester.tap(find.text('Vérifier'));
      await tester.pumpAndSettle();
    }

    await ecrire('des gen');
    expect(find.byKey(const Key('faute_surlignee')), findsOneWidget);
    expect(find.text('des gens'), findsNothing, reason: 'pas encore montré');
    await ecrire('des jens');
    expect(find.byKey(const Key('bon_texte')), findsOneWidget);
    expect(find.text('Réécris-le juste'), findsOneWidget);
    await ecrire('des gens');
    expect(find.text('Suivant'), findsOneWidget);
    final cle = cleMot('fr', 'des gens');
    expect(MemoireService().memoire.etat(cle)!.ratees, 1);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('seance_vus_$kTitreSintra'), [cle]);

    await tester.tap(find.byKey(const Key('reecouter')));
    await tester.tap(find.text('Suivant'));
    await tester.pumpAndSettle();
    expect(find.text('les pays'), findsOneWidget);
    expect(voix.lus.last, contains('les pays'));
    await _fermer(tester);
  });

  testWidgets('sans voix française : message clair, pas de dictée', (
    tester,
  ) async {
    await _preparer(tester);
    final voix = FausseVoix(EtatVoix.pasDeVoix);
    await tester.pumpWidget(
      _appli(HomeScreen(voix: voix, horloge: () => DateTime(2026, 11, 24))),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Toutes les activités'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('activite_bilan')), findsOneWidget);
    await tester.tap(find.byKey(const Key('activite_mots')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Pas de voix française'), findsOneWidget);
    expect(find.text('Commencer'), findsNothing);
    await tester.tap(find.text('Revenir'));
    await tester.pumpAndSettle();
    // Les verbes restent faisables sans le son.
    await tester.tap(find.byKey(const Key('activite_verbes')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Commencer'));
    await tester.pumpAndSettle();
    expect(find.textContaining('______'), findsOneWidget);
    expect(voix.lus, isEmpty);
    await _fermer(tester);
  });

  testWidgets('import : liste corrigeable, confirmation avant écrasement', (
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
                      titresExistants: const {kTitreSintra},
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
    expect(find.text('24 mots'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('mot_0')), 'les gens');
    await tester.ensureVisible(find.byKey(const Key('supprimer_mot_1')));
    await tester.tap(find.byKey(const Key('supprimer_mot_1')));
    await tester.pumpAndSettle();
    expect(find.text('23 mots'), findsOneWidget);

    final bouton = find.byKey(const Key('enregistrer_dictee'));
    await tester.ensureVisible(bouton);
    await tester.tap(bouton);
    await tester.pumpAndSettle();
    expect(find.text('Remplacer la leçon existante ?'), findsOneWidget);
    await tester.tap(find.text('ANNULER'));
    await tester.pumpAndSettle();
    expect(recu, isNull);

    await tester.ensureVisible(bouton);
    await tester.pumpAndSettle();
    await tester.tap(bouton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('REMPLACER'));
    await tester.pumpAndSettle();
    final d = recu!.lecon.dictee!;
    expect(d.mots.length, 23);
    expect(d.mots.first.mot, 'les gens');
    expect(d.mots[1].mot, 'les monuments');
    expect(d.ajoutee, isNotEmpty);
    expect(recu!.lecon.code, 'G5');
  });

  testWidgets('coller un JSON de dictée ouvre la vérification', (tester) async {
    await _preparer(tester);
    var importees = 0;
    await tester.pumpWidget(
      _appli(
        Scaffold(
          body: ImportLeconView(onLessonImported: (_, _) => importees++),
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
      jsonEncode(jsonSintra()),
    );
    await tester.ensureVisible(find.text('Analyser 🚀'));
    await tester.tap(find.text('Analyser 🚀'));
    await tester.pumpAndSettle();
    expect(find.text('Vérifier la dictée'), findsOneWidget);
    expect(importees, 0, reason: 'rien n\'est enregistré avant validation');
  });
}
