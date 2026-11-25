import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myapp/logic/lecon_json_logic.dart';
import 'package:myapp/services/gemini_key_store.dart';
import 'package:myapp/services/gemini_lecon_service.dart';
import 'package:myapp/services/gemini_quota_store.dart';
import 'package:myapp/views/comparer_modeles_view.dart';
import 'package:myapp/views/import_lecon_view.dart';
import 'package:myapp/widgets/dialogue_modeles_gemini.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _cle = 'AIzaCleSecrete1234';
const _h = kModeleGeminiPrincipal;
const _flash = kModeleGeminiLecon;
const _lite = kModeleGeminiRapide;

final _lecon = jsonEncode({
  'matiere': 'Sciences',
  'titre': 'Les états de l’eau',
  'astuces': [
    {'question': 'Que devient l’eau à 0 degré ?', 'reponse': 'De la glace.'},
  ],
  'exercices': [],
  'quiz': [],
});

final _photo = PhotoLecon(
  octets: base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQ'
    'GAhKmMIQAAAABJRU5ErkJggg==',
  ),
  mimeType: 'image/png',
  nom: 'feuille.png',
);

String _sse(List<Map<String, dynamic>> parts, {String? fin}) {
  final json = jsonEncode({
    'candidates': [
      {
        'content': {'parts': parts},
        'finishReason': ?fin,
      },
    ],
    'usageMetadata': {'totalTokenCount': 42},
  });
  return 'data: $json\r\n\r\n';
}

http.StreamedResponse _statut(int code, [String corps = '{}']) =>
    http.StreamedResponse(Stream.value(utf8.encode(corps)), code);

/// Réponse complète en flux : réflexion, puis la leçon en deux morceaux.
http.StreamedResponse _ok() => http.StreamedResponse(
  Stream.fromIterable([
    for (final t in [
      _sse([
        {'text': 'je réfléchis', 'thought': true},
      ]),
      _sse([
        {'text': _lecon.substring(0, 20)},
      ]),
      _sse([
        {'text': _lecon.substring(20)},
      ], fin: 'STOP'),
    ])
      utf8.encode(t),
  ]),
  200,
);

/// Faux Gemini : [repondre] reçoit le modèle ; `null` = muet pour toujours.
class _Faux {
  final http.StreamedResponse? Function(String modele, Map corps) repondre;
  final appeles = <String>[];
  final corps = <Map>[];
  final List<String> liste;
  var coupes = 0;

  _Faux(this.repondre, {this.liste = const []});

  late final http.Client client = MockClient.streaming((req, octets) async {
    if (req.method == 'GET') {
      return _statut(
        200,
        jsonEncode({
          'models': [
            for (final m in liste)
              {
                'name': 'models/$m',
                'supportedGenerationMethods': ['generateContent'],
              },
          ],
        }),
      );
    }
    final modele = req.url.path.split('/').last.split(':').first;
    final envoye = jsonDecode(utf8.decode(await octets.toBytes())) as Map;
    appeles.add(modele);
    corps.add(envoye);
    unawaited((req as http.Abortable).abortTrigger!.then((_) => coupes++));
    return repondre(modele, envoye) ??
        await Completer<http.StreamedResponse>().future;
  });
}

Map? _reflexion(Map corps) =>
    (corps['generationConfig'] as Map?)?['thinkingConfig'] as Map?;

Future<LeconImportee> _generer(
  _Faux faux, {
  ControleGemini? controle,
  Duration silence = kSilenceMaxGemini,
  Duration parEssai = kDelaiEssaiGemini,
  Duration total = kDelaiTotalGemini,
  String? prefere,
  void Function(int)? jetons,
}) => genererLeconDepuisPhotos(
  apiKey: _cle,
  photos: [_photo],
  client: faux.client,
  controle: controle,
  delaiSilence: silence,
  delaiParEssai: parEssai,
  timeout: total,
  modelePrefere: prefere,
  surUtilisation: jetons,
);

Future<ErreurGeminiLecon> _echec(Future<Object?> f) async {
  try {
    await f;
  } on ErreurGeminiLecon catch (e) {
    return e;
  }
  fail('une erreur était attendue');
}

Future<void> _toucher(WidgetTester tester, String cle) async {
  final bouton = find.byKey(ValueKey(cle));
  await tester.ensureVisible(bouton);
  await tester.pump();
  await tester.tap(bouton);
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('délais : 5 min par modèle, 8 au total, test 2 min', () {
    expect(kDelaiEssaiGemini, const Duration(minutes: 5));
    expect(kDelaiTotalGemini, const Duration(minutes: 8));
    expect(kDelaiTestGemini, const Duration(minutes: 2));
    expect(kSilenceMaxGemini, const Duration(minutes: 2));
    expect(dureeLisible(const Duration(seconds: 125)), '2 min 05 s');
  });

  test('réflexion réduite selon le modèle', () {
    for (final m in [_h, _flash, 'gemini-3.8-flash', 'gemini-3.6-flash']) {
      expect(reflexionGemini(m)?['thinkingLevel'], 'low', reason: m);
    }
    for (final m in [
      _lite,
      'gemini-3.5-flash-lite',
      'gemini-3.1-flash-lite-preview',
      'gemini-2.5-flash',
      'gemini-3-pro-preview',
      'gemma-4-31b-it',
    ]) {
      expect(reflexionGemini(m), isNull, reason: m);
    }
  });

  test('flux : Hydrogen d’abord, réflexion écartée, jetons comptés', () async {
    final faux = _Faux((_, _) => _ok());
    final controle = ControleGemini();
    var jetons = 0;
    final res = await _generer(
      faux,
      controle: controle,
      jetons: (n) => jetons += n,
    );
    expect(res.lecon.titre, 'Les états de l’eau');
    expect(faux.appeles, [_h]);
    expect(_reflexion(faux.corps.single)?['thinkingLevel'], 'low');
    expect(
      faux.corps.single['generationConfig'],
      isNot(contains('maxOutputTokens')),
    );
    expect((jetons, controle.recoit, controle.modele), (42, true, _h));
  });

  test('503 : suivant tout de suite ; Lite sans réglage', () async {
    final faux = _Faux((m, _) => m == _lite ? _ok() : _statut(503));
    await _generer(faux);
    expect(faux.appeles, [_h, _flash, _lite]);
    expect(_reflexion(faux.corps.last), isNull);
  });

  test('400 : un seul nouvel essai sans réflexion, cause gardée', () async {
    final accepte = _Faux(
      (_, c) => _reflexion(c) == null ? _ok() : _statut(400),
    );
    await _generer(accepte);
    expect(accepte.appeles, [_h, _h]);

    final refuse = _Faux((_, c) => _statut(_reflexion(c) == null ? 429 : 400));
    final e = await _echec(_generer(refuse));
    expect(refuse.appeles, [_h, _h, _flash, _flash, _lite]);
    expect(
      e.details,
      contains('$_h : 400 avec réglage de réflexion, puis 429'),
    );

    final cle = _Faux((_, _) => _statut(400, 'API key not valid'));
    final refusee = await _echec(_generer(cle));
    expect(cle.appeles, [_h]);
    expect(refusee.message, contains('Clé Gemini refusée'));
  });

  test('modèle muet : abandonné tôt, requête coupée', () async {
    final faux = _Faux((m, _) => m == _h ? null : _ok());
    await _generer(faux, silence: const Duration(milliseconds: 40));
    expect(faux.appeles, [_h, _flash]);
    expect(faux.coupes, greaterThanOrEqualTo(1));
  });

  test('un modèle qui travaille n’est pas coupé pour silence', () async {
    final faux = _Faux((_, _) {
      Stream<List<int>> lent() async* {
        yield utf8.encode(
          _sse([
            {'text': 'je réfléchis', 'thought': true},
          ]),
        );
        await Future<void>.delayed(const Duration(milliseconds: 120));
        yield utf8.encode(
          _sse([
            {'text': _lecon},
          ], fin: 'STOP'),
        );
      }

      return http.StreamedResponse(lent(), 200);
    });
    await _generer(faux, silence: const Duration(milliseconds: 40));
    expect(faux.appeles, [_h]);
  });

  test('flux coupé ou erreur dans le flux : modèle suivant', () async {
    final faux = _Faux(
      (m, _) => switch (m) {
        _h => _statut(
          200,
          _sse([
            {'text': '{'},
          ]),
        ),
        _flash => _statut(200, 'data: {"error": {"code": 503}}\n\n'),
        _ => _statut(429),
      },
    );
    final e = await _echec(_generer(faux));
    expect(e.details, contains('$_h : réponse coupée (0 s)'));
    expect(e.details, contains('$_flash : 503 (0 s)'));
  });

  test('tout muet : borne totale tenue, Lite a son tour', () async {
    final faux = _Faux((_, _) => null);
    final chrono = Stopwatch()..start();
    final e = await _echec(
      _generer(
        faux,
        prefere: 'gemini-9-oxygen',
        parEssai: const Duration(milliseconds: 300),
        total: const Duration(milliseconds: 600),
        silence: const Duration(milliseconds: 150),
      ),
    );
    expect(chrono.elapsed, lessThan(const Duration(seconds: 2)));
    expect(faux.appeles, contains(_lite));
    expect(faux.appeles.length, lessThanOrEqualTo(kMaxEssaisGemini));
    expect(e.details, contains('gemini-9-oxygen : aucune réponse'));
  });

  test('annuler : la requête est coupée, aucun autre essai', () async {
    final faux = _Faux((_, _) => null);
    final controle = ControleGemini();
    final f = _echec(_generer(faux, controle: controle));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    controle.annuler();
    expect(await f, isA<GenerationAnnulee>());
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(faux.appeles, [_h]);
    expect(faux.coupes, 1);
  });

  test('passer au modèle suivant', () async {
    final faux = _Faux((m, _) => m == _h ? null : _ok());
    final controle = ControleGemini();
    final f = _generer(faux, controle: controle);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(controle.peutPasser, isTrue);
    controle.passerAuSuivant();
    await f;
    expect(faux.appeles, [_h, _flash]);
    expect(faux.coupes, greaterThanOrEqualTo(1));
  });

  test('tester : réflexion réduite, repli sur 400, durée gardée', () async {
    final faux = _Faux((_, c) => _statut(_reflexion(c) == null ? 200 : 400));
    final res = await testerModeleGemini(
      client: faux.client,
      apiKey: _cle,
      modele: _h,
    );
    expect(faux.appeles, [_h, _h]);
    expect(res.etat, EtatModeleGemini.disponible);
    await enregistrerTestModeleGemini(_h, res);
    expect((await lireTestsModelesGemini())[_h]!.duree, isNotNull);
    expect(
      libelleTestModele(
        TestModeleGemini(
          EtatModeleGemini.disponible,
          '200',
          DateTime(2026, 11, 26, 9),
          const Duration(seconds: 12),
        ),
      ),
      startsWith('Disponible en 12 s'),
    );
  });

  test('tester : un délai dépassé ne relègue pas le modèle', () async {
    await enregistrerTestModeleGemini(
      _h,
      await testerModeleGemini(
        client: _Faux((_, _) => null).client,
        apiKey: _cle,
        modele: _h,
        timeout: const Duration(milliseconds: 40),
      ),
    );
    expect((await lireTestsModelesGemini())[_h]!.code, 'délai dépassé');
    expect(await lireModelesGeminiEnQuota(), isEmpty);
  });

  testWidgets('création : attente affichée, passer puis annuler', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({kCleGeminiPrefs: _cle});
    final faux = _Faux((_, _) => null);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImportLeconView(
            onLessonImported: (_, _) => fail('rien à enregistrer'),
            nouveauClient: () => faux.client,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // La photo passe par un sélecteur natif : ajoutée directement à l'écran.
    final dynamic etat = tester.state(find.byType(ImportLeconView));
    etat.ajouterPhotoPourTest(_photo);
    await tester.pump();
    final bouton = find.text('Fabriquer la leçon avec Gemini');
    await tester.ensureVisible(bouton);
    await tester.pump();
    await tester.tap(bouton);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('Modèle en cours : $_h'), findsOneWidget);
    expect(find.textContaining('Temps écoulé'), findsOneWidget);

    await _toucher(tester, 'modele-suivant');
    expect(find.textContaining('Modèle en cours : $_flash'), findsOneWidget);

    await _toucher(tester, 'annuler-gemini');
    await tester.pumpAndSettle();
    expect(find.textContaining('Création annulée'), findsOneWidget);
    expect(find.textContaining('Temps écoulé'), findsNothing);
    expect(faux.appeles, [_h, _flash]);
    expect((await GeminiQuotaStore.charger()).lecons, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tester : annulable, rien de noté', (tester) async {
    final faux = _Faux((_, _) => null);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DialogueModelesGemini(
            apiKey: _cle,
            modeles: const [ModeleGemini(_h, 'Hydrogen')],
            tests: const {},
            modelePrefere: null,
            nouveauClient: () => faux.client,
          ),
        ),
      ),
    );
    await _toucher(tester, 'tester-$_h');
    expect(find.textContaining('Test en cours'), findsOneWidget);
    await _toucher(tester, 'annuler-test');
    await tester.pumpAndSettle();
    expect(find.text('Tester'), findsOneWidget);
    expect(await lireTestsModelesGemini(), isEmpty);
    expect(faux.coupes, 1);
  });

  testWidgets('comparer : temps par colonne, annulable', (tester) async {
    final faux = _Faux((m, _) => m == _h ? null : _ok(), liste: [_h, _flash]);
    await tester.pumpWidget(
      MaterialApp(
        home: ComparerModelesView(
          apiKey: _cle,
          photos: [_photo],
          commentaireParent: '',
          feuilleDictee: false,
          nouveauClient: () => faux.client,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lancer la comparaison (2 demandes)'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('Temps écoulé'), findsOneWidget);
    expect(find.textContaining('Durée : '), findsOneWidget);
    await _toucher(tester, 'annuler-comparaison');
    await tester.pumpAndSettle();
    expect(find.text('Comparaison annulée.'), findsOneWidget);
    expect(find.textContaining('Durée : '), findsNWidgets(2));
    expect(faux.appeles.length, 2);
    expect(tester.takeException(), isNull);
  });
}
