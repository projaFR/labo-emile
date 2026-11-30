import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'labo_firebase_auth.dart';

/// Réglages publics de la connexion Google sur Android, donnés à la
/// fabrication par `--dart-define` (aucune valeur dans le dépôt).
class ReglagesGoogle {
  const ReglagesGoogle({
    this.projet = '',
    this.cleApi = '',
    this.clientWeb = '',
  });

  static const ReglagesGoogle injectes = ReglagesGoogle(
    projet: String.fromEnvironment('LABO_FIREBASE_PROJET'),
    cleApi: String.fromEnvironment('LABO_FIREBASE_CLE_API'),
    clientWeb: String.fromEnvironment('LABO_GOOGLE_CLIENT_WEB'),
  );

  final String projet;
  final String cleApi;

  /// Identifiant client « Application Web ».
  final String clientWeb;

  bool get complets =>
      projet.isNotEmpty && cleApi.isNotEmpty && clientWeb.isNotEmpty;
}

/// Où le bouton Google peut marcher : Android avec les réglages, Windows avec
/// une configuration trouvée. Jamais sur le web (code de connexion seulement).
bool boutonGoogleVisible({
  required bool web,
  required TargetPlatform plateforme,
  required bool reglagesAndroid,
  required bool configWindows,
}) {
  if (web) return false;
  return switch (plateforme) {
    TargetPlatform.android => reglagesAndroid,
    TargetPlatform.windows => configWindows,
    _ => false,
  };
}

/// Sélecteur de compte Google du téléphone.
abstract interface class SourceJetonGoogle {
  /// Jeton d'identité, ou nul si l'utilisateur a renoncé.
  Future<String?> idToken(String clientWeb);

  Future<void> deconnecter(String clientWeb);
}

class SourceJetonGoogleAndroid implements SourceJetonGoogle {
  Future<void>? _initialisation;

  /// `initialize` ne doit être appelé qu'une fois (sauf après un échec).
  Future<void> _preparer(String clientWeb) async {
    final attente = _initialisation ??= GoogleSignIn.instance.initialize(
      serverClientId: clientWeb,
    );
    try {
      await attente;
    } catch (_) {
      _initialisation = null;
      rethrow;
    }
  }

  @override
  Future<String?> idToken(String clientWeb) async {
    try {
      await _preparer(clientWeb);
      final compte = await GoogleSignIn.instance.authenticate();
      final jeton = compte.authentication.idToken;
      if (jeton == null) throw const ErreurSyncLabo('Connexion impossible.');
      return jeton;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return null;
      throw ErreurSyncLabo('Connexion Google refusée (${e.code.name}).');
    }
  }

  @override
  Future<void> deconnecter(String clientWeb) async {
    try {
      await _preparer(clientWeb);
      await GoogleSignIn.instance.signOut();
    } catch (_) {
      // La session du Labo est déjà fermée.
    }
  }
}
