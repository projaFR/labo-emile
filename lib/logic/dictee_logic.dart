/// Parcours de la dictée de la semaine (Dart pur, sans Flutter ni stockage).
///
/// IDENTITÉ D'UN MOT POUR LA MÉMOIRE : langue + mot (ou forme conjuguée),
/// jamais le titre de la dictée. Renommer, réimporter ou corriger une dictée
/// garde donc la mémoire des mots inchangés, et un mot qui revient une autre
/// semaine reprend là où Émile en était. Un mot dont l'orthographe est corrigée
/// par le parent est un nouveau mot.
library;

import '../models/lesson_model.dart';
import 'accueil_logic.dart';
import 'correction_logic.dart';
import 'memoire.dart';

/// Tailles de séance (environ 10 à 15 minutes au plus).
const int kTailleSeanceMots = 12;
const int kTailleSeanceFormes = 9;

/// Mots des semaines passées glissés au plus dans une dictée de mots.
const int kMaxAnciensMots = 3;

/// Phrases de la dictée bilan blanche.
const int kMaxPhrasesBilan = 5;

// ── Clés de mémoire ─────────────────────────────────────────────────────────

String _normeCle(String s) => normaliserSaisie(s).texte;

String cleMot(String langue, String mot) =>
    empreinte('dictee\u0001$langue\u0001mot\u0001${_normeCle(mot)}');

String cleForme(String langue, String forme) =>
    empreinte('dictee\u0001$langue\u0001forme\u0001${_normeCle(forme)}');

/// Une forme conjuguée d'un verbe de la feuille.
class FormeVerbe {
  final MotDictee verbe;

  /// 0 à 5 : je, tu, il, nous, vous, ils.
  final int personne;
  final String forme;

  /// Courte phrase contenant la forme (peut être vide).
  final String phrase;

  const FormeVerbe(this.verbe, this.personne, this.forme, this.phrase);
}

/// Toutes les formes remplies des verbes de la dictée.
List<FormeVerbe> formesDe(DicteeModel d) => [
  for (final v in d.mots)
    if (v.estVerbe)
      for (var i = 0; i < v.formes.length; i++)
        if (v.formes[i].trim().isNotEmpty)
          FormeVerbe(
            v,
            i,
            v.formes[i].trim(),
            i < v.phrasesFormes.length ? v.phrasesFormes[i].trim() : '',
          ),
];

/// Clés de mémoire d'une dictée (mots puis formes, sans doublon).
List<String> clesDictee(DicteeModel d) => {
  for (final m in d.mots) cleMot(d.langue, m.mot),
  for (final f in formesDe(d)) cleForme(d.langue, f.forme),
}.toList();

/// Clés de mémoire d'une leçon, ordinaire ou dictée.
List<String> clesDeLecon(LessonModel l) {
  final d = l.dictee;
  if (d != null) return clesDictee(d);
  return [for (final q in questionsDeLecon(l)) q.cle];
}

// ── Choix des mots ──────────────────────────────────────────────────────────

/// Le moins sûr d'abord : boîte la plus basse (jamais vu = 0), puis le plus
/// souvent raté, le moins travaillé, le plus anciennement dû.
int _comparerFaiblesse(Memoire m, String a, String b) {
  final ea = m.etat(a);
  final eb = m.etat(b);
  var c = (ea?.boite ?? 0).compareTo(eb?.boite ?? 0);
  if (c != 0) return c;
  c = (eb?.ratees ?? 0).compareTo(ea?.ratees ?? 0);
  if (c != 0) return c;
  c = (ea?.reps ?? 0).compareTo(eb?.reps ?? 0);
  if (c != 0) return c;
  return (ea?.retour ?? '').compareTo(eb?.retour ?? '');
}

/// Éléments uniques (par clé), les plus faibles d'abord ; à égalité, l'ordre de
/// la feuille est gardé.
List<T> _faiblesDabord<T>(
  Iterable<T> elements,
  String Function(T) cle,
  Memoire m,
) {
  final vues = <String>{};
  final liste = <(int, T)>[
    for (final (i, e) in elements.indexed)
      if (vues.add(cle(e))) (i, e),
  ];
  liste.sort((a, b) {
    final c = _comparerFaiblesse(m, cle(a.$2), cle(b.$2));
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final x in liste) x.$2];
}

/// Mots pas encore découverts ([vus] contient les clés déjà découvertes).
List<MotDictee> motsNonDecouverts(DicteeModel d, Set<String> vus) {
  final cles = <String>{};
  return [
    for (final m in d.mots)
      if (!vus.contains(cleMot(d.langue, m.mot)) &&
          cles.add(cleMot(d.langue, m.mot)))
        m,
  ];
}

/// Découverte : la suite de la feuille ; tout vu, les mots les moins sûrs.
List<MotDictee> choisirDecouverte(
  DicteeModel d,
  Set<String> vus,
  Memoire memoire, {
  int taille = kTailleSeanceMots,
}) {
  final reste = motsNonDecouverts(d, vus);
  if (reste.isNotEmpty) return reste.take(taille).toList();
  return _faiblesDabord(
    d.mots,
    (m) => cleMot(d.langue, m.mot),
    memoire,
  ).take(taille).toList();
}

/// Mot à dicter avec sa dictée d'origine (pour la phrase et la mémoire).
class MotChoisi {
  final MotDictee mot;
  final String langue;

  /// Vrai pour un mot d'une semaine passée.
  final bool ancien;
  const MotChoisi(this.mot, this.langue, {this.ancien = false});

  String get cle => cleMot(langue, mot.mot);
}

/// Mots de la feuille déjà appris : découverts, ou déjà suivis en mémoire.
List<MotDictee> motsAppris(DicteeModel d, Set<String> vus, Memoire memoire) => [
  for (final m in d.mots)
    if (vus.contains(cleMot(d.langue, m.mot)) ||
        memoire.etat(cleMot(d.langue, m.mot)) != null)
      m,
];

/// Dictée de mots : les mots appris de la semaine, les moins sûrs d'abord, puis
/// quelques mots dus des semaines passées (même langue). Jamais un mot jamais vu.
List<MotChoisi> choisirMots(
  DicteeModel courante,
  Iterable<DicteeModel> autres,
  Memoire memoire, {
  required Set<String> vus,
  int taille = kTailleSeanceMots,
}) {
  final actuelles = {
    for (final m in courante.mots) cleMot(courante.langue, m.mot),
  };
  final candidats = <MotChoisi>[
    for (final d in autres)
      if (d.langue == courante.langue)
        for (final m in d.mots)
          if (!actuelles.contains(cleMot(d.langue, m.mot)) &&
              memoire.estDue(cleMot(d.langue, m.mot)))
            MotChoisi(m, d.langue, ancien: true),
  ];
  candidats.sort(
    (a, b) =>
        memoire.etat(a.cle)!.retour.compareTo(memoire.etat(b.cle)!.retour),
  );
  final vues = <String>{};
  final anciens = [
    for (final c in candidats)
      if (vues.add(c.cle)) c,
  ].take(kMaxAnciensMots).toList();
  final semaine = _faiblesDabord(
    motsAppris(courante, vus, memoire),
    (m) => cleMot(courante.langue, m.mot),
    memoire,
  ).take(taille - anciens.length);
  return [for (final m in semaine) MotChoisi(m, courante.langue), ...anciens];
}

/// Verbes : les formes les moins sûres d'abord (toutes finissent par passer).
List<FormeVerbe> choisirFormes(
  DicteeModel d,
  Memoire memoire, {
  int taille = kTailleSeanceFormes,
}) => _faiblesDabord(
  formesDe(d),
  (f) => cleForme(d.langue, f.forme),
  memoire,
).take(taille).toList();

List<String> phrasesBilan(DicteeModel d) => [
  for (final p in d.phrases)
    if (p.trim().isNotEmpty) p.trim(),
].take(kMaxPhrasesBilan).toList();

// ── Calendrier de la semaine ────────────────────────────────────────────────

enum ActiviteDictee {
  decouvrir('Découvrir les mots', '👀', 0),
  mots('Dictée de mots', '👂', 1),
  verbes('Les verbes', '🏃', null),
  bilan('Dictée bilan blanche', '📝', 2);

  final String nom;
  final String icone;

  /// Étoile gagnée par cette activité (null : aucune).
  final int? etoile;
  const ActiviteDictee(this.nom, this.icone, this.etoile);

  /// Impossible sans entendre.
  bool get demandeVoix => this == mots || this == bilan;
}

/// Activités possibles pour cette dictée.
List<ActiviteDictee> activitesDisponibles(DicteeModel d) => [
  ActiviteDictee.decouvrir,
  ActiviteDictee.mots,
  if (formesDe(d).isNotEmpty) ActiviteDictee.verbes,
  if (phrasesBilan(d).isNotEmpty) ActiviteDictee.bilan,
];

/// Activité proposée aujourd'hui. Les autres restent toujours accessibles : un
/// jour manqué ne bloque rien.
ActiviteDictee proposerActivite(
  DateTime date,
  DicteeModel d,
  Set<String> vus,
  Memoire memoire,
) {
  // Tant qu'il reste des mots à découvrir, on commence par là, quel que soit
  // le jour (les autres activités restent accessibles).
  if (motsNonDecouverts(d, vus).isNotEmpty) return ActiviteDictee.decouvrir;
  final formesNeuves = formesDe(
    d,
  ).any((f) => memoire.etat(cleForme(d.langue, f.forme)) == null);
  switch (date.weekday) {
    case DateTime.wednesday:
      return formesDe(d).isNotEmpty
          ? ActiviteDictee.verbes
          : ActiviteDictee.mots;
    case DateTime.saturday:
      return formesNeuves ? ActiviteDictee.verbes : ActiviteDictee.mots;
    case DateTime.sunday:
      return phrasesBilan(d).isNotEmpty
          ? ActiviteDictee.bilan
          : ActiviteDictee.mots;
    default:
      // Lundi, mardi, jeudi, vendredi.
      return ActiviteDictee.mots;
  }
}

/// Activité réellement lancée : une dictée de mots demandée avant d'avoir
/// appris un seul mot de la feuille commence par la découverte.
ActiviteDictee activiteALancer(
  ActiviteDictee demandee,
  DicteeModel d,
  Set<String> vus,
  Memoire memoire,
) => demandee == ActiviteDictee.mots && motsAppris(d, vus, memoire).isEmpty
    ? ActiviteDictee.decouvrir
    : demandee;

/// La dictée de la semaine : la plus récemment ajoutée (à égalité, la
/// dernière de la liste). null s'il n'y en a pas.
LeconRef? dicteeCourante(List<LeconRef> lecons) {
  LeconRef? meilleure;
  for (final r in lecons) {
    final d = r.lecon.dictee;
    if (d == null || d.mots.isEmpty) continue;
    if (meilleure == null ||
        d.ajoutee.compareTo(meilleure.lecon.dictee!.ajoutee) >= 0) {
      meilleure = r;
    }
  }
  return meilleure;
}

// ── Questions d'une séance ──────────────────────────────────────────────────

enum TypeItem { mot, forme, phrase }

class ItemDictee {
  final TypeItem type;

  /// Clé de mémoire (vide pour une phrase : voir [resultatsMotsPhrase]).
  final String cle;

  /// Ce qu'Émile doit écrire.
  final String attendu;

  /// Ce que la voix dit.
  final String aDire;

  /// Phrase à trou (verbes) : texte avant et après la case.
  final String avant;
  final String apres;
  final String consigne;
  final String indice;
  final bool ancien;

  /// Verbes : le pronom attendu (« tu », « j' »), vide s'il n'y en a pas.
  final String pronom;

  const ItemDictee({
    required this.type,
    required this.cle,
    required this.attendu,
    required this.aDire,
    this.avant = '',
    this.apres = '',
    required this.consigne,
    required this.indice,
    this.ancien = false,
    this.pronom = '',
  });
}

String _avecPoint(String s) {
  final t = s.trim();
  return t.isEmpty || RegExp(r'[.!?…]$').hasMatch(t) ? t : '$t.';
}

final RegExp _pluriel = RegExp(
  r'^(les|des|mes|tes|ses|nos|vos|leurs|ces|aux)\s',
  caseSensitive: false,
);

String _indiceMot(MotDictee m) {
  final base = switch (m.categorie) {
    'nom' =>
      _pluriel.hasMatch(m.mot)
          ? 'Il y en a plusieurs : regarde la fin du nom.'
          : 'C\'est un nom : pense au petit mot devant.',
    'adjectif' => 'C\'est un adjectif : avec quel nom s\'accorde-t-il ?',
    'verbe' => 'C\'est un verbe : pense à sa terminaison.',
    _ => 'C\'est un petit mot à connaître par cœur.',
  };
  return '$base Regarde les lettres en rouge.';
}

ItemDictee itemMot(MotChoisi c) {
  final m = c.mot;
  final mot = _avecPoint(m.mot);
  return ItemDictee(
    type: TypeItem.mot,
    cle: c.cle,
    attendu: m.mot,
    aDire: m.contexte.isEmpty
        ? '$mot $mot'
        : '$mot ${_avecPoint(m.contexte)} $mot',
    consigne: m.categorie == 'nom'
        ? 'Écoute et écris, avec le petit mot devant.'
        : 'Écoute et écris.',
    indice: _indiceMot(m),
    ancien: c.ancien,
  );
}

final RegExp _pronom = RegExp(
  r"^(?:(?:j|je|tu|il/elle|ils/elles|il|elle|on|nous|vous|ils|elles)(?:\s+|(?<=j)['’]\s*)"
  r'|(?:i|you|he/she/it|he/she|he|she|it|we|they)\s+)',
  caseSensitive: false,
);

/// Sépare une forme (« j'admire ») en pronom (« j' ») et verbe (« admire »).
({String pronom, String verbe}) decomposerForme(String forme) {
  final f = forme.trim();
  final m = _pronom.firstMatch(f);
  if (m == null || m.end >= f.length) return (pronom: '', verbe: f);
  return (pronom: f.substring(0, m.end).trim(), verbe: f.substring(m.end));
}

final RegExp _lettre = RegExp(r'\p{L}', unicode: true);

/// Position du mot entier [cherche] dans [phrase] (casse ignorée), ou -1.
int _positionMot(String phrase, String cherche) {
  final p = phrase.toLowerCase().replaceAll('’', "'");
  final c = cherche.toLowerCase().replaceAll('’', "'");
  var i = p.indexOf(c);
  while (i >= 0) {
    final avant = i == 0 || !_lettre.hasMatch(p[i - 1]);
    final fin = i + c.length;
    final apres = fin >= p.length || !_lettre.hasMatch(p[fin]);
    if (avant && apres) return i;
    i = p.indexOf(c, i + 1);
  }
  return -1;
}

ItemDictee itemForme(String langue, FormeVerbe f) {
  final d = decomposerForme(f.forme);
  var avant = '';
  var apres = '.';
  var aDire = _avecPoint(f.forme);
  final pos = f.phrase.isEmpty ? -1 : _positionMot(f.phrase, d.verbe);
  if (pos >= 0) {
    avant = f.phrase.substring(0, pos);
    apres = f.phrase.substring(pos + d.verbe.length);
    aDire = _avecPoint(f.phrase);
  } else if (d.pronom.isNotEmpty) {
    final p = d.pronom[0].toUpperCase() + d.pronom.substring(1);
    avant = p.endsWith("'") || p.endsWith('’') ? p : '$p ';
  }
  final qui = d.pronom.isEmpty ? '' : ' avec « ${d.pronom} »';
  return ItemDictee(
    type: TypeItem.forme,
    cle: cleForme(langue, f.forme),
    attendu: d.verbe,
    aDire: aDire,
    avant: avant,
    apres: apres,
    pronom: d.pronom,
    consigne: 'Écris le verbe « ${f.verbe.mot} » au présent.',
    indice: 'Pense à la fin du verbe$qui. Regarde les lettres en rouge.',
  );
}

/// Pronoms d'une même personne, interchangeables.
const List<Set<String>> _memePersonne = [
  {'il', 'elle', 'on'},
  {'ils', 'elles'},
  {'he', 'she', 'it'},
];

/// Quand seul le verbe est demandé, « tu admires » est aussi accepté : renvoie
/// alors le verbe seul. Avec un autre pronom ou sans l'élision (« je admire »),
/// la saisie est rendue telle quelle, donc corrigée.
String saisieForme(ItemDictee item, String texte) {
  if (item.type != TypeItem.forme || item.pronom.isEmpty) return texte;
  final attendu = item.pronom.toLowerCase();
  final pronoms = {attendu, ...attendu.split('/')};
  for (final groupe in _memePersonne) {
    if (pronoms.any(groupe.contains)) pronoms.addAll(groupe);
  }
  for (final p in pronoms) {
    final colle = p.endsWith("'") || p.endsWith('’');
    if (saisieJuste('$p${colle ? '' : ' '}${item.attendu}', texte)) {
      return item.attendu;
    }
  }
  return texte;
}

ItemDictee itemPhrase(String phrase) => ItemDictee(
  type: TypeItem.phrase,
  cle: '',
  attendu: phrase,
  aDire: _avecPoint(phrase),
  consigne: 'Écoute et écris toute la phrase.',
  indice: 'Pense aux accords (pluriel, verbe). Regarde les endroits en rouge.',
);

/// Questions d'une séance.
List<ItemDictee> composerSeance(
  ActiviteDictee activite,
  DicteeModel d, {
  required Set<String> vus,
  required Memoire memoire,
  Iterable<DicteeModel> autres = const [],
}) => switch (activite) {
  ActiviteDictee.decouvrir => [
    for (final m in choisirDecouverte(d, vus, memoire))
      itemMot(MotChoisi(m, d.langue)),
  ],
  ActiviteDictee.mots => [
    for (final c in choisirMots(d, autres, memoire, vus: vus)) itemMot(c),
  ],
  ActiviteDictee.verbes => [
    for (final f in choisirFormes(d, memoire)) itemForme(d.langue, f),
  ],
  ActiviteDictee.bilan => [for (final p in phrasesBilan(d)) itemPhrase(p)],
};

// ── Mémoire ─────────────────────────────────────────────────────────────────

Resultat resultatMemoire(ReussiteSaisie r) => switch (r) {
  ReussiteSaisie.premierCoup => Resultat.premierCoup,
  ReussiteSaisie.deuxiemeEssai => Resultat.deuxiemeEssai,
  ReussiteSaisie.rate => Resultat.rate,
};

/// Découverte : recopier un mot qu'on vient de voir ne prouve pas qu'on le
/// sait. Un mot neuf entre dans la mémoire ; un mot déjà suivi ne monte jamais
/// de boîte (null : rien à noter).
Resultat? resultatDecouverte(EtatQuestion? ancien, ReussiteSaisie r) {
  if (ancien == null) return resultatMemoire(r);
  return r == ReussiteSaisie.premierCoup ? null : Resultat.deuxiemeEssai;
}

final RegExp _determinant = RegExp(
  r"^(?:(?:le|la|les|un|une|des|du|de|mon|ma|mes|ton|ta|tes|son|sa|ses|notre|nos|votre|vos|leur|leurs|ce|cet|cette|ces|the|a|an|my|your)\s+|(?:l|d)')",
);

/// Plages (positions normalisées) où [cherche] apparaît dans [phrase].
List<(int, int)> _plages(String phrase, String cherche) {
  final res = <(int, int)>[];
  if (cherche.isEmpty) return res;
  var i = phrase.indexOf(cherche);
  while (i >= 0) {
    final fin = i + cherche.length;
    final avant = i == 0 || !_lettre.hasMatch(phrase[i - 1]);
    final apres = fin >= phrase.length || !_lettre.hasMatch(phrase[fin]);
    if (avant && apres) res.add((i, fin));
    i = phrase.indexOf(cherche, i + 1);
  }
  return res;
}

/// Dictée bilan : résultat de chaque mot (ou forme) de la liste présent dans la
/// phrase, d'après le 1er essai et le 2e s'il a eu lieu.
Map<String, Resultat> resultatsMotsPhrase(
  DicteeModel d,
  String phrase,
  String essai1, [
  String? essai2,
]) {
  final norme = normaliserSaisie(phrase).texte;
  final fautes1 = comparerDictee(phrase, essai1).fautesAttendu;
  final fautes2 = essai2 == null
      ? null
      : comparerDictee(phrase, essai2).fautesAttendu;
  final res = <String, Resultat>{};
  void noter(String cle, String texte) {
    final plages = _plages(norme, texte);
    if (plages.isEmpty) return;
    bool juste(Set<int> fautes) =>
        plages.every((p) => !fautes.any((i) => i >= p.$1 && i < p.$2));
    res[cle] = juste(fautes1)
        ? Resultat.premierCoup
        : (fautes2 != null && juste(fautes2)
              ? Resultat.deuxiemeEssai
              : Resultat.rate);
  }

  for (final m in d.mots) {
    noter(
      cleMot(d.langue, m.mot),
      normaliserSaisie(m.mot).texte.replaceFirst(_determinant, ''),
    );
  }
  // Formes : la forme entière (pronom compris), sinon le verbe seul s'il
  // n'appartient qu'à une personne (« les gens admirent » : ils admirent ; mais
  // « admire » seul pourrait être je ou il).
  final formes = formesDe(d);
  String verbeSeul(FormeVerbe f) =>
      normaliserSaisie(decomposerForme(f.forme).verbe).texte;
  for (final f in formes) {
    final cle = cleForme(d.langue, f.forme);
    final entiere = normaliserSaisie(f.forme).texte;
    final seul = verbeSeul(f);
    if (_plages(norme, entiere).isNotEmpty) {
      noter(cle, entiere);
    } else if (formes.where((x) => verbeSeul(x) == seul).length == 1) {
      noter(cle, seul);
    }
  }
  return res;
}

/// Étoile de fin de séance : aucun mot raté (au besoin au 2e essai) ; pour la
/// découverte, il faut aussi avoir découvert toute la feuille.
bool etoileSeance(
  ActiviteDictee activite, {
  required int rates,
  required bool toutDecouvert,
}) =>
    activite.etoile != null &&
    rates == 0 &&
    (activite != ActiviteDictee.decouvrir || toutDecouvert);
