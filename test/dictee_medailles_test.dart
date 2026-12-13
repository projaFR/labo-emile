import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myapp/logic/accueil_logic.dart';
import 'package:myapp/logic/chasse_jeu_logic.dart';
import 'package:myapp/logic/dictee_cahier_logic.dart';
import 'package:myapp/logic/dictee_logic.dart';
import 'package:myapp/logic/dictee_medailles_logic.dart';
import 'package:myapp/logic/dictee_sync_logic.dart';
import 'package:myapp/logic/memoire.dart';
import 'package:myapp/logic/sauvegarde.dart';
import 'package:myapp/logic/sync_logic.dart';
import 'package:myapp/logic/trophees_logic.dart';
import 'package:myapp/models/lesson_model.dart';
import 'package:myapp/services/dictee_donnees_service.dart';
import 'package:myapp/services/labo_firestore_client.dart';
import 'package:myapp/services/labo_sync_service.dart';
import 'package:myapp/services/memoire_service.dart';
import 'package:myapp/services/settings_service.dart';
import 'package:myapp/services/voix_base.dart';
import 'package:myapp/theme.dart';
import 'package:myapp/views/aujourdhui_view.dart';
import 'package:myapp/views/dictee_cahier_screen.dart';
import 'package:myapp/views/dictee_hub_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dictee_exemple.dart';

class _Voix implements Voix {
  @override
  Future<EtatVoix> verifier(String langue) async => EtatVoix.ok;
  @override
  Future<EtatVoix> dire(String t, String l, {bool lent = false}) async =>
      EtatVoix.ok;
  @override
  Future<void> arreter() async {}
}

const String _titreEn = 'English week';

LessonModel _anglais() => LessonModel(
  titre: _titreEn,
  astuces: const [],
  exercices: const [],
  quiz: const [],
  dictee: const DicteeModel(langue: 'en', mots: []),
);

String _lecons() => jsonEncode({
  'Français': [leconSintra().toJson()],
  'Anglais': [_anglais().toJson()],
});

Map<String, Object> _ancien() => {
  'custom_lessons': _lecons(),
  '${kTitreSintra}_star_astuces': true,
  '${kTitreSintra}_star_train': true,
  '${_titreEn}_star_astuces': true,
  'reglage_sons': false,
};

/// Faux Firestore : une seule progression, aucune leçon distante.
class _Faux {
  Map<String, Object?>? progression;
  final Map<String, Map<String, Object?>> lecons = {};

  LaboFirestoreClient get client => LaboFirestoreClient(
    projectId: 'faux',
    jetonValide: () async => 'jeton',
    client: MockClient(_repondre),
  );

  http.Response _json(Object corps, [int code = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(corps)), code);

  Map<String, Object?> _coder(Map<String, Object?> champs) => {
    'fields': {
      for (final e in champs.entries) e.key: encodeValeurFirestore(e.value),
    },
  };

  Future<http.Response> _repondre(http.Request r) async {
    final chemin = r.url.path.split('/documents/').last;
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

  ProgressionSync? get lue =>
      ProgressionSync.tryFromJsonString(progression?['json'] as String?);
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

void main() {
  group('conversion des anciennes étoiles (stockage local)', () {
    test('une seule fois : Bronze déjà faite, étoiles à zéro, anglais compris', () async {
      SharedPreferences.setMockInitialValues(_ancien());
      final prefs = await SharedPreferences.getInstance();
      expect(await convertirDicteesSiBesoin(prefs), isTrue);
      for (final s in ['astuces', 'train', 'quiz']) {
        expect(prefs.getBool('${kTitreSintra}_star_$s') ?? false, isFalse);
      }
      expect(prefs.getBool('${_titreEn}_star_astuces') ?? false, isFalse);
      expect(medaillesStockees(prefs, _titreEn).bronzeDejaFaite, isTrue);
      expect(prefs.getString(kCleConversionAnglais), isNotEmpty);
      final m = medaillesStockees(prefs, kTitreSintra);
      expect(m.a(MedailleDictee.bronze), isTrue);
      expect(m.bronzeDejaFaite, isTrue);
      expect(prefs.getString(kCleConversionDictees), isNotEmpty);

      // Une étoile du nouveau système gagnée ensuite n'est plus jamais touchée.
      await prefs.setBool('${kTitreSintra}_star_astuces', true);
      expect(await convertirDicteesSiBesoin(prefs), isFalse);
      expect(prefs.getBool('${kTitreSintra}_star_astuces'), isTrue);
    });

    test('données de dictée : lecture et écriture exactes', () async {
      SharedPreferences.setMockInitialValues({
        cleMotsRouges('A'): ajouterSeanceRouges(
          null,
          const SeanceRouges(jour: '2026-12-10', rouges: ['x'], id: 'i1'),
        ),
        cleReussitesRouges('A'): ajouterEssaiMotRouge(
          null,
          'x',
          '2026-12-11',
          reussi: true,
        ),
        cleChasseNiveau2('A'): true,
        cleChasseNiveau2Reussie('A'): ['2026-12-12'],
        cleMedaillesDictee('A'): const MedaillesDictee({
          MedailleDictee.bronze: 'deja',
        }).ecrire(),
        kCleConversionDictees: 'T',
      });
      final prefs = await SharedPreferences.getInstance();
      final d = lireDonneesDictees(prefs);
      expect(d.rouges['A']!.single.id, 'i1');
      expect(d.niveau2, {'A'});
      expect(d.niveau2Reussi['A'], {'2026-12-12'});
      expect(d.convertieLe, 'T');
      await ecrireDonneesDictees(prefs, const DonneesDictees());
      expect(prefs.getKeys().where((k) => k.contains('dictee_')), isEmpty);
      expect(prefs.getKeys().where((k) => k.startsWith('chasse_')), isEmpty);
      await ecrireDonneesDictees(prefs, d);
      expect(
        lireDonneesDictees(prefs).toJson().toString(),
        d.toJson().toString(),
      );
    });

    test('la sauvegarde et la restauration gardent les nouvelles clés', () async {
      SharedPreferences.setMockInitialValues({
        cleMotsRouges('A'): ajouterSeanceRouges(
          null,
          const SeanceRouges(jour: '2026-12-10', rouges: ['x']),
        ),
        cleReussitesRouges('A'): '{"v":1,"mots":{}}',
        cleChasseNiveau2('A'): true,
        cleChasseNiveau2Reussie('A'): ['2026-12-12'],
        cleMedaillesDictee('A'): const MedaillesDictee({
          MedailleDictee.argent: '2026-12-12',
        }).ecrire(),
        kCleConversionDictees: 'T',
        'parent_pin': '1234',
      });
      final prefs = await SharedPreferences.getInstance();
      final texte = await sauvegardeActuelle(prefs);
      expect(texte.contains('1234'), isFalse);
      final avant = valeursSauvegardables(prefs);
      expect(avant.keys, containsAll([
        cleMotsRouges('A'),
        cleMedaillesDictee('A'),
        cleChasseNiveau2('A'),
        cleChasseNiveau2Reussie('A'),
        kCleConversionDictees,
      ]));
      await prefs.remove(cleMedaillesDictee('A'));
      await prefs.setString(cleMotsRouges('B'), 'x');
      await appliquerSauvegarde(validerSauvegarde(texte), prefs);
      expect(valeursSauvegardables(prefs), avant);
    });

    test('une sauvegarde d\'avant 2.0.40 se restaure et se convertit', () async {
      SharedPreferences.setMockInitialValues({
        ..._ancien(),
        kCleConversionDictees: 'T',
      });
      final prefs = await SharedPreferences.getInstance();
      final ancienne = construireSauvegarde({
        'custom_lessons': _lecons(),
        '${kTitreSintra}_star_quiz': true,
      });
      await appliquerSauvegarde(validerSauvegarde(ancienne), prefs);
      expect(prefs.getString(kCleConversionDictees), isNull);
      expect(await convertirDicteesSiBesoin(prefs), isTrue);
      expect(prefs.getBool('${kTitreSintra}_star_quiz') ?? false, isFalse);
      expect(medaillesStockees(prefs, kTitreSintra).bronzeDejaFaite, isTrue);
    });

    test('médailles : calculées, enregistrées, jamais perdues', () async {
      SharedPreferences.setMockInitialValues({
        cleMotsRouges('A'): ajouterSeanceRouges(
          null,
          const SeanceRouges(jour: '2026-12-10', rouges: ['x']),
        ),
      });
      final prefs = await SharedPreferences.getInstance();
      var m = majMedaillesDictee(
        prefs,
        'A',
        [true, true, true],
        jour: '2026-12-10',
      );
      expect(m.a(MedailleDictee.bronze), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(medaillesStockees(prefs, 'A'), m);
      // Moins d'étoiles ensuite (remise à zéro) : la médaille reste.
      m = majMedaillesDictee(
        prefs,
        'A',
        [false, false, false],
        jour: '2026-12-11',
      );
      expect(m.a(MedailleDictee.bronze), isTrue);
      expect(m.obtenues[MedailleDictee.bronze], '2026-12-10');
    });
  });

  group('synchronisation (faux Firestore)', () {
    test('deux appareils, une ancienne appli : les vieilles étoiles ne reviennent pas', () async {
      SharedPreferences.setMockInitialValues(_ancien());
      final faux = _Faux();
      // Un document d'ancienne appli : vieilles étoiles, pas de `dictees`.
      faux.progression = {
        'json': ProgressionSync(
          diamants: 5,
          diamantsModifieLe: '2026-12-10T10:00:00.000Z',
          etoiles: {
            kTitreSintra: [false, false, true],
            _titreEn: [false, true, false],
          },
          cartesDiamant: const {},
          seanceVus: const {},
          memoireJson: Memoire().toJsonString(),
        ).toJsonString(),
        'modifieLe': '2026-12-10T10:00:00.000Z',
      };
      final sync = LaboSyncService()..viderFilesPourTest();
      await sync.synchroniserAvec(faux.client);

      // Appareil 1 : converti avant l'envoi.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('${kTitreSintra}_star_astuces') ?? false, isFalse);
      expect(prefs.getBool('${kTitreSintra}_star_quiz') ?? false, isFalse);
      var enLigne = faux.lue!;
      expect(enLigne.dictees.convertieLe, isNotNull);
      expect(enLigne.etoiles[kTitreSintra]!.every((e) => !e), isTrue);
      expect(enLigne.dictees.medailles[kTitreSintra]!.bronzeDejaFaite, isTrue);
      // L'anglais est converti aussi (2.0.41), des deux côtés.
      expect(enLigne.etoiles[_titreEn]!.every((e) => !e), isTrue);
      expect(enLigne.dictees.medailles[_titreEn]!.bronzeDejaFaite, isTrue);

      // Étoile du nouveau système gagnée sur l'appareil 1.
      await prefs.setBool('${kTitreSintra}_star_astuces', true);
      // Une ancienne appli (2.0.37) réécrit le document : sans `dictees`, avec
      // ses vieilles étoiles.
      final m = jsonDecode(faux.progression!['json'] as String)
          as Map<String, dynamic>
        ..remove('dictees');
      (m['etoiles'] as Map)[kTitreSintra] = [true, true, true];
      faux.progression = {
        'json': jsonEncode(m),
        'modifieLe': '2026-12-12T10:00:00.000Z',
      };
      await sync.synchroniserAvec(faux.client);
      expect(prefs.getBool('${kTitreSintra}_star_astuces'), isTrue);
      expect(prefs.getBool('${kTitreSintra}_star_train') ?? false, isFalse);
      expect(prefs.getBool('${kTitreSintra}_star_quiz') ?? false, isFalse);
      enLigne = faux.lue!;
      expect(enLigne.etoiles[kTitreSintra], [true, false, false]);
      expect(enLigne.dictees.convertieLe, isNotNull);
      expect(enLigne.dictees.medailles[kTitreSintra]!.a(MedailleDictee.bronze),
          isTrue);

      // Appareil 2 (téléphone), avec ses vieilles étoiles : converti à son tour,
      // sans rien renvoyer d'ancien.
      SharedPreferences.setMockInitialValues(_ancien());
      final prefs2 = await SharedPreferences.getInstance();
      await sync.synchroniserAvec(faux.client);
      expect(prefs2.getBool('${kTitreSintra}_star_astuces'), isTrue); // du PC
      expect(prefs2.getBool('${kTitreSintra}_star_train') ?? false, isFalse);
      expect(faux.lue!.etoiles[kTitreSintra], [true, false, false]);
    });

    test('mots rouges, réussites et médailles voyagent entre appareils', () async {
      final faux = _Faux();
      SharedPreferences.setMockInitialValues({
        'custom_lessons': _lecons(),
        kCleConversionDictees: 'T0',
        cleMotsRouges(kTitreSintra): ajouterSeanceRouges(
          null,
          const SeanceRouges(
            jour: '2026-12-10',
            rouges: ['jardins'],
            id: 'A1',
          ),
        ),
        cleMedaillesDictee(kTitreSintra): const MedaillesDictee({
          MedailleDictee.bronze: '2026-12-10',
        }).ecrire(),
      });
      final sync = LaboSyncService()..viderFilesPourTest();
      await sync.synchroniserAvec(faux.client);
      expect(faux.lue!.dictees.rouges[kTitreSintra], hasLength(1));

      SharedPreferences.setMockInitialValues({
        'custom_lessons': _lecons(),
        kCleConversionDictees: 'T0',
        cleMotsRouges(kTitreSintra): ajouterSeanceRouges(
          null,
          const SeanceRouges(
            jour: '2026-12-11',
            rouges: ['fées'],
            id: 'B1',
          ),
        ),
        cleReussitesRouges(kTitreSintra): ajouterEssaiMotRouge(
          null,
          'fées',
          '2026-12-12',
          reussi: true,
        ),
        cleMedaillesDictee(kTitreSintra): const MedaillesDictee({
          MedailleDictee.argent: '2026-12-12',
        }).ecrire(),
      });
      await sync.synchroniserAvec(faux.client);
      final prefs = await SharedPreferences.getInstance();
      final d = lireDonneesDictees(prefs);
      expect(d.rouges[kTitreSintra], hasLength(2));
      expect(d.medailles[kTitreSintra]!.a(MedailleDictee.bronze), isTrue);
      expect(d.medailles[kTitreSintra]!.a(MedailleDictee.argent), isTrue);
      expect(faux.lue!.dictees.reussites[kTitreSintra]!['fées'], hasLength(1));
      expect(faux.lue!.dictees.medailles[kTitreSintra]!.niveau.rang,
          NiveauBadge.argent.rang);
    });
  });

  group('écrans', () {
    testWidgets('fin de séance : médailles et « Papa vérifie »', (tester) async {
      await _preparer(tester);
      final d = dicteeSintra();
      final phrases = phrasesDeLaDictee(d);
      var calculees = 0;
      List<String>? rougesPapa;
      var codes = 0;
      await tester.pumpWidget(
        _appli(
          DicteeCahierScreen(
            dictee: d,
            titre: kTitreSintra,
            motsPieges: const [],
            voix: _Voix(),
            graine: 9,
            onEtoile: (_) {},
            onRouges: (_, _) {},
            medaillesAvant: const MedaillesDictee({
              MedailleDictee.bronze: 'deja',
            }),
            medaillesFin: (e) {
              calculees++;
              return const MedaillesDictee({MedailleDictee.bronze: 'deja'});
            },
            onPapaVerifie: (r) async {
              rougesPapa = r;
              return const MedaillesDictee({
                MedailleDictee.bronze: 'deja',
                MedailleDictee.or: '2026-12-13',
              });
            },
            demanderCode: (_) async {
              codes++;
              return true;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('cahier_commencer')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('cahier_ecouter_texte')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('cahier_commencer_dictee')));
      await tester.pumpAndSettle();
      while (find.byKey(const Key('cahier_suivant')).evaluate().isNotEmpty) {
        await tester.tap(find.byKey(const Key('cahier_suivant')));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const Key('cahier_relu')));
      await tester.pumpAndSettle();
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byKey(const Key('cahier_question_ok')));
        await tester.pumpAndSettle();
      }
      for (var i = 0; i < phrases.length; i++) {
        await tester.tap(find.byKey(const Key('cahier_phrase_suivante')));
        await tester.pumpAndSettle();
      }
      // Sans mot rouge : la chasse. On l'abandonne pour atteindre la fin.
      expect(find.text('5. Chasse aux fautes'), findsOneWidget);
      await tester.tap(find.byKey(const Key('chasse_abandon')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chasse_continuer')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cahier_terminer')), findsOneWidget);
      expect(calculees, 1);
      expect(find.byKey(const Key('medaille_bronze')), findsOneWidget);
      expect(find.textContaining('Déjà faite'), findsOneWidget);
      expect(find.text('Nouveau !'), findsNothing); // « déjà faite » d'avant

      await tester.ensureVisible(find.byKey(const Key('papa_verifie')));
      await tester.tap(find.byKey(const Key('papa_verifie')));
      await tester.pumpAndSettle();
      expect(codes, 1);
      expect(find.text('Papa vérifie'), findsOneWidget);
      expect(find.byKey(const Key('papa_compte')), findsOneWidget);
      // Touche un mot : il devient rouge, un second appui l'enlève.
      await tester.tap(find.byKey(const Key('papa_puce_1_1')));
      await tester.pumpAndSettle();
      expect(find.textContaining('1 mot rouge'), findsOneWidget);
      await tester.tap(find.byKey(const Key('papa_puce_1_1')));
      await tester.pumpAndSettle();
      expect(find.textContaining('0 mot'), findsOneWidget);
      await tester.tap(find.byKey(const Key('papa_puce_1_1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('papa_valider')));
      await tester.pumpAndSettle();
      expect(rougesPapa, hasLength(1));
      expect(find.byKey(const Key('papa_a_verifie')), findsOneWidget);
      expect(find.byKey(const Key('medaille_or')), findsOneWidget);
      expect(find.text('Nouveau !'), findsOneWidget); // l'Or de « Papa vérifie »
      // Les étoiles de la séance n'ont pas bougé : toujours affichées.
      expect(find.byKey(const Key('cahier_etoile_1')), findsOneWidget);
    });

    testWidgets('sans l\'option, pas de bouton « Papa vérifie »', (tester) async {
      await _preparer(tester);
      await tester.pumpWidget(
        _appli(
          DicteeCahierScreen(
            dictee: const DicteeModel(mots: []),
            titre: 'Vide',
            motsPieges: const [],
            voix: _Voix(),
            onEtoile: (_) {},
            onRouges: (_, _) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('papa_verifie')), findsNothing);
    });

    testWidgets('page de la dictée : les 4 médailles et le conseil', (
      tester,
    ) async {
      await _preparer(tester);
      await tester.pumpWidget(
        _appli(
          DicteeHubScreen(
            lecon: LeconRef('Français', leconSintra()),
            etoiles: () => [true, true, true],
            memoire: () => Memoire(),
            vus: () => const {},
            lancer: (_) async {},
            lancerCahier: () async {},
            medailles: () => const MedaillesDictee({
              MedailleDictee.bronze: '2026-12-10',
              MedailleDictee.argent: '2026-12-12',
            }),
            horloge: () => DateTime(2026, 11, 24),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('carte_medailles')), findsOneWidget);
      for (final c in ['bronze', 'argent', 'or', 'diamant']) {
        expect(find.byKey(Key('medaille_$c')), findsOneWidget);
      }
      expect(find.text('Argent'), findsWidgets);
      expect(find.textContaining('Diamant'), findsWidgets);
    });

    testWidgets('accueil : la médaille de la dictée de la semaine', (tester) async {
      await _preparer(tester);
      await tester.pumpWidget(
        _appli(
          Scaffold(
            body: CarteDictee(
              titre: 'Sintra',
              activite: ActiviteDictee.mots,
              nbARevoir: 0,
              onCommencer: () {},
              onToutes: () {},
              niveauMedaille: NiveauBadge.argent,
            ),
          ),
        ),
      );
      expect(find.byKey(const Key('medaille_dictee_accueil')), findsOneWidget);
      expect(find.text('Argent'), findsOneWidget);
    });
  });
}
