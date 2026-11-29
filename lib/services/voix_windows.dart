import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../logic/choix_voix.dart';
import 'voix_base.dart';

/// Script PowerShell CONSTANT : aucun texte de leçon n'y est jamais inséré.
/// Ses données arrivent par des variables d'environnement (`LABO_LANGUE`,
/// `LABO_VITESSE`, `LABO_VOIX`, `LABO_TEXTE` en base64). Le texte décodé est lu comme du
/// texte simple : il ne peut rien exécuter. Sans texte, le script annonce les
/// langues disponibles. Il ne contient aucun guillemet double (passage sûr en
/// argument).
///
/// Un processus par lecture : un PowerShell gardé ouvert et nourri par son
/// entrée standard ne recevait rien depuis Dart (essayé sur ce PC).
const String kScriptVoixWindows = r'''
try {
  Add-Type -AssemblyName System.Speech -ErrorAction Stop
  $s = New-Object System.Speech.Synthesis.SpeechSynthesizer -ErrorAction Stop
  [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
  $voix = @{}
  foreach ($v in $s.GetInstalledVoices()) {
    if (-not $v.Enabled) { continue }
    $l = $v.VoiceInfo.Culture.TwoLetterISOLanguageName
    $preferee = @('fr-FR', 'en-GB') -contains $v.VoiceInfo.Culture.Name
    if ($preferee -or -not $voix.ContainsKey($l)) { $voix[$l] = $v.VoiceInfo.Name }
    if (-not $env:LABO_TEXTE) {
      [Console]::Out.WriteLine('VOIX ' + $v.VoiceInfo.Culture.Name + '|' + $v.VoiceInfo.Name)
    }
  }
  foreach ($v in $s.GetInstalledVoices()) {
    if ($v.Enabled -and $v.VoiceInfo.Name -eq $env:LABO_VOIX -and $v.VoiceInfo.Culture.TwoLetterISOLanguageName -eq $env:LABO_LANGUE) {
      $voix[$env:LABO_LANGUE] = $v.VoiceInfo.Name
    }
  }
  if (-not $env:LABO_TEXTE) {
    [Console]::Out.WriteLine('PRET ' + ($voix.Keys -join ','))
    exit 0
  }
  if (-not $voix.ContainsKey($env:LABO_LANGUE)) { exit 2 }
  $s.SelectVoice($voix[$env:LABO_LANGUE])
  $s.Rate = [int]$env:LABO_VITESSE
  if ($env:LABO_MUET -eq '1') { $s.Volume = 0 }
  [Console]::Out.WriteLine('LECTURE ' + $s.Voice.Name)
  $s.Speak([System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($env:LABO_TEXTE)))
  [Console]::Out.WriteLine('FINI')
  exit 0
} catch {
  exit 1
}
''';

/// Variables d'environnement d'une lecture : uniquement des caractères sûrs.
Map<String, String> environnementLecture(
  String texte,
  String langue, {
  bool lent = false,
}) => {
  'LABO_LANGUE': langue == 'en' ? 'en' : 'fr',
  'LABO_VITESSE': '${(lent ? -5 : -2) + ReglagesVoix.vitesse}',
  // Voix du parent ; vide ou disparue : choix automatique du script.
  'LABO_VOIX': ReglagesVoix.choisie(langue) ?? '',
  'LABO_TEXTE': base64Encode(utf8.encode(texte)),
};

/// Voix annoncée par une ligne « VOIX fr-FR|Nom », ou null.
InfoVoix? voixAnnoncee(String ligne) {
  final m = RegExp(r'^VOIX ([^|]+)\|(.+)$').firstMatch(ligne.trim());
  return m == null ? null : InfoVoix(m[2]!, m[2]!, m[1]!);
}

/// Langues annoncées par la ligne « PRET fr,en », ou null.
Set<String>? languesPretes(String ligne) {
  if (!ligne.startsWith('PRET')) return null;
  return {
    for (final l in ligne.substring(4).split(','))
      if (l.trim().isNotEmpty) l.trim().toLowerCase(),
  };
}

String cheminPowerShell() {
  final racine = Platform.environment['SystemRoot'] ?? r'C:\Windows';
  return '$racine\\System32\\WindowsPowerShell\\v1.0\\powershell.exe';
}

const List<String> kArgumentsPowerShell = [
  '-NoProfile',
  '-NonInteractive',
  '-WindowStyle',
  'Hidden',
  '-Command',
  kScriptVoixWindows,
];

/// Lance le script ([environnement] vide : liste des langues).
Future<Process> lancerScriptVoix(Map<String, String> environnement) async {
  final p = await Process.start(
    cheminPowerShell(),
    kArgumentsPowerShell,
    environment: {
      'LABO_TEXTE': '',
      'LABO_MUET': '',
      'LABO_VOIX': '',
      ...environnement,
    },
  );
  p.stdin.done.catchError((_) {});
  unawaited(p.stdin.close().catchError((_) {}));
  p.stderr.drain<void>();
  return p;
}

/// Voix de Windows, sans DLL ajoutée : un PowerShell du système par lecture,
/// arrêté pour couper le son.
class VoixWindows implements VoixAvecListe {
  Set<String>? _langues;
  List<InfoVoix> _installees = const [];
  Process? _lecture;

  /// Numéro de la dernière demande : une lecture dépassée est abandonnée.
  int _demande = 0;

  @override
  Future<List<InfoVoix>> lister() async {
    await verifier('fr');
    return _installees;
  }

  @override
  Future<EtatVoix> verifier(String langue) async {
    var langues = _langues;
    if (langues == null) {
      try {
        final p = await lancerScriptVoix(const {});
        final sortie = await p.stdout
            .transform(const Utf8Decoder(allowMalformed: true))
            .transform(const LineSplitter())
            .toList()
            .timeout(
              const Duration(seconds: 20),
              onTimeout: () {
                p.kill();
                return const [];
              },
            );
        for (final l in sortie) {
          langues ??= languesPretes(l);
        }
        _installees = [for (final l in sortie) ?voixAnnoncee(l)];
      } catch (_) {}
      if (langues == null) return EtatVoix.indisponible;
      _langues = langues;
    }
    return langues.contains(langue) ? EtatVoix.ok : EtatVoix.pasDeVoix;
  }

  @override
  Future<EtatVoix> dire(
    String texte,
    String langue, {
    bool lent = false,
  }) async {
    final demande = ++_demande;
    _couper();
    final etat = await verifier(langue);
    if (etat != EtatVoix.ok || demande != _demande) return etat;
    try {
      final p = await lancerScriptVoix(
        environnementLecture(texte, langue, lent: lent),
      );
      if (demande != _demande) {
        p.kill();
        return etat;
      }
      _lecture = p;
      p.stdout.drain<void>();
      unawaited(
        p.exitCode.then((_) {
          if (identical(_lecture, p)) _lecture = null;
        }),
      );
      return EtatVoix.ok;
    } catch (_) {
      return EtatVoix.indisponible;
    }
  }

  void _couper() {
    _lecture?.kill();
    _lecture = null;
  }

  @override
  Future<void> arreter() async {
    _demande++;
    _couper();
  }
}
