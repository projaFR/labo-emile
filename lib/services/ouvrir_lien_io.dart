import 'dart:io';
import 'package:url_launcher/url_launcher.dart';
import 'ouvrir_lien.dart';

/// Ouvre un message dans l'appli de courrier. Sous Windows par PowerShell,
/// l'adresse transmise par variable d'environnement (jamais lue comme une
/// commande).
Future<bool> ouvrirCourriel(Uri courriel) async {
  if (courriel.scheme != 'mailto') return false;
  try {
    if (Platform.isWindows) {
      final res = await Process.run(
        'powershell',
        [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          r"$ErrorActionPreference = 'Stop'; Start-Process $env:LABO_COURRIEL",
        ],
        environment: {'LABO_COURRIEL': courriel.toString()},
      );
      return res.exitCode == 0;
    }
    return await launchUrl(courriel, mode: LaunchMode.externalApplication);
  } catch (_) {}
  return false;
}

/// Ouvre [url] : sous Windows par `cmd /c start`, ailleurs par url_launcher.
Future<bool> ouvrirLien(String url) async {
  try {
    if (Platform.isWindows) {
      if (!lienSurPourCmd(url)) return false;
      final res = await Process.run('cmd', argumentsCmdStart(url));
      return res.exitCode == 0;
    }
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  } catch (_) {}
  return false;
}
