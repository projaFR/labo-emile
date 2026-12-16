import 'package:flutter/material.dart';
import '../logic/memoire.dart';
import '../logic/reviser_lecon_logic.dart';
import '../models/lesson_model.dart';
import '../services/memoire_service.dart';
import '../theme.dart';
import 'revision_view.dart';
import '../services/ecran_allume.dart';

/// Bouton « Réviser » d'une leçon : des manches de 8 questions de cette seule
/// leçon, choisies par l'appli. Pas de chrono, pas de récompense : les
/// réponses comptent dans la mémoire comme d'habitude. Après chaque manche :
/// bilan, puis « Encore 8 ! » ou « J'arrête ». Rien n'est enregistré ailleurs
/// que dans la mémoire existante (les « déjà revues » ne durent que la séance).
class ReviserLeconView extends StatefulWidget {
  final LessonModel lecon;

  /// Mémoire à lire (par défaut celle de l'appli).
  final Memoire Function()? memoire;

  const ReviserLeconView({super.key, required this.lecon, this.memoire});

  @override
  State<ReviserLeconView> createState() => _ReviserLeconViewState();
}

class _ReviserLeconViewState extends State<ReviserLeconView> {
  final Set<String> _dejaVues = {};
  late List<RefQuestion> _manche;
  Map<String, int> _rateesAvant = {};
  int _i = 0;
  int? _bonnes; // renseigné à la fin d'une manche
  int _numero = 0;

  Memoire get _mem => widget.memoire?.call() ?? MemoireService().memoire;

  @override
  void dispose() {
    EcranAllume.relacher();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    EcranAllume.garder();
    _nouvelleManche();
  }

  void _nouvelleManche() {
    _manche = choisirManche(
      memoire: _mem,
      lecon: widget.lecon,
      dejaVues: _dejaVues,
    );
    _rateesAvant = {
      for (final r in _manche) r.cle: _mem.etat(r.cle)?.ratees ?? 0,
    };
    _i = 0;
    _bonnes = null;
    _numero++;
  }

  void _suite() {
    if (_i + 1 < _manche.length) {
      setState(() => _i++);
      return;
    }
    _dejaVues.addAll(_manche.map((r) => r.cle));
    setState(() => _i = _manche.length);
    // Les réponses s'inscrivent dans la mémoire juste après : on attend la fin
    // de ces écritures avant de compter.
    Future(() {
      if (!mounted) return;
      setState(() => _bonnes = compterBonnes(_mem, _manche, _rateesAvant));
    });
  }

  Widget _gros(String texte, VoidCallback onTap, {bool principal = true}) =>
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: ElevatedButton(
          onPressed: onTap,
          style: ElevatedButton.styleFrom(
            minimumSize: const Size.fromHeight(60),
            backgroundColor: principal ? LaboPalette.encre : Colors.white,
            foregroundColor: principal ? Colors.white : LaboPalette.encre,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(30),
              side: const BorderSide(color: LaboPalette.encre, width: 2),
            ),
          ),
          child: Text(
            texte,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
        ),
      );

  Widget _page(String titre, String? texte, List<Widget> boutons) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            titre,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: LaboPalette.encre,
            ),
          ),
          if (texte != null && texte.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              texte,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16, color: Colors.black54),
            ),
          ],
          const SizedBox(height: 12),
          ...boutons,
        ],
      ),
    ),
  );

  void _arreter() => Navigator.of(context).pop();

  Widget _corps() {
    final qs = _manche;
    if (qs.isEmpty) {
      return _page('Cette leçon n\'a pas de question', null, [
        _gros('Retour à la leçon', _arreter),
      ]);
    }
    if (_i >= qs.length) {
      final b = _bonnes;
      if (b == null) return const Center(child: CircularProgressIndicator());
      final courte = qs.length < kTailleManche;
      return _page(
        '$b bonne${b > 1 ? 's' : ''} réponse${b > 1 ? 's' : ''} sur ${qs.length}',
        '${phraseBilan(b, qs.length)}'
            '${courte ? '\nCette leçon n\'a que ${qs.length} question${qs.length > 1 ? 's' : ''} : tu les as toutes revues.' : ''}',
        [
          _gros(
            courte ? 'Encore une fois !' : 'Encore $kTailleManche !',
            () => setState(_nouvelleManche),
          ),
          _gros('J\'arrête', _arreter, principal: false),
        ],
      );
    }
    final r = qs[_i];
    final (ecran, etiquette) = ecranQuestionRevision(
      r,
      '_${_numero}_$_i',
      _suite,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          color: LaboPalette.paper,
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Question ${_i + 1} / ${qs.length}  ·  $etiquette',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                  color: LaboPalette.muted,
                ),
              ),
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: _i / qs.length,
                  minHeight: 5,
                  backgroundColor: LaboPalette.line,
                  valueColor: const AlwaysStoppedAnimation(LaboPalette.encre),
                ),
              ),
            ],
          ),
        ),
        Expanded(child: ecran),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          '🔁 Réviser',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: Colors.white,
            fontSize: 16,
          ),
        ),
        backgroundColor: Theme.of(context).colorScheme.primary,
        iconTheme: const IconThemeData(color: Colors.white),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: _corps(),
          ),
        ),
      ),
    );
  }
}
