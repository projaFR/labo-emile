import 'dart:async';
import 'dart:math';

import 'package:confetti/confetti.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../logic/memoire.dart';
import '../logic/tables_logic.dart';
import '../services/memoire_service.dart';
import '../services/sound_service.dart';
import '../theme.dart';
import '../widgets/confetti_couche.dart';

/// Séance d'entraînement aux tables de multiplication (pavé numérique intégré +
/// clavier physique, 2 essais avec indice, chrono facultatif sans pénalité).
class TablesSeanceScreen extends StatefulWidget {
  final String titre;
  final List<QuestionTable> questions;
  final bool chronoActif;
  final int dureeChronoSecondes;
  final ConfettiController? confetti;
  final VoidCallback onSuccess;
  final VoidCallback onFailure;

  const TablesSeanceScreen({
    super.key,
    required this.titre,
    required this.questions,
    this.chronoActif = false,
    this.dureeChronoSecondes = 15,
    this.confetti,
    required this.onSuccess,
    required this.onFailure,
  });

  @override
  State<TablesSeanceScreen> createState() => _TablesSeanceScreenState();
}

class _TablesSeanceScreenState extends State<TablesSeanceScreen> {
  final FocusNode _clavierFocus = FocusNode();

  int _index = 0;
  String _saisie = '';
  int _essai = 1;
  bool _termine = false;
  bool _juste = false;
  bool _tempsEcoule = false;
  bool _finSeance = false;
  String? _indice;

  int _premierCoup = 0;
  int _deuxieme = 0;
  int _rates = 0;
  final List<String> _aRevoir = [];

  Timer? _timer;
  int _secondesRestantes = 0;

  bool get _avecChrono =>
      widget.chronoActif && widget.dureeChronoSecondes > 0;

  QuestionTable get _q => widget.questions[_index];

  @override
  void initState() {
    super.initState();
    if (widget.questions.isNotEmpty) {
      _demarrerQuestion();
    } else {
      _finSeance = true;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _clavierFocus.dispose();
    super.dispose();
  }

  void _demarrerQuestion() {
    _timer?.cancel();
    _saisie = '';
    _essai = 1;
    _termine = false;
    _juste = false;
    _tempsEcoule = false;
    _indice = null;
    if (_avecChrono) {
      _secondesRestantes = widget.dureeChronoSecondes;
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        if (_secondesRestantes > 1) {
          setState(() => _secondesRestantes--);
        } else {
          _timer?.cancel();
          _surTempsEcoule();
        }
      });
    }
  }

  void _surTempsEcoule() {
    if (_termine) return;
    unawaited(MemoireService().enregistrer(_q.cle, Resultat.deuxiemeEssai));
    setState(() {
      _termine = true;
      _juste = false;
      _tempsEcoule = true;
      _deuxieme++;
      _aRevoir.add('${_q.a} × ${_q.b} = ${_q.reponse}');
    });
  }

  void _ajouterChiffre(String chiffre) {
    if (_termine || _finSeance) return;
    if (_saisie.length >= 3) return;
    setState(() => _saisie += chiffre);
  }

  void _effacerChiffre() {
    if (_termine || _finSeance || _saisie.isEmpty) return;
    setState(() => _saisie = _saisie.substring(0, _saisie.length - 1));
  }

  void _valider() {
    if (_termine || _finSeance) return;
    final val = int.tryParse(_saisie);
    if (val == null) return;

    if (val == _q.reponse) {
      _timer?.cancel();
      SoundService().playSuccess();
      SoundService().hapticSuccess();
      final res =
          _essai == 1 ? Resultat.premierCoup : Resultat.deuxiemeEssai;
      unawaited(MemoireService().enregistrer(_q.cle, res));
      widget.onSuccess();
      setState(() {
        _termine = true;
        _juste = true;
        if (_essai == 1) {
          _premierCoup++;
        } else {
          _deuxieme++;
        }
      });
      return;
    }

    SoundService().playError();
    SoundService().hapticError();
    widget.onFailure();
    if (_essai == 1) {
      setState(() {
        _essai = 2;
        _saisie = '';
        _indice = indiceTable(_q.a, _q.b);
      });
    } else {
      _timer?.cancel();
      unawaited(MemoireService().enregistrer(_q.cle, Resultat.rate));
      setState(() {
        _termine = true;
        _juste = false;
        _rates++;
        _aRevoir.add('${_q.a} × ${_q.b} = ${_q.reponse}');
      });
    }
  }

  void _suivant() {
    if (_index + 1 >= widget.questions.length) {
      _timer?.cancel();
      if (_rates == 0 && widget.questions.isNotEmpty) {
        SoundService().playPerfect();
        widget.confetti?.play();
      }
      setState(() => _finSeance = true);
      return;
    }
    setState(() {
      _index++;
      _demarrerQuestion();
    });
  }

  KeyEventResult _surTouche(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.backspace ||
        key == LogicalKeyboardKey.delete) {
      _effacerChiffre();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (_termine && !_finSeance) {
        _suivant();
      } else {
        _valider();
      }
      return KeyEventResult.handled;
    }
    final char = event.character;
    if (char != null && char.length == 1) {
      final code = char.codeUnitAt(0);
      if (code >= 48 && code <= 57) {
        _ajouterChiffre(char);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _clavierFocus,
      autofocus: true,
      onKeyEvent: _surTouche,
      child: Scaffold(
        backgroundColor: LaboPalette.paper,
        appBar: AppBar(
          title: Text(
            _finSeance
                ? widget.titre
                : '${widget.titre} · ${_index + 1} / ${widget.questions.length}',
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          backgroundColor: Theme.of(context).colorScheme.primary,
          iconTheme: const IconThemeData(color: Colors.white),
        ),
        body: SafeArea(
          child: Stack(
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: _finSeance ? _ecranFin() : _ecranQuestion(),
                ),
              ),
              if (widget.confetti != null)
                ConfettiCouche(controller: widget.confetti!),
            ],
          ),
        ),
      ),
    );
  }

  Widget _ecranQuestion() {
    final q = _q;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_avecChrono && !_termine) ...[
          Row(
            children: [
              const Icon(Icons.timer_outlined, size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: (_secondesRestantes / max(1, widget.dureeChronoSecondes))
                        .clamp(0.0, 1.0),
                    minHeight: 8,
                    backgroundColor: LaboPalette.line,
                    valueColor: AlwaysStoppedAnimation(
                      _secondesRestantes <= 4
                          ? LaboPalette.warn
                          : LaboPalette.encre,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '$_secondesRestantes s',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        if (q.revision)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Center(
              child: Chip(
                avatar: Text('🔁'),
                label: Text('Révision d\'une table d\'avant'),
              ),
            ),
          ),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            child: Column(
              children: [
                Text(
                  '${q.a} × ${q.b} = ${_saisie.isEmpty ? '?' : _saisie}',
                  key: const Key('calcul_table'),
                  style: const TextStyle(
                    fontSize: 40,
                    fontWeight: FontWeight.w900,
                    color: LaboPalette.ink,
                  ),
                ),
                if (_indice != null && !_termine) ...[
                  const SizedBox(height: 14),
                  Container(
                    key: const Key('indice_table'),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.amber.shade50,
                      borderRadius: LaboShape.card,
                      border: Border.all(color: LaboPalette.warn),
                    ),
                    child: Text(
                      '💡 $_indice',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: LaboPalette.ink,
                      ),
                    ),
                  ),
                ],
                if (_termine) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: (_juste ? Colors.green : Colors.orange).shade50,
                      borderRadius: LaboShape.card,
                      border: Border.all(
                        color: _juste ? LaboPalette.good : LaboPalette.warn,
                      ),
                    ),
                    child: Text(
                      _juste
                          ? '✅ Bravo ! ${q.a} × ${q.b} = ${q.reponse}'
                          : _tempsEcoule
                          ? '⏱️ Temps écoulé : ${q.a} × ${q.b} = ${q.reponse}'
                          : '💡 La bonne réponse : ${q.a} × ${q.b} = ${q.reponse}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: LaboPalette.ink,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (_termine)
          ElevatedButton(
            key: const Key('table_suivant'),
            onPressed: _suivant,
            style: ElevatedButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
              backgroundColor: Colors.green.shade700,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(28),
              ),
            ),
            child: Text(
              _index + 1 >= widget.questions.length
                  ? 'Voir le résultat'
                  : 'Suivant',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          )
        else
          _paveNumerique(),
      ],
    );
  }

  Widget _paveNumerique() {
    Widget touche(String chiffre) => Expanded(
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: ElevatedButton(
          key: Key('touche_$chiffre'),
          onPressed: () => _ajouterChiffre(chiffre),
          style: ElevatedButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
            backgroundColor: Colors.white,
            foregroundColor: LaboPalette.ink,
            elevation: 1,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: LaboPalette.line),
            ),
          ),
          child: Text(
            chiffre,
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
          ),
        ),
      ),
    );

    return Column(
      children: [
        for (final ligne in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
        ])
          Row(children: [for (final c in ligne) touche(c)]),
        Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: OutlinedButton(
                  key: const Key('touche_effacer'),
                  onPressed: _saisie.isEmpty ? null : _effacerChiffre,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text('⌫', style: TextStyle(fontSize: 22)),
                ),
              ),
            ),
            touche('0'),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: ElevatedButton(
                  key: const Key('table_valider'),
                  onPressed: _saisie.isEmpty ? null : _valider,
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                    backgroundColor: LaboPalette.encre,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    'Valider',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _ecranFin() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          _rates == 0 ? '🏆' : '👏',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 56),
        ),
        const SizedBox(height: 8),
        const Text(
          'Séance de tables terminée !',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w900,
            color: LaboPalette.ink,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Du premier coup : $_premierCoup\nAu 2e essai : $_deuxieme',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 17),
        ),
        if (_aRevoir.isNotEmpty) ...[
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'À revoir bientôt :',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  for (final ligne in _aRevoir)
                    Text('• $ligne', style: const TextStyle(fontSize: 16)),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 20),
        ElevatedButton(
          onPressed: () => Navigator.pop(context),
          style: ElevatedButton.styleFrom(
            minimumSize: const Size.fromHeight(54),
            backgroundColor: LaboPalette.encre,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(27),
            ),
          ),
          child: const Text(
            'Terminer',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
        ),
      ],
    );
  }
}
