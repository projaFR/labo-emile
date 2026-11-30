import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myapp/services/labo_firebase_auth.dart';
import 'package:myapp/services/labo_sync_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _session = ConfigFirebaseLabo(
  projectId: 'projet-test',
  webApiKey: 'cle-test',
  email: 'parent@example.com',
  refreshToken: 'jeton-test',
  uid: 'uid-test',
);

const _lecons =
    '{"Français":[{"titre":"Ma leçon","astuces":[{"question":"Q",'
    '"reponse":"R"}],"exercices":[],"quiz":[]}]}';

/// Réponse de Firestore : un code HTTP, ou nul pour « pas de réseau ».
/// Zéro : tout va bien.
int? _firestore = 0;

Future<http.Response> _repondre(http.Request r) async {
  if (r.url.host == 'securetoken.googleapis.com') {
    return http.Response('{"id_token":"t","expires_in":"3600"}', 200);
  }
  final code = _firestore;
  if (code == null) throw http.ClientException('hors ligne');
  if (code != 0) return http.Response('{}', code);
  if (r.method == 'GET' && !r.url.path.endsWith('/labo_lecons')) {
    return http.Response('', 404);
  }
  return http.Response('{}', 200);
}

/// Le service garde le client HTTP créé à sa première utilisation.
LaboSyncService _service() =>
    http.runWithClient(LaboSyncService.new, () => MockClient(_repondre));

/// Tout ce qui n'appartient pas à la connexion.
Map<String, Object?> _donnees(SharedPreferences prefs) => {
  for (final cle in prefs.getKeys())
    if (cle != LaboSyncService.kCleSessionFirebase &&
        cle != LaboSyncService.kCleMetaSync)
      cle: prefs.get(cle),
};

void main() {
  late LaboSyncService sync;
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'custom_lessons': _lecons,
      'emile_diamonds': 42,
      'Ma leçon_star_quiz': true,
    });
    prefs = await SharedPreferences.getInstance();
    sync = _service()..viderFilesPourTest();
    _firestore = 0;
    await sync.deconnecterCompte();
  });

  Future<void> connecter() =>
      sync.connecterAvecCode(encoderCodeConnexion(_session));

  void verifierDonneesPresentes() {
    expect(prefs.getInt('emile_diamonds'), 42);
    expect(prefs.getBool('Ma leçon_star_quiz'), isTrue);
    expect(
      jsonDecode(prefs.getString('custom_lessons')!).toString(),
      contains('Ma leçon'),
    );
  }

  test('403 : session fermée, leçons et progression intactes', () async {
    await connecter();
    expect(sync.estConfigure, isTrue);
    final avant = _donnees(prefs);

    _firestore = 403;
    expect(await sync.synchroniserMaintenant(), isFalse);

    expect(sync.estConfigure, isFalse);
    expect(sync.etat, EtatSyncLabo.nonConfigure);
    expect(sync.erreur, 'Ce compte n’a pas accès.');
    expect(prefs.getString(LaboSyncService.kCleSessionFirebase), isNull);
    expect(_donnees(prefs), avant);
    verifierDonneesPresentes();
  });

  test('403 dès la connexion : non connecté, rien d’effacé', () async {
    final avant = _donnees(prefs);
    _firestore = 403;
    await connecter();

    expect(sync.estConfigure, isFalse);
    expect(sync.erreur, 'Ce compte n’a pas accès.');
    expect(_donnees(prefs), avant);
  });

  for (final (nom, code, etat) in [
    ('401', 401, EtatSyncLabo.erreur),
    ('500', 500, EtatSyncLabo.erreur),
    ('hors ligne', null, EtatSyncLabo.horsLigne),
  ]) {
    test('$nom : la session reste ouverte', () async {
      await connecter();
      final avant = _donnees(prefs);

      _firestore = code;
      expect(await sync.synchroniserMaintenant(), isFalse);

      expect(sync.estConfigure, isTrue);
      expect(sync.etat, etat);
      expect(prefs.getString(LaboSyncService.kCleSessionFirebase), isNotNull);
      expect(_donnees(prefs), avant);
      verifierDonneesPresentes();
    });
  }
}
