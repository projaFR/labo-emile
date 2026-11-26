import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myapp/logic/edition_logic.dart';
import 'package:myapp/logic/memoire.dart';
import 'package:myapp/logic/sync_logic.dart';
import 'package:myapp/models/lesson_model.dart';
import 'package:myapp/services/labo_firestore_client.dart';
import 'package:myapp/services/labo_sync_service.dart';
import 'package:myapp/services/memoire_service.dart';
import 'package:myapp/services/questions_masquees_service.dart';
import 'package:myapp/services/settings_service.dart';
import 'package:myapp/theme.dart';
import 'package:myapp/views/home_screen.dart';
import 'package:myapp/views/import_lecon_view.dart';
import 'package:myapp/views/parent_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

LessonModel _lecon(String titre, [String question = 'Le hibou']) => LessonModel(
  titre: titre,
  astuces: [FlashcardModel(question: question, reponse: 'R')],
  exercices: const [],
  quiz: const [],
);

String _cle(String titre, [String q = 'Le hibou']) =>
    cleQuestion(titre, TypeQuestion.astuce, q);

/// Faux Firestore : la demande [suspendre] (« liste », « envoi » d'une leçon ou
/// « progression ») attend [reprendre], une seule fois.
class _Faux {
  final String suspendre;
  final Completer<void> reprendre = Completer<void>();
  bool atteint = false;

  /// Leçons distantes, par identifiant.
  final Map<String, Map<String, Object?>> lecons = {};
  Map<String, Object?>? progression;

  _Faux(this.suspendre);

  void ajouter(LessonModel l) {
    final d = LeconSyncDistante(
      id: identifiantLeconSync('Français', l.titre),
      matiere: 'Français',
      lecon: l,
      modifieLe: '2026-11-20T10:00:00.000Z',
    );
    lecons[d.id] = d.toFirestoreFields();
  }

  LaboFirestoreClient get client => LaboFirestoreClient(
    projectId: 'faux',
    jetonValide: () async => 'jeton',
    client: MockClient(_repondre),
  );

  Future<http.Response> _repondre(http.Request r) async {
    final chemin = r.url.path.split('/documents/').last;
    final lecture = r.method == 'GET';
    final etape = chemin.startsWith('labo_progression')
        ? (lecture ? 'progression' : '')
        : (lecture ? 'liste' : 'envoi');
    // La réponse est préparée avant l'attente, comme sur le vrai réseau.
    final reponse = _traiter(r, chemin);
    if (etape == suspendre && !atteint) {
      atteint = true;
      await reprendre.future;
    }
    return reponse;
  }

  Map<String, Object?> _coder(Map<String, Object?> champs) => {
    'fields': {
      for (final e in champs.entries) e.key: encodeValeurFirestore(e.value),
    },
  };

  http.Response _json(Object corps, [int code = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(corps)), code);

  http.Response _traiter(http.Request r, String chemin) {
    if (r.method == 'GET') {
      if (chemin == 'labo_lecons') {
        return _json({
          'documents': [
            for (final e in lecons.entries)
              {'name': 'x/labo_lecons/${e.key}', ..._coder(e.value)},
          ],
        });
      }
      final p = progression;
      return p == null ? _json({}, 404) : _json(_coder(p));
    }
    final champs = decodeChampsFirestore(
      (jsonDecode(r.body) as Map).cast<String, Object?>().map(
        (k, v) => MapEntry(
          k,
          (v as Map).map(
            (a, b) => MapEntry(a as String, (b as Map).cast<String, Object?>()),
          ),
        ),
      ),
    );
    if (chemin.startsWith('labo_lecons/')) {
      lecons[chemin.split('/').last] = champs;
    } else {
      progression = champs;
    }
    return _json({});
  }

  Iterable<String> get titresActifs => [
    for (final d in lecons.values)
      if (d['supprimee'] != true) d['titre'] as String,
  ];
}

Future<void> _preparer(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({
    'parent_pin': '1234',
    'reglage_sons': false,
    'reglage_vibrations': false,
    'custom_lessons': jsonEncode({
      'Français': [_lecon('Num6').toJson()],
    }),
    'memoire_v1': Memoire(
      etats: {
        _cle('Num6'): const EtatQuestion(
          boite: 4,
          retour: '2026-12-01',
          reps: 4,
        ),
      },
    ).toJsonString(),
  });
  await SettingsService().load();
  MemoireService().viderFileEcriture();
  LaboSyncService().viderFilesPourTest();
  await MemoireService().charger(forcer: true);
  await QuestionsMasqueesService().charger(forcer: true);
  tester.view.physicalSize = const Size(420, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(theme: buildTheme(LaboColors.light), home: const HomeScreen()),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Leçons'));
  await tester.pumpAndSettle();
}

Future<void> _toucher(WidgetTester tester, Finder f) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

/// Ouvre la modification de Num6 et saisit le nouveau titre, sans enregistrer.
Future<void> _commencer(WidgetTester tester) async {
  await _toucher(tester, find.byTooltip('Modifier la leçon').first);
  // La liste est triée : Num6 vient avant les leçons de base.
  await tester.enterText(find.byType(TextField).last, '1234');
  await tester.tap(find.text('VALIDER'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key('titre_lecon')), 'Num7');
}

Future<List<String>> _titresEnregistres() async {
  final prefs = await SharedPreferences.getInstance();
  final m = jsonDecode(prefs.getString('custom_lessons')!) as Map;
  return [
    for (final l in m.values)
      for (final j in l as List) (j as Map)['titre'] as String,
  ];
}

Future<void> _verifierRenommee(_Faux faux) async {
  expect(await _titresEnregistres(), unorderedEquals(['Num7', 'Recue']));
  expect(faux.titresActifs, unorderedEquals(['Num7', 'Recue']));
  final prefs = await SharedPreferences.getInstance();
  final m = Memoire.lire(prefs.getString('memoire_v1')).memoire;
  expect(m.etat(_cle('Num7'))!.boite, 4);
  expect(m.etat(_cle('Num6')), isNull);
  final p = ProgressionSync.tryFromJsonString(
    faux.progression!['json'] as String,
  )!;
  expect(Memoire.lire(p.memoireJson).memoire.etats.keys, [_cle('Num7')]);
}

Future<void> _fin(WidgetTester tester) async {
  tester
      .state<NavigatorState>(find.byType(Navigator))
      .popUntil((r) => r.isFirst);
  await tester.pumpAndSettle(const Duration(seconds: 5));
}

void main() {
  for (final etape in ['liste', 'envoi', 'progression']) {
    testWidgets('modification pendant la synchro (attente : $etape)', (
      tester,
    ) async {
      await _preparer(tester);
      final faux = _Faux(etape)
        ..ajouter(_lecon('Recue', 'Reçue'));
      // L'ancienne version est déjà en ligne, sauf pour suspendre un envoi.
      if (etape != 'envoi') faux.ajouter(_lecon('Num6'));
      await _commencer(tester);
      var finie = false;
      unawaited(
        LaboSyncService()
            .synchroniserAvec(faux.client)
            .then((_) => finie = true),
      );
      await tester.pumpAndSettle();
      expect(faux.atteint, isTrue);
      await _toucher(tester, find.byKey(const Key('enregistrer_lecon')));
      faux.reprendre.complete();
      await tester.pumpAndSettle(const Duration(seconds: 1));
      expect(finie, isTrue);
      await _verifierRenommee(faux);
      await _fin(tester);
      expect(find.text('Num7'), findsOneWidget);
      expect(find.text('Num6'), findsNothing);
      expect(find.text('Recue'), findsOneWidget);
    });
  }

  testWidgets('leçon changée par la synchro : rien écrasé, on rouvre', (
    tester,
  ) async {
    await _preparer(tester);
    await _commencer(tester);
    final faux = _Faux('rien')..ajouter(_lecon('Num6', 'Le hibou !'));
    var finie = false;
    unawaited(
      LaboSyncService()
          .synchroniserAvec(faux.client)
          .then((_) => finie = true),
    );
    for (var i = 0; i < 50 && !finie; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(finie, isTrue);
    await tester.pumpAndSettle();
    await _toucher(tester, find.byKey(const Key('enregistrer_lecon')));
    expect(find.text('La leçon a changé entre-temps'), findsOneWidget);
    expect(await _titresEnregistres(), ['Num6']);
    await tester.tap(find.text('ROUVRIR'));
    await tester.pumpAndSettle();
    await _toucher(tester, find.byKey(const Key('section_astuce')));
    await _toucher(tester, find.text('Astuce n°1'));
    expect(find.text('Le hibou !'), findsWidgets);
    await _fin(tester);
  });

  testWidgets('réimport : l\'ancienne correction est annulée', (tester) async {
    await _preparer(tester);
    await _commencer(tester);
    await _toucher(tester, find.byKey(const Key('enregistrer_lecon')));
    tester.view.physicalSize = const Size(900, 3000);
    await tester.pumpAndSettle();
    await _toucher(tester, find.byTooltip('Espace Parent'));
    await tester.enterText(find.byType(TextField).last, '1234');
    await tester.tap(find.text('VALIDER'));
    await tester.pumpAndSettle();
    final parent = tester.widget<ParentView>(find.byType(ParentView));
    parent.onReplaceLesson!('Num7');
    await tester.pumpAndSettle();
    final importer = tester.widget<ImportLeconView>(
      find.byType(ImportLeconView),
    );
    importer.onLessonImported('Français', _lecon('Num6'));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    final c = lireCorrections(prefs.getString(kCleCorrections));
    expect(c[_cle('Num6')]!.vers, _cle('Num6'));
    await _fin(tester);
  });
}
