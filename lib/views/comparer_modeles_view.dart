import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../widgets/texte_maths_widget.dart';
import '../logic/lecon_json_logic.dart';
import '../services/gemini_key_store.dart';
import '../services/gemini_lecon_service.dart';
import '../services/gemini_quota_store.dart';
import '../theme.dart';
import '../widgets/attente_gemini.dart';

/// Résultat d'une colonne : une leçon lue, ou un échec, et le temps pris.
typedef _Resultat = ({
  LeconImportee? lecon,
  ErreurGeminiLecon? erreur,
  Duration duree,
});

/// Envoie les mêmes photos à deux modèles et montre les deux réponses.
/// Rien n'est enregistré ni importé : seul « Garder ce modèle » agit, sur la
/// préférence locale.
class ComparerModelesView extends StatefulWidget {
  final String apiKey;
  final List<PhotoLecon> photos;
  final String commentaireParent;
  final bool feuilleDictee;
  final http.Client Function() nouveauClient;

  const ComparerModelesView({
    super.key,
    required this.apiKey,
    required this.photos,
    required this.commentaireParent,
    required this.feuilleDictee,
    required this.nouveauClient,
  });

  @override
  State<ComparerModelesView> createState() => _ComparerModelesViewState();
}

class _ComparerModelesViewState extends State<ComparerModelesView> {
  List<ModeleGemini>? _modeles;
  String? _erreurListe;
  String? _garde;
  final List<String?> _choix = [null, null];

  /// Modèles de la comparaison affichée (indépendants des listes déroulantes).
  List<ModeleGemini> _compares = const [];
  List<_Resultat?> _resultats = const [];
  bool _enCours = false;
  List<ControleGemini> _controles = const [];

  @override
  void dispose() {
    _annuler();
    super.dispose();
  }

  void _annuler() {
    for (final c in _controles) {
      c.annuler();
    }
  }

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger() async {
    setState(() => _erreurListe = null);
    final client = widget.nouveauClient();
    try {
      final modeles = trierModelesPourMenu(
        await listerModelesGeminiCompatibles(
          client: client,
          apiKey: widget.apiKey,
          timeout: const Duration(seconds: 15),
        ),
      );
      final prefere = await lireModeleGeminiPrefere();
      if (!mounted) return;
      final ids = [for (final m in modeles) m.id];
      setState(() {
        _modeles = modeles;
        _garde = prefere;
        if (ids.isEmpty) return;
        _choix[0] = ids.contains(prefere) ? prefere : ids.first;
        _choix[1] = ids.where((id) => id != _choix[0]).firstOrNull;
      });
    } on ErreurGeminiLecon catch (e) {
      if (mounted) setState(() => _erreurListe = e.message);
    } finally {
      client.close();
    }
  }

  Future<void> _comparer() async {
    final a = _choix[0], b = _choix[1];
    if (_enCours || a == null || b == null || a == b) return;
    setState(() {
      _enCours = true;
      _compares = [
        for (final id in [a, b]) _modeles!.firstWhere((m) => m.id == id),
      ];
      _resultats = [null, null];
      _controles = [ControleGemini(), ControleGemini()];
    });
    final controles = _controles;
    var jetons = 0;
    Future<void> lancer(int i) async {
      final client = widget.nouveauClient();
      final chrono = Stopwatch()..start();
      LeconImportee? lecon;
      ErreurGeminiLecon? erreur;
      try {
        lecon = await genererLeconDepuisPhotos(
          apiKey: widget.apiKey,
          photos: widget.photos,
          commentaireParent: widget.commentaireParent,
          feuilleDictee: widget.feuilleDictee,
          modeleUnique: _compares[i].id,
          client: client,
          controle: controles[i],
          surUtilisation: (n) => jetons += n,
        );
      } on GenerationAnnulee {
        erreur = const ErreurGeminiLecon('Comparaison annulée.');
      } on ErreurGeminiLecon catch (e) {
        erreur = e;
      } catch (e) {
        erreur = erreurInattendueGemini(e, apiKey: widget.apiKey);
      } finally {
        client.close();
      }
      if (mounted) {
        setState(
          () => _resultats[i] = (
            lecon: lecon,
            erreur: erreur,
            duree: chrono.elapsed,
          ),
        );
      }
    }

    await Future.wait([lancer(0), lancer(1)]);
    await GeminiQuotaStore.enregistrer(appelsAjoutes: 2, jetonsAjoutes: jetons);
    if (mounted) setState(() => _enCours = false);
  }

  Future<void> _garder(ModeleGemini m) async {
    await enregistrerModeleGeminiPrefere(m.id, nom: m.nom);
    if (!mounted) return;
    setState(() => _garde = m.id);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('« ${m.nom} » sera utilisé en premier.')),
    );
  }

  Widget _liste(int i) => DropdownButtonFormField<String>(
    key: ValueKey('modele-$i'),
    initialValue: _choix[i],
    isExpanded: true,
    decoration: InputDecoration(
      labelText: 'Modèle ${i + 1}',
      border: const OutlineInputBorder(),
      isDense: true,
    ),
    items: [
      for (final m in _modeles!)
        DropdownMenuItem(
          value: m.id,
          child: Text(
            '${m.nom} (${m.id})',
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13),
          ),
        ),
    ],
    onChanged: _enCours ? null : (v) => setState(() => _choix[i] = v),
  );

  Widget _colonne(int i) {
    final m = _compares[i];
    final r = _resultats[i];
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: LaboShape.card,
        border: Border.all(color: LaboPalette.encre),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            m.nom,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
          ),
          Text(
            m.id,
            style: const TextStyle(fontSize: 11, color: LaboPalette.muted),
          ),
          const SizedBox(height: 8),
          if (r != null)
            Text(
              'Durée : ${dureeLisible(r.duree)}',
              style: const TextStyle(fontSize: 12, color: LaboPalette.muted),
            ),
          if (r == null) ...[
            const Center(child: CircularProgressIndicator()),
            const SizedBox(height: 6),
            Chronometre(
              builder: (ecoule) => Text(
                'Temps écoulé : ${dureeLisible(ecoule)}',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ] else if (r.erreur != null) ...[
            Text(
              r.erreur!.message,
              style: const TextStyle(
                color: LaboPalette.rouge,
                fontWeight: FontWeight.bold,
              ),
            ),
            if (r.erreur!.details != null)
              Text(
                r.erreur!.details!,
                style: const TextStyle(fontSize: 11, color: LaboPalette.muted),
              ),
          ] else ...[
            ..._contenu(r.lecon!),
            const SizedBox(height: 10),
            ElevatedButton.icon(
              key: ValueKey('garder-$i'),
              onPressed: _garde == m.id ? null : () => _garder(m),
              icon: const Icon(Icons.check),
              label: Text(_garde == m.id ? 'Modèle gardé' : 'Garder ce modèle'),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _contenu(LeconImportee importee) {
    final l = importee.lecon;
    final d = l.dictee;
    Widget titre(String t) => Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 4),
      child: Text(t, style: const TextStyle(fontWeight: FontWeight.w800)),
    );
    Widget ligne(String t) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: TexteMaths(t, style: const TextStyle(fontSize: 13)),
    );
    return [
      Text(
        importee.matiere,
        style: const TextStyle(fontSize: 12, color: LaboPalette.muted),
      ),
      Text(
        l.titre,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
      ),
      if (d != null) ...[
        titre('Règle'),
        ligne(d.regle.isEmpty ? '(aucune)' : d.regle),
        titre('Mots (${d.mots.length})'),
        for (final m in d.mots)
          ligne(
            '• ${m.mot} (${m.categorie})'
            '${m.contexte.isEmpty ? '' : ' : ${m.contexte}'}',
          ),
        for (final m in d.mots)
          if (m.formes.isNotEmpty || m.phrasesFormes.isNotEmpty) ...[
            titre('Formes de ${m.mot}'),
            if (m.formes.isNotEmpty) ligne(m.formes.join(', ')),
            for (final p in m.phrasesFormes) ligne('• $p'),
          ],
        titre('Phrases (${d.phrases.length})'),
        for (final p in d.phrases) ligne('• $p'),
      ] else ...[
        titre('Astuces (${l.astuces.length})'),
        for (final a in l.astuces) ligne('• ${a.question}\n  ${a.reponse}'),
        titre('Exercices (${l.exercices.length})'),
        for (final e in l.exercices)
          ligne(
            [
              '• ${e.consigne} ${e.question}',
              if (e.options.isNotEmpty) '  Choix : ${e.options.join(' | ')}',
              if (e.reponsesMultiples.isNotEmpty)
                '  Réponses : ${e.reponsesMultiples.join(' | ')}'
              else if (e.reponseAttendue.isNotEmpty)
                '  Réponse : ${e.reponseAttendue}',
              if (e.astuceErreur.isNotEmpty) '  Indice : ${e.astuceErreur}',
            ].join('\n'),
          ),
        titre('Quiz (${l.quiz.length})'),
        for (final q in l.quiz)
          ligne(
            '• ${q.question}\n  Choix : ${q.options.join(' | ')}\n'
            '  Réponse : ${q.options.elementAtOrNull(q.indexCorrect) ?? '?'}',
          ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final modeles = _modeles;
    return Scaffold(
      appBar: AppBar(title: const Text('Comparer deux modèles')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${widget.photos.length} photo(s) · '
                '${widget.feuilleDictee ? 'feuille de dictée' : 'leçon'}.\n'
                'La comparaison consomme 2 demandes de ton quota. Rien n’est '
                'enregistré ni ajouté au Labo.',
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              if (_erreurListe != null) ...[
                Text(
                  _erreurListe!,
                  style: const TextStyle(color: LaboPalette.rouge),
                ),
                TextButton(onPressed: _charger, child: const Text('Réessayer')),
              ] else if (modeles == null)
                const Center(child: CircularProgressIndicator())
              else if (modeles.length < 2)
                const Text('Il faut au moins deux modèles pour comparer.')
              else ...[
                _liste(0),
                const SizedBox(height: 10),
                _liste(1),
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  onPressed: (_enCours || _choix[0] == _choix[1])
                      ? null
                      : _comparer,
                  icon: const Icon(Icons.compare_arrows),
                  label: Text(
                    _enCours
                        ? 'Comparaison en cours (5 minutes au plus)…'
                        : 'Lancer la comparaison (2 demandes)',
                  ),
                ),
                if (_enCours)
                  TextButton.icon(
                    key: const ValueKey('annuler-comparaison'),
                    onPressed: _annuler,
                    icon: const Icon(Icons.close),
                    label: const Text('Annuler'),
                  ),
              ],
              if (_compares.isNotEmpty) ...[
                const SizedBox(height: 16),
                // Côte à côte sur grand écran, l'un sous l'autre sinon.
                LayoutBuilder(
                  builder: (context, c) => c.maxWidth >= 640
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: _colonne(0)),
                            const SizedBox(width: 12),
                            Expanded(child: _colonne(1)),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [_colonne(0), _colonne(1)],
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
