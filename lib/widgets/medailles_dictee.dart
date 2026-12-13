import 'package:flutter/material.dart';

import '../logic/dictee_medailles_logic.dart';
import '../logic/trophees_logic.dart';
import '../theme.dart';
import 'badge_rond.dart';

/// Les 4 médailles d'une dictée (Bronze, Argent, Or, Diamant), au même
/// affichage que les tables : médaillons `MedailleTable` et pilule
/// `PastilleMedaille` pour la plus haute. Les médailles pas encore gagnées
/// sont grisées. [nouvelles] porte un « Nouveau ! ».
class MedaillesDicteeRangee extends StatelessWidget {
  final MedaillesDictee medailles;
  final List<MedailleDictee> nouvelles;
  final double diametre;

  const MedaillesDicteeRangee({
    super.key,
    required this.medailles,
    this.nouvelles = const [],
    this.diametre = 46,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            for (final m in MedailleDictee.values)
              Column(
                key: Key('medaille_${m.code}'),
                mainAxisSize: MainAxisSize.min,
                children: [
                  MedailleTable(
                    texte: m.emoji,
                    niveau: medailles.a(m) ? m.niveau : NiveauBadge.verrouille,
                    diametre: diametre,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    nouvelles.contains(m)
                        ? 'Nouveau !'
                        : m == MedailleDictee.bronze && medailles.bronzeDejaFaite
                        ? 'Déjà faite'
                        : m.libelle,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: nouvelles.contains(m)
                          ? FontWeight.w900
                          : FontWeight.normal,
                      color: medailles.a(m)
                          ? LaboPalette.ink
                          : LaboPalette.muted,
                    ),
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: 8),
        PastilleMedaille(
          niveau: medailles.niveau,
          libelleVerrouille: 'Pas encore de médaille',
        ),
      ],
    );
  }
}
