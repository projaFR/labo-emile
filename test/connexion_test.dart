import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/services/google_connexion.dart';
import 'package:myapp/services/labo_firebase_auth.dart';
import 'package:myapp/services/labo_sync_service.dart';
import 'package:myapp/services/ouvrir_lien.dart';
import 'package:myapp/widgets/bloc_synchronisation.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _session = ConfigFirebaseLabo(
  projectId: 'projet-test',
  webApiKey: 'cle-test',
  email: 'parent@example.com',
  refreshToken: 'jeton-test',
  uid: 'uid-test',
  desktopClientId: 'id-bureau',
  desktopClientSecret: 'secret-bureau',
);

Future<void> _afficher(WidgetTester tester) async {
  tester.view.physicalSize = const Size(320, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: BlocSynchronisation(message: (_, {erreur = false}) {}),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('code de connexion', () {
    test('le code ne porte aucun identifiant du PC', () {
      final code = encoderCodeConnexion(_session);
      expect(code, startsWith('LABO1:'));
      final texte = utf8.decode(
        base64Url.decode(base64Url.normalize(code.substring(6))),
      );
      expect(texte, isNot(contains('desktopClient')));
      expect(texte, isNot(contains('secret-bureau')));

      final relu = lireCodeConnexion(code)!;
      expect(relu.refreshToken, 'jeton-test');
      expect(relu.email, 'parent@example.com');
      expect(relu.desktopClientSecret, isNull);
    });

    test('un ancien code reste accepté, même coupé en lignes', () {
      final b64 = base64UrlEncode(
        utf8.encode(jsonEncode(_session.toJson())),
      ).replaceAll('=', '');
      final relu = lireCodeConnexion(
        'LABO1:${b64.substring(0, 20)}\n ${b64.substring(20)}',
      )!;
      expect(relu.desktopClientSecret, 'secret-bureau');
      expect(relu.sansSecretsBureau().desktopClientSecret, isNull);
      expect(lireCodeConnexion('pas un code'), isNull);
    });

    test('le message contient le code', () {
      final code = encoderCodeConnexion(_session);
      final uri = courrielCodeConnexion(code);
      expect(uri.scheme, 'mailto');
      expect(uri.queryParameters['body'], code);
    });
  });

  test('visibilité du bouton Google', () {
    bool visible(
      TargetPlatform p, {
      bool web = false,
      bool android = false,
      bool windows = false,
    }) => boutonGoogleVisible(
      web: web,
      plateforme: p,
      reglagesAndroid: android,
      configWindows: windows,
    );
    expect(visible(TargetPlatform.android, android: true), isTrue);
    expect(visible(TargetPlatform.android, windows: true), isFalse);
    expect(visible(TargetPlatform.windows, windows: true), isTrue);
    expect(visible(TargetPlatform.windows, android: true), isFalse);
    expect(
      visible(TargetPlatform.iOS, web: true, android: true, windows: true),
      isFalse,
    );
    expect(
      visible(TargetPlatform.android, web: true, android: true),
      isFalse,
    );
  });

  // Plateforme Android des tests : aucun fichier du PC n'est lu.
  group('rubrique Synchronisation (écran étroit)', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      LaboSyncService().viderFilesPourTest();
    });

    testWidgets('sans réglages : code seulement, pas de « ou »', (tester) async {
      LaboSyncService().reglagesGoogle = const ReglagesGoogle();
      await _afficher(tester);
      expect(find.text('Se connecter avec Google'), findsNothing);
      expect(find.text('ou'), findsNothing);
      expect(find.text('Coller le code'), findsOneWidget);
      expect(find.text('Se connecter'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('avec réglages : bouton Google puis code', (tester) async {
      LaboSyncService().reglagesGoogle = const ReglagesGoogle(
        projet: 'p',
        cleApi: 'c',
        clientWeb: 'w',
      );
      await _afficher(tester);
      expect(find.text('Se connecter avec Google'), findsOneWidget);
      expect(find.text('ou'), findsOneWidget);
      expect(find.text('Coller le code'), findsOneWidget);
      expect(tester.takeException(), isNull);
      LaboSyncService().reglagesGoogle = const ReglagesGoogle();
    });

    testWidgets('code invalide : message court', (tester) async {
      await _afficher(tester);
      await tester.enterText(find.byKey(const Key('code_connexion')), 'abc');
      await tester.tap(find.text('Se connecter'));
      await tester.pumpAndSettle();
      expect(find.text('Code invalide.'), findsOneWidget);
    });
  });
}
