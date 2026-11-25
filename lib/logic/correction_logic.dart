/// Correction d'une dictée, lettre par lettre (Dart pur, sans Flutter).
///
/// COMPTENT : les lettres, les accents, les apostrophes, les traits d'union et
/// les espaces entre les mots.
/// NE COMPTENT PAS (indulgence) : majuscules, ponctuation (point, virgule…),
/// espaces en trop ou autour d'une apostrophe, forme de l'apostrophe (’ ou '),
/// « oe » écrit à la place de « œ ».
library;

/// Texte ramené à ce qui compte, avec pour chaque caractère sa position (en
/// caractères Unicode) dans le texte d'origine.
class TexteNormalise {
  final List<String> lettres;
  final List<int> origines;
  const TexteNormalise(this.lettres, this.origines);

  String get texte => lettres.join();
}

const Set<String> _apostrophes = {"'", '’', '‘', 'ʼ', '′', '´', '`'};
const Set<String> _ignores = {
  '.',
  ',',
  ';',
  ':',
  '!',
  '?',
  '…',
  '"',
  '«',
  '»',
  '“',
  '”',
};

/// Lettre suivie d'un accent séparé (certains claviers) : lettre accentuée.
const Map<String, String> _accentsSepares = {
  'é': 'é',
  'è': 'è',
  'ê': 'ê',
  'ë': 'ë',
  'à': 'à',
  'â': 'â',
  'î': 'î',
  'ï': 'ï',
  'ô': 'ô',
  'ù': 'ù',
  'û': 'û',
  'ü': 'ü',
  'ç': 'ç',
};

List<String> _caracteres(String s) => [
  for (final r in s.runes) String.fromCharCode(r),
];

TexteNormalise normaliserSaisie(String brut) {
  final lettres = <String>[];
  final origines = <int>[];
  final car = _caracteres(brut);
  int? espaceEnAttente;

  void ajouter(String l, int origine) {
    final espace = espaceEnAttente;
    espaceEnAttente = null;
    if (espace != null &&
        lettres.isNotEmpty &&
        lettres.last != "'" &&
        l != "'") {
      lettres.add(' ');
      origines.add(espace);
    }
    lettres.add(l);
    origines.add(origine);
  }

  for (var i = 0; i < car.length; i++) {
    var c = car[i].toLowerCase();
    if (c.trim().isEmpty) {
      espaceEnAttente ??= i;
      continue;
    }
    if (_ignores.contains(c)) continue;
    if (_apostrophes.contains(c)) {
      ajouter("'", i);
      continue;
    }
    if (i + 1 < car.length) {
      final compose = _accentsSepares['$c${car[i + 1]}'];
      if (compose != null) {
        ajouter(compose, i);
        i++;
        continue;
      }
    }
    if (c == 'œ') {
      ajouter('o', i);
      ajouter('e', i);
    } else if (c == 'æ') {
      ajouter('a', i);
      ajouter('e', i);
    } else {
      ajouter(c, i);
    }
  }
  return TexteNormalise(lettres, origines);
}

bool saisieJuste(String attendu, String saisi) =>
    normaliserSaisie(attendu).texte == normaliserSaisie(saisi).texte;

enum Marque {
  /// Bien écrit.
  juste,

  /// Lettre fausse ou en trop.
  faute,

  /// Il manque quelque chose ici.
  manque,
}

/// Morceau de texte à afficher avec sa couleur.
class Segment {
  final String texte;
  final Marque marque;
  const Segment(this.texte, this.marque);

  @override
  bool operator ==(Object other) =>
      other is Segment && other.texte == texte && other.marque == marque;

  @override
  int get hashCode => Object.hash(texte, marque);

  @override
  String toString() => '${marque.name}($texte)';
}

/// Caractère affiché à la place d'une lettre oubliée.
const String kSigneManque = '_';

class Correction {
  final bool juste;

  /// Ce qu'Émile a écrit, fautes marquées.
  final List<Segment> saisi;

  /// Le bon texte, avec les endroits à regarder marqués.
  final List<Segment> attendu;

  /// Positions (dans le texte attendu normalisé) touchées par une faute.
  final Set<int> fautesAttendu;

  const Correction(this.juste, this.saisi, this.attendu, this.fautesAttendu);
}

/// Compare [saisi] au texte [attendu] (distance d'édition lettre par lettre).
Correction comparerDictee(String attendu, String saisi) {
  final a = normaliserSaisie(attendu);
  final s = normaliserSaisie(saisi);
  final n = a.lettres.length;
  final m = s.lettres.length;
  final d = [for (var i = 0; i <= n; i++) List<int>.filled(m + 1, 0)];
  for (var i = 0; i <= n; i++) {
    d[i][0] = i;
  }
  for (var j = 0; j <= m; j++) {
    d[0][j] = j;
  }
  for (var i = 1; i <= n; i++) {
    for (var j = 1; j <= m; j++) {
      final sub =
          d[i - 1][j - 1] + (a.lettres[i - 1] == s.lettres[j - 1] ? 0 : 1);
      final oubli = d[i - 1][j] + 1;
      final enTrop = d[i][j - 1] + 1;
      var min = sub < oubli ? sub : oubli;
      if (enTrop < min) min = enTrop;
      d[i][j] = min;
    }
  }

  final fautesSaisi = <int>{}; // positions d'origine fausses
  final manquesSaisi = <int>{}; // un signe avant cette position d'origine
  final marquesAttendu = <int>{}; // positions d'origine à regarder
  final fautesAttendu = <int>{};
  final carSaisi = _caracteres(saisi);

  void marquerAttendu(int i) {
    fautesAttendu.add(i);
    marquesAttendu.add(a.origines[i]);
  }

  var i = n;
  var j = m;
  while (i > 0 || j > 0) {
    if (i > 0 &&
        j > 0 &&
        d[i][j] ==
            d[i - 1][j - 1] + (a.lettres[i - 1] == s.lettres[j - 1] ? 0 : 1)) {
      if (a.lettres[i - 1] != s.lettres[j - 1]) {
        fautesSaisi.add(s.origines[j - 1]);
        marquerAttendu(i - 1);
      }
      i--;
      j--;
    } else if (i > 0 && d[i][j] == d[i - 1][j] + 1) {
      // Lettre oubliée par Émile.
      manquesSaisi.add(j < m ? s.origines[j] : carSaisi.length);
      marquerAttendu(i - 1);
      i--;
    } else {
      // Lettre en trop : marquée aussi sur le mot voisin du texte attendu.
      fautesSaisi.add(s.origines[j - 1]);
      if (n > 0) {
        var k = i > 0 ? i - 1 : 0;
        if (a.lettres[k] == ' ' && i < n) k = i;
        fautesAttendu.add(k);
      }
      j--;
    }
  }

  final segSaisi = <Segment>[];
  void pousser(List<Segment> liste, String t, Marque marque) {
    if (liste.isNotEmpty &&
        liste.last.marque == marque &&
        marque != Marque.manque) {
      liste.last = Segment(liste.last.texte + t, marque);
    } else {
      liste.add(Segment(t, marque));
    }
  }

  for (var k = 0; k <= carSaisi.length; k++) {
    if (manquesSaisi.contains(k)) {
      pousser(segSaisi, kSigneManque, Marque.manque);
    }
    if (k == carSaisi.length) break;
    pousser(
      segSaisi,
      carSaisi[k],
      fautesSaisi.contains(k) ? Marque.faute : Marque.juste,
    );
  }
  final segAttendu = <Segment>[];
  final carAttendu = _caracteres(attendu);
  for (var k = 0; k < carAttendu.length; k++) {
    pousser(
      segAttendu,
      carAttendu[k],
      marquesAttendu.contains(k) ? Marque.faute : Marque.juste,
    );
  }

  return Correction(a.texte == s.texte, segSaisi, segAttendu, fautesAttendu);
}

/// Où en est Émile sur un mot (ou une phrase).
enum PhaseSaisie { essai1, essai2, recopie, termine }

/// Résultat final d'un mot, au sens de la dictée.
enum ReussiteSaisie { premierCoup, deuxiemeEssai, rate }

/// Ce qui vient de se passer après « Vérifier ».
enum EvenementSaisie {
  ignore,
  juste,
  aReessayer,
  aRecopier,
  recopieJuste,
  recopieFausse,
}

/// Nombre de recopies fausses après lequel on peut continuer quand même.
const int kRecopiesAvantPasser = 2;

/// Déroulé d'un mot : 1er essai, 2e essai avec indice, puis le bon mot montré
/// et à réécrire juste. Aucune pénalité.
class SaisieDictee {
  final String attendu;
  PhaseSaisie phase = PhaseSaisie.essai1;

  /// Connu dès que le sort du mot est décidé.
  ReussiteSaisie? reussite;

  /// Dernière comparaison (pour surligner la faute).
  Correction? derniere;
  int recopiesRatees = 0;

  SaisieDictee(this.attendu);

  bool get peutPasser =>
      phase == PhaseSaisie.recopie && recopiesRatees >= kRecopiesAvantPasser;

  EvenementSaisie valider(String texte) {
    if (phase == PhaseSaisie.termine || normaliserSaisie(texte).texte.isEmpty) {
      return EvenementSaisie.ignore;
    }
    final c = comparerDictee(attendu, texte);
    derniere = c;
    switch (phase) {
      case PhaseSaisie.essai1:
        if (c.juste) {
          reussite = ReussiteSaisie.premierCoup;
          phase = PhaseSaisie.termine;
          return EvenementSaisie.juste;
        }
        phase = PhaseSaisie.essai2;
        return EvenementSaisie.aReessayer;
      case PhaseSaisie.essai2:
        if (c.juste) {
          reussite = ReussiteSaisie.deuxiemeEssai;
          phase = PhaseSaisie.termine;
          return EvenementSaisie.juste;
        }
        reussite = ReussiteSaisie.rate;
        phase = PhaseSaisie.recopie;
        return EvenementSaisie.aRecopier;
      case PhaseSaisie.recopie:
        if (c.juste) {
          phase = PhaseSaisie.termine;
          return EvenementSaisie.recopieJuste;
        }
        recopiesRatees++;
        return EvenementSaisie.recopieFausse;
      case PhaseSaisie.termine:
        return EvenementSaisie.ignore;
    }
  }

  /// « Continuer quand même » après plusieurs recopies fausses.
  void passer() {
    if (peutPasser) phase = PhaseSaisie.termine;
  }
}
