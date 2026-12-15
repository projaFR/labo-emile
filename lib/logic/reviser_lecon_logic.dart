import '../models/lesson_model.dart';
import 'memoire.dart';

/// Bouton « Réviser » d'une leçon : choix des questions d'une manche.
/// Logique pure, sans stockage : rien n'est synchronisé, rien n'est écrit.

/// Taille d'une manche.
const int kTailleManche = 8;

/// Toutes les questions de la leçon, dans l'ordre de priorité :
/// 1. celles que l'élève a ratées et pas encore bien apprises ;
/// 2. celles jamais réussies (jamais vues) ;
/// 3. les dues, les plus en retard d'abord ;
/// 4. les autres, les plus faibles d'abord (pour toujours pouvoir continuer).
/// Sans doublon (deux questions identiques ont la même clé).
List<RefQuestion> ordrePrioriteLecon(Memoire memoire, LessonModel lecon) {
  final refs = questionsDeLecon(lecon);
  final vues = <String>{};
  final sortie = <RefQuestion>[];
  void ajouter(Iterable<RefQuestion> l) {
    for (final r in l) {
      if (vues.add(r.cle)) sortie.add(r);
    }
  }

  int comparer(RefQuestion a, RefQuestion b) {
    final ea = memoire.etat(a.cle)!;
    final eb = memoire.etat(b.cle)!;
    final cb = ea.boite.compareTo(eb.boite);
    if (cb != 0) return cb;
    final c = ea.retour.compareTo(eb.retour);
    if (c != 0) return c;
    return a.cle.compareTo(b.cle);
  }

  final ratees = [
    for (final r in refs)
      if ((memoire.etat(r.cle)?.ratees ?? 0) > 0 &&
          memoire.etat(r.cle)!.boite < kBoiteMaitrisee)
        r,
  ]..sort(comparer);
  ajouter(ratees);
  ajouter([
    for (final r in refs)
      if (memoire.etat(r.cle) == null) r,
  ]);
  ajouter(memoire.dues(refs, max: 1 << 30));
  ajouter(memoire.plusFaibles(refs, max: 1 << 30));
  return sortie;
}

/// Questions de la prochaine manche (au plus [taille]). Celles déjà revues
/// pendant la séance ([dejaVues], par clé) passent après toutes les autres,
/// mais restent possibles : on peut toujours continuer. Une leçon de moins de
/// [taille] questions donne une manche plus courte.
List<RefQuestion> choisirManche({
  required Memoire memoire,
  required LessonModel lecon,
  Set<String> dejaVues = const {},
  int taille = kTailleManche,
}) {
  final tout = ordrePrioriteLecon(memoire, lecon);
  final neuves = [
    for (final r in tout)
      if (!dejaVues.contains(r.cle)) r,
  ];
  final revues = [
    for (final r in tout)
      if (dejaVues.contains(r.cle)) r,
  ];
  return [...neuves, ...revues].take(taille).toList();
}

/// Nombre de bonnes réponses d'une manche : une question est « bonne » si
/// elle n'a pas été comptée ratée pendant la manche. [rateesAvant] donne le
/// nombre de ratés de chaque clé au début de la manche.
int compterBonnes(
  Memoire memoire,
  List<RefQuestion> manche,
  Map<String, int> rateesAvant,
) => manche
    .where(
      (r) => (memoire.etat(r.cle)?.ratees ?? 0) <= (rateesAvant[r.cle] ?? 0),
    )
    .length;

/// Phrase du bilan, simple et jamais décourageante.
String phraseBilan(int bonnes, int total) {
  if (total <= 0) return '';
  if (bonnes == total) return 'Bravo, tout juste ! 🌟';
  if (bonnes * 2 >= total) {
    return 'Bien joué, ça se retient de mieux en mieux ! 💪';
  }
  return 'Ce qu\'on a revu aujourd\'hui, tu le retiendras mieux demain ! 🌱';
}
