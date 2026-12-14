// Sans Flutter : dart --packages=.dart_tool/package_config.json tool/verif_dictee_decoupage.dart
// Groupes dictés sur des phrases de CE2 : entre le sujet et le verbe, le verbe
// avec son complément.
import 'dart:io';

import 'package:myapp/logic/dictee_cahier_logic.dart';

const attendus = [
  'Le jeune pharaon | repose dans un grand sarcophage.',
  'Le pharaon doré | repose dans son tombeau.',
  'Le masque magique du roi | brille dans la nuit.',
  'La porte rouge de la maison | reste fermée.',
  "Les petits enfants | jouent dans la grande cour de l'école.",
  'Mon frère et ma sœur | regardent les étoiles depuis le balcon.',
  "La reine d'Égypte | porte une magnifique couronne en or.",
  'Les ouvriers | construisent une immense pyramide dans le désert.',
  'Le petit chat noir | se cache sous le lit de Léa.',
  'Ce matin, | les élèves de la classe | visitent un vieux château.',
  'Le jeune pharaon | repose dans un très grand sarcophage doré.',
  'Les momies des rois | dorment au fond des tombeaux secrets.',
  'Dans la forêt, | un renard roux | guette une poule imprudente.',
  'Les archéologues | découvrent des trésors cachés | sous le sable chaud.',
  'La maîtresse | distribue les cahiers aux élèves.',
  'Il prépare un gâteau | au chocolat pour son anniversaire.',
  'Le bateau pirate | avance lentement sur la mer calme.',
  'Les hirondelles | reviennent au printemps et construisent leur nid.',
  'Chaque soir, | mon grand-père | raconte une histoire à ses petits-enfants.',
  "Les statues de pierre | gardent l'entrée du temple depuis des siècles.",
];

void main() {
  var rate = false;
  for (final attendu in attendus) {
    final phrase = attendu.replaceAll(' | ', ' ');
    final obtenu = groupesDeMots(phrase).join(' | ');
    stdout.writeln(obtenu);
    if (obtenu != attendu) {
      rate = true;
      stderr.writeln('  ÉCHEC, attendu : $attendu');
    }
  }
  if (rate) exit(1);
  stdout.writeln('Découpage : OK');
}
