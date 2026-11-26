import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myapp/logic/lecon_json_logic.dart';
import 'package:myapp/services/gemini_key_store.dart';
import 'package:myapp/services/gemini_lecon_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _jsonValide({String succes = '🦉 Dompteur de Hiboux'}) => jsonEncode({
  'matiere': 'Français',
  'titre': 'Le pluriel des noms en -ou',
  'succes': succes,
  'astuces': [
    {'question': 'Règle générale ?', 'reponse': 'Les noms en -ou prennent -s.'},
  ],
  'exercices': [
    {
      'question': 'Un hibou -> des [?]',
      'consigne': 'Choisis la bonne réponse :',
      'options': ['hiboux', 'bijoux', 'cailloux', 'genoux'],
      'reponseAttendue': 'hiboux',
      'astuceErreur': 'Cherche celui qui correspond à un oiseau de nuit.',
    },
    {
      'question': '10 + [?] = [?]',
      'consigne': 'Complète :',
      'reponsesMultiples': ['5', '15'],
      'astuceErreur': 'Ajoute 5 à 10.',
    },
  ],
  'quiz': [
    {
      'question': 'Quel mot prend un X au pluriel ?',
      'options': ['clou', 'trou', 'hibou', 'fou'],
      'indexCorrect': 2,
    },
  ],
});

void main() {
  group('lecon_json_logic', () {
    test('nettoie les balises markdown et parse succes', () {
      final brut = 'Voici :\n```json\n${_jsonValide()}\n```\nBon courage !';
      final res = analyserJsonLecon(brut);
      expect(res.matiere, 'Français');
      expect(res.lecon.titre, 'Le pluriel des noms en -ou');
      expect(res.lecon.succes, '🦉 Dompteur de Hiboux');
      expect(res.lecon.exercices.length, 2);
      expect(res.lecon.quiz.length, 1);
    });

    test('rejette titre absent, trous invalides et quiz invalide', () {
      expect(
        () => analyserJsonLecon('{"titre": " "}'),
        throwsFormatException,
      );
      expect(
        () => analyserJsonLecon(
          jsonEncode({
            'titre': 'Maths',
            'exercices': [
              {'question': '[?] + [?] = 10'},
            ],
          }),
        ),
        throwsFormatException,
      );
      expect(
        () => analyserJsonLecon(
          jsonEncode({
            'titre': 'Maths',
            'quiz': [
              {
                'question': 'Q ?',
                'options': ['A', 'B'],
                'indexCorrect': 5,
              },
            ],
          }),
        ),
        throwsFormatException,
      );
    });
  });

  group('gemini_key_store', () {
    test('lit, enregistre, efface et masque la clé', () async {
      SharedPreferences.setMockInitialValues({});
      expect(await lireCleGemini(), isNull);
      expect(masquerCleGemini(null), 'Aucune clé configurée');

      await enregistrerCleGemini('  AIzaTestKey9876  ');
      expect(await lireCleGemini(), 'AIzaTestKey9876');
      expect(masquerCleGemini('AIzaTestKey9876'), 'Clé configurée (••••9876)');

      await enregistrerCleGemini('   ');
      expect(await lireCleGemini(), isNull);
    });
  });

  group('gemini_lecon_service', () {
    final photo = PhotoLecon(
      octets: Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]),
      mimeType: 'image/jpeg',
      nom: 'cahier.jpg',
    );

    test('succès au 1er essai', () async {
      var appels = 0;
      final client = MockClient((req) async {
        appels++;
        expect(req.headers['x-goog-api-key'], 'AIza123');
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': _jsonValide()},
                  ],
                },
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final res = await genererLeconDepuisPhotos(
        apiKey: 'AIza123',
        photos: [photo],
        client: client,
      );
      expect(appels, 1);
      expect(res.lecon.titre, 'Le pluriel des noms en -ou');
      expect(res.lecon.succes, '🦉 Dompteur de Hiboux');
    });

    test('corrige automatiquement au 2e essai après JSON invalide', () async {
      var appels = 0;
      final client = MockClient((req) async {
        appels++;
        final corps = appels == 1
            ? '{"titre": "Invalide", "exercices": [{"question": "[?] + [?] = 4"}]}'
            : _jsonValide();
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': corps},
                  ],
                },
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final res = await genererLeconDepuisPhotos(
        apiKey: 'AIza123',
        photos: [photo],
        client: client,
      );
      expect(appels, 2);
      expect(res.lecon.titre, 'Le pluriel des noms en -ou');
    });

    test('gère les erreurs 401/403 et 429 en français', () async {
      final client403 = MockClient(
        (_) async => http.Response('{"error": {}}', 403),
      );
      await expectLater(
        () => genererLeconDepuisPhotos(
          apiKey: 'mauvaise',
          photos: [photo],
          client: client403,
        ),
        throwsA(
          isA<ErreurGeminiLecon>().having(
            (e) => e.message,
            'message',
            contains('Clé Gemini refusée'),
          ),
        ),
      );

      final client429 = MockClient(
        (_) async => http.Response('{"error": {}}', 429),
      );
      await expectLater(
        () => genererLeconDepuisPhotos(
          apiKey: 'AIza123',
          photos: [photo],
          client: client429,
        ),
        throwsA(
          isA<ErreurGeminiLecon>().having(
            (e) => e.message,
            'message',
            contains('Limite gratuite Gemini atteinte'),
          ),
        ),
      );
    });

    test('402 : crédit épuisé, message clair', () async {
      final client = MockClient((_) async => http.Response('{}', 402));
      await expectLater(
        () => genererLeconDepuisPhotos(
          apiKey: 'AIza123',
          photos: [photo],
          client: client,
        ),
        throwsA(
          isA<ErreurGeminiLecon>().having(
            (e) => e.message,
            'message',
            contains(
              'Crédit épuisé sur le compte de facturation lié à cette clé',
            ),
          ),
        ),
      );
    });

    http.Response ok() => http.Response.bytes(
      utf8.encode(
        jsonEncode({
          'candidates': [
            {
              'content': {
                'parts': [
                  {'text': _jsonValide()},
                ],
              },
            },
          ],
        }),
      ),
      200,
    );

    // Faux client : statut par modèle (0 = réponse trop lente, 404 sinon).
    MockClient faux(
      List<String> appeles,
      Map<String, int> statuts, {
      List<String> liste = const [],
    }) => MockClient((req) async {
      if (req.method == 'GET') {
        return http.Response(
          jsonEncode({
            'models': [
              for (final m in liste)
                {
                  'name': 'models/$m',
                  'supportedGenerationMethods': ['generateContent'],
                },
            ],
          }),
          200,
        );
      }
      final modele = req.url.path.split('/').last.split(':').first;
      appeles.add(modele);
      final statut = statuts[modele] ?? 404;
      if (statut == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        return ok();
      }
      return statut == 200 ? ok() : http.Response('corps brut secret', statut);
    });

    Future<ErreurGeminiLecon> echec(
      http.Client client, {
      String? modele,
      bool dictee = false,
    }) async {
      try {
        await genererLeconDepuisPhotos(
          apiKey: 'AIzaSecrete',
          photos: [photo],
          modelePrefere: modele,
          feuilleDictee: dictee,
          client: client,
          delaiParEssai: const Duration(milliseconds: 60),
        );
      } on ErreurGeminiLecon catch (e) {
        return e;
      }
      fail('une erreur était attendue');
    }

    test('ordre automatique : la qualité d’abord, dictée comprise', () async {
      for (final dictee in [false, true]) {
        final appeles = <String>[];
        await echec(faux(appeles, {}), dictee: dictee);
        expect(appeles, [
          kModeleGeminiPrincipal,
          kModeleGeminiLecon,
          kModeleGeminiRapide,
        ]);
      }
    });

    test('un 404 de secours ne masque pas la vraie cause', () async {
      final appeles = <String>[];
      final e = await echec(
        faux(
          appeles,
          {kModeleGeminiPrincipal: 0},
          liste: [
            'gemini-9-hydrogen',
            'gemini-2.0-flash',
            'gemini-1.5-flash',
            'gemini-1.0-flash',
            kModeleGeminiRapide,
          ],
        ),
      );
      expect(appeles.length, kMaxEssaisGemini);
      // La liste ajoute des Flash, mais la 4e demande est la dernière.
      expect(appeles, [
        kModeleGeminiPrincipal,
        kModeleGeminiLecon,
        kModeleGeminiRapide,
        'gemini-2.0-flash',
      ]);
      expect(e.message, contains('trop de temps'));
      expect(e.details, contains('$kModeleGeminiPrincipal : délai dépassé'));
      expect(e.details, contains('gemini-2.0-flash : 404'));
      expect('${e.message}${e.details}', isNot(contains('secret')));
      expect('${e.message}${e.details}', isNot(contains('AIza')));

      final quota = await echec(
        faux([], {kModeleGeminiLecon: 429, kModeleGeminiRapide: 403}),
      );
      expect(quota.message, contains('Limite gratuite'));
      expect(quota.details, contains('$kModeleGeminiRapide : 403'));
    });

    test('délai du 1er modèle : le secours réussit', () async {
      final appeles = <String>[];
      await genererLeconDepuisPhotos(
        apiKey: 'AIza123',
        photos: [photo],
        feuilleDictee: true,
        client: faux(appeles, {
          kModeleGeminiPrincipal: 0,
          kModeleGeminiRapide: 200,
        }),
        delaiParEssai: const Duration(milliseconds: 60),
      );
      expect(appeles, [
        kModeleGeminiPrincipal,
        kModeleGeminiLecon,
        kModeleGeminiRapide,
      ]);
    });

    test('attente totale bornée', () async {
      final appeles = <String>[];
      await expectLater(
        genererLeconDepuisPhotos(
          apiKey: 'AIza123',
          photos: [photo],
          client: faux(appeles, {
            kModeleGeminiPrincipal: 0,
            kModeleGeminiLecon: 0,
            kModeleGeminiRapide: 0,
          }),
          delaiParEssai: const Duration(milliseconds: 200),
          timeout: const Duration(milliseconds: 200),
        ),
        throwsA(isA<ErreurGeminiLecon>()),
      );
      // Hydrogen s'arrête avant la fin : le Lite garde son tour.
      expect(appeles, [kModeleGeminiPrincipal, kModeleGeminiRapide]);
    });

    test('modèle choisi à la main : le message le nomme', () async {
      final appeles = <String>[];
      final e = await echec(
        faux(appeles, {kModeleGeminiLecon: 429}),
        modele: 'gemini-4-hydrogen',
      );
      expect(appeles.first, 'gemini-4-hydrogen');
      expect(e.message, contains('« gemini-4-hydrogen »'));
      expect(e.message, contains('erreur 404'));
      expect(e.details, contains('$kModeleGeminiLecon : 429'));
    });
  });
}
