import '../logic/maj_logic.dart';

/// Web et iPad : la page se met à jour toute seule, rien à proposer.
bool get majDisponibleIci => false;

Future<String?> versionInstallee() async => null;

Future<void> nettoyerTelechargements() async {}

Future<bool> installationAutorisee() async => false;

Future<bool> demanderAutorisationInstallation() async => false;

Future<void> telechargerVerifierInstaller(
  InfoMaj info, {
  required void Function(double part) progression,
  required bool Function() annule,
}) async => throw UnsupportedError('Mise à jour indisponible ici.');
