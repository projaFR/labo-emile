import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/services/ecran_allume.dart';
import 'package:myapp/views/chasse_fautes_screen.dart';
import 'package:myapp/views/import_lecon_view.dart';
import 'package:myapp/views/tables_seance_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  toutesLesSeances();
  testWidgets('écran gardé allumé puis relâché en quittant', (tester) async {
    final appels = <bool>[];
    final avant = EcranAllume.appliquer;
    EcranAllume.appliquer = (allume) async => appels.add(allume);
    addTearDown(() => EcranAllume.appliquer = avant);

    await tester.pumpWidget(
      MaterialApp(
        home: ChasseMotsRougesScreen(chasses: const [], onResultat: (_, _) {}),
      ),
    );
    expect(appels, [true]);

    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    expect(appels, [true, false]);
  });
}

void _suivreEcran(WidgetTester tester, List<bool> appels) {
  final avant = EcranAllume.appliquer;
  EcranAllume.appliquer = (allume) async => appels.add(allume);
  addTearDown(() => EcranAllume.appliquer = avant);
}

void toutesLesSeances() {
  testWidgets('tables : écran allumé pendant la séance, relâché après', (
    tester,
  ) async {
    final appels = <bool>[];
    _suivreEcran(tester, appels);
    await tester.pumpWidget(
      MaterialApp(
        home: TablesSeanceScreen(
          titre: 'T',
          questions: const [],
          onSuccess: () {},
          onFailure: () {},
        ),
      ),
    );
    expect(appels, [true]);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    expect(appels, [true, false]);
  });

  testWidgets('fabrication avec Gemini : écran allumé tant que l\'écran '
      'd\'import est ouvert', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final appels = <bool>[];
    _suivreEcran(tester, appels);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ImportLeconView(onLessonImported: (_, _) {})),
      ),
    );
    expect(appels, [true]);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump();
    expect(appels, [true, false]);
  });
}
