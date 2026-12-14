import 'dart:io';

import 'package:flutter/services.dart';

const MethodChannel _canal = MethodChannel('fr.thibaut.laboemile/ecran');

/// Android seulement ; ailleurs (Windows) rien.
Future<void> appliquerEcranAllume(bool allume) async {
  if (!Platform.isAndroid) return;
  try {
    await _canal.invokeMethod<void>('garder', {'allume': allume});
  } catch (_) {}
}
