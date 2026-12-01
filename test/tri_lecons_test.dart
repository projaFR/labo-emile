import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/logic/accueil_logic.dart';
import 'package:myapp/logic/tri_lecons_logic.dart';
import 'package:myapp/models/lesson_model.dart';
import 'package:myapp/theme.dart';
import 'package:myapp/views/lecons_view.dart';

LessonModel _lecon(
  String titre, {
  String? code,
  String? dateAjout,
}) => LessonModel(
  titre: titre,
  code: code,
  dateAjout: dateAjout,
  astuces: const [],
  exercices: const [],
  quiz: const [],
);

void main() {
  group('tri_lecons_logic', () {
    final lecons = [
      LeconRef(
        'Mathématiques',
        _lecon('Num 10 - Grands nombres', code: 'Num10', dateAjout: '2026-11-10T10:00:00Z'),
      ),
      LeconRef(
        'Français',
        _lecon('G2 - Le verbe', code: 'G2', dateAjout: '2026-11-28T10:00:00Z'),
      ),
      LeconRef(
        'Français',
        _lecon('Écriture des nombres', dateAjout: '2026-11-20T10:00:00Z'),
      ),
      LeconRef(
        'Mathématiques',
        _lecon('Num 4 - Fractions', code: 'Num4'),
      ),
    ];

    test('trierLecons ne mute pas la liste et gère les 5 tris', () {
      final revoir = {'Num 4 - Fractions': 4, 'G2 - Le verbe': 1};
      final maitrise = {'Num 4 - Fractions': 0.1, 'G2 - Le verbe': 0.5};
      int nbRevoir(LeconRef r) => revoir[r.lecon.titre] ?? 0;
      double valMaitrise(LeconRef r) => maitrise[r.lecon.titre] ?? 0.8;

      final parRecent = trierLecons(
        lecons,
        TriLecons.recent,
        nbARevoirDe: nbRevoir,
        maitriseDe: valMaitrise,
      );
      expect(
        parRecent.map((r) => r.lecon.titre).toList(),
        [
          'G2 - Le verbe',
          'Écriture des nombres',
          'Num 10 - Grands nombres',
          'Num 4 - Fractions',
        ],
      );

      final parNumero = trierLecons(
        lecons,
        TriLecons.numero,
        nbARevoirDe: nbRevoir,
        maitriseDe: valMaitrise,
      );
      expect(
        parNumero.map((r) => r.lecon.titre).toList(),
        [
          'G2 - Le verbe',
          'Num 4 - Fractions',
          'Num 10 - Grands nombres',
          'Écriture des nombres',
        ],
      );

      final parMatiere = trierLecons(
        lecons,
        TriLecons.matiere,
        nbARevoirDe: nbRevoir,
        maitriseDe: valMaitrise,
      );
      expect(
        parMatiere.map((r) => r.lecon.titre).toList(),
        [
          'G2 - Le verbe',
          'Écriture des nombres',
          'Num 4 - Fractions',
          'Num 10 - Grands nombres',
        ],
      );

      final parTitre = trierLecons(
        lecons,
        TriLecons.titre,
        nbARevoirDe: nbRevoir,
        maitriseDe: valMaitrise,
      );
      expect(
        parTitre.map((r) => r.lecon.titre).toList(),
        [
          'Écriture des nombres',
          'G2 - Le verbe',
          'Num 4 - Fractions',
          'Num 10 - Grands nombres',
        ],
      );

      final parRevoir = trierLecons(
        lecons,
        TriLecons.aRevoir,
        nbARevoirDe: nbRevoir,
        maitriseDe: valMaitrise,
      );
      expect(parRevoir.first.lecon.titre, 'Num 4 - Fractions');
      expect(parRevoir[1].lecon.titre, 'G2 - Le verbe');

      // Source intacte
      expect(lecons.first.lecon.titre, 'Num 10 - Grands nombres');
    });
  });

  testWidgets('LeconsView permet de changer le tri via le menu', (tester) async {
    final lecons = [
      LeconRef('Français', _lecon('G10 - Adjectifs', code: 'G10')),
      LeconRef('Français', _lecon('G2 - Verbe', code: 'G2')),
    ];
    TriLecons tri = TriLecons.titre;

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(LaboColors.light),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => LeconsView(
              toutes: lecons,
              matiereChoisie: null,
              onMatiere: (_) {},
              etoilesDe: (_) => const [false, false, false],
              maitriseDe: (_) => 0,
              nbARevoirDe: (_) => 0,
              onOuvrir: (_) {},
              onAjouter: () {},
              onParent: () {},
              triActif: tri,
              onTri: (nouveau) => setState(() => tri = nouveau),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('bouton_tri_lecons')), findsOneWidget);
    await tester.tap(find.byKey(const Key('bouton_tri_lecons')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tri_option_recent')));
    await tester.pumpAndSettle();

    expect(tri, TriLecons.recent);
  });
}
