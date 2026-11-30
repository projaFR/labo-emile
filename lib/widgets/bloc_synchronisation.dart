import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/labo_sync_service.dart';
import '../services/ouvrir_lien.dart';
import '../theme.dart';
import 'bouton_google.dart';

/// Rubrique « Synchronisation » de l'Espace Parent.
class BlocSynchronisation extends StatefulWidget {
  const BlocSynchronisation({super.key, required this.message, this.envoyer});

  /// Message court en bas d'écran.
  final void Function(String texte, {bool erreur}) message;

  /// Remplace l'ouverture de l'appli de courrier (tests).
  final Future<bool> Function(Uri courriel)? envoyer;

  @override
  State<BlocSynchronisation> createState() => _BlocSynchronisationState();
}

class _BlocSynchronisationState extends State<BlocSynchronisation> {
  final _sync = LaboSyncService();
  final _code = TextEditingController();
  bool _google = false;

  @override
  void initState() {
    super.initState();
    unawaited(_verifierGoogle());
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _verifierGoogle() async {
    var disponible = false;
    try {
      disponible = await _sync.googleDisponible();
    } catch (_) {}
    if (mounted) setState(() => _google = disponible);
  }

  Future<void> _connecter(Future<void> Function() connexion) async {
    await connexion();
    if (!mounted) return;
    if (_sync.estConfigure) _code.clear();
    await _verifierGoogle();
  }

  Future<void> _synchroniser() async {
    final ok = await _sync.synchroniserMaintenant();
    if (ok && mounted) widget.message('Synchronisation terminée.');
  }

  Future<void> _deconnecter() async {
    await _sync.deconnecterCompte();
    if (mounted) await _verifierGoogle();
  }

  Future<void> _copier(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (mounted) widget.message('Code copié.');
  }

  Future<void> _envoyerParEmail(String code) async {
    var courriel = courrielCodeConnexion(code);
    // Code trop long pour une adresse sous Windows : il passe par le
    // presse-papiers.
    final aColler =
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.windows &&
        courriel.toString().length > kLongueurMaxCourrielWindows;
    if (aColler) {
      await Clipboard.setData(ClipboardData(text: code));
      courriel = courrielCodeConnexion(null);
    }
    final ok = await (widget.envoyer ?? ouvrirCourriel)(courriel);
    if (!mounted) return;
    if (ok) {
      if (aColler) widget.message('Code copié : colle-le dans le message.');
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Impossible d’ouvrir l’e-mail.'),
        backgroundColor: LaboPalette.rouge,
        persist: false,
        action: SnackBarAction(
          label: 'Copier le code',
          textColor: Colors.white,
          onPressed: () => unawaited(Clipboard.setData(ClipboardData(text: code))),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _sync,
    builder: (context, _) {
      final occupe =
          _sync.connexionEnCours || _sync.etat == EtatSyncLabo.synchronisation;
      final horsLigne = _sync.etat == EtatSyncLabo.horsLigne;
      final erreur = horsLigne ? null : _sync.erreur;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_sync.estConfigure && !_sync.connexionEnCours)
            ..._connecte(occupe)
          else
            ..._nonConnecte(occupe),
          if (occupe) ...[
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    _sync.connexionEnCours
                        ? 'Connexion en cours…'
                        : 'Synchronisation en cours…',
                  ),
                ),
              ],
            ),
          ],
          if (horsLigne) ...[
            const SizedBox(height: 8),
            const Text('Hors ligne', textAlign: TextAlign.center),
          ],
          if (erreur != null) ...[
            const SizedBox(height: 8),
            Text(
              erreur,
              textAlign: TextAlign.center,
              style: const TextStyle(color: LaboPalette.rouge),
            ),
          ],
        ],
      );
    },
  );

  List<Widget> _nonConnecte(bool occupe) => [
    if (_google) ...[
      Center(
        child: BoutonGoogle(
          onPressed: occupe
              ? null
              : () => unawaited(_connecter(_sync.connecterAvecGoogle)),
        ),
      ),
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(child: Divider()),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 10),
              child: Text('ou'),
            ),
            Expanded(child: Divider()),
          ],
        ),
      ),
    ],
    TextField(
      key: const Key('code_connexion'),
      controller: _code,
      enabled: !occupe,
      autocorrect: false,
      enableSuggestions: false,
      decoration: const InputDecoration(
        hintText: 'Coller le code',
        border: OutlineInputBorder(),
        isDense: true,
      ),
    ),
    const SizedBox(height: 8),
    OutlinedButton(
      onPressed: occupe
          ? null
          : () => unawaited(
              _connecter(() => _sync.connecterAvecCode(_code.text)),
            ),
      child: const Text('Se connecter'),
    ),
  ];

  List<Widget> _connecte(bool occupe) {
    final code = _sync.exporterCodeConnexion();
    return [
      Text(
        _sync.emailCompte ?? '',
        textAlign: TextAlign.center,
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: occupe ? null : () => unawaited(_synchroniser()),
        icon: const Icon(Icons.sync),
        label: const Text('Synchroniser'),
      ),
      const SizedBox(height: 6),
      Wrap(
        alignment: WrapAlignment.center,
        spacing: 8,
        runSpacing: 6,
        children: [
          OutlinedButton.icon(
            onPressed: occupe || code == null
                ? null
                : () => unawaited(_copier(code)),
            icon: const Icon(Icons.copy),
            label: const Text('Copier le code'),
          ),
          OutlinedButton.icon(
            onPressed: occupe || code == null
                ? null
                : () => unawaited(_envoyerParEmail(code)),
            icon: const Icon(Icons.mail_outline),
            label: const Text('Envoyer par e-mail'),
          ),
        ],
      ),
      const SizedBox(height: 6),
      TextButton(
        onPressed: occupe ? null : () => unawaited(_deconnecter()),
        child: const Text('Se déconnecter'),
      ),
    ];
  }
}
