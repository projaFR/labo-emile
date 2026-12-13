import 'package:flutter/material.dart';

import '../logic/chasse_fautes_logic.dart';
import '../logic/chasse_jeu_logic.dart';
import '../logic/dictee_cahier_logic.dart' show nettoyerMot;
import '../services/sound_service.dart';
import '../theme.dart';

/// Le cœur de la chasse aux fautes (sans barre de titre), utilisé par l'étape 5
/// de la dictée, par le module seul et par la Révision du jour.
///
/// Jamais de clavier : Émile touche le mot qu'il croit faux, puis choisit la
/// bonne orthographe parmi 2 ou 3 propositions. Un mot juste touché donne un
/// retour doux, sans pénalité lourde.
class ChasseFautesPanneau extends StatefulWidget {
  final ChasseFautes chasse;

  /// « Continuer » : la chasse est finie (réussie ou non).
  final VoidCallback onFin;

  /// Texte du bouton de sortie.
  final String texteContinuer;

  const ChasseFautesPanneau({
    super.key,
    required this.chasse,
    required this.onFin,
    this.texteContinuer = 'Continuer',
  });

  @override
  State<ChasseFautesPanneau> createState() => _ChasseFautesPanneauState();
}

class _ChasseFautesPanneauState extends State<ChasseFautesPanneau> {
  String? _message;
  bool _messageBon = false;

  ChasseFautes get _c => widget.chasse;

  void _dire(String m, {bool bon = false}) {
    setState(() {
      _message = m;
      _messageBon = bon;
    });
  }

  void _toucher(int p, int m) {
    switch (_c.toucher(p, m)) {
      case Touche.motJuste:
        _dire('Ce mot est bien écrit ✓ Cherche encore !');
      case Touche.faute:
        _choisir(_c.texte.fauteA(p, m)!);
      case Touche.dejaCorrigee:
        _dire('Celle-là, tu l\'as déjà corrigée.', bon: true);
      case Touche.fini:
        break;
    }
  }

  Future<void> _choisir(Faute f) async {
    final essayes = <String>{};
    String? aide;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: LaboPalette.paper,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, majFeuille) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Comment faut-il écrire ce mot ?',
                  key: Key('chasse_choix_titre'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: LaboPalette.ink,
                  ),
                ),
                if (aide != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      aide!,
                      key: const Key('chasse_choix_aide'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 16,
                        color: Colors.deepOrange.shade700,
                      ),
                    ),
                  ),
                for (final (i, x) in f.choix.indexed)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: ElevatedButton(
                      key: Key('chasse_choix_$i'),
                      onPressed: essayes.contains(x)
                          ? null
                          : () {
                              if (_c.choisir(f, x)) {
                                SoundService().playSuccess();
                                Navigator.of(ctx).pop();
                              } else {
                                SoundService().playError();
                                majFeuille(() {
                                  essayes.add(x);
                                  aide = 'Pas celle-là, essaie encore.';
                                });
                              }
                            },
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size.fromHeight(64),
                        backgroundColor: Colors.white,
                        foregroundColor: LaboPalette.ink,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(28),
                          side: BorderSide(
                            color: Colors.grey.shade400,
                            width: 2,
                          ),
                        ),
                      ),
                      child: Text(
                        x,
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (_c.estCorrigee(f)) {
      _dire(
        _c.toutesTrouvees
            ? 'Bravo, tu as trouvé toutes les fautes !'
            : 'Bravo, c\'est corrigé !',
        bon: true,
      );
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final fini = _c.terminee;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _entete(),
        const SizedBox(height: 8),
        Container(
          key: const Key('chasse_texte'),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.grey.shade300, width: 2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var p = 0; p < _c.texte.affiches.length; p++)
                Padding(
                  padding: EdgeInsets.only(
                    bottom: p + 1 < _c.texte.affiches.length ? 14 : 0,
                  ),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 8,
                    children: [
                      for (var m = 0; m < _c.texte.affiches[p].length; m++)
                        _puce(p, m),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (_message != null && !fini)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              _message!,
              key: const Key('chasse_message'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: _messageBon ? LaboPalette.good : LaboPalette.muted,
              ),
            ),
          ),
        if (!fini) ..._boutons() else ..._bilan(),
      ],
    );
  }

  Widget _entete() {
    final n = _c.nbFautes;
    final consigne = _c.niveau == 1
        ? (n == 1
              ? 'Il y a 1 faute dans ce texte. Trouve-la !'
              : 'Il y a $n fautes dans ce texte. Trouve-les !')
        : 'Il y a des fautes dans ce texte. Trouve-les toutes !';
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            consigne,
            key: const Key('chasse_consigne'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: LaboPalette.ink,
            ),
          ),
        ),
        Text(
          _c.niveau == 1
              ? '🔍 Trouvées : ${_c.nbTrouvees} sur $n'
              : '🔍 Trouvées : ${_c.nbTrouvees}',
          key: const Key('chasse_compteur'),
          style: const TextStyle(color: LaboPalette.muted, fontSize: 16),
        ),
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text(
            'Touche le mot que tu crois faux.',
            style: TextStyle(color: LaboPalette.muted, fontSize: 15),
          ),
        ),
      ],
    );
  }

  Widget _puce(int p, int m) {
    final mot = _c.texte.affiches[p][m];
    final f = _c.texte.fauteA(p, m);
    final touchable = nettoyerMot(mot).isNotEmpty && !_c.terminee;
    final corrigee = f != null && _c.estCorrigee(f);
    final montree = f != null && _c.terminee && !corrigee;
    final original = _c.texte.originaux[p][m];
    final texte = corrigee ? original : mot;
    return InkWell(
      key: Key('chasse_mot_${p}_$m'),
      borderRadius: BorderRadius.circular(14),
      onTap: touchable ? () => _toucher(p, m) : null,
      child: Container(
        constraints: const BoxConstraints(minHeight: 52, minWidth: 40),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: corrigee
              ? const Color(0xFFC8E6C9)
              : montree
              ? const Color(0xFFFFE0B2)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          border: corrigee
              ? Border.all(color: Colors.green.shade700, width: 2)
              : montree
              ? Border.all(color: Colors.deepOrange.shade700, width: 2)
              : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              texte,
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                color: corrigee ? Colors.green.shade900 : LaboPalette.ink,
                decoration: montree ? TextDecoration.lineThrough : null,
              ),
            ),
            if (montree)
              Text(
                original,
                key: Key('chasse_solution_${p}_$m'),
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: Colors.green.shade800,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _bouton(
    String cle,
    String texte,
    VoidCallback onTap, {
    bool clair = false,
  }) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: ElevatedButton(
      key: Key(cle),
      onPressed: onTap,
      style: ElevatedButton.styleFrom(
        minimumSize: Size.fromHeight(clair ? 56 : 68),
        backgroundColor: clair ? Colors.white : LaboPalette.good,
        foregroundColor: clair ? LaboPalette.ink : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(32),
          side: clair
              ? BorderSide(color: Colors.grey.shade400, width: 2)
              : BorderSide.none,
        ),
      ),
      child: Text(
        texte,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: clair ? 18 : 22,
          fontWeight: FontWeight.bold,
        ),
      ),
    ),
  );

  List<Widget> _boutons() => [
    if (_c.niveau == 2)
      _bouton('chasse_fini', 'J\'ai fini ✓', () {
        _c.jaiFini();
        setState(() {});
      }),
    _bouton(
      'chasse_abandon',
      _c.niveau == 2 ? 'Montre-moi les fautes' : 'J\'abandonne, montre-moi',
      () {
        _c.abandonner();
        setState(() {});
      },
      clair: true,
    ),
  ];

  List<Widget> _bilan() {
    final restantes = _c.restantes;
    final String titre;
    if (_c.reussie) {
      titre = '🎉 Bravo, tu as trouvé toutes les fautes !';
    } else if (_c.toutesTrouvees) {
      titre = _c.mauvaisChoix > kMauvaisChoixMax
          ? 'Toutes les fautes sont corrigées ! Pour l\'étoile, il faut '
                'moins d\'hésitations. Tu peux recommencer.'
          : 'Toutes les fautes sont corrigées ! Pour l\'étoile, touche moins '
                'de mots justes.';
    } else if (restantes.isEmpty) {
      titre = 'C\'est fini.';
    } else {
      final n = restantes.length;
      titre = n == 1
          ? 'Voici la faute que tu n\'avais pas trouvée (en orange).'
          : 'Voici les $n fautes que tu n\'avais pas trouvées (en orange).';
    }
    return [
      Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Text(
          titre,
          key: const Key('chasse_bilan'),
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: LaboPalette.ink,
          ),
        ),
      ),
      _bouton('chasse_continuer', widget.texteContinuer, widget.onFin),
    ];
  }
}

/// Module seul : une chasse aux fautes sur le texte d'une dictée.
class ChasseFautesScreen extends StatefulWidget {
  final String titre;
  final TexteAvecFautes texte;
  final int niveau;

  /// Appelé une fois, quand la chasse est finie et qu'Émile continue.
  final void Function(ChasseFautes chasse) onTerminee;

  const ChasseFautesScreen({
    super.key,
    required this.titre,
    required this.texte,
    required this.niveau,
    required this.onTerminee,
  });

  @override
  State<ChasseFautesScreen> createState() => _ChasseFautesScreenState();
}

class _ChasseFautesScreenState extends State<ChasseFautesScreen> {
  late final ChasseFautes _chasse = ChasseFautes(
    widget.texte,
    niveau: widget.niveau,
  );
  bool _rendu = false;

  void _fin() {
    if (_rendu) return;
    _rendu = true;
    widget.onTerminee(_chasse);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => _CadreChasse(
    titre: 'Chasse aux fautes · niveau ${widget.niveau}',
    enfant: ChasseFautesPanneau(
      chasse: _chasse,
      onFin: _fin,
      texteContinuer: 'Terminer',
    ),
  );
}

/// Révision du jour : une petite chasse (une phrase, une faute) par mot rouge.
class ChasseMotsRougesScreen extends StatefulWidget {
  final List<(MotRougeDu, TexteAvecFautes)> chasses;

  /// Résultat d'un mot rouge : retrouvé et corrigé du premier coup, ou non.
  final void Function(MotRougeDu mot, bool reussi) onResultat;

  const ChasseMotsRougesScreen({
    super.key,
    required this.chasses,
    required this.onResultat,
  });

  @override
  State<ChasseMotsRougesScreen> createState() => _ChasseMotsRougesScreenState();
}

class _ChasseMotsRougesScreenState extends State<ChasseMotsRougesScreen> {
  int _i = 0;
  int _reussis = 0;
  ChasseFautes? _chasse;

  ChasseFautes _courante() =>
      _chasse ??= ChasseFautes(widget.chasses[_i].$2, niveau: 1);

  void _suivante() {
    final c = _courante();
    final reussi =
        c.reussie && c.resultatsParFaute.every((r) => r.$2) && !c.abandonnee;
    widget.onResultat(widget.chasses[_i].$1, reussi);
    if (reussi) _reussis++;
    setState(() {
      _i++;
      _chasse = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final fini = _i >= widget.chasses.length;
    return _CadreChasse(
      titre: fini
          ? 'Mots rouges'
          : 'Mot rouge ${_i + 1} sur ${widget.chasses.length}',
      enfant: fini
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 20),
                const Text(
                  '🎉',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 64),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    '$_reussis mot${_reussis > 1 ? 's' : ''} retrouvé'
                    '${_reussis > 1 ? 's' : ''} du premier coup sur '
                    '${widget.chasses.length}.',
                    key: const Key('chasse_rouges_bilan'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: LaboPalette.ink,
                    ),
                  ),
                ),
                ElevatedButton(
                  key: const Key('chasse_rouges_terminer'),
                  onPressed: () => Navigator.of(context).pop(),
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size.fromHeight(68),
                    backgroundColor: LaboPalette.good,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(32),
                    ),
                  ),
                  child: const Text(
                    'Terminer',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            )
          : ChasseFautesPanneau(
              key: ValueKey(_i),
              chasse: _courante(),
              onFin: _suivante,
              texteContinuer: _i + 1 < widget.chasses.length
                  ? 'Mot suivant ➡️'
                  : 'Terminer',
            ),
    );
  }
}

class _CadreChasse extends StatelessWidget {
  final String titre;
  final Widget enfant;
  const _CadreChasse({required this.titre, required this.enfant});

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: LaboPalette.paper,
    appBar: AppBar(
      title: Text(
        titre,
        style: const TextStyle(
          fontWeight: FontWeight.bold,
          color: Colors.white,
        ),
      ),
      backgroundColor: Theme.of(context).colorScheme.primary,
      iconTheme: const IconThemeData(color: Colors.white),
      centerTitle: true,
    ),
    body: SafeArea(
      top: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: enfant,
          ),
        ),
      ),
    ),
  );
}
