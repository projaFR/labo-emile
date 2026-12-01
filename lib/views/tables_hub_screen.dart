import 'package:confetti/confetti.dart';
import 'package:flutter/material.dart';

import '../logic/memoire.dart';
import '../logic/tables_logic.dart';
import '../logic/trophees_logic.dart';
import '../services/settings_service.dart';
import '../theme.dart';
import '../widgets/badge_rond.dart';
import '../widgets/route_rapide.dart';
import 'tables_seance_screen.dart';

/// Hub des tables de multiplication (2 à 10) : table du moment, révision des
/// tables apprises, lecture d'une table et chrono facultatif.
class TablesHubScreen extends StatefulWidget {
  final ConfigTables config;
  final Memoire Function() memoire;
  final ConfettiController? confetti;
  final VoidCallback onSuccess;
  final VoidCallback onFailure;

  const TablesHubScreen({
    super.key,
    required this.config,
    required this.memoire,
    this.confetti,
    required this.onSuccess,
    required this.onFailure,
  });

  @override
  State<TablesHubScreen> createState() => _TablesHubScreenState();
}

class _TablesHubScreenState extends State<TablesHubScreen> {
  bool _chronoActif = false;

  int get _dureeChrono {
    final c = SettingsService().chronoSecondes;
    return c > 0 ? c : 15;
  }

  Future<void> _lancerSeance(
    String titre,
    List<int> principales, {
    List<int> revision = const [],
  }) async {
    final questions = composerSeanceTables(
      tablesPrincipales: principales,
      tablesRevision: revision,
      memoire: widget.memoire(),
    );
    if (questions.isEmpty || !mounted) return;
    await Navigator.of(context).push(
      RouteRapide(
        builder: (_) => TablesSeanceScreen(
          titre: titre,
          questions: questions,
          chronoActif: _chronoActif,
          dureeChronoSecondes: _dureeChrono,
          confetti: widget.confetti,
          onSuccess: widget.onSuccess,
          onFailure: widget.onFailure,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  void _afficherLectureTable(int table) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('👀 Table de $table'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 1; i <= 10; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '$table × $i = ',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                          color: LaboPalette.ink,
                        ),
                      ),
                      Text(
                        '${table * i}',
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: LaboPalette.encre,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Fermer'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              _lancerSeance('Table de $table', [table]);
            },
            child: const Text('S\'entraîner'),
          ),
        ],
      ),
    );
  }

  Future<void> _choisirActionTable(int table) async {
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('✖️ Table de $table'),
        children: [
          SimpleDialogOption(
            key: Key('table_entrainer_$table'),
            onPressed: () => Navigator.pop(ctx, 'entrainer'),
            child: const Text(
              '🎯 S\'entraîner',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
          SimpleDialogOption(
            key: Key('table_lire_$table'),
            onPressed: () => Navigator.pop(ctx, 'lire'),
            child: Text(
              '👀 Lire la table de $table',
              style: const TextStyle(fontSize: 16),
            ),
          ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'entrainer') {
      await _lancerSeance('Table de $table', [table]);
    } else if (action == 'lire') {
      _afficherLectureTable(table);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cfg = widget.config;
    final mem = widget.memoire();
    final moment = cfg.tableDuMoment;
    return Scaffold(
      backgroundColor: LaboPalette.paper,
      appBar: AppBar(
        title: const Text(
          'Tables de multiplication',
          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
        ),
        backgroundColor: Theme.of(context).colorScheme.primary,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (moment > 0) ...[
                  _carteTableDuMoment(moment, mem),
                  const SizedBox(height: 12),
                ],
                Card(
                  child: SwitchListTile(
                    key: const Key('tables_switch_chrono'),
                    title: Text('⏱️ Avec chrono ($_dureeChrono s)'),
                    subtitle: const Text(
                      'Temps écoulé = jamais une faute',
                      style: TextStyle(fontSize: 12),
                    ),
                    value: _chronoActif,
                    onChanged: (v) => setState(() => _chronoActif = v),
                  ),
                ),
                if (cfg.tablesApprises.length >= 2) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    key: const Key('tables_melanger'),
                    onPressed: () => _lancerSeance(
                      'Mélange de mes tables',
                      cfg.tablesApprises,
                    ),
                    icon: const Text('🔀', style: TextStyle(fontSize: 18)),
                    label: const Text(
                      'Mélanger toutes mes tables',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                const Text(
                  'Toutes les tables (2 à 10)',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    color: LaboPalette.ink,
                  ),
                ),
                const SizedBox(height: 2),
                const Text(
                  'Bronze (1re séance) · Argent · Or · Diamant',
                  style: TextStyle(fontSize: 12, color: LaboPalette.muted),
                ),
                const SizedBox(height: 10),
                GridView.count(
                  crossAxisCount: 3,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  childAspectRatio: 0.84,
                  children: [
                    for (final t in kTablesDisponibles)
                      _tuileTable(t, mem, cfg),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _carteTableDuMoment(int moment, Memoire mem) {
    final niveau = niveauBadgeTable(mem, moment);
    final apprises = widget.config.tablesApprises;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.cyan.shade50,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.cyan.shade600, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '✖️ Table du moment',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 13,
              color: Colors.cyan.shade900,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              MedailleTable(table: moment, niveau: niveau, diametre: 48),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Table de $moment',
                      style: const TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w900,
                        color: LaboPalette.ink,
                      ),
                    ),
                    const SizedBox(height: 4),
                    PastilleMedaille(niveau: niveau),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ElevatedButton(
            key: const Key('tables_seance_soir'),
            onPressed: () => _lancerSeance(
              'Table de $moment',
              [moment],
              revision: apprises,
            ),
            style: ElevatedButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              backgroundColor: Colors.cyan.shade800,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(26),
              ),
            ),
            child: const Text(
              '🎯 Séance du soir',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tuileTable(int t, Memoire mem, ConfigTables cfg) {
    final niveau = niveauBadgeTable(mem, t);
    final style = styleNiveauBadge(niveau);
    final estMoment = cfg.tableDuMoment == t;
    final estApprise = cfg.tablesApprises.contains(t);
    final etiquette = estMoment
        ? 'Cette semaine'
        : estApprise
        ? 'Apprise'
        : '';

    return Card(
      key: Key('carte_table_$t'),
      color: estMoment ? Colors.cyan.shade50 : null,
      child: InkWell(
        borderRadius: LaboShape.card,
        onTap: () => _choisirActionTable(t),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              MedailleTable(table: t, niveau: niveau, diametre: 46),
              const SizedBox(height: 6),
              Text(
                niveau == NiveauBadge.verrouille ? 'À faire' : niveau.libelle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: style.pastille,
                ),
              ),
              if (etiquette.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  etiquette,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: estMoment
                        ? Colors.cyan.shade900
                        : LaboPalette.muted,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
