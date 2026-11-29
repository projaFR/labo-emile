import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/logic/choix_voix.dart';
import 'package:myapp/logic/sauvegarde.dart';
import 'package:myapp/services/voix_base.dart';
import 'package:myapp/services/voix_windows.dart';
import 'package:myapp/widgets/dialogue_voix.dart';
import 'package:shared_preferences/shared_preferences.dart';

InfoVoix _v(String nom, [String langue = 'fr-FR', String? id]) =>
    InfoVoix(id ?? 'com.apple.voice.compact.$langue.$nom', nom, langue);

/// Liste comme sur un iPad : les voix fantaisie viennent en premier.
final _ipad = [
  _v('Eddy (français (France))', 'fr-FR', 'com.apple.eloquence.fr-FR.Eddy'),
  _v('Flo (français (France))'),
  _v('Grand-mère (français (France))'),
  _v('Jacques', 'fr-FR', 'com.apple.eloquence.fr-FR.Jacques'),
  _v('Rocko'),
  _v('Amélie', 'fr-CA'),
  _v('Nicolas'),
  _v('Marie'),
  _v('Thomas'),
  _v('Albert', 'en-US'),
  _v('Zarvox', 'en-US'),
  _v('Samantha', 'en-US'),
  _v('Daniel', 'en-GB'),
];

class _Fausse implements VoixAvecListe {
  final dites = <String>[];

  @override
  Future<List<InfoVoix>> lister() async => _ipad;
  @override
  Future<EtatVoix> verifier(String langue) async => EtatVoix.ok;
  @override
  Future<EtatVoix> dire(String texte, String langue, {bool lent = false}) async {
    dites.add(texte);
    return EtatVoix.ok;
  }

  @override
  Future<void> arreter() async {}
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await ReglagesVoix.charger();
  });

  test('iPad : Thomas, sans voix fantaisie, fr-CA en dernier', () {
    expect(
      [for (final v in voixClassees(_ipad, 'fr')) v.nom],
      ['Thomas', 'Marie', 'Nicolas', 'Amélie'],
    );
    expect(
      [for (final v in voixClassees(_ipad, 'en')) v.nom],
      ['Daniel', 'Samantha'],
    );
  });

  test('une voix premium puis améliorée passe devant', () {
    final l = [
      ..._ipad,
      _v('Audrey (améliorée)'),
      _v('Aurélie (Premium)'),
      _v('Amélie (Premium)', 'fr-CA'),
    ];
    expect(
      [for (final v in voixClassees(l, 'fr').take(3)) v.nom],
      ['Aurélie (Premium)', 'Audrey (améliorée)', 'Thomas'],
    );
  });

  test('choix du parent, voix disparue, rien dans la langue', () {
    final marie = _ipad[7].id;
    expect(choisirVoix(_ipad, 'fr', choisie: marie)!.nom, 'Marie');
    expect(choisirVoix(_ipad, 'fr', choisie: 'disparue')!.nom, 'Thomas');
    expect(choisirVoix([_v('Daniel', 'en-GB')], 'fr'), isNull);
    expect(choisirVoix([_v('Eddy')], 'fr')!.nom, 'Eddy');
  });

  test('réglage local : gardé, hors sauvegarde, lecture lente cohérente', () async {
    await ReglagesVoix.choisir('fr', 'Microsoft Julie');
    await ReglagesVoix.reglerVitesse(1);
    await ReglagesVoix.charger();
    expect(ReglagesVoix.choisie('fr'), 'Microsoft Julie');
    expect(environnementLecture('a', 'fr')['LABO_VITESSE'], '-1');
    expect(environnementLecture('a', 'fr', lent: true)['LABO_VITESSE'], '-4');
    expect(environnementLecture('a', 'fr')['LABO_VOIX'], 'Microsoft Julie');
    final prefs = await SharedPreferences.getInstance();
    final sauvegarde = construireSauvegarde({
      for (final k in prefs.getKeys()) k: prefs.get(k)!,
    });
    expect(sauvegarde.toString(), isNot(contains('voix')));
    final v = voixAnnoncee('VOIX fr-FR|Microsoft Julie')!;
    expect((v.nom, v.langue), ('Microsoft Julie', 'fr-FR'));
  });

  testWidgets('dialogue : Automatique, choix, écouter', (tester) async {
    final voix = _Fausse();
    await tester.pumpWidget(MaterialApp(home: DialogueVoix(voix: voix)));
    await tester.pumpAndSettle();
    expect(find.text('Automatique'), findsNWidgets(2));
    await tester.tap(find.byKey(const Key('voix_fr')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Eddy'), findsNothing);
    await tester.tap(find.text('Marie (fr-FR)').last);
    await tester.pumpAndSettle();
    expect(ReglagesVoix.choisie('fr'), _ipad[7].id);
    await tester.tap(find.byKey(const Key('ecouter_fr')));
    await tester.pumpAndSettle();
    expect(voix.dites.single, contains('château'));
  });
}
