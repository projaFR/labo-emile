/// Découpage des phrases de la dictée sur cahier (Dart pur, règles fixes, sans
/// IA) :
///  - [groupesDeMots] : les groupes DICTÉS, coupés selon le sens (ponctuation,
///    puis sujet, verbe et compléments), d'environ 3 à 7 mots ;
///  - [groupesDeCorrection] : les petits groupes CORRIGÉS comme par la
///    maîtresse (« une incroyable cité », « de maçons », « précieux ») ;
///  - [texteDicte] : ce que dit la voix, ponctuation comprise ;
///  - [precisionsAuto] : « ils, au pluriel » quand rien ne permet de le savoir.
library;

import 'dictee_cahier_logic.dart' show motsDeLaPhrase, nettoyerMot;

// ── Listes fermées ──────────────────────────────────────────────────────────

const Set<String> _determinantsPluriels = {
  'les', 'des', 'ces', 'mes', 'tes', 'ses', 'nos', 'vos', 'leurs', 'aux',
  'quelques', 'plusieurs', 'deux', 'trois', 'quatre', 'cinq', 'six', 'sept',
  'huit', 'neuf', 'dix', 'tous', 'toutes', 'certains', 'certaines', //
};

const Set<String> _determinants = {
  ..._determinantsPluriels,
  'le', 'la', 'un', 'une', 'du', 'au', 'ce', 'cet', 'cette', 'mon', 'ton',
  'son', 'ma', 'ta', 'sa', 'notre', 'votre', 'leur', 'chaque', 'tout', 'toute',
  'quel', 'quelle', 'quels', 'quelles', 'aucun', 'aucune', //
};

const Set<String> _prepositionsFortes = {
  'à', 'au', 'aux', 'dans', 'sur', 'sous', 'pour', 'avec', 'sans', 'chez',
  'vers', 'depuis', 'pendant', 'devant', 'derrière', 'entre', 'après', 'avant',
  'contre', 'malgré', 'parmi', //
};

const Set<String> _liaisonsDePhrase = {
  'que', 'qui', 'où', 'dont', 'quand', 'car', 'mais', 'parce', 'comme',
  'lorsque', 'puis', 'donc', 'si', //
};

const Set<String> _pronomsSujets = {
  'je', 'tu', 'il', 'elle', 'on', 'nous', 'vous', 'ils', 'elles', //
};

const Set<String> _clitiques = {
  'ne', 'se', 'me', 'te', 'le', 'la', 'les', 'lui', 'y', 'en', 'nous', 'vous',
  'leur', //
};

/// Jamais de coupe APRÈS ces mots : le mot suivant leur appartient.
final Set<String> _motsLies = {
  ..._determinants,
  ..._prepositionsFortes,
  'de', 'en', 'par', 'ne', 'se', 'me', 'te', 'je', 'tu', 'il', 'ils', 'elle',
  'elles', 'on', 'et', 'ou', 'que', 'qui', 'dont', 'où', 'si', 'très', 'plus',
  'moins', 'aussi', 'trop', 'parce', //
};

/// Adjectifs qui se placent avant le nom.
const Set<String> adjectifsAvantLeNom = {
  'grand', 'grande', 'grands', 'grandes', 'petit', 'petite', 'petits',
  'petites', 'beau', 'bel', 'belle', 'beaux', 'belles', 'joli', 'jolie',
  'jolis', 'jolies', 'gros', 'grosse', 'grosses', 'long', 'longue', 'longs',
  'longues', 'vieux', 'vieil', 'vieille', 'vieilles', 'jeune', 'jeunes',
  'nouveau', 'nouvel', 'nouvelle', 'nouveaux', 'nouvelles', 'bon', 'bonne',
  'bons', 'bonnes', 'mauvais', 'mauvaise', 'premier', 'première', 'premiers',
  'premières', 'dernier', 'dernière', 'derniers', 'dernières', 'autre',
  'autres', 'même', 'mêmes', 'incroyable', 'incroyables', 'magnifique',
  'magnifiques', 'immense', 'immenses', 'énorme', 'énormes', 'superbe',
  'superbes', 'splendide', 'splendides', 'merveilleux', 'merveilleuse',
  'extraordinaire', 'extraordinaires', 'vrai', 'vraie', 'vrais', 'vraies',
  'seul', 'seule', 'ancien', 'ancienne', 'anciens', 'anciennes', 'célèbre',
  'célèbres', 'nombreux', 'nombreuses', 'meilleur', 'meilleure', 'gentil',
  'gentille', 'haut', 'haute', 'hauts', 'hautes', 'étrange', 'étranges', //
};

const Set<String> _verbesCourants = {
  'est', 'sont', 'était', 'étaient', 'sera', 'seront', 'a', 'ont', 'avait',
  'avaient', 'aura', 'auront', 'fait', 'font', 'va', 'vont', 'peut', 'peuvent',
  'veut', 'veulent', 'doit', 'doivent', 'voit', 'voient', 'vit', 'vivent',
  'vient', 'viennent', 'prend', 'prennent', 'met', 'mettent', 'dit', 'disent',
  'trouve', 'trouvent', 'reste', 'restent', 'devient', 'deviennent', //
};

/// Mots en « -ent » ou « -ait » qui ne sont pas des verbes au pluriel.
const Set<String> _faussementVerbes = {
  'souvent', 'moment', 'comment', 'vraiment', 'présent', 'absent', 'content',
  'parent', 'argent', 'serpent', 'vent', 'dent', 'cent', 'client', 'président',
  'accident', 'incident', 'document', 'instrument', 'élément', 'sentiment',
  'vêtement', 'logement', 'événement', 'gouvernement', 'ressent', 'consent',
  'torrent', 'continent', 'occident', 'orient', 'talent', 'urgent', 'prudent',
  'violent', 'récent', 'différent', 'excellent', 'transparent', 'lait',
  'fait', 'trait', 'portrait', 'parfait', 'souhait', 'forfait', 'attrait',
  'extrait', //
};

/// Radicaux de verbes du 1er groupe courants en CE2 : seules les formes en
/// « -e », « -ent » et « -èrent » servent. Liste fermée, sans les verbes qui se
/// confondent avec un adjectif (ferme, calme, vide, double, sombre…).
const String _radicaux =
    'abandonn abrit accompagn admir ador aid aim ajout allum amus apport '
    'approch arros arrêt arriv attaqu attrap avanc balanc bavard bloqu '
    'bouscul brill brod brûl cach caress cass chant chass cherch chuchot '
    'circul class coll command commenc compt consolid continu contempl coup '
    'coul creus cri croqu cueill cuisin dans déball décid décor découp '
    'déguis déjeun demand déménag dépass dépos dérang descend dessin dévor '
    'dirig discut disput distribu domin donn écart échang échapp éclair '
    'écout écras effac emball emmen empêch emport enferm enlev enregistr '
    'enseign entass entour entr envelopp escalad essuy étal étonn étudi '
    'examin explor expliqu fabriqu fil fix flott fouill frapp frott gagn '
    'gard gliss gout goût grimp grogn guett guid habill habit hésit imagin '
    'indiqu install invent invit jou jur lanc lav longe lutt mang manqu '
    'march mélang menac mérit mim mont montr murmur nag navigu not observ '
    'occup orn oubli parl particip pass patient pêch pédal pench pens perch '
    'pilot pique plac plaisant plant pleur pli plong port pos poss pouss '
    'prépar présent press prêt progress promen protèg protég quitt racont '
    'rall ramass ramp rang rapport rassembl rat réchauff récit récolt '
    'recouvr refus regard regrett remarqu rembours remercie remont rencontr '
    'rentr renvers répar repos représent respir ressembl retomb retourn '
    'retrouv réveill révis rêv ronfl ronronn roucoul roul sabl salu saut '
    'sauv savour secou sembl séjourn serr siffl sign signal soign sonn '
    'soufflo souffl soulèv soupir sursaut surveill survol taill tap tard '
    'téléphon termin tir tomb touch tourn tousse trac traîn trait travaill '
    'travers trembl tricot tromp trott trouv tutoy utilis vers veill '
    'visit voyag vol';

/// Formes à part (radical modifié, 2e et 3e groupes).
const String _autresFormes =
    'achète achètent amène amènent appelle appellent emmène emmènent enlève '
    'enlèvent espère espèrent jette jettent lève lèvent mène mènent pèse '
    'pèsent possède possèdent préfère préfèrent promène promènent répète '
    'répètent aboie aboient essaie essaient envoie envoient nettoie nettoient '
    'paie paient balaie balaient appuie appuient ouvre ouvrent couvre couvrent '
    'découvre découvrent offre offrent cueille cueillent accueille '
    'accueillent dort dorment courent part partent sort sortent sent sentent '
    'sert servent tient tiennent revient reviennent construit construisent '
    'détruit détruisent conduit conduisent écrit écrivent décrit décrivent '
    'lit lisent boit boivent reçoit reçoivent aperçoit aperçoivent sait savent '
    'connaît connaissent apparaît apparaissent disparaît disparaissent naît '
    'naissent meurt meurent suit suivent rit rient sourit sourient finit '
    'finissent choisit choisissent grandit grandissent nourrit nourrissent '
    'remplit remplissent bâtit bâtissent obéit obéissent réfléchit '
    'réfléchissent réussit réussissent surgit surgissent brandit brandissent '
    'attend attendent descend descendent entend entendent répond répondent '
    'vend vendent perd perdent rend rendent défend défendent pend pendent '
    'apprend apprennent comprend comprennent peint peignent rejoint rejoignent '
    'craint craignent plaît plaisent bout cuit cuisent';

final Set<String> _verbesDeDictee = {
  for (final r in _radicaux.split(' ')) ...['${r}e', '${r}ent', '${r}èrent'],
  ..._autresFormes.split(' '),
};

// ── Mots ────────────────────────────────────────────────────────────────────

final RegExp _elision = RegExp(
  r"^(qu|lorsqu|jusqu|[ldjnsmtc])'(.+)$",
  unicode: true,
);
final RegExp _finDeSegment = RegExp(r'[,;:.!?…]["»”)]*$');

String _norme(String morceau) =>
    nettoyerMot(morceau).toLowerCase().replaceAll('’', "'");

/// Le mot sans son élision (« l'astronomie » donne « astronomie »).
String _noyau(String norme) => _elision.firstMatch(norme)?.group(2) ?? norme;

String _prefixe(String norme) => _elision.firstMatch(norme)?.group(1) ?? '';

bool _coupeApres(String morceau) => _finDeSegment.hasMatch(morceau);

bool _determinant(String norme) =>
    norme == 'de' || _determinants.contains(_noyau(norme));

bool _ressembleAUnVerbe(String norme) {
  if (_verbesCourants.contains(norme)) return true;
  if (_faussementVerbes.contains(norme) || norme.length < 5) return false;
  if (norme.endsWith('ment')) return false;
  return norme.endsWith('ent') ||
      norme.endsWith('aient') ||
      norme.endsWith('ait');
}

// ── Groupes dictés ──────────────────────────────────────────────────────────

/// Les morceaux d'une phrase, la ponctuation isolée (« ? ») collée au mot
/// précédent.
List<String> _motsAvecPonctuation(String phrase) {
  final res = <String>[];
  for (final m in motsDeLaPhrase(phrase)) {
    if (nettoyerMot(m).isEmpty && res.isNotEmpty) {
      res.last = '${res.last} $m';
    } else {
      res.add(m);
    }
  }
  return res;
}

const int _interdit = 100000;

/// Vrai si [mot], placé après [avant], est un verbe conjugué. Après un
/// déterminant, une préposition ou un adjectif placé avant le nom, c'est un
/// nom (« la porte », « de danse », « une grande marche »).
bool _verbeApres(String avant, String mot) {
  if (_determinant(avant) ||
      _prepositionsFortes.contains(avant) ||
      const {'en', 'par', 'très', 'plus'}.contains(avant) ||
      adjectifsAvantLeNom.contains(_noyau(avant))) {
    return false;
  }
  return _verbesDeDictee.contains(_noyau(mot)) || _ressembleAUnVerbe(mot);
}

/// Négatif : cette coupe est préférée aux autres.
const int _entreSujetEtVerbe = -4;

/// Plus le coût est faible, plus la coupe entre [avant] et [apres] est logique.
int _coutDeCoupe(String? avantAvant, String avant, String apres) {
  final a = _noyau(avant);
  if (_motsLies.contains(a)) return _interdit;
  final b = _noyau(apres);
  final prefixe = _prefixe(apres);
  final verbeApres = _verbeApres(avant, apres);
  final verbeAvant = avantAvant != null && _verbeApres(avantAvant, avant);
  if (_liaisonsDePhrase.contains(apres) ||
      prefixe == 'qu' ||
      prefixe == 'lorsqu' ||
      _pronomsSujets.contains(apres)) {
    return 1;
  }
  // Le verbe reste avec son complément.
  if (verbeAvant) return 8;
  // De préférence entre le sujet et le verbe.
  if (verbeApres || apres == 'ne' || apres == 'se' || prefixe == 's') {
    return _entreSujetEtVerbe;
  }
  if (_prepositionsFortes.contains(apres)) return 2;
  final determinantAvant =
      avantAvant != null && _determinant(avantAvant) && !_determinant(avant);
  if (apres == 'et' || apres == 'ou') return 6;
  if (apres == 'de' || b == 'du' || b == 'des' || prefixe == 'd') return 6;
  if (_determinants.contains(b)) return 7;
  if (adjectifsAvantLeNom.contains(a) && determinantAvant) return 30;
  return 10;
}

int _coutDeTaille(int n) => switch (n) {
  1 => 40,
  2 => 15,
  3 => 2,
  4 || 5 => 0,
  6 => 4,
  7 => 22,
  _ => 30 + 20 * (n - 8),
};

/// La meilleure façon de couper un segment sans ponctuation intérieure.
List<String> _couper(List<String> mots) {
  final n = mots.length;
  final normes = [for (final m in mots) _norme(m)];
  final coupes = [
    for (var k = 1; k < n; k++)
      _coutDeCoupe(k > 1 ? normes[k - 2] : null, normes[k - 1], normes[k]),
  ];
  final cout = List<int>.filled(n + 1, _interdit * 10);
  final depuis = List<int>.filled(n + 1, 0);
  cout[0] = 0;
  for (var fin = 1; fin <= n; fin++) {
    for (var debut = 0; debut < fin; debut++) {
      final coupe = debut == 0 ? 0 : coupes[debut - 1];
      if (coupe >= _interdit) continue;
      // Une proposition (« qui évoquent… ») commence de préférence son groupe.
      var dedans = 0;
      for (var k = debut + 1; k < fin; k++) {
        if (const {'qui', 'que', 'dont'}.contains(normes[k])) dedans += 10;
      }
      final taille = fin - debut;
      // Un sujet de 2 mots (« Le pharaon ») ou un « reste fermée » final
      // peuvent être dits seuls, et le verbe garde son complément jusqu'à
      // 7 mots.
      final apresSujet = debut > 0 && coupe == _entreSujetEtVerbe;
      final court =
          taille == 2 &&
          (fin < n ? coupes[fin - 1] == _entreSujetEtVerbe : apresSujet);
      final predicat = (taille == 6 || taille == 7) && apresSujet;
      final total =
          cout[debut] +
          coupe +
          dedans +
          (court || predicat ? 3 : _coutDeTaille(taille));
      if (total < cout[fin]) {
        cout[fin] = total;
        depuis[fin] = debut;
      }
    }
  }
  final res = <String>[];
  for (var fin = n; fin > 0; fin = depuis[fin]) {
    res.insert(0, mots.sublist(depuis[fin], fin).join(' '));
  }
  return res;
}

/// La phrase découpée en groupes à dicter : d'abord à la ponctuation, puis
/// selon le sens. Un déterminant ou une préposition reste avec le mot qui suit.
List<String> groupesDeMots(String phrase) {
  final res = <String>[];
  var segment = <String>[];
  for (final m in _motsAvecPonctuation(phrase)) {
    segment.add(m);
    if (_coupeApres(m)) {
      res.addAll(_couper(segment));
      segment = [];
    }
  }
  if (segment.isNotEmpty) res.addAll(_couper(segment));
  return res;
}

// ── Ponctuation dite ────────────────────────────────────────────────────────

const Map<String, String> _nomsPonctuation = {
  ',': 'virgule',
  ';': 'point virgule',
  ':': 'deux points',
  '.': 'point',
  '!': 'point d\'exclamation',
  '?': 'point d\'interrogation',
  '…': 'points de suspension',
};

/// Ce que dit la voix pour un groupe : la ponctuation est nommée, comme en
/// classe. [precision] est ajoutée à la fin (« ils, au pluriel »).
String texteDicte(String groupe, {String precision = ''}) {
  final res = StringBuffer();
  for (final m in groupe.split(RegExp(r'\s+')).where((m) => m.isNotEmpty)) {
    final fin = RegExp(r'(\.\.\.|[,;:.!?…])["»”)]*$').firstMatch(m);
    final mot = fin == null ? m : m.substring(0, fin.start);
    if (mot.isNotEmpty) {
      if (res.isNotEmpty) res.write(' ');
      res.write(mot);
    }
    if (fin != null) {
      final signe = fin.group(1) == '...' ? '…' : fin.group(1)!;
      res.write(', ${_nomsPonctuation[signe]}');
      if (!',;:'.contains(signe)) res.write('.');
    }
  }
  if (precision.trim().isNotEmpty) {
    var t = res.toString();
    if (!t.endsWith('.')) t = '$t.';
    return '$t ${precision.trim()}.';
  }
  return res.toString();
}

// ── Groupes de correction ───────────────────────────────────────────────────

/// Les groupes touchés à la correction, en rangs de [motsDeLaPhrase] : un
/// déterminant avec son nom (et l'adjectif placé avant), un pronom sujet avec
/// son verbe ; les autres mots restent seuls. La ponctuation sépare toujours.
List<List<int>> groupesDeCorrection(String phrase) {
  final mots = motsDeLaPhrase(phrase);
  final normes = [for (final m in mots) _norme(m)];
  final res = <List<int>>[];
  var i = 0;
  while (i < mots.length) {
    final groupe = [i];
    bool suite() {
      final j = groupe.last;
      return !_coupeApres(mots[j]) &&
          j + 1 < mots.length &&
          normes[j + 1].isNotEmpty;
    }

    void prendre() => groupe.add(groupe.last + 1);

    final n = normes[i];
    if (_determinant(n)) {
      while (suite() && _determinant(normes[groupe.last])) {
        final suivant = normes[groupe.last + 1];
        if (const {'tout', 'tous', 'toutes'}.contains(normes[groupe.last]) &&
            _ressembleAUnVerbe(suivant)) {
          break;
        }
        prendre();
      }
      _etendreAdjectifs(normes, groupe, suite, prendre);
    } else if (_prefixe(n) == 'l' || _prefixe(n) == 'd') {
      _etendreAdjectifs(normes, groupe, suite, prendre);
    } else if (_pronomsSujets.contains(n) &&
        !(i > 0 && _prepositionsFortes.contains(normes[i - 1]))) {
      while (suite() && _clitiques.contains(normes[groupe.last + 1])) {
        prendre();
      }
      if (suite()) prendre();
    }
    res.add(groupe);
    i = groupe.last + 1;
  }
  return res;
}

/// Après un adjectif placé avant le nom, le groupe va jusqu'au nom.
void _etendreAdjectifs(
  List<String> normes,
  List<int> groupe,
  bool Function() suite,
  void Function() prendre,
) {
  while (suite() && adjectifsAvantLeNom.contains(_noyau(normes[groupe.last]))) {
    final suivant = normes[groupe.last + 1];
    if (_verbesCourants.contains(suivant) || _motsLies.contains(suivant)) break;
    prendre();
  }
}

/// Les endroits du texte où se trouve [entree] (un mot ou un groupe rouge),
/// sans tenir compte des majuscules : (phrase, rangs des morceaux).
List<(int, List<int>)> occurrencesDans(
  List<String> phrases,
  String entree, {
  List<String> Function(String phrase) decouper = motsDeLaPhrase,
}) {
  final cible = entree.toLowerCase().replaceAll('’', "'");
  if (cible.isEmpty) return const [];
  final res = <(int, List<int>)>[];
  for (var p = 0; p < phrases.length; p++) {
    final normes = [for (final m in decouper(phrases[p])) _norme(m)];
    for (var i = 0; i < normes.length; i++) {
      if (normes[i].isEmpty) continue;
      var texte = normes[i];
      var j = i;
      while (texte.length < cible.length &&
          j + 1 < normes.length &&
          normes[j + 1].isNotEmpty) {
        texte = '$texte ${normes[++j]}';
      }
      if (texte == cible) {
        res.add((p, [for (var k = i; k <= j; k++) k]));
      }
    }
  }
  return res;
}

// ── Précisions dites par la voix ────────────────────────────────────────────

/// Terminaisons en « -ent » qui s'entendent au pluriel (« ils prennent ») ou
/// dont on n'est pas sûr : jamais de précision automatique.
const List<String> _plurielsEntendus = [
  'issent', 'aissent', 'ennent', 'ettent', 'attent', 'ortent', 'artent',
  'ervent', 'orment', 'sentent', 'mentent', 'isent', 'ousent', 'endent',
  'ondent', 'erdent', 'ordent', 'oivent', 'ivent', 'uivent', 'euvent',
  'eulent', 'valent', 'solvent', 'aignent', 'eignent', 'oignent', 'savent',
  'bouillent', 'vainquent', 'moulent', //
];

bool _commenceParVoyelle(String s) =>
    s.isNotEmpty && 'aàâeéèêëiîïoôuùûyh'.contains(s[0]);

/// Vrai si, après « ils » (les morceaux [suite]), rien ne s'entend du pluriel.
bool _verbeMuet(List<String> suite) {
  var k = 0;
  while (k < suite.length && _clitiques.contains(suite[k])) {
    k++;
  }
  if (k >= suite.length || suite.first.isEmpty) return false;
  // Liaison : « ils_arrivent », « ils_en mangent ».
  if (_commenceParVoyelle(suite.first)) return false;
  final verbe = _noyau(suite[k]);
  if (verbe.length < 4 || _faussementVerbes.contains(verbe)) return false;
  if (verbe.endsWith('aient')) return true;
  return verbe.endsWith('ent') && !_plurielsEntendus.any(verbe.endsWith);
}

/// Vrai si un autre verbe du même sujet (« … et finissent », « …, puis
/// partent ») fait entendre le pluriel. [mots] suivent le pronom.
bool _autreVerbeEntendu(List<String> mots) {
  var relie = false;
  for (final m in mots) {
    final n = _norme(m);
    if (const {'et', 'puis', 'mais', 'ou'}.contains(n)) {
      relie = true;
    } else if (relie &&
        !_clitiques.contains(n) &&
        !_pronomsSujets.contains(n)) {
      if (!_faussementVerbes.contains(n) &&
          _plurielsEntendus.any(_noyau(n).endsWith)) {
        return true;
      }
      relie = false;
    }
    if (m.endsWith(',')) relie = true;
  }
  return false;
}

/// Vrai si [mots] laissent entendre un pluriel ou des personnes qui peuvent
/// être « ils » (déterminant pluriel, nom propre, « et »).
bool _indiceDePluriel(List<String> mots) {
  for (var i = 0; i < mots.length; i++) {
    final n = _noyau(_norme(mots[i]));
    if (_determinantsPluriels.contains(n) || n == 'et' || n == 'eux') {
      return true;
    }
    final nu = nettoyerMot(mots[i]);
    if (i > 0 && nu.isNotEmpty && nu[0] != nu[0].toLowerCase()) return true;
  }
  return false;
}

/// La précision sûre d'une phrase (« ils, au pluriel »), ou vide. Elle n'est
/// dite que si rien dans la phrase, ni dans la précédente, ne permet de savoir
/// que le pronom est au pluriel.
String precisionAuto(String phrase, {String precedente = ''}) {
  final mots = motsDeLaPhrase(phrase);
  final normes = [for (final m in mots) _norme(m)];
  // Un pluriel qui s'entend ailleurs dans la phrase suffit.
  if (normes.any(
    (n) => const {
      'tous',
      'toutes',
      'eux',
      'sont',
      'ont',
      'font',
      'vont',
    }.contains(n),
  )) {
    return '';
  }
  final res = <String>{};
  for (var i = 0; i < normes.length; i++) {
    final pronom = _noyau(normes[i]);
    if (pronom != 'ils' && pronom != 'elles') continue;
    if (i > 0 && _prepositionsFortes.contains(normes[i - 1])) continue;
    if (_indiceDePluriel(mots.sublist(0, i)) ||
        _indiceDePluriel(motsDeLaPhrase(precedente))) {
      continue;
    }
    if (_verbeMuet(normes.sublist(i + 1)) &&
        !_autreVerbeEntendu(mots.sublist(i + 1))) {
      res.add('$pronom, au pluriel');
    }
  }
  return res.join(', ');
}

/// La précision à dire pour chaque phrase : celle du parent ([manuelles],
/// par phrase ; « - » pour ne rien dire) remplace l'automatique.
List<String> precisionsDesPhrases(
  List<String> phrases,
  Map<String, String> manuelles,
) => [
  for (var p = 0; p < phrases.length; p++)
    switch (manuelles[phrases[p].trim()]?.trim()) {
      null ||
      '' => precisionAuto(phrases[p], precedente: p > 0 ? phrases[p - 1] : ''),
      '-' => '',
      final manuelle => manuelle,
    },
];

/// Le rang du groupe après lequel dire [precision] : le premier qui contient
/// son premier mot (« ils »), sinon le dernier.
int groupeDeLaPrecision(List<String> groupes, String precision) {
  final mots = motsDeLaPhrase(precision);
  if (mots.isNotEmpty) {
    final cible = _norme(mots.first);
    for (var g = 0; g < groupes.length; g++) {
      if (motsDeLaPhrase(groupes[g]).any((m) => _noyau(_norme(m)) == cible)) {
        return g;
      }
    }
  }
  return groupes.length - 1;
}
