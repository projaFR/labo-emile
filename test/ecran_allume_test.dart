import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/services/ecran_allume.dart';
import 'package:myapp/views/chasse_fautes_screen.dart';

void main() {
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
