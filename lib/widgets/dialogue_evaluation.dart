import 'package:flutter/material.dart';
import '../logic/accueil_logic.dart';
import '../logic/ce_soir_logic.dart';
import '../logic/dictee_calendrier.dart';
import '../logic/memoire.dart';
import '../theme.dart';

/// Ouvre un dialogue simple pour programmer une évaluation (codes ou leçons +
/// date). Renvoie `null` si le parent annule.
Future<EvaluationProgramme?> demanderEvaluation(
  BuildContext context, {
  required List<LeconRef> lecons,
  DateTime? aujourdhui,
}) => showDialog<EvaluationProgramme>(
  context: context,
  builder: (_) => _DialogueEvaluation(
    lecons: lecons,
    aujourdhui: aujourdhui ?? DateTime.now(),
  ),
);

class _DialogueEvaluation extends StatefulWidget {
  final List<LeconRef> lecons;
  final DateTime aujourdhui;

  const _DialogueEvaluation({
    required this.lecons,
    required this.aujourdhui,
  });

  @override
  State<_DialogueEvaluation> createState() => _DialogueEvaluationState();
}

class _DialogueEvaluationState extends State<_DialogueEvaluation> {
  final _codesCtrl = TextEditingController();
  final Set<String> _choisies = {};
  late final List<String> _jours = [
    for (var i = 0; i <= 28; i++) ajouterJours(widget.aujourdhui, i),
  ];
  late String _date = _jours.length > 2 ? _jours[2] : _jours.first;
  String? _erreur;

  @override
  void dispose() {
    _codesCtrl.dispose();
    super.dispose();
  }

  List<LeconRef> get _leconsEligibles => [
    for (final r in widget.lecons)
      if (!r.lecon.estDictee) r,
  ];

  void _valider() {
    final cibles = <String>[];
    final vus = <String>{};

    void ajouter(String c) {
      final propre = c.trim();
      if (propre.isEmpty) return;
      if (vus.add(normaliserCodeLecon(propre))) cibles.add(propre);
    }

    for (final c in parserCodesCibles(_codesCtrl.text)) {
      ajouter(c);
    }
    for (final r in _leconsEligibles) {
      if (_choisies.contains(r.lecon.titre)) {
        ajouter(extraireCodeDeLecon(r.lecon) ?? r.lecon.titre);
      }
    }

    if (cibles.isEmpty) {
      setState(() {
        _erreur = 'Indique au moins un code ou choisis une leçon.';
      });
      return;
    }

    final now = DateTime.now().toUtc();
    Navigator.pop(
      context,
      EvaluationProgramme(
        id: 'eval_${now.microsecondsSinceEpoch}',
        date: _date,
        cibles: cibles,
        modifieLe: now.toIso8601String(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final eligibles = _leconsEligibles;
    return AlertDialog(
      title: const Text('📅 Programmer une évaluation'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('eval_codes'),
                controller: _codesCtrl,
                decoration: const InputDecoration(
                  labelText: 'Codes ou titre (ex : G3-G5, Num4)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: (_) {
                  if (_erreur != null) setState(() => _erreur = null);
                },
              ),
              const SizedBox(height: 12),
              const Text(
                'Date de l\'évaluation :',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              const SizedBox(height: 4),
              DropdownButton<String>(
                key: const Key('eval_date'),
                isExpanded: true,
                value: _date,
                items: [
                  for (final j in _jours)
                    DropdownMenuItem(
                      value: j,
                      child: Text(libelleJour(lireJour(j)!)),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _date = v);
                },
              ),
              if (eligibles.isNotEmpty) ...[
                const SizedBox(height: 10),
                const Text(
                  'Ou sélectionne des leçons :',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final r in eligibles)
                      FilterChip(
                        label: Text(
                          _libellePuce(r),
                          overflow: TextOverflow.ellipsis,
                        ),
                        selected: _choisies.contains(r.lecon.titre),
                        onSelected: (sel) => setState(() {
                          _erreur = null;
                          if (sel) {
                            _choisies.add(r.lecon.titre);
                          } else {
                            _choisies.remove(r.lecon.titre);
                          }
                        }),
                      ),
                  ],
                ),
              ],
              if (_erreur != null) ...[
                const SizedBox(height: 10),
                Text(
                  _erreur!,
                  style: const TextStyle(
                    color: LaboPalette.rouge,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        ElevatedButton(
          key: const Key('eval_enregistrer'),
          onPressed: _valider,
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }

  String _libellePuce(LeconRef r) {
    final code = extraireCodeDeLecon(r.lecon);
    if (code == null ||
        r.lecon.titre.toLowerCase().startsWith(code.toLowerCase())) {
      return r.lecon.titre;
    }
    return '[$code] ${r.lecon.titre}';
  }
}
