// Sans Flutter : dart --enable-asserts --packages=.dart_tool/package_config.json tool/verif_pave_maths.dart
import 'dart:io';

import 'package:myapp/logic/pave_maths_logic.dart';
import 'package:myapp/models/lesson_model.dart';

void main() {
  // 1. Reconnaissance des réponses mathématiques vs texte.
  for (final ok in const [
    '6',
    '3,5',
    '4/7',
    '-5',
    '<',
    '≤',
    '90°',
    '25%',
    '5²',
    '1 250',
    '2 1/3',
    '√9',
    'π',
    r'$\frac{4}{7}$',
    r'$3{,}5$',
    r'$3 \times 4$',
  ]) {
    assert(estReponseMathematique(ok), 'Attendu mathématique : $ok');
  }

  for (final non in const [
    'hibou',
    '3 cm',
    'Vrai',
    '',
    '   ',
    ',',
    ' . ',
  ]) {
    assert(!estReponseMathematique(non), 'Attendu non mathématique : $non');
  }

  // 2. exerciceUtilisePaveMaths et estSaisieMot sur tous les types.
  const exNumBlanks = ExerciseModel(
    question: '14 x 4 = ([?] x 4) + ([?] x 4)',
    consigne: 'Décompose',
    reponsesMultiples: ['10', '4'],
    astuceErreur: '',
  );
  assert(exerciceUtilisePaveMaths(exNumBlanks));
  assert(exNumBlanks.utilisePaveMaths);
  assert(!exNumBlanks.estSaisieMot);

  const exNumBlanksTexte = ExerciseModel(
    question: 'Complète : [?] et [?]',
    consigne: 'Écris les mots',
    reponsesMultiples: ['hibou', 'chou'],
    astuceErreur: '',
  );
  assert(!exerciceUtilisePaveMaths(exNumBlanksTexte));

  const exSingleNombre = ExerciseModel(
    question: 'Combien de faces ?',
    consigne: 'Réponds',
    reponseAttendue: '6',
    astuceErreur: '',
  );
  assert(exerciceUtilisePaveMaths(exSingleNombre));
  assert(!exSingleNombre.estSaisieMot);

  const exSingleFrac = ExerciseModel(
    question: 'Fraction : [?]',
    consigne: 'Réponds',
    reponseAttendue: r'$\frac{4}{7}$',
    astuceErreur: '',
  );
  assert(exerciceUtilisePaveMaths(exSingleFrac));
  assert(!exSingleFrac.estSaisieMot);

  const exSingleSymb = ExerciseModel(
    question: 'Compare 4 [?] 7',
    consigne: 'Signe',
    reponseAttendue: '<',
    astuceErreur: '',
  );
  assert(exerciceUtilisePaveMaths(exSingleSymb));
  assert(!exSingleSymb.estSaisieMot);

  const exSingleMotImplicite = ExerciseModel(
    question: 'Animal : [?]',
    consigne: 'Écris',
    reponseAttendue: 'hibou',
    astuceErreur: '',
  );
  assert(!exerciceUtilisePaveMaths(exSingleMotImplicite));
  assert(exSingleMotImplicite.estSaisieMot);

  const exSingleMotExplicite = ExerciseModel(
    typeExplicite: 'saisieMot',
    question: 'Année : [?]',
    consigne: 'Écris',
    reponseAttendue: '2026',
    astuceErreur: '',
  );
  assert(!exerciceUtilisePaveMaths(exSingleMotExplicite));
  assert(exSingleMotExplicite.estSaisieMot);

  for (final exAutre in const [
    ExerciseModel(
      question: 'QCM [?]',
      consigne: 'Choisis',
      options: ['1', '2'],
      reponseAttendue: '1',
      astuceErreur: '',
    ),
    ExerciseModel(
      typeExplicite: 'ordre',
      question: 'Ordre',
      consigne: 'Range',
      reponsesMultiples: ['1', '2', '3'],
      astuceErreur: '',
    ),
    ExerciseModel(
      typeExplicite: 'association',
      question: 'Relie',
      consigne: 'Relie',
      options: ['1+1'],
      reponsesMultiples: ['2'],
      astuceErreur: '',
    ),
    ExerciseModel(
      typeExplicite: 'classement',
      question: 'Classe',
      consigne: 'Classe',
      options: ['2'],
      reponsesMultiples: ['Pair'],
      astuceErreur: '',
    ),
  ]) {
    assert(!exerciceUtilisePaveMaths(exAutre));
  }

  // 3. exerciceNecessiteSignesAvances.
  assert(!exerciceNecessiteSignesAvances(exSingleFrac));
  for (final resp in const [
    '90°',
    r'$3 \times 4$',
    '≤',
    '5²',
    '25%',
  ]) {
    assert(
      exerciceNecessiteSignesAvances(
        ExerciseModel(
          question: '[?]',
          consigne: 'Calcule',
          reponseAttendue: resp,
          astuceErreur: '',
        ),
      ),
      'Signes avancés attendus pour $resp',
    );
  }

  // 4. Normalisation et comparaison mathématique.
  assert(memeReponseMath('3.5', '3,5'));
  assert(memeReponseMath('3,5', r'$3{,}5$'));
  assert(memeReponseMath('4 / 7', r'$\frac{4}{7}$'));
  assert(memeReponseMath('<=', '≤'));
  assert(memeReponseMath('>=', '≥'));
  assert(memeReponseMath('!=', '≠'));
  assert(memeReponseMath('3*4', r'$3 \times 4$'));
  assert(memeReponseMath('1 250', '1250'));
  assert(memeReponseMath('2 1/3', r'$2\frac{1}{3}$'));
  assert(memeReponseMath('90 °', '90°'));
  assert(memeReponseMath('−5', '-5'));
  assert(!memeReponseMath('', ''));
  assert(!memeReponseMath('4/7', '2/7'));

  // 5. Navigation champs vides et édition de texte.
  assert(prochainChampVide(['10', ''], 0) == 1);
  assert(prochainChampVide(['', '4'], 1) == 0);
  assert(prochainChampVide(['10', '4'], 0) == -1);
  assert(prochainChampVide(['', ''], 0) == 1);
  assert(prochainChampVide(const [], 0) == -1);

  final ins1 = insererDansTexte('12', 1, ',');
  assert(ins1.texte == '1,2' && ins1.curseur == 2);
  final ins2 = insererDansTexte('12', -1, '3');
  assert(ins2.texte == '123' && ins2.curseur == 3);
  final insMax = insererDansTexte('1234', 4, '5', maxLen: 4);
  assert(insMax.texte == '1234' && insMax.curseur == 4);

  final eff1 = effacerDansTexte('1,2', 2);
  assert(eff1.texte == '12' && eff1.curseur == 1);
  final eff0 = effacerDansTexte('12', 0);
  assert(eff0.texte == '12' && eff0.curseur == 0);
  final effSurrogate = effacerDansTexte('a😀b', 3);
  assert(effSurrogate.texte == 'ab' && effSurrogate.curseur == 1);

  stdout.writeln('OK: toutes les assertions du pave maths ont reussi.');
}
