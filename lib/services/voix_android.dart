import 'package:flutter/services.dart';

import '../logic/choix_voix.dart';
import 'voix_base.dart';

/// Voix du système Android (TextToSpeech), via un canal de `MainActivity`.
class VoixAndroid implements Voix {
  static const MethodChannel canal = MethodChannel('fr.thibaut.laboemile/voix');

  Future<EtatVoix> _appeler(String methode, Map<String, Object> args) async {
    try {
      final r = await canal
          .invokeMethod<String>(methode, args)
          .timeout(const Duration(seconds: 10));
      return switch (r) {
        'ok' => EtatVoix.ok,
        'pas_de_voix' => EtatVoix.pasDeVoix,
        _ => EtatVoix.indisponible,
      };
    } catch (_) {
      return EtatVoix.indisponible;
    }
  }

  @override
  Future<EtatVoix> verifier(String langue) =>
      _appeler('verifier', {'langue': langue});

  @override
  Future<EtatVoix> dire(String texte, String langue, {bool lent = false}) =>
      _appeler('dire', {
        'texte': texte,
        'langue': langue,
        'lent': lent,
        'facteur': ReglagesVoix.facteur,
      });

  @override
  Future<void> arreter() async {
    try {
      await canal.invokeMethod<void>('arreter');
    } catch (_) {}
  }
}
