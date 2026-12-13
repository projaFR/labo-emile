import 'package:flutter/material.dart';

import '../logic/dictee_cahier_logic.dart';
import '../theme.dart';
import '../widgets/puce_mot.dart';

/// « Papa vérifie » : après avoir regardé le cahier d'Émile, le parent touche
/// les mots du texte pour ajouter ou enlever des mots rouges. Rend la liste
/// des mots rouges (ou null si on annule). Ne retire aucune étoile.
class PapaVerifieScreen extends StatefulWidget {
  final List<String> phrases;

  /// Les mots rouges actuels de la séance.
  final List<String> rouges;

  /// Découpage d'une phrase en morceaux touchables (anglais : l'entrée entière).
  final List<String> Function(String phrase) decouper;

  /// Les groupes qui deviennent rouges ensemble.
  final List<List<int>> Function(String phrase) grouper;

  const PapaVerifieScreen({
    super.key,
    required this.phrases,
    required this.rouges,
    this.decouper = motsDeLaPhrase,
    this.grouper = groupesDeCorrection,
  });

  @override
  State<PapaVerifieScreen> createState() => _PapaVerifieScreenState();
}

class _PapaVerifieScreenState extends State<PapaVerifieScreen> {
  late List<String> _rouges = [...widget.rouges];

  void _basculer(int phrase, int mot) {
    setState(() {
      _rouges = basculerRouge(
        widget.phrases,
        _rouges,
        phrase,
        mot,
        decouper: widget.decouper,
        grouper: widget.grouper,
      );
    });
  }

  /// Les rouges dans l'ordre du texte ; un rouge absent du texte est gardé.
  List<String> _resultat() {
    (int, int) place(String r) {
      final o = occurrencesDans(widget.phrases, r, decouper: widget.decouper);
      return o.isEmpty
          ? (widget.phrases.length, 0)
          : (o.first.$1, o.first.$2.first);
    }

    return [..._rouges]..sort((a, b) {
      final x = place(a);
      final y = place(b);
      return x.$1 != y.$1 ? x.$1.compareTo(y.$1) : x.$2.compareTo(y.$2);
    });
  }

  /// Les places (phrase, morceau) couvertes par un rouge.
  Set<(int, int)> get _places => {
    for (final r in _rouges)
      for (final o in occurrencesDans(
        widget.phrases,
        r,
        decouper: widget.decouper,
      ))
        for (final m in o.$2) (o.$1, m),
  };

  @override
  Widget build(BuildContext context) {
    final places = _places;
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
                  '${_rouges.length} mot${_rouges.length > 1 ? 's' : ''} '
                  'rouge${_rouges.length > 1 ? 's' : ''}',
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
                        runSpacing: 6,
                        children: [
                          for (final groupe in widget.grouper(phrase))
                            for (final i in groupe)
                              _puce(
                                p,
                                i,
                                widget.decouper(phrase)[i],
                                rouge: places.contains((p, i)),
                                debut: i == groupe.first,
                                fin: i == groupe.last,
                              ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                ElevatedButton(
                  key: const Key('papa_valider'),
                  onPressed: () => Navigator.of(context).pop(_resultat()),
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

  Widget _puce(
    int phrase,
    int i,
    String morceau, {
    required bool rouge,
    required bool debut,
    required bool fin,
  }) {
    return PuceMot(
      key: Key('papa_puce_${phrase}_$i'),
      onTap: nettoyerMot(morceau).isEmpty ? null : () => _basculer(phrase, i),
      fond: rouge ? const Color(0xFFFFCDD2) : null,
      debut: debut,
      fin: fin,
      child: Text(
        morceau,
        style: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w700,
          color: rouge ? Colors.red.shade800 : LaboPalette.ink,
        ),
      ),
    );
  }
}
