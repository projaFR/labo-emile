import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../services/gemini_key_store.dart';
import '../services/gemini_lecon_service.dart';
import '../services/gemini_quota_store.dart';
import '../theme.dart';
import 'attente_gemini.dart';

String _deuxChiffres(int n) => n.toString().padLeft(2, '0');

/// Cause d'une erreur sans code HTTP (les anciens codes restent « Erreur »).
String _libelleErreur(String code) => switch (code) {
  'réseau injoignable' =>
    'Erreur : Google est injoignable (Internet, DNS ou réseau)',
  'navigateur : failed to fetch' =>
    'Erreur : le navigateur n’a pas pu joindre Google (réseau ou blocage)',
  'réponse coupée' => 'Erreur : connexion coupée pendant la réponse',
  'délai dépassé' => 'Erreur : délai dépassé',
  'aucune réponse' => 'Erreur : aucune réponse (silence)',
  'certificat' => 'Erreur : problème de certificat ou de sécurité',
  'erreur appli' => 'Erreur inattendue de l’appli',
  _ => 'Erreur',
};

/// Résultat d'un test en clair, avec sa date.
String libelleTestModele(TestModeleGemini t) {
  final duree = t.duree;
  final en = duree == null ? '' : ' en ${dureeLisible(duree)}';
  final etat = switch (t.etat) {
    EtatModeleGemini.disponible => 'Disponible$en',
    EtatModeleGemini.quota when t.code == '402' =>
      'Crédit épuisé sur le compte de facturation lié à cette clé',
    EtatModeleGemini.quota => 'Quota épuisé ou payant pour toi',
    EtatModeleGemini.erreur => _libelleErreur(t.code),
  };
  final d = t.date;
  return '$etat · testé le ${_deuxChiffres(d.day)}/${_deuxChiffres(d.month)} '
      'à ${_deuxChiffres(d.hour)}:${_deuxChiffres(d.minute)}';
}

/// Menu « Choisir » : tous les modèles de la clé, chacun testable à la demande.
/// Se ferme avec le modèle choisi (identifiant vide = « Automatique »).
class DialogueModelesGemini extends StatefulWidget {
  final String apiKey;
  final List<ModeleGemini> modeles;
  final Map<String, TestModeleGemini> tests;
  final String? modelePrefere;
  final http.Client Function() nouveauClient;

  const DialogueModelesGemini({
    super.key,
    required this.apiKey,
    required this.modeles,
    required this.tests,
    required this.modelePrefere,
    required this.nouveauClient,
  });

  @override
  State<DialogueModelesGemini> createState() => _DialogueModelesGeminiState();
}

class _DialogueModelesGeminiState extends State<DialogueModelesGemini> {
  late final Map<String, TestModeleGemini> _tests = Map.of(widget.tests);
  String? _enTest;
  ControleGemini? _controle;

  @override
  void dispose() {
    _controle?.annuler();
    super.dispose();
  }

  /// Un seul test à la fois, toujours demandé par le parent (petit quota).
  Future<void> _tester(String modele) async {
    if (_enTest != null) return;
    final controle = ControleGemini();
    setState(() {
      _enTest = modele;
      _controle = controle;
    });
    final client = widget.nouveauClient();
    try {
      final test = await testerModeleGemini(
        client: client,
        apiKey: widget.apiKey,
        modele: modele,
        controle: controle,
      );
      await enregistrerTestModeleGemini(modele, test);
      await GeminiQuotaStore.enregistrer(appelsAjoutes: 1);
      _tests[modele] = test;
    } on GenerationAnnulee {
      // Rien de noté : le résultat précédent reste, la demande est comptée.
      await GeminiQuotaStore.enregistrer(appelsAjoutes: 1);
    } finally {
      client.close();
      if (mounted) setState(() => _enTest = null);
    }
  }

  Widget _radio(bool coche) => Icon(
    coche ? Icons.radio_button_checked : Icons.radio_button_off,
    size: 18,
    color: LaboPalette.encre,
  );

  Widget _ligne(ModeleGemini m) {
    final coche = widget.modelePrefere == m.id;
    final test = _tests[m.id];
    const petit = TextStyle(fontSize: 11, color: LaboPalette.muted);
    return InkWell(
      onTap: () => Navigator.pop(context, m),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Row(
          children: [
            _radio(coche),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    m.nom,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: coche ? FontWeight.bold : FontWeight.w600,
                    ),
                  ),
                  Text(m.id, style: petit),
                  if (_enTest == m.id)
                    Chronometre(
                      builder: (ecoule) => Text(
                        'Test en cours : ${dureeLisible(ecoule)} '
                        '(2 minutes au plus)',
                        style: const TextStyle(fontSize: 12),
                      ),
                    )
                  else if (test != null) ...[
                    Text(
                      libelleTestModele(test),
                      style: TextStyle(
                        fontSize: 12,
                        color: switch (test.etat) {
                          EtatModeleGemini.disponible => LaboPalette.good,
                          EtatModeleGemini.quota => LaboPalette.warn,
                          EtatModeleGemini.erreur => LaboPalette.rouge,
                        },
                      ),
                    ),
                    if (test.etat != EtatModeleGemini.disponible)
                      Text('code : ${test.code}', style: petit),
                    if (test.technique != null)
                      SelectableText(test.technique!, style: petit),
                  ],
                ],
              ),
            ),
            _enTest == m.id
                ? TextButton(
                    key: const ValueKey('annuler-test'),
                    onPressed: () => _controle?.annuler(),
                    child: const Text(
                      'Annuler',
                      style: TextStyle(fontSize: 12),
                    ),
                  )
                : TextButton(
                    key: ValueKey('tester-${m.id}'),
                    onPressed: _enTest == null ? () => _tester(m.id) : null,
                    child: const Text('Tester', style: TextStyle(fontSize: 12)),
                  ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text(
                '🤖 Modèles Gemini disponibles',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'Touche un modèle pour le choisir. « Tester » consomme une '
                'petite demande.',
                style: TextStyle(fontSize: 12, color: LaboPalette.muted),
              ),
            ),
            ListTile(
              dense: true,
              leading: _radio(widget.modelePrefere == null),
              title: const Text(
                '⚡ Automatique (recommandé)',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: const Text(
                'Gemini 4 Hydrogen d’abord, puis Flash, Flash-Lite en '
                'secours.',
              ),
              onTap: () =>
                  Navigator.pop(context, const ModeleGemini('', 'Automatique')),
            ),
            const Divider(height: 1),
            Flexible(
              child: widget.modeles.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'Aucun modèle retourné par Google pour cette clé.',
                        style: TextStyle(
                          color: LaboPalette.muted,
                          fontSize: 13,
                        ),
                      ),
                    )
                  : Scrollbar(
                      child: ListView(
                        primary: true,
                        shrinkWrap: true,
                        children: [for (final m in widget.modeles) _ligne(m)],
                      ),
                    ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Fermer'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
