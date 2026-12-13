// Les mots touchables se lisent en lignes, pas les uns sous les autres.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/logic/chasse_fautes_logic.dart';
import 'package:myapp/logic/chasse_jeu_logic.dart';
import 'package:myapp/views/chasse_fautes_screen.dart';
import 'package:myapp/views/papa_verifie_screen.dart';

const _phrases = [
  'Ce lieu de passage pour les caravanes des commerçants était célèbre pour '
      'sa culture et sa tolérance.',
];

void main() {
  for (final largeur in [360.0, 1200.0]) {
    testWidgets('texte en lignes, largeur $largeur', (tester) async {
      tester.view.physicalSize = Size(largeur, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final (cle, ecran) in [
        (
          'chasse_mot_0_',
          ChasseFautesScreen(
            titre: 'T',
            texte: fabriquerFautes(_phrases, seed: 1),
            niveau: 1,
            onTerminee: (ChasseFautes c) {},
          ),
        ),
        (
          'papa_puce_0_',
          const PapaVerifieScreen(phrases: _phrases, rouges: []),
        ),
      ]) {
        await tester.pumpWidget(MaterialApp(home: ecran));
        final a = tester.getRect(find.byKey(Key('${cle}0')));
        final b = tester.getRect(find.byKey(Key('${cle}1')));
        expect(b.top, a.top, reason: '$cle : même ligne');
        expect(b.left, greaterThanOrEqualTo(a.right));
        expect(a.width, lessThan(120));
      }
    });
  }
}
