/// English test sur cahier (Dart pur) : Émile écrit à la main, dans les 2 sens,
/// sans clavier. Mêmes étapes et mêmes étoiles que la dictée sur cahier :
///  - étoile 1 : tous les mots écrits ;
///  - étoile 2 : correction faite (mots ratés touchés puis réécrits) ;
///  - étoile 3 : chasse aux mots anglais mal écrits réussie.
library;

import 'dart:math';

import '../models/lesson_model.dart';
import 'anglais_fautes_logic.dart';
import 'dictee_cahier_logic.dart';

/// Un mot demandé, dans un sens.
class QuestionAnglais {
  final MotDictee mot;

  /// Vrai : Émile écrit le mot anglais ; faux : il écrit le mot français.
  final bool versAnglais;
  const QuestionAnglais(this.mot, this.versAnglais);

  /// Identité du mot (celle du mot rouge).
  String get entree => entreeAnglaise(mot);

  /// Ce qu'il doit écrire sur son cahier.
  String get attendu => versAnglais ? mot.mot : mot.traduction;

  /// Le mot tel qu'il est retenu s'il est raté : DANS LA LANGUE DE L'ERREUR
  /// (le mot français raté en écrivant le français, le mot anglais raté en
  /// écrivant l'anglais), sans ponctuation autour. C'est ce mot-là qui est
  /// ensuite révisé, avec la bonne orthographe.
  String get ecrit =>
      nettoyerMot(attendu.trim().replaceAll(RegExp(r'\s+'), ' '));
}

/// Les questions d'une séance : ordre au hasard, moitié dans chaque sens. Un
/// mot sans traduction ne peut être demandé qu'en anglais.
List<QuestionAnglais> composerAnglais(DicteeModel d, Random rng) {
  final mots = motsAnglais(d.mots)..shuffle(rng);
  final traduits = [
    for (var i = 0; i < mots.length; i++)
      if (mots[i].traduction.trim().isNotEmpty) i,
  ]..shuffle(rng);
  final enFrancais = traduits.take(min(traduits.length, mots.length ~/ 2));
  final versFrancais = enFrancais.toSet();
  return [
    for (var i = 0; i < mots.length; i++)
      QuestionAnglais(mots[i], !versFrancais.contains(i)),
  ];
}

List<String> _entier(String entree) => [entree];
List<List<int>> _unSeul(String entree) => const [
  [0],
];

/// Déroulé d'un English test sur cahier. Chaque « phrase » est ce qu'Émile écrit
/// (le mot anglais OU le mot français, selon le sens), touché d'un seul bloc ;
/// la suite (réécriture, chasse, étoiles) est celle de la dictée. Un mot raté
/// garde donc la langue de son erreur.
class SeanceAnglais extends SeanceCahier {
  SeanceAnglais(List<QuestionAnglais> questions, {super.reprise})
    : super(
        motsPieges: const [],
        phrases: [for (final q in questions) q.ecrit],
        decouper: _entier,
        grouper: _unSeul,
        groupesDictes: [
          for (final q in questions) [q.ecrit],
        ],
      );

  /// Pas de « fin de phrase » à l'English test : « J'arrête là » met la séance
  /// en pause, tout est déjà retenu.
  @override
  bool get peutArreter => false;

  @override
  String get aLUnite => 'au mot';

  /// « J'ai écrit » : le mot suivant ; après le dernier, la correction.
  void motEcrit() {
    if (etape != EtapeCahier.dictee) return;
    if (phrase + 1 < phrases.length) {
      phrase++;
    } else {
      dicteeEcrite = true;
      etape = EtapeCahier.correction;
    }
  }

  /// Émile touche un mot raté (le rouge s'enlève en touchant de nouveau).
  void basculerEntree(int i) {
    if (etape != EtapeCahier.correction) return;
    phraseCorrection = i;
    basculerMot(0);
  }

  bool entreeRouge(int i) => estRouge(i, 0);

  /// « J'ai fini » : les mots rouges à réécrire, ou la fin.
  void correctionTerminee() {
    phraseCorrection = phrases.length - 1;
    phraseCorrectionSuivante();
  }
}

/// Les mots à apprendre (étape « Apprendre ») : ceux de la liste, sans doublon.
List<MotDictee> motsAApprendre(DicteeModel d) => motsAnglais(d.mots);

/// Les textes de la séance d'anglais, tels que la reprise les retient (sert à
/// oublier la reprise si la liste de mots change). [apprendre] : l'étape
/// « Apprendre », sinon l'étape « Écrire ».
List<String> textesAnglais(DicteeModel d, int graine, {required bool apprendre}) =>
    apprendre
    ? [for (final m in motsAApprendre(d)) entreeAnglaise(m)]
    : [for (final q in composerAnglais(d, Random(graine))) q.ecrit];

/// Étape « Apprendre » : je regarde, je cache, j'écris, je vérifie, mot après
/// mot (la même séance que la découverte du français, avec les mots anglais).
SeanceCahier seanceApprendre(DicteeModel d, {RepriseDictee? reprise}) =>
    SeanceCahier(
      motsPieges: motsAApprendre(d),
      phrases: const [],
      reprise: reprise,
    );
