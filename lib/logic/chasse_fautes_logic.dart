/// Chasse aux fautes : fabrication de fautes inventées SANS IA (Dart pur).
///
/// À partir d'un texte correct, on choisit quelques mots et on les écrit mal.
/// Émile doit retrouver le mot faux, puis choisir la bonne orthographe.
///
/// FIABILITÉ : la bonne orthographe est toujours le mot d'origine du texte, et
/// la faute ne doit JAMAIS pouvoir passer pour juste. L'appli n'a pas de
/// dictionnaire : chaque type de faute n'est donc fabriqué que dans un contexte
/// où la version fautive est sûrement fausse (liste fermée de mots voisins).
/// Dans le doute, on ne fabrique rien : mieux vaut moins de fautes qu'une
/// faute douteuse.
///  - jamais sur un nom propre (majuscule ailleurs qu'en début de phrase) ;
///  - en début de phrase, seulement des homophones (mots de liste fermée) ;
///  - jamais deux fautes sur le même mot, ni sur deux mots voisins, ni sur deux
///    mots dont l'un sert de contexte à l'autre ;
///  - même graine, même résultat (tests reproductibles).
///
/// Limite connue : ces ressemblances (ces/ses, leur/leurs, c'est/s'est) ne sont
/// pas fabriquées, car sans contexte les deux écritures peuvent être justes.
library;

import 'dart:math';

import '../models/lesson_model.dart';
import 'dictee_cahier_logic.dart'
    show adjectifsAvantLeNom, motsDeLaPhrase, nettoyerMot, occurrencesDans;
import 'dictee_regle.dart' show categorieSelonRegle, noyauMot, sonsDeLaRegle;

/// Nombre de fautes visé dans un texte de dictée.
const int kFautesMin = 3;
const int kFautesMax = 5;

/// Étoile 3 : au plus ce nombre de mauvais choix d'orthographe.
const int kMauvaisChoixMax = 2;

/// Niveau 2 (sans annoncer le nombre) : au plus ce nombre de mots justes
/// touchés par erreur.
const int kMotsJustesMaxNiveau2 = 3;

// Types de fautes.
const String tHomophone = 'homophone';
const String tPluriel = 'pluriel';
const String tVerbe = 'verbe';
const String tMuette = 'muette';
const String tDouble = 'double';
const String tAccent = 'accent';
const String tInfinitif = 'infinitif';
const String tGenre = 'genre';
const String tFinalX = 'x';

/// Les fautes les plus fréquentes dans ces dictées, visées en priorité.
const Set<String> _typiques = {tPluriel, tGenre, tDouble, tFinalX};

/// Une faute fabriquée.
class Faute {
  /// Place du mot : phrase et rang du mot dans [motsDeLaPhrase].
  final int phrase;
  final int mot;
  final String type;

  /// La bonne orthographe (le mot du texte d'origine, sans ponctuation).
  final String correct;

  /// Le mot écrit avec la faute (sans ponctuation).
  final String fautif;

  /// Les propositions montrées (2 ou 3), mélangées : la bonne orthographe, le
  /// mot fautif tel qu'il est écrit, et parfois une autre écriture fausse.
  final List<String> choix;

  const Faute({
    required this.phrase,
    required this.mot,
    required this.type,
    required this.correct,
    required this.fautif,
    required this.choix,
  });
}

/// Le texte (phrases) avec ses fautes.
class TexteAvecFautes {
  final List<String> phrases;

  /// Mots d'origine, tels que dans le texte juste (avec leur ponctuation).
  final List<List<String>> originaux;

  /// Mots affichés (les fautes y sont écrites).
  final List<List<String>> affiches;
  final List<Faute> fautes;

  const TexteAvecFautes({
    required this.phrases,
    required this.originaux,
    required this.affiches,
    required this.fautes,
  });

  Faute? fauteA(int phrase, int mot) {
    for (final f in fautes) {
      if (f.phrase == phrase && f.mot == mot) return f;
    }
    return null;
  }

  String phraseAffichee(int phrase) => affiches[phrase].join(' ');
}

/// Nombre de fautes à viser pour un texte (3 à 5, un mot sur sept environ).
int nbFautesPourTexte(List<String> phrases) {
  final mots = phrases.fold<int>(0, (n, p) => n + motsDeLaPhrase(p).length);
  return (mots ~/ 7).clamp(kFautesMin, kFautesMax);
}

// ── Listes fermées ──────────────────────────────────────────────────────────

const Set<String> _pluDets = {
  'les', 'des', 'ces', 'mes', 'tes', 'ses', 'nos', 'vos', 'leurs',
  'quelques', 'plusieurs', 'deux', 'trois', 'quatre', 'cinq', 'six', 'sept',
  'huit', 'neuf', 'dix', //
};

const Set<String> _prepositions = {
  'dans', 'sur', 'avec', 'sous', 'pour', 'par', 'vers', 'chez', 'de', 'à',
  'sans', 'devant', 'derrière', 'après', 'avant', //
};

const Set<String> _modaux = {
  'va', 'vont', 'vais', 'allons', 'allez', 'peut', 'peuvent', 'veut',
  'veulent', 'doit', 'doivent', 'pouvons', 'pouvez', 'voulons', 'voulez',
  'devons', 'devez', 'pourra', 'pourront', 'devra', 'devront', //
};

const Set<String> _auxiliaires = {
  'a', 'ont', 'as', 'avons', 'avez', 'ai', 'avait', 'avaient', 'est', 'sont',
  'était', 'étaient', 'sera', 'seront', 'serait', //
};

const Set<String> _pronomsOuDeterminants = {
  'il', 'ils', 'elle', 'elles', 'lui', 'moi', 'toi', 'nous', 'vous', 'eux',
  'on', 'un', 'une', 'le', 'la', 'les', 'des', 'du', 'ses', 'mes', 'tes', //
  'ces', 'ce', 'ton', 'ta', 'mon', 'ma', 'sa', 'son', 'leur', 'leurs', //
};

/// Mots finissant par « s » qui ne se mettent pas au singulier.
const Set<String> _sansSingulier = {
  'gens', 'corps', 'temps', 'fils', 'cours', 'plus', 'dans', 'sans', 'vers',
  'très', 'tous', 'mais', 'alors', 'jamais', 'toujours', 'après', 'depuis',
  'puis', 'pas', 'bras', 'repas', 'pays', 'bois', 'mois', 'vous', 'nous',
  'sous', 'chez', 'lors', 'ailleurs', 'parfois', 'autrefois', 'toutefois',
  'ainsi', 'jadis', 'assez', 'moins', 'lieux', 'les', 'des', 'ces', 'mes',
  'tes', 'ses', 'nos', 'vos', 'leurs', 'lundis', 'mardis', 'longtemps',
  'dessus', 'dessous', 'dehors', 'dedans', 'volontiers', 'certes',
  'désormais', 'néanmoins', 'aux', //
};

/// Après eux, « de » introduit sûrement un pluriel (« des équipes de maçons »).
const Set<String> _collectifs = {
  'équipe', 'équipes', 'groupe', 'groupes', 'foule', 'foules', 'bande',
  'bandes', 'troupe', 'troupes', 'dizaine', 'dizaines', 'centaine',
  'centaines', 'millier', 'milliers', //
};

/// Noms dont le genre est sûr sans que la terminaison le dise.
const Set<String> _nomsFeminins = {
  'terre', 'ville', 'maison', 'école', 'forêt', 'rivière', 'montagne',
  'église', 'porte', 'fenêtre', 'table', 'chaise', 'voiture', 'fleur',
  'histoire', 'culture', 'musique', 'justice', 'médecine', 'caravane',
  'mosquée', 'façade', 'bibliothèque', 'rue', 'route', 'plage', 'image', //
};
const Set<String> _nomsMasculins = {
  'désert', 'lieu', 'château', 'jardin', 'village', 'bateau', 'chemin',
  'arbre', 'animal', 'bâtiment', 'passage', 'manuscrit', 'commerçant',
  'maçon', 'pays', 'garçon', 'roi', 'palais', //
};

/// Noms en « -té » masculins (les autres en « -té » sont féminins).
const Set<String> _teMasculins = {
  'été', 'côté', 'comité', 'député', 'traité', 'pâté', 'comté', 'raté',
  'invité', 'doigté', 'velouté', 'santé', //
};

/// Adjectifs au féminin et leur masculin : après un nom ou un déterminant
/// féminin, le masculin est sûrement faux.
const Map<String, String> _adjectifsFeminins = {
  'grande': 'grand', 'petite': 'petit', 'jolie': 'joli', 'longue': 'long',
  'mauvaise': 'mauvais', 'ancienne': 'ancien', 'nouvelle': 'nouveau',
  'belle': 'beau', 'vieille': 'vieux', 'blanche': 'blanc', 'verte': 'vert',
  'ronde': 'rond', 'haute': 'haut', 'lourde': 'lourd', 'première': 'premier',
  'dernière': 'dernier', 'forte': 'fort', 'chaude': 'chaud',
  'froide': 'froid', 'noire': 'noir', 'grise': 'gris', 'bleue': 'bleu',
  'précieuse': 'précieux', 'heureuse': 'heureux', //
};

const Set<String> _detsFeminins = {'une', 'la', 'cette', 'ma', 'ta', 'sa'};

/// « f », « m » ou null quand le genre du nom n'est pas sûr.
String? _genre(String nom) {
  if (_nomsFeminins.contains(nom)) return 'f';
  if (_nomsMasculins.contains(nom)) return 'm';
  if (nom.length < 4) return null;
  if (nom.endsWith('tion') || nom.endsWith('sion')) return 'f';
  if (nom.endsWith('té')) return _teMasculins.contains(nom) ? 'm' : 'f';
  if (nom.endsWith('ette') && nom != 'squelette') return 'f';
  if (nom.endsWith('ment') && nom != 'jument') return 'm';
  return null;
}

/// Verbes en « -ent » qui peuvent être au singulier (« il ressent »).
const Set<String> _entSingulier = {
  'ressent', 'consent', 'pressent', 'dément', 'souvent', 'moment', 'comment',
  'vraiment', 'évidemment', 'présent', 'absent', 'content', 'parent',
  'argent', 'serpent', 'vent', 'dent', 'cent', 'client', 'président',
  'accident', 'incident', 'document', 'instrument', 'élément', 'sentiment',
  'vêtement', 'logement', 'événement', 'gouvernement', //
};

/// Mots écrits sans accent qui existent aussi : jamais fabriqués.
const Set<String> _sansAccentValides = {
  'pate', 'pates', 'cote', 'cotes', 'foret', 'forets', 'tache', 'taches',
  'male', 'males', 'peche', 'peches', 'pecher', 'pecheur', 'mur', 'murs',
  'mure', 'sure', 'sures', 'ou', 'des', 'du', 'sur', 'ca', 'age', 'ages',
  'cure', 'hate', 'role', 'cruel', 'jeune', 'pole', 'poles', 'tot', 'mat',
  'ile', 'iles', 'gite', 'gites', 'dome', 'domes', 'cone', 'cones', //
};

/// Mots écrits avec une seule consonne qui existent aussi : jamais fabriqués.
const Set<String> _consonneSimpleValide = {
  'balade', 'balades', 'paser', 'metre', 'metres', 'poison', 'poisons',
  'ruse', 'case', 'cases', 'base', 'bases', 'vile', 'sale', 'sales', 'male',
  'pate', 'file', 'files', 'mare', 'mares', 'mile', 'miles', 'home', 'homes',
  'cole', 'bale', 'bone', 'done', 'sone', 'tone', 'rame', 'ramer', 'rames',
  'dame', 'dames', 'lame', 'lames', 'sole', 'pole', 'tale', 'tales', //
};

/// Ce qui suit une consonne double dans les mots que l'on ne fabrique jamais
/// (belle, bonne, patte, terre, pomme : la forme simple existe souvent).
const Set<String> _suitesRefusees = {
  '', 'e', 'es', 'er', 'ers', 'ent', 'on', 'ons', 'ez', 'ie', 'ies', 'ier',
  'a', 'as', 'at', 'ai', //
};

/// Mots finissant par une lettre muette dont la forme tronquée existe aussi.
const Set<String> _muetteValide = {'plant', 'plan', 'banc', 'tarot', 'dépôt'};

// ── Découpage des mots ──────────────────────────────────────────────────────

class _Jeton {
  final String prefixe;
  final String mot;
  final String suffixe;
  const _Jeton(this.prefixe, this.mot, this.suffixe);
}

final RegExp _elision = RegExp(
  r"^(?:qu|[ldjnsmtc])['’](?=\p{L})",
  caseSensitive: false,
  unicode: true,
);

/// L'élision (« l' ») reste avec le préfixe : la faute porte sur le mot.
_Jeton _decouper(String t) {
  var c = nettoyerMot(t);
  if (c.isEmpty) return _Jeton(t, '', '');
  final d = t.indexOf(c);
  final suffixe = t.substring(d + c.length);
  var prefixe = t.substring(0, d);
  final e = _elision.firstMatch(c);
  if (e != null) {
    prefixe += e.group(0)!;
    c = c.substring(e.end);
  }
  return _Jeton(prefixe, c, suffixe);
}

final RegExp _lettres = RegExp(r'^\p{L}+$', unicode: true);

bool _majuscule(String s) =>
    s.isNotEmpty && s[0] != s[0].toLowerCase() && s[0] == s[0].toUpperCase();

String _avecCasse(String modele, String s) =>
    _majuscule(modele) ? '${s[0].toUpperCase()}${s.substring(1)}' : s;

/// Le mot sans élision, en minuscules (« qu'il » donne « il »).
String _norme(String m) {
  final x = m.toLowerCase().replaceAll('’', "'");
  final i = x.lastIndexOf("'");
  return i < 0 ? x : x.substring(i + 1);
}

class _Cand {
  final int phrase;
  final int mot;
  final String type;
  final String lw; // le mot d'origine, en minuscules
  final String correct;
  final String fautif;
  final List<String> alts;

  /// Mots de la phrase consultés pour décider (dont le mot lui-même).
  final Set<int> lus;
  double score = 0;
  _Cand(
    this.phrase,
    this.mot,
    this.type,
    this.lw,
    this.correct,
    this.fautif,
    this.alts,
    this.lus,
  );
}

bool _finitParSOuX(String m) => m.endsWith('s') || m.endsWith('x');

/// Mot pluriel sûr : détermina pluriel puis nom qui finit par s ou x.
bool _nomPluriel(String prev1, String prev2) =>
    prev1.isNotEmpty &&
    _finitParSOuX(prev1) &&
    !_pluDets.contains(prev1) &&
    _pluDets.contains(prev2);

/// Les homophones sûrs pour [lw] : (faute, autres écritures fausses).
(String, List<String>)? _homophone(
  String lw,
  String prev1,
  String prev2,
  String next,
  bool nextMajuscule,
) {
  switch (lw) {
    case 'a':
      if (const {
        'il',
        'elle',
        'on',
        'qui',
        'y',
        'ça',
        'cela',
      }.contains(prev1)) {
        return ('à', ['as']);
      }
    case 'à':
      if (const {
            'va', 'vont', 'vais', 'allons', 'allez', 'parle', 'parlent',
            'pense', 'pensent', 'ressemble', 'ressemblent', 'répond',
            'répondent', 'jouent', //
          }.contains(prev1) ||
          (prev1 == 'peu' && next == 'peu')) {
        return ('a', ['as']);
      }
    case 'et':
      if (_nomPluriel(prev1, prev2)) return ('est', const []);
    case 'est':
      if (const {'il', 'elle', 'on'}.contains(prev1) &&
          next.isNotEmpty &&
          !nextMajuscule &&
          !_pronomsOuDeterminants.contains(next)) {
        return ('et', ['es']);
      }
    case 'son':
      if (_prepositions.contains(prev1)) return ('sont', const []);
    case 'sont':
      if (const {'ils', 'elles'}.contains(prev1) || _nomPluriel(prev1, prev2)) {
        return ('son', const []);
      }
    case 'on':
      if (next.isNotEmpty &&
          (next.endsWith('e') || next.endsWith('a')) &&
          !const {'envie', 'peur', 'honte', 'place', 'lieu'}.contains(next)) {
        return ('ont', const []);
      }
    case 'ont':
      if (const {'ils', 'elles'}.contains(prev1) || _nomPluriel(prev1, prev2)) {
        return ('on', const []);
      }
    case 'ou':
      if ((prev1 == 'oui' && next == 'non') ||
          (prev1 == 'plus' && next == 'moins') ||
          (prev1 == 'tôt' && next == 'tard') ||
          (prev1 == 'avec' && next == 'sans')) {
        return ('où', const []);
      }
    case 'où':
      if (prev1.isEmpty &&
          const {
            'est', 'sont', 'vas', 'va', 'allez', 'vont', 'habites', 'habitez',
            'étais', 'étiez', 'es', //
          }.contains(next)) {
        return ('ou', const []);
      }
    case 'se':
      if (const {'il', 'elle', 'on', 'ils', 'elles'}.contains(prev1)) {
        return ('ce', ['ses']);
      }
    case 'ce':
      if (const {
        'dans',
        'sur',
        'avec',
        'sous',
        'vers',
        'chez',
        'devant',
        'derrière',
      }.contains(prev1)) {
        final pluriel = next.endsWith('s') || next.endsWith('x');
        return ('se', pluriel ? const [] : ['ces']);
      }
    case 'ces':
      if (next.length > 4 &&
          next.endsWith('s') &&
          !'aiouy'.contains(next[next.length - 2]) &&
          !_sansSingulier.contains(next)) {
        return ('ce', const []);
      }
  }
  return null;
}

/// Toutes les fautes sûres possibles dans une phrase.
List<_Cand> _candidatsPhrase(int p, List<_Jeton> js) {
  final res = <_Cand>[];
  var debut = true; // le mot courant ouvre une phrase
  for (var i = 0; i < js.length; i++) {
    final j = js[i];
    final w = j.mot;
    final ouvre = debut;
    if (w.isNotEmpty) debut = false;
    if (RegExp(r'[.!?…]').hasMatch(j.suffixe)) debut = true;
    if (w.isEmpty || !_lettres.hasMatch(w)) continue;
    final cap = _majuscule(w);
    if (w.length > 1 && w == w.toUpperCase()) continue; // sigle
    if (cap && !ouvre) continue; // nom propre
    final lw = w.toLowerCase();
    final lus = <int>{i};

    String prev(int k) {
      for (var d = 1; d <= k; d++) {
        final t = i - d;
        if (t < 0) return '';
        lus.add(t);
        if (js[t].suffixe.isNotEmpty || js[t].mot.isEmpty) return '';
      }
      return _norme(js[i - k].mot);
    }

    String next() {
      if (i + 1 >= js.length) return '';
      lus.add(i + 1);
      if (j.suffixe.isNotEmpty) return '';
      return js[i + 1].mot.toLowerCase();
    }

    void ajouter(String type, String fautif, List<String> alts) {
      if (fautif.isEmpty || fautif == lw) return;
      res.add(
        _Cand(
          p,
          i,
          type,
          lw,
          w,
          _avecCasse(w, fautif),
          [for (final a in alts) _avecCasse(w, a)],
          {...lus},
        ),
      );
    }

    final prev1 = prev(1);
    final prev2 = prev(2);
    final suivant = next();
    final suivantMaj = i + 1 < js.length && _majuscule(js[i + 1].mot);
    final elision = j.prefixe.toLowerCase();
    final apresElision = elision.endsWith("l'") || elision.endsWith('l’');

    // Homophones : liste fermée, permis aussi en début de phrase.
    final h = _homophone(lw, prev1, prev2, suivant, suivantMaj);
    if (h != null) ajouter(tHomophone, h.$1, h.$2);
    if (cap) continue;

    // Pluriel en s oublié (après un déterminant pluriel).
    if (_pluDets.contains(prev1) &&
        lw.length >= 4 &&
        lw.endsWith('s') &&
        !lw.endsWith('ss') &&
        !'aiouy'.contains(lw[lw.length - 2]) &&
        !_sansSingulier.contains(lw)) {
      ajouter(tPluriel, lw.substring(0, lw.length - 1), const []);
    }

    // Pluriel en s oublié sur l'adjectif qui suit un nom pluriel
    // (« des manuscrits anciens »).
    if (_pluDets.contains(prev2) &&
        _nomPluriel(prev1, prev2) &&
        !_sansSingulier.contains(prev1) &&
        lw.length >= 4 &&
        lw.endsWith('s') &&
        !lw.endsWith('ss') &&
        !lw.endsWith('ons') &&
        !'aiouy'.contains(lw[lw.length - 2]) &&
        !_sansSingulier.contains(lw)) {
      ajouter(tPluriel, lw.substring(0, lw.length - 1), const []);
    }

    // « des équipes de maçons » : le s après « de ».
    if ((prev1 == 'de' || elision.startsWith('d')) &&
        lw.length >= 4 &&
        lw.endsWith('s') &&
        !lw.endsWith('ss') &&
        !_sansSingulier.contains(lw) &&
        _collectifs.contains(elision.startsWith('d') ? prev1 : prev2)) {
      ajouter(tPluriel, lw.substring(0, lw.length - 1), const []);
    }

    // Le x final (« précieux », « des bateaux ») écrit s.
    if (lw.endsWith('x') &&
        ((lw.length >= 5 && lw.endsWith('eux')) ||
            (lw.length >= 4 &&
                _pluDets.contains(prev1) &&
                (lw.endsWith('eux') ||
                    lw.endsWith('aux') ||
                    lw.endsWith('oux'))))) {
      final radical = lw.substring(0, lw.length - 1);
      ajouter(tFinalX, '${radical}s', [radical]);
    }

    // Genre du déterminant : « un incroyable cité ».
    if (lw == 'une' || lw == 'un') {
      var k = i;
      while (k + 1 < js.length && js[k].suffixe.isEmpty) {
        k++;
        lus.add(k);
        if (!adjectifsAvantLeNom.contains(js[k].mot.toLowerCase())) break;
      }
      if (k > i && _genre(js[k].mot.toLowerCase()) == (lw == 'une' ? 'f' : 'm')) {
        ajouter(tGenre, lw == 'une' ? 'un' : 'une', const []);
      }
    }

    // Genre de l'adjectif : « une petit fille », « la ville ancien ».
    final masculin = _adjectifsFeminins[lw];
    if (masculin != null &&
        !const {'mère', 'tante', 'rue', 'chose', 'soif', 'faim'}.contains(
          suivant,
        ) &&
        // Avant le nom, il faut un nom féminin sûr derrière (« La petite
        // joue » peut aussi se corriger en « Le petit ») ; « porte » et les
        // mots en -ette peuvent être des verbes.
        ((_detsFeminins.contains(prev1) &&
                _genre(suivant) == 'f' &&
                suivant != 'porte' &&
                !suivant.endsWith('ette')) ||
            (_detsFeminins.contains(prev2) && _genre(prev1) == 'f'))) {
      ajouter(tGenre, masculin, const []);
    }

    // Le e final des noms en -omie, -ogie, -phie, -erie.
    if (lw.length >= 6 &&
        RegExp(r'(?:omie|ogie|phie|erie)$').hasMatch(lw) &&
        (apresElision || const {'la', 'une'}.contains(prev1))) {
      ajouter(tMuette, lw.substring(0, lw.length - 1), const []);
    }

    // Verbe : -ent oublié (sujet pluriel sûr).
    if (lw.length >= 5 &&
        lw.endsWith('ent') &&
        !_entSingulier.contains(lw) &&
        (const {'ils', 'elles'}.contains(prev1) ||
            (!lw.endsWith('ment') && _nomPluriel(prev1, prev2)))) {
      final radical = lw.substring(0, lw.length - 2);
      ajouter(tVerbe, radical, ['${radical}s']);
    }

    // Infinitif en -er après un verbe qui le demande, participe en -é après
    // un auxiliaire.
    if (lw.length >= 5 &&
        lw.endsWith('er') &&
        _modaux.contains(prev1) &&
        !const {'hiver', 'super', 'enfer', 'cancer', 'laser'}.contains(lw)) {
      final radical = lw.substring(0, lw.length - 2);
      ajouter(tInfinitif, '$radical\u00e9', ['${radical}ez']);
    }
    if (lw.length >= 5 && lw.endsWith('é') && _auxiliaires.contains(prev1)) {
      final radical = lw.substring(0, lw.length - 1);
      ajouter(tInfinitif, '${radical}er', ['${radical}ez']);
    }

    // Lettre muette finale oubliée.
    if (lw.length >= 5 &&
        RegExp(r'(?:nt|nd|rd|rt|ut|it|at|ot)$').hasMatch(lw) &&
        !lw.endsWith('ent') &&
        !_muetteValide.contains(lw) &&
        !_muetteValide.contains(lw.substring(0, lw.length - 1))) {
      final sans = lw.substring(0, lw.length - 1);
      final dernier = lw[lw.length - 1];
      final alt = RegExp(r'(?:nt|nd|rt|rd)$').hasMatch(lw)
          ? sans + (dernier == 't' ? 'd' : 't')
          : null;
      ajouter(tMuette, sans, [?alt]);
    }

    // Consonne double simplifiée (jamais en fin de mot : belle, bonne...).
    if (lw.length >= 5) {
      for (var k = 1; k + 2 <= lw.length; k++) {
        if (lw[k] == lw[k + 1] &&
            ('lnmstrpf'.contains(lw[k]) ||
                (lw[k] == 'c' &&
                    k + 2 < lw.length &&
                    !'eiéè'.contains(lw[k + 2])))) {
          final suite = lw.substring(k + 2);
          final simple = lw.substring(0, k) + lw.substring(k + 1);
          if (!_suitesRefusees.contains(suite) &&
              !_consonneSimpleValide.contains(simple) &&
              !_consonneSimpleValide.contains(simple.replaceAll('é', 'e'))) {
            ajouter(tDouble, simple, const []);
          }
          break;
        }
      }
    }

    // Accent oublié (jamais sur la dernière lettre, jamais « ...és »).
    if (lw.length >= 4) {
      const sans = {
        'é': 'e', 'è': 'e', 'ê': 'e', 'â': 'a', 'î': 'i', 'ô': 'o',
        'û': 'u', 'ç': 'c', //
      };
      for (var k = 0; k < lw.length - 1; k++) {
        final s = sans[lw[k]];
        if (s == null) continue;
        final fin = lw.substring(k + 1);
        final faux = lw.substring(0, k) + s + fin;
        if (!(lw[k] == 'é' && fin == 's') &&
            !_sansAccentValides.contains(faux)) {
          final autre = switch (lw[k]) {
            'é' => 'è',
            'è' => 'é',
            _ => null,
          };
          ajouter(tAccent, faux, [
            if (autre != null) lw.substring(0, k) + autre + fin,
          ]);
        }
        break;
      }
    }
  }
  return res;
}

// ── Fabrication ─────────────────────────────────────────────────────────────

/// Les mots utiles d'une liste de mots ou d'expressions (« les ruines » donne
/// « ruines »), en minuscules.
Set<String> motsCles(Iterable<String> entrees) {
  final res = <String>{};
  for (final e in entrees) {
    for (final m in e.toLowerCase().split(RegExp(r"[\s'’\-]+"))) {
      final n = nettoyerMot(m);
      if (n.length >= 3 &&
          !_pluDets.contains(n) &&
          !_pronomsOuDeterminants.contains(n)) {
        res.add(n);
      }
    }
  }
  return res;
}

/// Les types de fautes que la règle de la dictée travaille.
Set<String> typesDeLaRegle(String regle) {
  final r = regle.toLowerCase();
  final res = <String>{};
  if (r.contains('pluriel')) res.addAll({tPluriel, tFinalX});
  if (r.contains('féminin') || r.contains('genre')) res.add(tGenre);
  if (RegExp(r'verbe|conjug|accord|-ent|ils|elles').hasMatch(r)) {
    res.addAll({tVerbe, tInfinitif});
  }
  if (r.contains('accent') || sonsDeLaRegle(regle, 'fr') != null) {
    res.add(tAccent);
  }
  if (r.contains('double') || r.contains('consonne')) res.add(tDouble);
  if (r.contains('muet')) res.add(tMuette);
  if (r.contains('homophone') ||
      r.contains('a/à') ||
      r.contains('et/est') ||
      r.contains('on/ont') ||
      r.contains('son/sont')) {
    res.add(tHomophone);
  }
  return res;
}

/// Les mots de la dictée que sa règle travaille (règle sur c, ç et qu), en
/// minuscules, pour les mettre en priorité.
Set<String> motsDeLaRegle(DicteeModel d) {
  final res = <String>{};
  for (final m in d.mots) {
    if (categorieSelonRegle(d.regle, d.langue, m.mot) != null) {
      for (final x in noyauMot(m.mot).split(RegExp(r"[\s'’\-]+"))) {
        if (x.length >= 3) res.add(x);
      }
    }
  }
  return res;
}

/// Fabrique [n] fautes sûres (ou moins) dans [phrases].
///
/// Priorité : mots rouges ([rouges]), mots difficiles ratés ([difficiles]),
/// puis la règle ([motsRegle], [regle]), puis le reste. [seulementMot] ne garde
/// que les fautes sur ce mot (petite chasse d'un mot rouge).
TexteAvecFautes fabriquerFautes(
  List<String> phrases, {
  int? n,
  int seed = 0,
  Iterable<String> rouges = const [],
  Iterable<String> difficiles = const [],
  Iterable<String> motsRegle = const [],
  String regle = '',
  String? seulementMot,
}) {
  final rng = Random(seed);
  final jetons = [
    for (final p in phrases) [for (final m in motsDeLaPhrase(p)) _decouper(m)],
  ];
  final voulues = n ?? nbFautesPourTexte(phrases);
  final rouge = motsCles(rouges);
  final diff = motsCles(difficiles);
  final regleMots = motsCles(motsRegle);
  final regleTypes = typesDeLaRegle(regle);
  final seul = seulementMot?.toLowerCase();
  // Les places des mots et groupes rouges, et celles du mot demandé.
  Set<(int, int)> places(Iterable<String> entrees) => {
    for (final r in entrees)
      for (final o in occurrencesDans(phrases, r))
        for (final m in o.$2) (o.$1, m),
  };
  final placesRouges = places(rouges);
  final placesSeules = seul == null ? null : places([seul]);

  final cands = <_Cand>[
    for (var p = 0; p < jetons.length; p++)
      for (final c in _candidatsPhrase(p, jetons[p]))
        if (placesSeules == null || placesSeules.contains((p, c.mot))) c,
  ];
  for (final c in cands) {
    var s = rng.nextDouble() * 9;
    if (rouge.contains(c.lw) || placesRouges.contains((c.phrase, c.mot))) {
      s += 100;
    }
    if (_typiques.contains(c.type)) s += 15;
    if (diff.contains(c.lw)) s += 60;
    if (regleMots.contains(c.lw)) s += 30;
    if (regleTypes.contains(c.type)) s += 20;
    c.score = s;
  }

  bool conflit(_Cand a, _Cand b) {
    if (a.phrase != b.phrase) return false;
    return (a.mot - b.mot).abs() <= 1 ||
        a.lus.contains(b.mot) ||
        b.lus.contains(a.mot);
  }

  final choisies = <_Cand>[];
  while (choisies.length < voulues) {
    _Cand? meilleure;
    var meilleurScore = double.negativeInfinity;
    for (final c in cands) {
      if (choisies.any((x) => conflit(c, x) || x.lw == c.lw)) continue;
      final s =
          c.score -
          12 * choisies.where((x) => x.type == c.type).length -
          8 * choisies.where((x) => x.phrase == c.phrase).length;
      if (s > meilleurScore) {
        meilleurScore = s;
        meilleure = c;
      }
    }
    if (meilleure == null) break;
    choisies.add(meilleure);
  }
  choisies.sort(
    (a, b) => a.phrase != b.phrase
        ? a.phrase.compareTo(b.phrase)
        : a.mot.compareTo(b.mot),
  );

  final originaux = [for (final p in phrases) motsDeLaPhrase(p)];
  final affiches = [for (final l in originaux) List<String>.of(l)];
  final fautes = <Faute>[];
  for (final c in choisies) {
    final j = jetons[c.phrase][c.mot];
    affiches[c.phrase][c.mot] = '${j.prefixe}${c.fautif}${j.suffixe}';
    final vus = <String>{};
    final choix = <String>[
      for (final x in [c.correct, c.fautif, ...c.alts.take(1)])
        if (vus.add(x.toLowerCase())) x,
    ]..shuffle(rng);
    fautes.add(
      Faute(
        phrase: c.phrase,
        mot: c.mot,
        type: c.type,
        correct: c.correct,
        fautif: c.fautif,
        choix: choix,
      ),
    );
  }
  return TexteAvecFautes(
    phrases: List.of(phrases),
    originaux: originaux,
    affiches: affiches,
    fautes: fautes,
  );
}

/// Petite chasse sur UN mot rouge : une phrase du texte qui le contient, avec
/// une seule faute, sur ce mot. Null si aucune phrase ne permet une faute sûre
/// sur ce mot.
TexteAvecFautes? miniChasse(
  List<String> phrases,
  String motRouge, {
  int seed = 0,
}) {
  final cible = motRouge.toLowerCase();
  final contenant = [
    for (final p in phrases)
      if (occurrencesDans([p], cible).isNotEmpty) p,
  ];
  if (contenant.isEmpty) return null;
  final rng = Random(seed);
  final ordre = List.of(contenant)..shuffle(rng);
  for (final p in ordre) {
    final t = fabriquerFautes(
      [p],
      n: 1,
      seed: seed,
      rouges: [motRouge],
      seulementMot: cible,
    );
    if (t.fautes.isNotEmpty) return t;
  }
  return null;
}
