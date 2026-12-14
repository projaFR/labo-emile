// Garde l'écran allumé pendant les séances où Émile écrit ou lit sans toucher
// l'écran (dictée sur cahier, chasse aux fautes).
//  - Android : FLAG_KEEP_SCREEN_ON (MethodChannel natif sans plugin).
//  - Web : Screen Wake Lock, redemandé quand la page redevient visible.
//  - Windows : rien.
import 'dart:async';

import 'package:flutter/widgets.dart';

import 'ecran_allume_web.dart' if (dart.library.io) 'ecran_allume_io.dart';

/// Compte les écrans qui veulent l'écran allumé : il est relâché quand le
/// dernier est quitté.
class EcranAllume {
  /// Remplaçable dans les tests.
  static Future<void> Function(bool allume) appliquer = appliquerEcranAllume;

  static int _demandes = 0;

  static void garder() {
    if (_demandes++ == 0) unawaited(appliquer(true));
  }

  static void relacher() {
    if (_demandes == 0) return;
    if (--_demandes == 0) unawaited(appliquer(false));
  }
}

/// L'écran reste allumé tant que ce widget est affiché.
class GardeEcranAllume extends StatefulWidget {
  final Widget child;
  const GardeEcranAllume({super.key, required this.child});

  @override
  State<GardeEcranAllume> createState() => _GardeEcranAllumeState();
}

class _GardeEcranAllumeState extends State<GardeEcranAllume> {
  @override
  void initState() {
    super.initState();
    EcranAllume.garder();
  }

  @override
  void dispose() {
    EcranAllume.relacher();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
