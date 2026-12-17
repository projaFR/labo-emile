import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/logic/dictee_cahier_logic.dart';
import 'package:myapp/models/lesson_model.dart';
import 'package:myapp/services/settings_service.dart';
import 'package:myapp/services/voix_base.dart';
import 'package:myapp/theme.dart';
import 'package:myapp/views/dictee_cahier_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Voix implements Voix {
  @override
  Future<EtatVoix> verifier(String langue) async => EtatVoix.ok;
  @override
  Future<EtatVoix> dire(String t, String l, {bool lent = false}) async =>
      EtatVoix.ok;
  @override
  Future<void> arreter() async {}
}

const _phrases = ['Le chat dort.', 'Le chien joue.', 'Les oiseaux chantent.'];

const _dictee = DicteeModel(
  mots: [MotDictee(mot: 'le chat', categorie: 'nom')],
  phrases: _phrases,
);

class _Suivi {
  final etoiles = <int>[];
  final etapes = <List<String>>[];
  final rouges = <List<String>>[];
  final reprises = <RepriseDictee?>[];
}

Future<void> _ouvrir(
  WidgetTester tester,
  _Suivi suivi, {
  RepriseDictee? reprise,
}) async {
  SharedPreferences.setMockInitialValues({
    'reglage_sons': false,
    'reglage_vibrations': false,
  });
  await SettingsService().load();
  tester.view.physicalSize = const Size(900, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(LaboColors.light),
      home: DicteeCahierScreen(
        key: UniqueKey(),
        dictee: _dictee,
        titre: 'T',
        motsPieges: const [],
        voix: _Voix(),
        graine: 1,
        reprise: reprise,
        onReprise: suivi.reprises.add,
        onEtoile: suivi.etoiles.add,
        onEtapeFinie: suivi.etapes.add,
        onRouges: (r, _) => suivi.rouges.add(r),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _toucher(WidgetTester tester, String cle) async {
  final f = find.byKey(Key(cle));
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> _commencerDictee(WidgetTester tester) async {
  await _toucher(tester, 'cahier_commencer');
}

Future<void> _relire(WidgetTester tester) async {
  await _toucher(tester, 'cahier_relu');
  for (var i = 0; i < kQuestionsRelecture.length; i++) {
    await _toucher(tester, 'cahier_question_ok');
  }
}

void main() {
  test('reprise oubliée si le texte change ou si elle est abîmée', () {
    final json = const RepriseDictee(
      phrase: 1,
      rouges: ['chat'],
    ).ecrire(_phrases);
    expect(RepriseDictee.lire(json, _phrases)!.rouges, ['chat']);
    expect(RepriseDictee.lire(json, ['Autre.', 'Texte.']), isNull);
    expect(RepriseDictee.lire('abîmé', _phrases), isNull);
    expect(RepriseDictee.lire(null, _phrases), isNull);
  });

  testWidgets('pause : on corrige ce qui est écrit, sans étoile', (
    tester,
  ) async {
    final suivi = _Suivi();
    await _ouvrir(tester, suivi);
    await _commencerDictee(tester);
    // Confirmation : « non » continue la dictée.
    await _toucher(tester, 'cahier_arreter');
    await _toucher(tester, 'cahier_confirmer_non');
    expect(find.text('Phrase 1 sur 3'), findsOneWidget);
    await _toucher(tester, 'cahier_arreter');
    await _toucher(tester, 'cahier_confirmer_oui');
    await _relire(tester);
    expect(find.text('Phrase 1 sur 3'), findsOneWidget);
    await _toucher(tester, 'cahier_puce_1');
    await _toucher(tester, 'cahier_phrase_suivante');
    // Sauvegarde automatique : la correction en cours est retenue.
    expect(suivi.reprises.last!.etat!['etape'], 'aReecrire');
    await _toucher(tester, 'cahier_reecrit');
    expect(suivi.reprises.last!.phrase, 1);
    expect(suivi.reprises.last!.etat, isNull);
    expect(suivi.reprises.last!.rouges, ['Le chat']);
    expect(suivi.etoiles, isEmpty);
    expect(suivi.rouges, isEmpty);
    expect(find.textContaining('à la phrase 2 sur 3'), findsOneWidget);
  });

  testWidgets('reprise : la suite seulement, puis étoiles et tous les rouges', (
    tester,
  ) async {
    final suivi = _Suivi();
    await _ouvrir(
      tester,
      suivi,
      reprise: const RepriseDictee(phrase: 1, rouges: ['Le chat']),
    );
    await _commencerDictee(tester);
    expect(find.text('Phrase 2 sur 3'), findsOneWidget);
    while (find.byKey(const Key('cahier_suivant')).evaluate().isNotEmpty) {
      await _toucher(tester, 'cahier_suivant');
    }
    expect(suivi.etoiles, isEmpty);
    await _relire(tester);
    expect(find.text('Phrase 2 sur 3'), findsOneWidget);
    await _toucher(tester, 'cahier_phrase_suivante');
    await _toucher(tester, 'cahier_phrase_suivante');
    // Rien à réécrire : les rouges d'avant ont déjà été recopiés.
    expect(suivi.rouges.single, ['Le chat']);
    expect(suivi.etoiles, isEmpty);
    expect(suivi.etapes, hasLength(1)); // l'étape (l'étoile de phrases) est finie
    expect(suivi.reprises.last, isNull);
  });

  testWidgets('reprise : tout recommencer depuis le début', (tester) async {
    final suivi = _Suivi();
    await _ouvrir(tester, suivi, reprise: const RepriseDictee(phrase: 2));
    await _toucher(tester, 'cahier_recommencer');
    await _toucher(tester, 'cahier_confirmer_oui');
    expect(suivi.reprises, [null]);
    await _commencerDictee(tester);
    expect(find.text('Phrase 1 sur 3'), findsOneWidget);
  });
}
