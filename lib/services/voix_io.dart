import 'dart:io' show Platform;

import 'voix_android.dart';
import 'voix_base.dart';
import 'voix_windows.dart';

Voix creerVoix() {
  if (Platform.isAndroid) return VoixAndroid();
  if (Platform.isWindows) return VoixWindows();
  return VoixAbsente();
}

class VoixAbsente implements Voix {
  @override
  Future<EtatVoix> verifier(String langue) async => EtatVoix.indisponible;

  @override
  Future<EtatVoix> dire(
    String texte,
    String langue, {
    bool lent = false,
  }) async => EtatVoix.indisponible;

  @override
  Future<void> arreter() async {}
}
