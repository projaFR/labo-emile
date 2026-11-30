import 'dart:async';

import 'package:flutter/material.dart';

import '../services/gemini_lecon_service.dart';
import '../theme.dart';

/// Se redessine chaque seconde avec le temps écoulé depuis son apparition.
class Chronometre extends StatefulWidget {
  final Widget Function(Duration ecoule) builder;

  const Chronometre({super.key, required this.builder});

  @override
  State<Chronometre> createState() => _ChronometreState();
}

class _ChronometreState extends State<Chronometre> {
  final _chrono = Stopwatch()..start();
  late final Timer _tic;

  @override
  void initState() {
    super.initState();
    _tic = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tic.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_chrono.elapsed);
}

/// Attente d'une leçon : temps écoulé, modèle en cours, annulation et passage
/// au modèle suivant. L'écran parent se redessine via `surChangement`.
class AttenteGemini extends StatelessWidget {
  final ControleGemini controle;
  final bool dictee;

  const AttenteGemini({
    super.key,
    required this.controle,
    required this.dictee,
  });

  @override
  Widget build(BuildContext context) {
    const petit = TextStyle(fontSize: 13, color: LaboPalette.muted);
    final modele = controle.modele;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Chronometre(
                builder: (ecoule) => Text(
                  'Temps écoulé : ${dureeLisible(ecoule)}',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: LaboPalette.ink,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (modele != null)
          Text(
            'Modèle en cours : $modele\n'
            '${controle.recoit ? 'Il travaille : sa réponse arrive.' : 'Pas encore de réponse de sa part.'}',
            style: petit,
          ),
        const SizedBox(height: 4),
        if (controle.motsAPlacer > 0)
          Text(
            'Il complète les phrases (mots à placer : '
            '${controle.motsAPlacer}).',
            style: petit,
          ),
        Text(
          'Préparer la ${dictee ? 'dictée' : 'leçon'} peut prendre plusieurs '
          'minutes (5 au plus par modèle, 8 au total). Garde cet écran ouvert '
          'et allumé.',
          style: petit,
        ),
        Wrap(
          spacing: 8,
          children: [
            TextButton.icon(
              key: const ValueKey('annuler-gemini'),
              onPressed: controle.annuler,
              icon: const Icon(Icons.close),
              label: const Text('Annuler'),
            ),
            if (controle.peutPasser)
              TextButton.icon(
                key: const ValueKey('modele-suivant'),
                onPressed: controle.passerAuSuivant,
                icon: const Icon(Icons.skip_next),
                label: const Text('Essayer le modèle suivant'),
              ),
          ],
        ),
      ],
    );
  }
}
