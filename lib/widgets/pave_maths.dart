import 'package:flutter/material.dart';

import '../logic/pave_maths_logic.dart';
import '../theme.dart';

/// Pavé numérique et mathématique partagé entre les tables de multiplication et
/// les exercices à réponse numérique ou mathématique.
class PaveMaths extends StatefulWidget {
  final ValueChanged<String> onTouche;
  final VoidCallback onEffacer;
  final VoidCallback? onValider;
  final String libelleValider;
  final Key cleValider;
  final bool effacerActif;
  final bool afficherSignesMaths;
  final bool ouvrirSignesAvances;
  final Object? resetCle;
  final bool compact;
  final Color? couleurValider;

  const PaveMaths({
    super.key,
    required this.onTouche,
    required this.onEffacer,
    required this.onValider,
    this.libelleValider = 'Valider',
    this.cleValider = const Key('pave_valider'),
    this.effacerActif = true,
    this.afficherSignesMaths = false,
    this.ouvrirSignesAvances = false,
    this.resetCle,
    this.compact = false,
    this.couleurValider,
  });

  @override
  State<PaveMaths> createState() => _PaveMathsState();
}

class _PaveMathsState extends State<PaveMaths> {
  late bool _plusOuvert;

  @override
  void initState() {
    super.initState();
    _plusOuvert = widget.ouvrirSignesAvances;
  }

  @override
  void didUpdateWidget(covariant PaveMaths oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.resetCle != widget.resetCle) {
      _plusOuvert = widget.ouvrirSignesAvances;
    } else if (widget.ouvrirSignesAvances && !oldWidget.ouvrirSignesAvances) {
      _plusOuvert = true;
    }
  }

  Widget _toucheChiffre(String chiffre) {
    final hauteur = widget.compact ? 44.0 : 54.0;
    final marge = widget.compact ? 3.0 : 4.0;
    return Expanded(
      child: Padding(
        padding: EdgeInsets.all(marge),
        child: ElevatedButton(
          key: Key('touche_$chiffre'),
          onPressed: () => widget.onTouche(chiffre),
          style: ElevatedButton.styleFrom(
            minimumSize: Size.fromHeight(hauteur),
            padding: EdgeInsets.zero,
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
            style: TextStyle(
              fontSize: widget.compact ? 21 : 24,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }

  Widget _toucheSigne(String signe, {required bool avance}) {
    final hauteur = widget.compact
        ? (avance ? 36.0 : 38.0)
        : (avance ? 42.0 : 44.0);
    final etiquette = signe == ' ' ? '␣' : signe;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
        child: ElevatedButton(
          key: Key('touche_signe_$signe'),
          onPressed: () => widget.onTouche(signe),
          style: ElevatedButton.styleFrom(
            minimumSize: Size(0, hauteur),
            padding: EdgeInsets.zero,
            elevation: 0,
            backgroundColor: avance
                ? Colors.indigo.shade50
                : Colors.blueGrey.shade50,
            foregroundColor: LaboPalette.ink,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(
                color: avance
                    ? Colors.indigo.shade200
                    : LaboPalette.line,
              ),
            ),
          ),
          child: Text(
            etiquette,
            style: TextStyle(
              fontSize: widget.compact ? 17 : 19,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }

  Widget _ligneSignes(List<String> signes, {required bool avance}) => Row(
    children: [for (final s in signes) _toucheSigne(s, avance: avance)],
  );

  @override
  Widget build(BuildContext context) {
    final hauteurChiffre = widget.compact ? 44.0 : 54.0;
    final marge = widget.compact ? 3.0 : 4.0;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: ExcludeFocus(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.afficherSignesMaths) ...[
                _ligneSignes(kSignesMathsCourants, avance: false),
                TextButton(
                  key: const Key('pave_plus_signes'),
                  onPressed: () => setState(() => _plusOuvert = !_plusOuvert),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 30),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _plusOuvert
                          ? 'Masquer les autres signes ▴'
                          : 'Plus de signes (× ÷ ≤ ≥ % ° ² √ π …) ▾',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: LaboPalette.encre,
                      ),
                    ),
                  ),
                ),
                if (_plusOuvert) ...[
                  _ligneSignes(kSignesMathsAvancesLigne1, avance: true),
                  _ligneSignes(kSignesMathsAvancesLigne2, avance: true),
                  const SizedBox(height: 2),
                ],
              ],
              for (final ligne in const [
                ['1', '2', '3'],
                ['4', '5', '6'],
                ['7', '8', '9'],
              ])
                Row(children: [for (final c in ligne) _toucheChiffre(c)]),
              Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.all(marge),
                      child: OutlinedButton(
                        key: const Key('touche_effacer'),
                        onPressed: widget.effacerActif
                            ? widget.onEffacer
                            : null,
                        style: OutlinedButton.styleFrom(
                          minimumSize: Size.fromHeight(hauteurChiffre),
                          padding: EdgeInsets.zero,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Text('⌫', style: TextStyle(fontSize: 22)),
                      ),
                    ),
                  ),
                  _toucheChiffre('0'),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.all(marge),
                      child: ElevatedButton(
                        key: widget.cleValider,
                        onPressed: widget.onValider,
                        style: ElevatedButton.styleFrom(
                          minimumSize: Size.fromHeight(hauteurChiffre),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          backgroundColor:
                              widget.couleurValider ?? LaboPalette.encre,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            widget.libelleValider,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
