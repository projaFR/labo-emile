import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState, WidgetsBinding;

import '../logic/maj_logic.dart';
import 'maj_telechargement.dart';

/// Canal natif de `MainActivity` (vérification de l'APK et installeur).
const MethodChannel _canal = MethodChannel('fr.thibaut.laboemile/maj');

/// Windows utilise aussi `dart:io` : la mise à jour n'y est pas proposée.
bool get majDisponibleIci => Platform.isAndroid;

Future<Map<String, Object?>> _infos() async {
  final r = await _canal.invokeMapMethod<String, Object?>('infos');
  if (r == null) throw const ErreurMaj('Informations sur l’appli illisibles.');
  return r;
}

/// Version réellement installée (celle de l'APK).
Future<String?> versionInstallee() async {
  if (!majDisponibleIci) return null;
  return (await _infos())['version'] as String?;
}

/// Retire les APK et fichiers partiels restés d'une fois précédente.
Future<void> nettoyerTelechargements() async {
  if (!majDisponibleIci) return;
  try {
    final dossier = Directory((await _infos())['dossier'] as String);
    if (await dossier.exists()) await dossier.delete(recursive: true);
  } catch (_) {}
}

Future<bool> installationAutorisee() async =>
    await _canal.invokeMethod<bool>('autorise') ?? false;

/// Ouvre le réglage « Installer des applis inconnues » et attend le retour.
Future<bool> demanderAutorisationInstallation() async =>
    await _canal.invokeMethod<bool>('demanderAutorisation') ?? false;

/// Télécharge, vérifie (taille, empreinte, nom de paquet, version, signature)
/// puis ouvre l'installeur d'Android. Un fichier refusé est supprimé.
Future<void> telechargerVerifierInstaller(
  InfoMaj info, {
  required void Function(double part) progression,
  required bool Function() annule,
}) async {
  if (!majDisponibleIci) throw const ErreurMaj('Mise à jour indisponible ici.');
  await nettoyerTelechargements();
  final dossier = (await _infos())['dossier'] as String;
  // Nom fixe : le fournisseur natif ne sert que ce fichier.
  final apk = File('$dossier/labo-emile.apk');
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  var lance = false;
  try {
    await telechargerApk(
      info,
      apk,
      ouvrir: ouvrirAvec(client),
      progression: progression,
      annule: annule,
    );
    final refus = await _canal.invokeMethod<String>('verifierApk', {
      'taille': info.taille,
      'sha256': info.sha256,
      'version': info.version,
    });
    if (refus != 'ok') {
      throw ErreurMaj(refus ?? 'Le fichier téléchargé a été refusé.');
    }
    if (annule()) throw const ErreurMaj('Téléchargement annulé.');
    // Android n'ouvre pas l'installeur pour une appli passée à l'arrière-plan :
    // on attend le retour d'Émile ou du parent.
    while ((WidgetsBinding.instance.lifecycleState ??
            AppLifecycleState.resumed) !=
        AppLifecycleState.resumed) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (annule()) throw const ErreurMaj('Téléchargement annulé.');
    }
    if (!(await _canal.invokeMethod<bool>('installer') ?? false)) {
      throw const ErreurMaj("Impossible d'ouvrir l'installeur d'Android.");
    }
    lance = true;
  } on PlatformException {
    throw const ErreurMaj('La mise à jour a échoué sur ce téléphone.');
  } finally {
    client.close(force: true);
    if (!lance) await nettoyerTelechargements();
  }
}
