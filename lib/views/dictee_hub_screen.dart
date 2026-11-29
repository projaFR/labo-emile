import 'package:flutter/material.dart';

import '../widgets/texte_maths_widget.dart';
import '../logic/accueil_logic.dart';
import '../logic/dictee_logic.dart';
import '../logic/memoire.dart';
import '../models/lesson_model.dart';
import '../theme.dart';

/// Page d'une dictée : la règle, l'avancée et toutes les activités, ouvertes
/// n'importe quel jour. Celle du jour est mise en avant.
class DicteeHubScreen extends StatefulWidget {
  final LeconRef lecon;
  final List<bool> Function() etoiles;
  final Memoire Function() memoire;

  /// Clés des mots déjà découverts.
  final Set<String> Function() vus;
  final Future<void> Function(ActiviteDictee activite) lancer;
  final Horloge horloge;

  /// « Modifier la leçon » (protégé par le code parent).
  final VoidCallback? onModifier;

  const DicteeHubScreen({
    super.key,
    required this.lecon,
    required this.etoiles,
    required this.memoire,
    required this.vus,
    required this.lancer,
    this.horloge = DateTime.now,
    this.onModifier,
  });

  @override
  State<DicteeHubScreen> createState() => _DicteeHubScreenState();
}

class _DicteeHubScreenState extends State<DicteeHubScreen> {
  Future<void> _lancer(ActiviteDictee a) async {
    await widget.lancer(a);
    if (mounted) setState(() {});
  }

  String _detail(ActiviteDictee a, DicteeModel d, Set<String> vus, Memoire m) {
    switch (a) {
      case ActiviteDictee.decouvrir:
        final reste = motsNonDecouverts(d, vus).length;
        return reste == 0
            ? 'Tout est découvert : revoir tous les mots'
            : '$reste mot${reste > 1 ? 's' : ''} à découvrir';
      case ActiviteDictee.mots:
        return 'Tous les mots de la feuille, dans le désordre';
      case ActiviteDictee.verbes:
        final formes = formesDe(d);
        final jamais = formes
            .where((f) => m.etat(cleForme(d.langue, f.forme)) == null)
            .length;
        return jamais == 0
            ? 'Toutes les personnes ont été vues'
            : '$jamais forme${jamais > 1 ? 's' : ''} à travailler sur '
                  '${formes.length}';
      case ActiviteDictee.bilan:
        final n = phrasesBilan(d).length;
        return '$n phrase${n > 1 ? 's' : ''}, comme à l\'école';
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.lecon.lecon.dictee!;
    final memoire = widget.memoire();
    final vus = widget.vus();
    final etoiles = widget.etoiles();
    final duJour = proposerActivite(widget.horloge(), d, vus);
    final bilan = dateDuBilan(d);
    final total = clesDictee(d).length;
    final pct = (maitriseLecon(memoire, widget.lecon.lecon) * 100).round();
    final code = widget.lecon.lecon.code;
    return Scaffold(
      backgroundColor: LaboPalette.paper,
      appBar: AppBar(
        title: const Text(
          'Dictée',
          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
        ),
        backgroundColor: Theme.of(context).colorScheme.primary,
        iconTheme: const IconThemeData(color: Colors.white),
        centerTitle: true,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                widget.lecon.lecon.titre,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: LaboPalette.ink,
                ),
              ),
              Text(
                [widget.lecon.matiere, ?code].join(' · '),
                style: const TextStyle(color: LaboPalette.muted),
              ),
              const SizedBox(height: 8),
              Text(
                '⭐ ${nombreEtapesFaites(etoiles)}/3   🧠 $pct % bien sûrs '
                '($total mots et formes)',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              if (bilan != null)
                Text(
                  ecartJours(widget.horloge(), bilan) < 0
                      ? '📅 Dictée bilan passée (${libelleJour(bilan)})'
                      : '📅 Dictée bilan : ${libelleJour(bilan)}',
                ),
              if (d.regle.isNotEmpty) ...[
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: TexteMaths(
                      '📏 ${d.regle}',
                      dessinerTout: true,
                      style: const TextStyle(fontSize: 15),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              for (final a in activitesDisponibles(d))
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Card(
                    color: a == duJour ? const Color(0xFFFFF8E1) : null,
                    child: ListTile(
                      key: Key('activite_${a.name}'),
                      minVerticalPadding: 14,
                      leading: Text(
                        a.icone,
                        style: const TextStyle(fontSize: 28),
                      ),
                      title: Text(
                        a.nom,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text(
                        [
                          if (a == duJour) 'Conseillé aujourd\'hui',
                          _detail(a, d, vus, memoire),
                        ].join('\n'),
                      ),
                      trailing:
                          a.etoile != null &&
                              a.etoile! < etoiles.length &&
                              etoiles[a.etoile!]
                          ? const Text('⭐', style: TextStyle(fontSize: 22))
                          : const Icon(Icons.chevron_right),
                      onTap: () => _lancer(a),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
