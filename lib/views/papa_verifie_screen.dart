import 'package:flutter/material.dart';

import '../logic/dictee_cahier_logic.dart';
import '../theme.dart';

/// « Papa vérifie » : après avoir regardé le cahier d'Émile, le parent touche
/// les mots du texte pour ajouter ou enlever des mots rouges. Rend la liste
/// des mots rouges (ou null si on annule). Ne retire aucune étoile.
class PapaVerifieScreen extends StatefulWidget {
  final List<String> phrases;

  /// Les mots rouges actuels de la séance.
  final List<String> rouges;

  /// Découpage d'une phrase en morceaux touchables (anglais : l'entrée entière).
  final List<String> Function(String phrase) decouper;

  const PapaVerifieScreen({
    super.key,
    required this.phrases,
    required this.rouges,
    this.decouper = motsDeLaPhrase,
  });

  @override
  State<PapaVerifieScreen> createState() => _PapaVerifieScreenState();
}

class _PapaVerifieScreenState extends State<PapaVerifieScreen> {
  late final Set<String> _choisis = {
    for (final m in widget.rouges) m.toLowerCase(),
  };

  void _basculer(String mot) {
    final cle = mot.toLowerCase();
    setState(() {
      if (!_choisis.remove(cle)) _choisis.add(cle);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: LaboPalette.paper,
      appBar: AppBar(
        title: const Text(
          'Papa vérifie',
          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
        ),
        backgroundColor: Theme.of(context).colorScheme.primary,
        iconTheme: const IconThemeData(color: Colors.white),
        centerTitle: true,
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const Text(
                  'Regarde le cahier d\'Émile. Touche un mot pour l\'ajouter '
                  'ou l\'enlever des mots rouges.',
                  style: TextStyle(fontSize: 16, color: LaboPalette.ink),
                ),
                const SizedBox(height: 6),
                Text(
                  '${_choisis.length} mot${_choisis.length > 1 ? 's' : ''} '
                  'rouge${_choisis.length > 1 ? 's' : ''}',
                  key: const Key('papa_compte'),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                for (final (p, phrase) in widget.phrases.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: Colors.grey.shade300),
                      ),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 8,
                        children: [
                          for (final (i, morceau) in widget.decouper(phrase).indexed)
                            _puce(p, i, morceau),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                ElevatedButton(
                  key: const Key('papa_valider'),
                  onPressed: () => Navigator.of(context).pop(
                    rougesDuTexte(
                      widget.phrases,
                      _choisis,
                      decouper: widget.decouper,
                    ),
                  ),
                  child: const Text('Valider'),
                ),
                TextButton(
                  key: const Key('papa_annuler'),
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Annuler'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _puce(int phrase, int i, String morceau) {
    final mot = nettoyerMot(morceau);
    final rouge = mot.isNotEmpty && _choisis.contains(mot.toLowerCase());
    return InkWell(
      key: Key('papa_puce_${phrase}_$i'),
      borderRadius: BorderRadius.circular(12),
      onTap: mot.isEmpty ? null : () => _basculer(mot),
      child: Container(
        constraints: const BoxConstraints(minHeight: 44, minWidth: 36),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: rouge ? const Color(0xFFFFCDD2) : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: rouge ? Border.all(color: Colors.red.shade700, width: 2) : null,
        ),
        child: Text(
          morceau,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            color: rouge ? Colors.red.shade800 : LaboPalette.ink,
          ),
        ),
      ),
    );
  }
}
