/// Écritures mathématiques en LaTeX (Dart pur) : les leçons peuvent en contenir
/// entre « $ ». Rien ici ne modifie le texte enregistré (ni donc les clés de
/// mémoire) : tout sert à l'affichage, à la voix et à la comparaison.
library;

/// Un bout de texte : ordinaire, ou une formule (sans ses délimiteurs).
class Morceau {
  final String texte;
  final bool formule;
  const Morceau(this.texte, {this.formule = false});

  @override
  String toString() => formule ? 'formule($texte)' : 'texte($texte)';
}

/// « \frac » et « \times » mal échappés dans un JSON sont devenus un saut de
/// page ou une tabulation.
String _sansCaracteresDeControle(String s) =>
    s.replaceAll('\x0Crac', r'\frac').replaceAll('\times', r'\times');

/// Entre deux « $ » : une formule, et pas de vrais dollars dans une phrase.
bool _estFormule(String s) =>
    RegExp(r'\\[A-Za-z(,;{%]').hasMatch(s) ||
    (s.trim() == s &&
        // « 5$, 3$ » : une formule ne commence pas par une ponctuation.
        !RegExp(r'^(?:[,;.:!)]|\?\s)').hasMatch(s) &&
        RegExp(r'[0-9A-Za-z?]').hasMatch(s) &&
        !RegExp(r'[A-Za-zÀ-ÿ]{4}').hasMatch(s));

/// Début d'une formule : « $$…$$ », « \(…\) » ou « \[…\] » (barre simple ou
/// double).
final _bloc = RegExp(
  r'\$\$([^$]+)\$\$|\\{1,2}\(([\s\S]*?)\\{1,2}\)|\\{1,2}\[([\s\S]*?)\\{1,2}\]',
);

/// Découpe [brut] en textes ordinaires et formules.
List<Morceau> decouperFormules(String brut) {
  final s = _sansCaracteresDeControle(brut);
  final res = <Morceau>[];
  var debut = 0; // début du texte ordinaire en attente
  var i = 0;
  while (i < s.length) {
    String? formule;
    var fin = i;
    final bloc = _bloc.matchAsPrefix(s, i);
    if (bloc != null) {
      formule = (bloc[1] ?? bloc[2] ?? bloc[3]!).trim();
      fin = bloc.end;
    } else if (s[i] == r'$' && (i == 0 || s[i - 1] != r'\')) {
      final j = s.indexOf(r'$', i + 1);
      if (j > i + 1) {
        final contenu = s.substring(i + 1, j);
        if (!contenu.contains('\n') && _estFormule(contenu)) {
          formule = contenu.trim();
          fin = j + 1;
        }
      }
    }
    if (formule == null || formule.isEmpty) {
      i++;
      continue;
    }
    if (i > debut) res.add(Morceau(s.substring(debut, i)));
    // Commandes à double barre (JSON échappé deux fois) : une seule.
    res.add(
      Morceau(
        formule.replaceAllMapped(
          RegExp(r'\\\\(?=[A-Za-z,;%{}])'),
          (_) => r'\',
        ),
        formule: true,
      ),
    );
    debut = i = fin;
  }
  if (debut < s.length) res.add(Morceau(s.substring(debut)));
  return res;
}

bool contientFormule(String s) => decouperFormules(s).any((m) => m.formule);

const Map<String, String> _symboles = {
  'times': '×',
  'cdot': '×',
  'div': '÷',
  'le': '≤',
  'leq': '≤',
  'ge': '≥',
  'geq': '≥',
  'lt': '<',
  'gt': '>',
  'ne': '≠',
  'neq': '≠',
  'approx': '≈',
  'to': '→',
  'rightarrow': '→',
};

final _symbole = RegExp(
  '[ \\t]*\\\\{1,2}(${_symboles.keys.join('|')})(?![A-Za-z])[ \\t]*',
);

/// Argument d'une commande : {…} sans accolades, ou un seul chiffre.
const _arg = r'\s*(?:\{([^{}]*)\}|(\d))';
final _fraction = RegExp('\\\\{1,2}[dtc]?frac$_arg$_arg');
final _racine = RegExp('\\\\{1,2}sqrt$_arg');
final _habillage = RegExp(
  r'\\{1,2}(?:text|textbf|mathrm|mathbf|mathit|operatorname)\s*\{([^{}]*)\}',
);

String _terme(String t) {
  final u = t.trim();
  return RegExp(r'[\s+\-×÷*/=]').hasMatch(u) ? '($u)' : u;
}

/// Commandes LaTeX remplacées par du texte simple (délimiteurs déjà retirés).
String _simplifier(String brut) {
  if (!brut.contains(r'\') &&
      !brut.contains('^') &&
      !brut.contains('{,}')) {
    return brut;
  }
  var s = brut
      .replaceAll(RegExp(r'\\{1,2}[()\[\]]'), '')
      .replaceAll(RegExp(r'\\{1,2}(?:left|right)(?![A-Za-z])'), '')
      .replaceAll(RegExp(r'\\{1,2}(?:[,;: ]|q?quad(?![A-Za-z]))'), ' ')
      .replaceAll(RegExp(r'\\{1,2}!'), '')
      .replaceAll(RegExp(r'\\{1,2}%'), '%')
      .replaceAll('{,}', ',')
      .replaceAll(RegExp(r'\^(?:\{2\}|2)'), '²')
      .replaceAll(RegExp(r'\^(?:\{3\}|3)'), '³')
      .replaceAllMapped(_symbole, (m) => ' ${_symboles[m[1]]} ')
      .replaceAllMapped(_habillage, (m) => m[1]!);
  // Les commandes les plus profondes d'abord.
  while (_fraction.hasMatch(s) || _racine.hasMatch(s)) {
    final texte = s.replaceAllMapped(
      _racine,
      (m) => '√${_terme(m[1] ?? m[2]!)}',
    );
    s = texte.replaceAllMapped(_fraction, (m) {
      // Nombre mixte : « 2\frac{1}{3} » se lit « 2 1/3 ».
      final mixte =
          m.start > 0 && RegExp(r'\d').hasMatch(texte[m.start - 1]) ? ' ' : '';
      return '$mixte${_terme(m[1] ?? m[2]!)}/${_terme(m[3] ?? m[4]!)}';
    });
  }
  return s;
}

/// Version en texte simple : « $\frac{4}{7}$ » devient « 4/7 ». Un texte sans
/// écriture LaTeX est rendu tel quel.
String texteAffiche(String brut) {
  if (!brut.contains(r'\') &&
      !brut.contains(r'$') &&
      !brut.contains('{,}') &&
      !brut.contains('\x0C') &&
      !brut.contains('\t')) {
    return brut;
  }
  final s = [
    for (final m in decouperFormules(brut))
      m.formule ? _simplifier(m.texte).trim() : _simplifier(m.texte),
  ].join();
  return s == brut ? brut : s.trim();
}

/// Marque posée sur chaque caractère.
const _marques = {
  'overline': '̅',
  'bar': '̅',
  'underline': '̲',
  'hat': '̂',
  'tilde': '̃',
  'dot': '̇',
  'cancel': '̶',
  'bcancel': '̶',
  'xcancel': '̶',
  'sout': '̶',
};

final _decoration = RegExp(
  '\\\\{1,2}(${_marques.keys.join('|')}|widehat|vec|overrightarrow|boxed|fbox)'
  r'(?![A-Za-z])\s*(?:\{([^{}]*)\}|([A-Za-z0-9]))',
);

const _signes = {'pi': 'π', 'theta': 'θ', 'triangle': '△', 'angle': '∠'};

/// Formule écrite en texte, quand elle n'est pas dessinée. Ne sert qu'à
/// l'affichage : la comparaison des réponses ne l'utilise pas.
String texteDeSecours(String formule) {
  var s = formule.replaceAll(RegExp(r'\^\s*(?:\{\\circ\}|\\circ)'), '°');
  String avant;
  do {
    avant = s;
    s = _simplifier(s).replaceAllMapped(_decoration, (m) {
      final x = m[2] ?? m[3]!;
      final marque = _marques[m[1]];
      if (marque != null) {
        return [for (final r in x.runes) String.fromCharCode(r) + marque].join();
      }
      return switch (m[1]) {
        'widehat' => x.length > 1 ? '∠$x' : '$x̂',
        'boxed' || 'fbox' => '[$x]',
        _ => '→$x',
      };
    });
  } while (s != avant);
  return s
      .replaceAllMapped(
        RegExp('\\\\{1,2}(${_signes.keys.join('|')})(?![A-Za-z])'),
        (m) => _signes[m[1]]!,
      )
      .trim();
}

/// Texte ordinaire (hors formule) à montrer, espaces conservés.
String texteHorsFormule(String s) => _simplifier(s);

/// Question à trous : une formule qui contient « [?] » ne peut pas être coupée,
/// elle est écrite en texte simple.
String sansTrouDansFormule(String question) {
  if (!question.contains('[?]') || !contientFormule(question)) return question;
  return [
    for (final m in decouperFormules(question))
      if (!m.formule)
        m.texte
      else if (m.texte.contains('[?]'))
        _simplifier(m.texte)
      else
        '\$${m.texte}\$',
  ].join();
}

/// Réponse prête à comparer : écriture simple, sans espaces dans « 4 / 7 ».
String reponseNormalisee(String s) => texteAffiche(
  s,
).trim().replaceAllMapped(RegExp(r'(\d)\s*/\s*(?=\d)'), (m) => '${m[1]}/');

/// Même réponse, majuscules ignorées (choix, ordre, paires, catégories).
bool memeReponse(String a, String b) =>
    reponseNormalisee(a).toUpperCase() == reponseNormalisee(b).toUpperCase();

/// JSON écrit par Gemini ou collé à la main : une commande LaTeX à barre simple
/// (« \frac », « \ne ») serait décodée en caractère de contrôle, ou refusée.
/// On double la barre. « \n » et « \t » suivis d'un mot ordinaire, et les
/// « \uXXXX », restent tels quels.
String reparerEchappementsLatex(String json) => json.replaceAllMapped(
  RegExp(
    r'\\\\|\\(?='
    // Retour arrière et saut de page n'existent pas dans un texte.
    r'[bf][A-Za-z]'
    r'|(?:ne|neq|notin|nabla|times|to|theta|triangle|tilde|tfrac'
    r'|text(?:bf|it|rm)?|right(?:arrow)?|rangle|rho)(?![A-Za-zÀ-ÿ])'
    r'|u(?![0-9a-fA-F]{4})'
    r'|[^"\\/bfnrtu])',
  ),
  (m) => m[0] == r'\\' ? m[0]! : r'\\',
);
