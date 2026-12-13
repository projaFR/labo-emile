import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/logic/dictee_cahier_logic.dart';
import 'package:myapp/logic/dictee_logic.dart';
import 'package:myapp/logic/lecon_json_logic.dart';
import 'package:myapp/services/memoire_service.dart';
import 'package:myapp/services/settings_service.dart';
import 'package:myapp/services/voix_base.dart';
import 'package:myapp/theme.dart';
import 'package:myapp/views/dictee_edition_view.dart';
import 'package:myapp/views/dictee_seance_screen.dart';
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
  testWidgets('dictée sur cahier : sans clavier, texte caché, 2 étoiles, '
      'mots rouges gardés', (tester) async {
    await _preparer(tester);
    final voix = FausseVoix();
    await tester.pumpWidget(
      _appli(HomeScreen(voix: voix, horloge: () => DateTime(2026, 11, 24))),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('La dictée de la semaine'), findsOneWidget);
    expect(find.textContaining('Dictée sur cahier'), findsOneWidget);

    await tester.tap(find.byKey(const Key('commencer_dictee')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cahier_commencer')));
    await tester.pumpAndSettle();

    // 1. Mots difficiles : je regarde, je cache, j'écris, je vérifie.
    expect(find.byType(TextField), findsNothing);
    var mots = 0;
    while (find.byKey(const Key('cahier_vu')).evaluate().isNotEmpty) {
      expect(find.byKey(const Key('cahier_mot_affiche')), findsOneWidget);
      await tester.tap(find.byKey(const Key('cahier_vu')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cahier_mot_affiche')), findsNothing);
      expect(find.byKey(const Key('cahier_mot_cache')), findsOneWidget);
      await tester.tap(find.byKey(const Key('cahier_ecrit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cahier_mot_affiche')), findsOneWidget);
      await tester.tap(
        find.byKey(Key(mots == 1 ? 'cahier_mot_ko' : 'cahier_mot_ok')),
      );
      await tester.pumpAndSettle();
      mots++;
    }
    expect(mots, 8);

    // 2. La dictée : tout le texte lu une fois, puis par groupes ; jamais écrit.
    final phrases = dicteeSintra().phrases;
    expect(find.byKey(const Key('cahier_commencer_dictee')), findsNothing);
    await tester.tap(find.byKey(const Key('cahier_ecouter_texte')));
    await tester.pumpAndSettle();
    expect(voix.lus.last, phrases.join(' '));
    await tester.tap(find.byKey(const Key('cahier_commencer_dictee')));
    await tester.pumpAndSettle();
    var groupes = 0;
    while (find.byKey(const Key('cahier_suivant')).evaluate().isNotEmpty) {
      expect(find.byType(TextField), findsNothing);
      for (final p in phrases) {
        expect(
          find.textContaining(p.split(' ').take(2).join(' ')),
          findsNothing,
          reason: 'le texte ne s\'affiche jamais',
        );
      }
      expect(find.textContaining('Majuscule ? Point ?'), findsOneWidget);
      final avant = voix.lus.length;
      await tester.tap(find.byKey(const Key('cahier_repeter')));
      await tester.tap(find.byKey(const Key('cahier_lent')));
      expect(voix.lus.length, avant + 2);
      expect(voix.lus.last, voix.lus[avant]);
      await tester.tap(find.byKey(const Key('cahier_suivant')));
      await tester.pumpAndSettle();
      groupes++;
    }
    expect(groupes, greaterThan(phrases.length));

    // 3. Je me relis : tout le texte, puis 3 questions.
    await tester.tap(find.byKey(const Key('cahier_relire')));
    expect(voix.lus.last, phrases.join(' '));
    await tester.tap(find.byKey(const Key('cahier_relu')));
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      expect(find.textContaining('Question ${i + 1} sur 3'), findsOneWidget);
      await tester.tap(find.byKey(const Key('cahier_question_ok')));
      await tester.pumpAndSettle();
    }

    // 4. Je me corrige : le bon texte, mots touchés en rouge, réécriture.
    await tester.tap(find.byKey(const Key('cahier_puce_1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cahier_phrase_suivante')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cahier_phrase_suivante')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cahier_phrase_suivante')));
    await tester.pumpAndSettle();
    expect(find.text('Les gens'), findsOneWidget);
    await tester.tap(find.byKey(const Key('cahier_reecrit')));
    await tester.pumpAndSettle();

    // 5. Chasse aux fautes : ici on abandonne (l'étoile 3 est testée à part).
    expect(find.byKey(const Key('chasse_texte')), findsOneWidget);
    await tester.tap(find.byKey(const Key('chasse_abandon')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('chasse_continuer')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('cahier_etoile_1')), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('${kTitreSintra}_star_astuces'), isTrue);
    expect(prefs.getBool('${kTitreSintra}_star_train'), isTrue);
    expect(prefs.getBool('${kTitreSintra}_star_quiz'), isNot(true));
    final histo = lireHistoriqueRouges(
      prefs.getString(cleMotsRouges(kTitreSintra)),
    );
    expect(histo.single.rouges, ['Les gens']);
    expect(histo.single.jour, '2026-11-24');
    expect(histo.single.difficiles, hasLength(1));
    // Les confettis des étoiles ne « se posent » jamais : on avance le temps.
    await tester.tap(find.byKey(const Key('cahier_terminer')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('bilan : la phrase reste dans le champ pour être corrigée', (
    tester,
  ) async {
    await _preparer(tester);
    const phrase = 'Les gens admirent les ruines.';
    await tester.pumpWidget(
      _appli(
        DicteeSeanceScreen(
          dictee: dicteeSintra(),
          activite: ActiviteDictee.bilan,
          items: [itemPhrase(phrase)],
          voix: FausseVoix(),
          onSuccess: () {},
          onFailure: () {},
          onDecouvert: (_) {},
          onTerminee: (_) => false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Commencer'));
    await tester.pumpAndSettle();

    final champ = find.byKey(const Key('saisie_dictee'));
    String contenu() => tester.widget<TextField>(champ).controller!.text;
    Future<void> verifier([String? t]) async {
      if (t != null) await tester.enterText(champ, t);
      await tester.tap(find.text('Vérifier'));
      await tester.pumpAndSettle();
    }

    const faux = 'les gens admirent les ruine';
    await verifier(faux);
    expect(contenu(), faux);
    expect(find.byKey(const Key('faute_surlignee')), findsOneWidget);
    // Sans changement : le 2e essai n'est pas consommé.
    await verifier();
    expect(find.byKey(const Key('bon_texte')), findsNothing);
    const encoreFaux = 'les gens admirent les ruinse';
    await verifier(encoreFaux);
    expect(contenu(), encoreFaux);
    expect(find.byKey(const Key('bon_texte')), findsOneWidget);
    await verifier();
    await verifier();
    expect(find.text('Continuer, on le reverra'), findsNothing);
    final cle = cleMot('fr', 'les ruines');
    expect(MemoireService().memoire.etat(cle)!.ratees, 1);
    await verifier(phrase);
    expect(find.text('Voir le résultat'), findsOneWidget);
    expect(MemoireService().memoire.etat(cle)!.reps, 1);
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
    // Page de la dictée : une seule séance, sur cahier, sans clavier.
    expect(find.byKey(const Key('activite_cahier')), findsOneWidget);
    expect(find.byKey(const Key('activite_mots')), findsNothing);
    expect(find.byKey(const Key('activite_bilan')), findsNothing);
    expect(find.byKey(const Key('carte_chasse')), findsOneWidget);
    expect(find.textContaining('☆ chasse aux fautes'), findsOneWidget);
    await tester.tap(find.byKey(const Key('activite_cahier')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cahier_commencer')));
    await tester.pumpAndSettle();
    // Les mots difficiles se font sans voix ; la dictée, elle, en demande une.
    while (find.byKey(const Key('cahier_vu')).evaluate().isNotEmpty) {
      await tester.tap(find.byKey(const Key('cahier_vu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('cahier_ecrit')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('cahier_mot_ok')));
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('Pas de voix française'), findsOneWidget);
    final ecouter = tester.widget<ElevatedButton>(
      find.byKey(const Key('cahier_ecouter_texte')),
    );
    expect(ecouter.onPressed, isNull);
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
    await tester.tap(find.byKey(const Key('enregistrer_incomplet')));
    await tester.pumpAndSettle();
    expect(find.text('Remplacer la leçon existante ?'), findsOneWidget);
    await tester.tap(find.text('ANNULER'));
    await tester.pumpAndSettle();
    expect(recu, isNull);

    await tester.ensureVisible(bouton);
    await tester.pumpAndSettle();
    await tester.tap(bouton);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('enregistrer_incomplet')));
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
