import 'dart:math';
import '../models/lesson_model.dart';

/// Logique pure (sans affichage) des séances, essais, combo et chrono.
/// Séparée des écrans pour pouvoir être testée.

/// Nombre d'exercices d'une séance.
const int kTailleSeance = 10;

/// Nombre d'essais permis par exercice.
const int kEssaisMax = 2;

/// Résultat d'une validation.
enum ResultatEssai {
  /// Bonne réponse (au 1er ou au 2e essai).
  juste,

  /// Faux au 1er essai : on affiche l'indice et on laisse réessayer.
  reessayer,

  /// Faux au 2e essai : on montre la bonne réponse.
  montrerReponse,
}

ResultatEssai resoudreEssai({required bool estJuste, required int essai}) {
  if (estJuste) return ResultatEssai.juste;
  return essai < kEssaisMax
      ? ResultatEssai.reessayer
      : ResultatEssai.montrerReponse;
}

/// L'étoile est obtenue si aucun exercice n'a fini « montré » :
/// tout est juste, au besoin au 2e essai.
bool etoileExercices(int exercicesRates) => exercicesRates == 0;

/// Une erreur fait redescendre le combo d'un cran (jamais sous 0).
int comboApresErreur(int combo) => combo > 0 ? combo - 1 : 0;

/// Texte de la bonne réponse, y compris pour les nombres.
String texteBonneReponse(ExerciseModel ex) {
  if (ex.type == ExerciseType.ordre && ex.reponsesMultiples.isNotEmpty) {
    return ex.reponsesMultiples.map((r) => r.trim()).join(' → ');
  }
  if ((ex.type == ExerciseType.association ||
          ex.type == ExerciseType.classement) &&
      ex.options.length == ex.reponsesMultiples.length &&
      ex.options.isNotEmpty) {
    return [
      for (var i = 0; i < ex.options.length; i++)
        '${ex.options[i].trim()} → ${ex.reponsesMultiples[i].trim()}',
    ].join(' ; ');
  }
  if (ex.reponsesMultiples.isNotEmpty) {
    return ex.reponsesMultiples.map((r) => r.trim()).join(' ; ');
  }
  return ex.reponseAttendue.trim();
}

/// Séance tirée : indices dans la leçon + nouvel ensemble des « déjà vus ».
class SeanceTiree {
  final List<int> indices;
  final Set<int> vusApres;
  const SeanceTiree(this.indices, this.vusApres);
}

/// Tire une séance de [taille] exercices parmi [total].
/// - On pioche d'abord parmi ceux pas encore vus (pas de répétition tant
///   qu'il en reste).
/// - Quand il n'en reste plus assez, on prend ceux qui restent puis on
///   complète avec des déjà vus : un nouveau tour commence.
/// - Indices rendus dans l'ordre de la leçon : l'ordre de passage est tiré
///   ensuite par [melangerSeance].
SeanceTiree tirerSeance(
  int total,
  Set<int> vus, {
  int taille = kTailleSeance,
  Random? rng,
}) {
  final random = rng ?? Random();
  if (total <= 0) return const SeanceTiree([], {});
  final tous = List<int>.generate(total, (i) => i);
  final vusValides = vus.where((i) => i >= 0 && i < total).toSet();
  var nonVus = tous.where((i) => !vusValides.contains(i)).toList();

  if (nonVus.isEmpty) {
    // Tout a été vu : nouveau tour.
    nonVus = List<int>.from(tous);
    vusValides.clear();
  }

  if (total <= taille) {
    return SeanceTiree(tous, {...tous});
  }

  if (nonVus.length >= taille) {
    nonVus.shuffle(random);
    final choix = nonVus.take(taille).toList()..sort();
    return SeanceTiree(choix, {...vusValides, ...choix});
  }

  // Fin de tour : les derniers non vus + complément pris dans les déjà vus.
  final complement = tous.where((i) => !nonVus.contains(i)).toList()
    ..shuffle(random);
  final ajout = complement.take(taille - nonVus.length).toList();
  final choix = [...nonVus, ...ajout]..sort();
  // Nouveau tour : seuls les compléments comptent comme vus.
  return SeanceTiree(choix, {...ajout});
}

/// Palier (0 découverte, 1 entraînement, 2 défi) de l'exercice n°[index] sur
/// [total]. Le format JSON n'a pas de champ de difficulté : les leçons sont
/// écrites du plus facile au plus dur, le palier est donc le tiers de la leçon.
int palierExercice(int index, int total) => index * 3 ~/ total;

/// Copie de [elements] dans un ordre tiré au hasard ; les paliers restent dans
/// l'ordre croissant, on ne mélange qu'à l'intérieur de chacun. Quand c'est
/// possible, ni le premier élément ni l'ordre ne sont ceux de [precedent]
/// (les [id] de la séance d'avant).
List<T> melangerSeance<T>(
  List<T> elements, {
  required String Function(T) id,
  int Function(T)? palier,
  List<String> precedent = const [],
  Random? rng,
}) {
  final random = rng ?? Random();
  final p = palier ?? (_) => 0;
  final tirage = List<T>.of(elements)..shuffle(random);
  final res = <T>[
    for (final n in tirage.map(p).toSet().toList()..sort())
      ...tirage.where((e) => p(e) == n),
  ];
  if (res.length < 2 || precedent.isEmpty) return res;

  void echanger(int i, int j) {
    final e = res[i];
    res[i] = res[j];
    res[j] = e;
  }

  // Autre premier élément, pris dans le même palier.
  if (id(res.first) == precedent.first) {
    final autres = [
      for (var j = 1; j < res.length; j++)
        if (p(res[j]) == p(res.first) && id(res[j]) != precedent.first) j,
    ];
    if (autres.isNotEmpty) echanger(0, autres[random.nextInt(autres.length)]);
  }
  // Premier élément imposé et même ordre : on change la suite.
  if (res.map(id).join('\n') == precedent.join('\n')) {
    for (var i = 1; i < res.length - 1; i++) {
      final j = res.indexWhere(
        (e) => p(e) == p(res[i]) && id(e) != id(res[i]),
        i + 1,
      );
      if (j >= 0) {
        echanger(i, j);
        break;
      }
    }
  }
  return res;
}

/// Manche de quiz : gère diamants, bonnes réponses et temps écoulé.
class MancheQuiz {
  final int secondes; // 0 = sans chrono
  int bonnes = 0;
  int manquees = 0; // temps écoulé : « pas encore », pas une faute
  int erreurs = 0;

  MancheQuiz(this.secondes);

  bool get chrono => secondes > 0;

  /// Diamants pour une bonne réponse. Bonus de rapidité si on répond
  /// pendant le premier tiers du temps (>10 s restantes sur 15 s, comme avant).
  int repondreJuste(int secondesRestantes) {
    bonnes++;
    if (chrono && secondesRestantes * 3 > secondes * 2) return 2;
    return 1;
  }

  /// Faux : compte comme erreur (combo).
  void repondreFaux() => erreurs++;

  /// Temps écoulé : ni faute ni diamant ; la bonne réponse est montrée.
  void tempsEcoule() => manquees++;

  /// Étoile : tout juste, sans temps écoulé.
  bool etoile(int nbQuestions) =>
      bonnes == nbQuestions && erreurs == 0 && manquees == 0;
}
