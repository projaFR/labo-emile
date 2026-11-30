import 'package:http/http.dart' as http;

import 'labo_firebase_auth.dart';

/// Sur le Web / iPad, aucun fichier local du PC n'est accessible.
Future<ConfigOAuthGoogleLabo?> chargerConfigOAuthDepuisReviser() async => null;

/// Non disponible sur le Web (code de connexion seulement).
Future<String> obtenirIdTokenGoogleLoopback({
  required ConfigOAuthGoogleLabo oauthConfig,
  required Future<bool> Function(Uri url) ouvrirNavigateur,
  http.Client? client,
  Duration timeoutNavigateur = const Duration(minutes: 3),
}) async {
  throw const ErreurSyncLabo('Connexion Google indisponible.');
}

Future<bool> ouvrirNavigateurOAuth(Uri url) async => false;
