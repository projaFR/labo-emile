/// Parcours de la dictée de la semaine (Dart pur, sans Flutter ni stockage).
///
/// IDENTITÉ D'UN MOT POUR LA MÉMOIRE : langue + mot (ou forme conjuguée),
/// jamais le titre de la dictée. Renommer, réimporter ou corriger une dictée
/// garde donc la mémoire des mots inchangés, et un mot qui revient une autre
/// semaine reprend là où Émile en était. Un mot dont l'orthographe est corrigée
/// par le parent est un nouveau mot.
library;

import 'dart:math';

import '../models/lesson_model.dart';
import 'accueil_logic.dart';
import 'correction_logic.dart';
import 'dictee_calendrier.dart';
import 'dictee_regle.dart';
import 'memoire.dart';

export 'dictee_calendrier.dart';
export 'dictee_couverture.dart';
export 'dictee_regle.dart';

/// Mots des semaines passées glissés au plus dans une dictée de mots.
const int kMaxAnciensMots = 3;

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

  /// Phrase à sujet nom : le pronom qui le remplace, s'il est connu.
  final String pronomSujet;

  const FormeVerbe(
    this.verbe,
    this.personne,
    this.forme,
    this.phrase, {
    this.pronomSujet = '',
  });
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

/// Mot à dicter avec sa dictée d'origine (pour la phrase et la mémoire).
class MotChoisi {
  final MotDictee mot;
  final String langue;

  /// Vrai pour un mot d'une semaine passée.
  final bool ancien;
  const MotChoisi(this.mot, this.langue, {this.ancien = false});

  String get cle => cleMot(langue, mot.mot);
}

/// Dictée de mots : tous les mots de la feuille, découverts ou non, puis
/// quelques mots dus des semaines passées (même langue).
List<MotChoisi> choisirMots(
  DicteeModel courante,
  Iterable<DicteeModel> autres,
  Memoire memoire,
) {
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
    courante.mots,
    (m) => cleMot(courante.langue, m.mot),
    memoire,
  );
  return [for (final m in semaine) MotChoisi(m, courante.langue), ...anciens];
}

// ── Sujet nom (3e personne) ─────────────────────────────────────────────────

const Set<String> _pronomsSujets = {
  'je',
  'tu',
  'il',
  'elle',
  'on',
  'nous',
  'vous',
  'ils',
  'elles',
};

/// Le nom sujet de [phrase] : ce qui précède le verbe [verbe]. null s'il n'y a
/// rien, ou si le sujet est un pronom.
String? sujetNom(String phrase, String verbe) {
  final pos = _positionMot(phrase, verbe);
  if (pos <= 0) return null;
  final sujet = phrase
      .substring(0, pos)
      .split(RegExp(r'[.,;:!?…]'))
      .last
      .trim()
      .replaceFirst(
        RegExp(r"(?:^|\s+)(?:ne|se|me|te|n['’]|s['’])$", caseSensitive: false),
        '',
      )
      .trim();
  if (sujet.isEmpty) return null;
  final mots = sujet.toLowerCase().split(RegExp(r"[\s'’]+"));
  return mots.any(_pronomsSujets.contains) || mots.first == 'j' ? null : sujet;
}

/// La phrase à sujet nom du verbe [v] à la personne [personne] (2 : il, 5 :
/// ils), ou null (ancienne dictée, ou phrase sans la bonne forme).
FormeVerbe? formeAvecNom(MotDictee v, int personne) {
  if (personne != 2 && personne != 5) return null;
  if (personne >= v.formes.length) return null;
  final forme = v.formes[personne].trim();
  if (forme.isEmpty) return null;
  final verbe = decomposerForme(forme).verbe;
  for (final p in v.phrasesNoms) {
    if (sujetNom(p.phrase, verbe) != null) {
      return FormeVerbe(v, personne, forme, p.phrase, pronomSujet: p.pronom);
    }
  }
  return null;
}

/// Vrai si la forme a une phrase qui la contient.
bool _aSaPhrase(FormeVerbe f) =>
    f.phrase.isNotEmpty &&
    _positionMot(f.phrase, decomposerForme(f.forme).verbe) >= 0;

/// Nombre de formes de chaque verbe dans une dictée de mots.
const int kFormesParVerbe = 2;

bool _troisieme(FormeVerbe f) => f.personne == 2 || f.personne == 5;

/// Ordre au hasard où les 3e personnes, et les formes où la règle de la semaine
/// compte ([enValeur]), passent le plus souvent devant.
List<FormeVerbe> _tirage(
  Iterable<FormeVerbe> formes,
  Random r,
  bool Function(FormeVerbe) enValeur,
) {
  final reste = [...formes];
  int poids(FormeVerbe f) => _troisieme(f) || enValeur(f) ? 4 : 1;
  final res = <FormeVerbe>[];
  while (reste.isNotEmpty) {
    var n = r.nextInt(reste.fold(0, (s, f) => s + poids(f)));
    var i = 0;
    while (n >= poids(reste[i])) {
      n -= poids(reste[i++]);
    }
    res.add(reste.removeAt(i));
  }
  return res;
}

/// Soirs de dictée de mots : [kFormesParVerbe] formes par verbe, dans une
/// phrase. D'abord les formes ratées à revoir, puis celles pas encore posées
/// pour cette dictée ([vus]), puis au hasard. Quand tout a été posé, un verbe
/// irrégulier prend une forme de plus à un verbe en -er (même total).
///
/// S'il reste trop peu de soirs avant la veille du bilan pour tout poser, les
/// 3e personnes passent d'abord : le nombre de phrases n'augmente jamais.
///
/// Les formes où la règle de la semaine compte (« nous menaçons ») sont
/// favorisées : la première pas encore posée prend une des places du soir (après
/// les 3e personnes quand les soirs manquent).
List<FormeVerbe> formesDuSoir(
  DicteeModel d, {
  required Memoire memoire,
  Set<String> vus = const {},
  Random? rng,
}) {
  final r = rng ?? Random();
  final bilan = dateDuBilan(d);
  // Soirs de dictée de mots restants, celui-ci compris.
  final soirs = bilan == null ? 0 : ecartJours(memoire.horloge(), bilan) - 1;
  String cle(FormeVerbe f) => cleForme(d.langue, f.forme);
  bool regle(FormeVerbe f) => regleCompte(d.regle, d.langue, f.forme);
  bool ratee(FormeVerbe f) {
    final e = memoire.etat(cle(f));
    return e != null && e.boite == 1 && e.ratees > 0 && memoire.estDue(cle(f));
  }

  final parVerbe = <MotDictee, List<FormeVerbe>>{};
  for (final f in formesDe(d)) {
    parVerbe.putIfAbsent(f.verbe, () => []).add(f);
  }
  final choix = <MotDictee, List<FormeVerbe>>{};
  for (final e in parVerbe.entries) {
    final avecPhrase = [
      for (final f in e.value)
        if (_aSaPhrase(f) || formeAvecNom(f.verbe, f.personne) != null) f,
    ];
    choix[e.key] = avecPhrase.isEmpty ? e.value : avecPhrase;
  }

  final quotas = {for (final v in choix.keys) v: kFormesParVerbe};
  final toutPose = choix.values.every(
    (l) => l.every((f) => vus.contains(cle(f))),
  );
  if (toutPose && d.langue == 'fr') {
    final plus = [
      for (final v in choix.keys)
        if (!estRegulierEr(v) && choix[v]!.length > kFormesParVerbe) v,
    ];
    final moins = [
      for (final v in choix.keys)
        if (estRegulierEr(v) && choix[v]!.where(ratee).length < kFormesParVerbe)
          v,
    ];
    if (plus.isNotEmpty && moins.isNotEmpty) {
      quotas[plus[r.nextInt(plus.length)]] = kFormesParVerbe + 1;
      quotas[moins[r.nextInt(moins.length)]] = kFormesParVerbe - 1;
    }
  }

  final res = <FormeVerbe>[];
  final cles = <String>{};
  for (final e in choix.entries) {
    final ordre = _tirage(e.value, r, regle);
    var nouvelles = [
      for (final f in ordre)
        if (!vus.contains(cle(f))) f,
    ];
    if (soirs > 0 && nouvelles.length > soirs * kFormesParVerbe) {
      nouvelles = [
        ...nouvelles.where(_troisieme),
        ...nouvelles.where((f) => !_troisieme(f) && regle(f)),
        ...nouvelles.where((f) => !_troisieme(f) && !regle(f)),
      ];
    } else {
      final i = nouvelles.indexWhere(regle);
      if (i > 0) nouvelles.insert(0, nouvelles.removeAt(i));
    }
    var reste = quotas[e.key]!;
    for (final f in [...ordre.where(ratee), ...nouvelles, ...ordre]) {
      if (reste == 0) break;
      if (!cles.add(cle(f))) continue;
      reste--;
      // Sujet nom (le vrai piège) trois fois sur quatre quand il existe.
      final nom = formeAvecNom(f.verbe, f.personne);
      res.add(nom != null && (!_aSaPhrase(f) || r.nextInt(4) > 0) ? nom : f);
    }
  }
  return res;
}

List<String> phrasesBilan(DicteeModel d) => [
  for (final p in d.phrases)
    if (p.trim().isNotEmpty) p.trim(),
];

// ── Calendrier de la semaine ────────────────────────────────────────────────

enum ActiviteDictee {
  decouvrir('Découvrir les mots', '👀', 0),
  mots('Dictée de mots', '👂', 1),
  bilan('Dictée bilan blanche', '📝', 2);

  final String nom;
  final String icone;

  /// Étoile gagnée par cette activité.
  final int etoile;
  const ActiviteDictee(this.nom, this.icone, this.etoile);

  /// Impossible sans entendre.
  bool get demandeVoix => this == mots || this == bilan;
}

/// Activités possibles pour cette dictée.
List<ActiviteDictee> activitesDisponibles(DicteeModel d) => [
  ActiviteDictee.decouvrir,
  ActiviteDictee.mots,
  if (phrasesBilan(d).isNotEmpty) ActiviteDictee.bilan,
];

/// Activité proposée aujourd'hui, d'après la date de la dictée bilan : premier
/// soir découvrir, veille du bilan bilan blanc, entre les deux et après le
/// bilan dictée de mots. Les autres restent toujours accessibles : un soir manqué ne bloque rien.
ActiviteDictee proposerActivite(DateTime date, DicteeModel d, Set<String> vus) {
  final reste = motsNonDecouverts(d, vus).length;
  final bilan = dateDuBilan(d);
  final avant = bilan == null ? null : ecartJours(date, bilan);
  // La veille : bilan blanc, sauf si rien n'a encore été découvert.
  if (avant == 1 &&
      phrasesBilan(d).isNotEmpty &&
      reste < motsNonDecouverts(d, const {}).length) {
    return ActiviteDictee.bilan;
  }
  return reste > 0 ? ActiviteDictee.decouvrir : ActiviteDictee.mots;
}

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

/// La dictée / liste de la semaine pour une langue donnée (`'fr'` ou `'en'`).
LeconRef? dicteeCouranteParLangue(List<LeconRef> lecons, String langue) {
  LeconRef? meilleure;
  for (final r in lecons) {
    final d = r.lecon.dictee;
    if (d == null || d.mots.isEmpty || d.langue != langue) continue;
    if (meilleure == null ||
        d.ajoutee.compareTo(meilleure.lecon.dictee!.ajoutee) >= 0) {
      meilleure = r;
    }
  }
  return meilleure;
}

// ── Questions d'une séance ──────────────────────────────────────────────────

enum TypeItem { mot, forme, phrase, tableau }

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

  /// Verbes : le nom sujet de la phrase (« Les gens »), vide avec un pronom.
  final String sujet;

  /// Verbes : le pronom qui remplace [sujet].
  final String pronomSujet;

  /// Verbes : la terminaison attendue (« ent »), vide si inconnue.
  final String terminaison;

  /// Verbes : les autres formes du même verbe (sans pronom).
  final List<String> autresFormes;

  /// Découverte : clé du mot marqué « découvert » une fois la question finie
  /// (vide : aucun ; un verbe l'est une fois son tableau lu).
  final String decouvre;

  /// Tableau du présent (à lire) : une ligne par personne.
  final List<ItemDictee> lignes;

  /// Tableau : verbe régulier en -er.
  final bool regulierEr;

  /// Verbes d'une dictée en français (indices sur le sujet).
  final bool francais;

  /// Anglais : traduction française et emoji servant d'indice.
  final String traduction;
  final String emoji;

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
    this.sujet = '',
    this.pronomSujet = '',
    this.terminaison = '',
    this.autresFormes = const [],
    this.decouvre = '',
    this.lignes = const [],
    this.regulierEr = false,
    this.francais = false,
    this.traduction = '',
    this.emoji = '',
  });

  /// La réponse avec son pronom (« tu admires »).
  String get reponseEntiere => pronom.isEmpty
      ? attendu
      : (pronom.endsWith("'") || pronom.endsWith('’')
            ? '$pronom$attendu'
            : '$pronom $attendu');

  /// Indice après la faute [saisi] : une erreur de terminaison fait chercher
  /// le sujet.
  String indicePour(String saisi) {
    if (type != TypeItem.forme ||
        !francais ||
        (pronom.isEmpty && sujet.isEmpty)) {
      return indice;
    }
    if (!_erreurDeTerminaison(saisieForme(this, saisi))) return indice;
    final String qui;
    if (sujet.isEmpty) {
      qui = '« $pronom »';
    } else {
      qui = '${_sansMajuscule(sujet)} = $pronomSujet';
    }
    final fin = terminaison.isEmpty
        ? '. Ce verbe s\'apprend par cœur.'
        : ' → -$terminaison';
    return 'Qui fait l\'action ? $qui$fin';
  }

  bool _erreurDeTerminaison(String saisi) {
    final ecrit = normaliserSaisie(saisi).texte.split(RegExp(r"[ ']")).last;
    final juste = normaliserSaisie(attendu).texte;
    if (ecrit.isEmpty || ecrit == juste) return false;
    // Une autre personne du même verbe (« admire » pour « admirent »).
    if (autresFormes.any((f) => normaliserSaisie(f).texte == ecrit)) {
      return true;
    }
    // Le début du verbe est juste, la fin non.
    return terminaison.isNotEmpty &&
        ecrit.startsWith(juste.substring(0, juste.length - terminaison.length));
  }
}

final RegExp _debutNom = RegExp(
  r"^(?:le|la|les|l['’]|un|une|des|mon|ma|mes|ton|ta|tes|son|sa|ses|notre|nos|votre|vos|leur|leurs|ce|cet|cette|ces)(?:\s|(?<=['’]))",
  caseSensitive: false,
);

/// « Les gens » → « les gens » ; un prénom garde sa majuscule.
String _sansMajuscule(String s) =>
    _debutNom.hasMatch(s) ? s[0].toLowerCase() + s.substring(1) : s;

/// Pronom qui remplace un nom sujet, quand la dictée ne le donne pas.
String _pronomDuNom(String sujet, int personne) {
  if (personne == 5) return 'ils/elles';
  final premier = sujet.toLowerCase().split(RegExp(r'\s+')).first;
  if (const {'la', 'une', 'ma', 'ta', 'sa', 'cette'}.contains(premier)) {
    return 'elle';
  }
  if (const {'le', 'un', 'ce', 'cet'}.contains(premier)) return 'il';
  return 'il/elle';
}

// ── Terminaisons ────────────────────────────────────────────────────────────

const List<String> kTerminaisonsEr = ['e', 'es', 'e', 'ons', 'ez', 'ent'];

/// Terminaisons possibles du présent, par personne (la plus longue d'abord).
const List<List<String>> _terminaisons = [
  ['ai', 'e', 's', 'x'],
  ['es', 's', 'x'],
  ['e', 't', 'd', 'a'],
  ['ons'],
  ['ez'],
  ['ent', 'ont'],
];

/// Verbe en -er qui suit la règle « e, es, e, ons, ez, ent ».
bool estRegulierEr(MotDictee v) {
  final inf = v.mot.trim().toLowerCase().split(RegExp(r"[\s'’]+")).last;
  if (!inf.endsWith('er') || inf == 'aller' || v.formes.isEmpty) return false;
  for (final (i, f) in v.formes.indexed) {
    if (i >= kNbPersonnes || f.trim().isEmpty) continue;
    final verbe = decomposerForme(f).verbe.toLowerCase();
    if (!verbe.endsWith(kTerminaisonsEr[i]) || verbe[0] != inf[0]) {
      return false;
    }
  }
  return true;
}

/// Terminaison de [verbe] à la personne [personne], ou '' (« sommes »).
String terminaisonForme(int personne, String verbe, {bool regulierEr = false}) {
  if (personne < 0 || personne >= kNbPersonnes) return '';
  final v = verbe.toLowerCase();
  for (final t
      in regulierEr ? [kTerminaisonsEr[personne]] : _terminaisons[personne]) {
    if (v.length > t.length && v.endsWith(t)) return t;
  }
  return '';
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

ItemDictee itemMot(MotChoisi c, {String decouvre = ''}) {
  final m = c.mot;
  final mot = _avecPoint(m.mot);
  final anglais = c.langue == 'en';
  final String consigne;
  final String indice;
  if (anglais) {
    consigne = m.traduction.isNotEmpty
        ? 'Écris ce mot en anglais.'
        : 'Écoute et écris en anglais.';
    indice = m.traduction.isNotEmpty
        ? 'En français : « ${m.traduction} ». Regarde les lettres en rouge.'
        : 'Écoute bien le mot anglais et regarde les lettres en rouge.';
  } else {
    consigne = m.categorie == 'nom'
        ? 'Écoute et écris, avec le petit mot devant.'
        : 'Écoute et écris.';
    indice = _indiceMot(m);
  }
  return ItemDictee(
    type: TypeItem.mot,
    cle: c.cle,
    attendu: m.mot,
    aDire: m.contexte.isEmpty
        ? '$mot $mot'
        : '$mot ${_avecPoint(m.contexte)} $mot',
    consigne: consigne,
    indice: indice,
    ancien: c.ancien,
    decouvre: decouvre,
    traduction: m.traduction,
    emoji: m.emoji,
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
  final sujet = (f.personne == 2 || f.personne == 5) && pos >= 0
      ? sujetNom(f.phrase, d.verbe)
      : null;
  final regulier = langue == 'fr' && estRegulierEr(f.verbe);
  final qui = sujet != null || d.pronom.isEmpty ? '' : ' avec « ${d.pronom} »';
  return ItemDictee(
    type: TypeItem.forme,
    cle: cleForme(langue, f.forme),
    attendu: d.verbe,
    aDire: aDire,
    avant: avant,
    apres: apres,
    pronom: d.pronom,
    sujet: sujet ?? '',
    pronomSujet: sujet == null
        ? ''
        : (f.pronomSujet.isEmpty
              ? _pronomDuNom(sujet, f.personne)
              : f.pronomSujet),
    terminaison: langue == 'fr'
        ? terminaisonForme(f.personne, d.verbe, regulierEr: regulier)
        : '',
    autresFormes: [
      for (final x in f.verbe.formes)
        if (x.trim().isNotEmpty && x.trim() != f.forme)
          decomposerForme(x).verbe,
    ],
    francais: langue == 'fr',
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

/// Tableau du présent d'un verbe (découverte).
ItemDictee itemTableau(String langue, MotDictee verbe) {
  final lignes = [
    for (var i = 0; i < verbe.formes.length && i < kNbPersonnes; i++)
      if (verbe.formes[i].trim().isNotEmpty)
        itemForme(langue, FormeVerbe(verbe, i, verbe.formes[i].trim(), '')),
  ];
  return ItemDictee(
    type: TypeItem.tableau,
    cle: '',
    attendu: verbe.mot,
    aDire: [
      _avecPoint(verbe.mot),
      for (final l in lignes) _avecPoint(l.reponseEntiere),
    ].join(' '),
    consigne: 'Lis le verbe « ${verbe.mot} » au présent.',
    indice: '',
    decouvre: cleMot(langue, verbe.mot),
    lignes: lignes,
    regulierEr: langue == 'fr' && estRegulierEr(verbe),
    francais: langue == 'fr',
  );
}

/// Questions d'une séance (l'ordre de passage est tiré au hasard au
/// lancement ; les tableaux de la découverte viennent après les mots).
/// [vus] : clés des mots découverts et des formes déjà posées.
List<ItemDictee> composerSeance(
  ActiviteDictee activite,
  DicteeModel d, {
  required Memoire memoire,
  Iterable<DicteeModel> autres = const [],
  Set<String> vus = const {},
  Random? rng,
}) {
  switch (activite) {
    case ActiviteDictee.decouvrir:
      // Rien n'est encore « vu » ici : tous les mots, sans doublon.
      final mots = motsNonDecouverts(d, const {});
      bool aTableau(MotDictee m) =>
          m.estVerbe && m.formes.any((f) => f.trim().isNotEmpty);
      return [
        for (final m in mots)
          itemMot(
            MotChoisi(m, d.langue),
            decouvre: aTableau(m) ? '' : cleMot(d.langue, m.mot),
          ),
        for (final m in mots)
          if (aTableau(m)) itemTableau(d.langue, m),
      ];
    case ActiviteDictee.mots:
      return [
        for (final c in choisirMots(d, autres, memoire)) itemMot(c),
        for (final f in formesDuSoir(d, memoire: memoire, vus: vus, rng: rng))
          itemForme(d.langue, f),
      ];
    case ActiviteDictee.bilan:
      return [for (final p in phrasesBilan(d)) itemPhrase(p)];
  }
}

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
}) => rates == 0 && (activite != ActiviteDictee.decouvrir || toutDecouvert);

/// Mots pièges de la feuille pour l'étape « mots difficiles » de la dictée sur
/// cahier : les moins sûrs d'abord (jamais vus en premier), au plus [max], dans
/// l'ordre de la feuille à égalité.
List<MotDictee> motsPiegesDeLaDictee(
  DicteeModel d,
  Memoire m, {
  int max = 8,
}) => _faiblesDabord<MotDictee>(
  d.mots,
  (x) => cleMot(d.langue, x.mot),
  m,
).take(max).toList();
