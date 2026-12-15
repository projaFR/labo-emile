import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myapp/services/gemini_lecon_service.dart';
import 'package:myapp/widgets/dialogue_modeles_gemini.dart';

const _cle = 'AIzaCleSecrete1234';
const _h = kModeleGeminiPrincipal;

http.Client _qui(Object Function() erreur) =>
    MockClient.streaming((_, _) async => throw erreur());

Future<TestModeleGemini> _tester(http.Client c) => testerModeleGemini(
  client: c,
  apiKey: _cle,
  modele: _h,
  timeout: const Duration(milliseconds: 300),
);

Future<ErreurGeminiLecon> _generer(http.Client c) async {
  try {
    await genererLeconDepuisPhotos(
      apiKey: _cle,
      photos: [
        PhotoLecon(
          octets: base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQ'
            'GAhKmMIQAAAABJRU5ErkJggg==',
          ),
          mimeType: 'image/png',
          nom: 'a.png',
        ),
      ],
      client: c,
      modeleUnique: _h,
    );
  } on ErreurGeminiLecon catch (e) {
    return e;
  }
  throw StateError('aucune erreur');
}

void main() {
  final cas = <String, (Object Function(), String)>{
    'SocketException (DNS)': (
      () => const SocketException(
        'Failed host lookup: generativelanguage.googleapis.com',
      ),
      'réseau injoignable',
    ),
    'ClientException': (
      () => http.ClientException('Connection refused'),
      'réseau injoignable',
    ),
    'Failed to fetch (web)': (
      () => http.ClientException('Failed to fetch'),
      'navigateur : failed to fetch',
    ),
    'HandshakeException': (
      () => const HandshakeException('CERTIFICATE_VERIFY_FAILED'),
      'certificat',
    ),
    'connexion coupée': (
      () => http.ClientException('Connection closed before full header'),
      'réponse coupée',
    ),
    'TimeoutException': (() => TimeoutException('trop long'), 'délai dépassé'),
    'bug de l’appli': (() => StateError('oups'), 'erreur appli'),
  };

  for (final MapEntry(key: nom, value: (erreur, code)) in cas.entries) {
    test('tester : $nom -> $code', () async {
      final res = await _tester(_qui(erreur));
      expect(res.etat, EtatModeleGemini.erreur);
      expect(res.code, code);
      expect(res.code, isNot('pas de connexion'));
      expect(res.technique, isNotNull);
      expect(res.technique!.length, lessThanOrEqualTo(100));
      expect(res.technique, isNot(contains(_cle)));
      final relu = TestModeleGemini.tryFromJson(res.toJson())!;
      expect(relu.technique, res.technique);
      expect(libelleTestModele(res), isNot(equals('Erreur · testé')));
    });

    test('création : $nom -> message précis', () async {
      final e = await _generer(_qui(erreur));
      expect(e.message, isNot(contains('Vérifie la connexion internet.\n')));
      expect(e.details, contains(code));
      expect(e.details, isNot(contains(_cle)));
    });
  }

  test('réponse coupée en route', () async {
    final c = MockClient.streaming(
      (_, _) async => http.StreamedResponse(
        Stream<List<int>>.multi((s) {
          s.add(utf8.encode('data: {"cand'));
          s.addError(const SocketException('Connection reset by peer'));
          s.close();
        }),
        200,
      ),
    );
    final res = await _tester(c);
    expect(res.code, 'réponse coupée');
    final e = await _generer(c);
    expect(e.message, contains('coupée'));
  });

  test('délai : silence total', () async {
    final c = MockClient.streaming(
      (_, _) => Completer<http.StreamedResponse>().future,
    );
    expect((await _tester(c)).code, 'délai dépassé');
  });

  test('ligne technique : pas de clé, pas d’adresse complète, 100 max', () {
    final l = ligneTechniqueGemini(
      http.ClientException(
        'Failed https://generativelanguage.googleapis.com/v1beta/models/x'
        '?key=$_cle $_cle ${'z' * 200}',
      ),
      apiKey: _cle,
    );
    expect(l.length, lessThanOrEqualTo(100));
    expect(l, startsWith('ClientException'));
    expect(l, isNot(contains(_cle)));
    expect(l, isNot(contains('/v1beta')));
  });

  test('anciens résultats toujours lisibles', () {
    final t = TestModeleGemini.tryFromJson({
      'etat': 'erreur',
      'code': 'pas de connexion',
      'date': '2026-11-26T09:00:00.000',
    })!;
    expect(t.technique, isNull);
    expect(libelleTestModele(t), startsWith('Erreur · testé le 26/11'));
  });
}
