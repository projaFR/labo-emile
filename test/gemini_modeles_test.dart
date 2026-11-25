import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myapp/logic/sauvegarde.dart';
import 'package:myapp/services/gemini_key_store.dart';
import 'package:myapp/services/gemini_lecon_service.dart';
import 'package:myapp/services/gemini_quota_store.dart';
import 'package:myapp/views/comparer_modeles_view.dart';
import 'package:myapp/views/import_lecon_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _cle = 'AIzaCleSecrete1234';

Map<String, dynamic> _modele(
  String id, [
  String? nom,
  String methode = 'generateContent',
]) => {
  'name': 'models/$id',
  'displayName': ?nom,
  'supportedGenerationMethods': [methode],
};

http.Response _json(Object corps, [int statut = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(corps)), statut);

http.Response _reponse(String texte) => _json({
  'candidates': [
    {
      'content': {
        'parts': [
          {'text': 'réflexion', 'thought': true},
          {'text': texte},
        ],
      },
    },
  ],
});

String _dictee(String titre) => jsonEncode({
  'matiere': 'Français',
  'titre': titre,
  'astuces': [],
  'exercices': [],
  'quiz': [],
  'dictee': {
    'langue': 'fr',
    'regle': 'Les noms au pluriel prennent un s.',
    'phrases': ['Les contes sont jolis.'],
    'mots': [
      {'mot': 'des contes', 'categorie': 'nom'},
      {
        'mot': 'admirer',
        'categorie': 'verbe',
        'formes': [
          'j\'admire',
          'tu admires',
          'il admire',
          'nous admirons',
          'vous admirez',
          'ils admirent',
        ],
        'phrasesFormes': [
          'J\'admire la mer.',
          'Tu admires la mer.',
          'Il admire la mer.',
          'Nous admirons la mer.',
          'Vous admirez la mer.',
          'Ils admirent la mer.',
        ],
      },
    ],
  },
});

String _modeleAppele(http.Request r) =>
    r.url.path.split('/').last.split(':').first;

final _photo = PhotoLecon(
  octets: base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQ'
    'GAhKmMIQAAAABJRU5ErkJggg==',
  ),
  mimeType: 'image/png',
  nom: 'feuille.png',
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('menu : tous les modèles utiles, noms de code compris', () {
    final modeles = modelesGeminiDepuisListe([
      _modele('gemini-4-hydrogen', '4 Hydrogen'),
      _modele('gemini-flash-latest', 'Gemini Flash Latest'),
      _modele('gemini-flash-lite-latest'),
      _modele('gemini-3-pro-preview'),
      _modele('gemma-4-31b-it'),
      _modele('gemini-embedding-001', null, 'embedContent'),
      for (final inutile in [
        'gemini-2.5-flash-image',
        'gemini-3-pro-image-preview',
        'nano-banana-pro-preview',
        'imagen-4.0-generate-001',
        'gemini-2.5-flash-preview-tts',
        'gemini-2.5-flash-native-audio-latest',
        'gemini-3.1-flash-live-preview',
        'veo-3.1-generate-preview',
        'lyria-3-pro-preview',
        'gemini-omni-flash-preview',
        'deep-research-pro-preview',
        'gemini-2.5-computer-use-preview',
        'gemini-robotics-er-1.5-preview',
        'gemini-embedding-2',
        'aqa',
        'gemma-3-1b-it',
      ])
        _modele(inutile),
    ]);
    expect(trierModelesPourMenu(modeles).map((m) => m.id), [
      'gemini-4-hydrogen',
      'gemini-flash-latest',
      'gemini-flash-lite-latest',
      'gemma-4-31b-it',
      'gemini-3-pro-preview',
    ]);
    expect(modeles.first.nom, '4 Hydrogen');
    expect(modeles[2].nom, 'gemini-flash-lite-latest');
  });

  test('la liste suit la pagination', () async {
    final pages = <String?>[];
    final modeles = await listerModelesGeminiCompatibles(
      apiKey: _cle,
      timeout: const Duration(seconds: 5),
      client: MockClient((req) async {
        final page = req.url.queryParameters['pageToken'];
        pages.add(page);
        return _json({
          'models': [_modele(page == null ? 'gemini-a' : 'gemini-4-hydrogen')],
          if (page == null) 'nextPageToken': 'suite',
        });
      }),
    );
    expect(pages, [null, 'suite']);
    expect(modeles.map((m) => m.id), ['gemini-a', 'gemini-4-hydrogen']);
  });

  test('ordre automatique : Hydrogen, Flash, Lite, quota à la fin', () {
    const liste = [
      'gemini-9-oxygen',
      'gemini-4-hydrogen',
      'gemini-3.5-flash-lite',
      'gemini-3.5-flash',
      'gemini-3.5-flash-001',
      'gemini-3.8-flash',
      'gemini-flash-latest',
      'gemini-flash-lite-latest',
    ];
    expect(ordreAutomatiqueGemini(liste), [
      'gemini-4-hydrogen',
      'gemini-flash-latest',
      'gemini-3.8-flash',
      'gemini-3.5-flash',
      'gemini-flash-lite-latest',
      'gemini-3.5-flash-lite',
    ]);
    expect(
      ordreAutomatiqueGemini(liste, enQuota: {'gemini-flash-latest'}).last,
      'gemini-flash-latest',
    );
  });

  Future<List<String>> appels({
    String? prefere,
    Set<String> quota = const {},
    Duration delai = kDelaiEssaiGemini,
    Duration total = kDelaiTotalGemini,
    Set<String> lents = const {},
  }) async {
    final appeles = <String>[];
    try {
      await genererLeconDepuisPhotos(
        apiKey: _cle,
        photos: [_photo],
        feuilleDictee: true,
        modelePrefere: prefere,
        modelesEnQuota: quota,
        delaiParEssai: delai,
        timeout: total,
        client: MockClient((req) async {
          if (req.method == 'GET') {
            return _json({
              'models': [
                _modele('gemini-flash-latest'),
                _modele('gemini-3.8-flash'),
                _modele('gemini-flash-lite-latest'),
              ],
            });
          }
          final m = _modeleAppele(req);
          appeles.add(m);
          if (lents.contains(m)) {
            await Future<void>.delayed(delai * 2);
          }
          return _json({}, m == prefere ? 403 : 503);
        }),
      );
    } on ErreurGeminiLecon catch (_) {}
    return appeles;
  }

  test('automatique : préféré d’abord, quota derrière', () async {
    expect(await appels(), [
      'gemini-4-hydrogen',
      'gemini-flash-latest',
      'gemini-flash-lite-latest',
      'gemini-3.8-flash',
    ]);
    // Un 403 sur le modèle préféré ne bloque pas les autres.
    expect(await appels(prefere: 'gemini-9-oxygen'), [
      'gemini-9-oxygen',
      'gemini-4-hydrogen',
      'gemini-flash-latest',
      'gemini-flash-lite-latest',
    ]);
    expect(await appels(quota: {'gemini-flash-latest'}), [
      'gemini-4-hydrogen',
      'gemini-flash-lite-latest',
      'gemini-3.8-flash',
      'gemini-flash-latest',
    ]);
  });

  test('après un long délai, le secours Lite passe devant', () async {
    final appeles = await appels(
      lents: {'gemini-4-hydrogen'},
      delai: const Duration(milliseconds: 400),
      total: const Duration(milliseconds: 440),
    );
    expect(appeles[1], 'gemini-flash-lite-latest');
  });

  test('tester : une petite demande texte, trois résultats', () async {
    for (final (statut, etat) in [
      (200, EtatModeleGemini.disponible),
      (429, EtatModeleGemini.quota),
      (503, EtatModeleGemini.erreur),
    ]) {
      var n = 0;
      final res = await testerModeleGemini(
        apiKey: _cle,
        modele: 'gemini-4-hydrogen',
        client: MockClient((req) async {
          n++;
          expect(req.body, isNot(contains('inlineData')));
          expect(req.body.length, lessThan(200));
          return _json({}, statut);
        }),
      );
      expect((n, res.etat, res.code), (1, etat, '$statut'));
    }
  });

  test('préférence et tests : locaux, hors sauvegarde', () async {
    await enregistrerModeleGeminiPrefere('gemini-a', nom: 'Modèle A');
    await enregistrerTestModeleGemini(
      'gemini-a',
      TestModeleGemini(EtatModeleGemini.quota, '429', DateTime(2026, 11, 26)),
    );
    expect(await lireNomModeleGeminiPrefere(), 'Modèle A');
    expect(await lireModelesGeminiEnQuota(), {'gemini-a'});
    expect((await lireTestsModelesGemini())['gemini-a']!.date.day, 26);
    for (final cle in [
      kModeleGeminiPrefs,
      kNomModeleGeminiPrefs,
      kTestsModelesGeminiPrefs,
    ]) {
      expect(cleSauvegardee(cle), isFalse, reason: cle);
    }
  });

  void ecran(WidgetTester tester, double largeur) {
    tester.view.physicalSize = Size(largeur, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('menu sur téléphone : défile, teste à la demande seulement', (
    tester,
  ) async {
    ecran(tester, 360);
    SharedPreferences.setMockInitialValues({kCleGeminiPrefs: _cle});
    var posts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImportLeconView(
            onLessonImported: (_, _) => fail('rien à importer'),
            nouveauClient: () => MockClient((req) async {
              if (req.method == 'POST') {
                posts++;
                return _json({}, 429);
              }
              return _json({
                'models': [
                  for (var i = 10; i < 40; i++)
                    _modele('gemini-code-$i', 'Nom de code $i'),
                ],
              });
            }),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Choisir'));
    await tester.tap(find.text('Choisir'));
    await tester.pumpAndSettle();
    expect(find.text('Nom de code 39'), findsOneWidget);
    expect(posts, 0);

    await tester.tap(find.byKey(const ValueKey('tester-gemini-code-39')));
    await tester.pumpAndSettle();
    expect(posts, 1);
    expect(find.textContaining('Quota épuisé ou payant'), findsOneWidget);
    expect(find.text('code : 429'), findsOneWidget);
    expect(find.textContaining(_cle), findsNothing);
    expect((await GeminiQuotaStore.charger()).limiteAtteinte, isFalse);

    await tester.scrollUntilVisible(
      find.text('Nom de code 10'),
      300,
      scrollable: find
          .descendant(
            of: find.byType(Dialog),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(find.text('Nom de code 10'));
    await tester.pumpAndSettle();
    expect(await lireModeleGeminiPrefere(), 'gemini-code-10');
    expect(find.text('Modèle : Nom de code 10'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final largeur in [360.0, 900.0]) {
    testWidgets('comparer (largeur $largeur) : deux demandes, rien importé', (
      tester,
    ) async {
      ecran(tester, largeur);
      final appeles = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: ComparerModelesView(
            apiKey: _cle,
            photos: [_photo],
            commentaireParent: '',
            feuilleDictee: true,
            nouveauClient: () => MockClient((req) async {
              if (req.method == 'GET') {
                return _json({
                  'models': [
                    _modele('gemini-flash-latest', 'Flash'),
                    _modele('gemini-4-hydrogen', '4 Hydrogen'),
                  ],
                });
              }
              final m = _modeleAppele(req);
              appeles.add(m);
              expect(req.body, contains('inlineData'));
              expect(req.body, contains('DICTÉE'));
              return m == 'gemini-flash-latest'
                  ? _reponse(_dictee('Les contes'))
                  : _json({}, 429);
            }),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('consomme 2 demandes'), findsOneWidget);
      expect(appeles, isEmpty);
      await tester.tap(find.text('Lancer la comparaison (2 demandes)'));
      await tester.pumpAndSettle();

      // Aucun repli ni correction : exactement les deux modèles choisis.
      expect(appeles, ['gemini-4-hydrogen', 'gemini-flash-latest']);
      for (final t in [
        'Les contes',
        'Les noms au pluriel prennent un s.',
        '• des contes (nom)',
        'j\'admire, tu admires, il admire, nous admirons, vous admirez, '
            'ils admirent',
        '• J\'admire la mer.',
        '• Les contes sont jolis.',
        'gemini-4-hydrogen : 429 (0 s)',
      ]) {
        expect(find.text(t), findsOneWidget, reason: t);
      }
      expect(find.textContaining(_cle), findsNothing);
      expect(find.byKey(const ValueKey('garder-0')), findsNothing);
      final a = tester.getTopLeft(find.text('4 Hydrogen'));
      final b = tester.getTopLeft(find.text('Flash'));
      expect(largeur > 640 ? a.dy == b.dy : b.dy > a.dy, isTrue);

      // Rien d'enregistré hors la jauge, avant « Garder ce modèle ».
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), {'gemini_quota_jour_v1'});
      expect((await GeminiQuotaStore.charger()).appels, 2);
      await tester.ensureVisible(find.byKey(const ValueKey('garder-1')));
      await tester.tap(find.byKey(const ValueKey('garder-1')));
      await tester.pumpAndSettle();
      expect(await lireModeleGeminiPrefere(), 'gemini-flash-latest');
      expect(find.text('Modèle gardé'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  test('modèle unique : format invalide affiché sans second essai', () async {
    var n = 0;
    await expectLater(
      genererLeconDepuisPhotos(
        apiKey: _cle,
        photos: [
          PhotoLecon(
            octets: Uint8List.fromList([1]),
            mimeType: 'image/jpeg',
            nom: 'a.jpg',
          ),
        ],
        modeleUnique: 'gemini-4-hydrogen',
        client: MockClient((_) async {
          n++;
          return _reponse('{"titre": ""}');
        }),
      ),
      throwsA(isA<ErreurGeminiLecon>()),
    );
    expect(n, 1);
  });
}
