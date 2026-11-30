import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../logic/maj_logic.dart';
import '../services/maj_plateforme.dart' as plateforme;
import '../theme.dart';

/// Une seule mise à jour en cours (démarrage et bouton confondus).
bool _enCours = false;

/// Dernière version publiée ; null s'il n'y en a pas d'utilisable. Lance une
/// [ErreurMaj] si GitHub ne répond pas comme attendu.
Future<InfoMaj?> _chercher() async {
  final http.Response reponse;
  try {
    reponse = await http
        .get(
          Uri.parse(kUrlDerniereVersion),
          headers: const {'Accept': 'application/vnd.github+json'},
        )
        .timeout(const Duration(seconds: 15));
  } catch (_) {
    throw const ErreurMaj('Pas de réponse. Vérifie la connexion Internet.');
  }
  if (reponse.statusCode == 404) return null; // aucune version publiée
  if (reponse.statusCode != 200) {
    throw ErreurMaj(
      'GitHub ne répond pas (${reponse.statusCode}). Réessaie plus tard.',
    );
  }
  return lireDerniereVersion(reponse.body);
}

/// Contrôle du démarrage : une fois par jour au plus, silencieux en cas
/// d'erreur, et seulement si l'écran d'accueil est encore devant (jamais
/// pendant un exercice).
Future<void> controlerMajAuDemarrage(BuildContext context) async {
  if (!plateforme.majDisponibleIci || _enCours) return;
  _enCours = true;
  try {
    final prefs = await SharedPreferences.getInstance();
    // Le téléphone a fermé l'appli pendant l'écran d'autorisation : on reprend.
    final reprise = prefs.getBool(kCleMajReprise) ?? false;
    if (reprise) await prefs.remove(kCleMajReprise);
    final maintenant = DateTime.now();
    if (!reprise &&
        !controleAFaire(prefs.getString(kCleMajDernierControle), maintenant)) {
      return;
    }
    await plateforme.nettoyerTelechargements();
    final installee = await plateforme.versionInstallee();
    final info = await _chercher();
    if (installee == null) return;
    final proposer =
        info != null &&
        aProposer(
          disponible: info.version,
          installee: installee,
          refusee: reprise ? null : prefs.getString(kCleMajVersionRefusee),
        );
    // Un autre écran est ouvert : on repassera au prochain démarrage.
    if (proposer &&
        (!context.mounted || !(ModalRoute.of(context)?.isCurrent ?? false))) {
      return;
    }
    await prefs.setString(kCleMajDernierControle, jourMaj(maintenant));
    if (proposer && context.mounted) await _proposer(context, info, prefs);
  } catch (_) {
    // Pas de réseau ou autre souci : silence.
  } finally {
    _enCours = false;
  }
}

/// Bouton « Rechercher une mise à jour » de l'Espace Parent : répond toujours,
/// et repropose même une version déjà refusée.
Future<void> rechercherMajMaintenant(BuildContext context) async {
  if (!plateforme.majDisponibleIci) return;
  if (_enCours) {
    await _informer(
      context,
      'Mise à jour',
      'Une recherche est déjà en cours. Réessaie dans un instant.',
    );
    return;
  }
  _enCours = true;
  try {
    final installee = await plateforme.versionInstallee();
    final info = await _chercher();
    if (!context.mounted || installee == null) return;
    if (info == null || !versionPlusRecente(info.version, installee)) {
      await _informer(
        context,
        "L'appli est à jour",
        'Version installée : $installee.',
      );
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    if (context.mounted) await _proposer(context, info, prefs);
  } on ErreurMaj catch (e) {
    if (context.mounted) {
      await _informer(context, 'Mise à jour', e.message);
    }
  } catch (_) {
    if (context.mounted) {
      await _informer(context, 'Mise à jour', 'La recherche a échoué.');
    }
  } finally {
    _enCours = false;
  }
}

Future<void> _informer(BuildContext context, String titre, String texte) =>
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titre),
        content: Text(texte),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );

Future<bool> _demander(
  BuildContext context, {
  required String titre,
  required String texte,
  required String non,
  required String oui,
}) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(titre),
        content: SingleChildScrollView(child: Text(texte)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(non),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(oui),
          ),
        ],
      ),
    ) ??
    false;

Future<void> _proposer(
  BuildContext context,
  InfoMaj info,
  SharedPreferences prefs,
) async {
  // Un refus est retenu jusqu'à la version suivante.
  Future<void> retenirRefus() =>
      prefs.setString(kCleMajVersionRefusee, info.version);

  final oui = await _demander(
    context,
    titre: 'Mise à jour',
    texte: 'Nouvelle version ${info.version} disponible : mettre à jour ?',
    non: 'Plus tard',
    oui: 'Mettre à jour',
  );
  if (!oui) return retenirRefus();
  if (!context.mounted) return;

  if (!await plateforme.installationAutorisee()) {
    if (!context.mounted) return;
    final ouvrir = await _demander(
      context,
      titre: 'Une autorisation à donner',
      texte:
          'La première fois, Android demande la permission d’installer la '
          'mise à jour.\n\nSur l’écran qui va s’ouvrir, active « Autoriser '
          'cette source » (ou « Installer des applis inconnues ») pour le '
          'Labo d’Émile, puis reviens avec la flèche retour.',
      non: 'Annuler',
      oui: 'Ouvrir le réglage',
    );
    if (!ouvrir) return retenirRefus();
    await prefs.setBool(kCleMajReprise, true);
    final autorise = await plateforme.demanderAutorisationInstallation();
    await prefs.remove(kCleMajReprise);
    if (!autorise) {
      await retenirRefus();
      if (context.mounted) {
        await _informer(
          context,
          'Mise à jour non installée',
          'La permission n’a pas été donnée. Tu pourras réessayer dans '
              'l’Espace Parent : « Rechercher une mise à jour ».',
        );
      }
      return;
    }
  }
  if (!context.mounted) return;

  final erreur = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _Telechargement(
      info: info,
      // L'installeur va s'ouvrir : s'il est refermé sans installer, la version
      // n'est plus proposée toute seule.
      onInstalleur: retenirRefus,
    ),
  );
  if (erreur != null && context.mounted) {
    await _informer(context, 'Mise à jour non installée', erreur);
  }
}

/// Barre de progression ; se ferme avec le message d'erreur, ou sans rien
/// (installeur ouvert, ou annulation).
class _Telechargement extends StatefulWidget {
  final InfoMaj info;
  final Future<void> Function() onInstalleur;

  const _Telechargement({required this.info, required this.onInstalleur});

  @override
  State<_Telechargement> createState() => _TelechargementState();
}

class _TelechargementState extends State<_Telechargement> {
  double _part = 0;
  bool _annule = false;

  @override
  void initState() {
    super.initState();
    _lancer();
  }

  Future<void> _lancer() async {
    String? erreur;
    try {
      await plateforme.telechargerVerifierInstaller(
        widget.info,
        progression: (p) {
          // Un affichage par centième suffit.
          if (mounted && (p - _part >= 0.01 || p >= 1)) {
            setState(() => _part = p);
          }
        },
        annule: () => _annule,
      );
      await widget.onInstalleur();
    } on ErreurMaj catch (e) {
      erreur = e.message;
    } catch (_) {
      erreur = 'La mise à jour a échoué.';
    }
    if (!mounted) return;
    // Sa propre fenêtre, même si une autre (fête de badge) s'est ouverte dessus.
    final route = ModalRoute.of(context);
    if (route != null) {
      Navigator.of(context).removeRoute(route, _annule ? null : erreur);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text('Version ${widget.info.version}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LinearProgressIndicator(
              value: _part >= 1 ? null : _part,
              color: LaboPalette.encre,
            ),
            const SizedBox(height: 10),
            Text(
              _annule
                  ? 'Annulation…'
                  : _part >= 1
                  ? 'Vérification du fichier…'
                  : 'Téléchargement : ${(_part * 100).floor()} %',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: _annule ? null : () => setState(() => _annule = true),
            child: const Text('Annuler'),
          ),
        ],
      ),
    );
  }
}
