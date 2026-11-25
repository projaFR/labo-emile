import 'dart:async';

import 'package:confetti/confetti.dart';
import 'package:flutter/material.dart';

import '../logic/correction_logic.dart';
import '../logic/dictee_logic.dart';
import '../models/lesson_model.dart';
import '../services/memoire_service.dart';
import '../services/sound_service.dart';
import '../services/voix.dart';
import '../theme.dart';
import '../widgets/confetti_couche.dart';

/// Une séance de dictée : découvrir (regarder, cacher, écrire, vérifier),
/// dictée de mots, verbes ou dictée bilan blanche.
class DicteeSeanceScreen extends StatefulWidget {
  final DicteeModel dictee;
  final ActiviteDictee activite;
  final List<ItemDictee> items;
  final Voix voix;
  final ConfettiController? confetti;
  final VoidCallback onSuccess;
  final VoidCallback onFailure;

  /// Découverte : un mot (sa clé) vient d'être découvert.
  final void Function(String cle) onDecouvert;

  /// Séance finie avec [rates] mots ratés ; répond vrai si étoile.
  final bool Function(int rates) onTerminee;

  const DicteeSeanceScreen({
    super.key,
    required this.dictee,
    required this.activite,
    required this.items,
    required this.voix,
    this.confetti,
    required this.onSuccess,
    required this.onFailure,
    required this.onDecouvert,
    required this.onTerminee,
  });

  @override
  State<DicteeSeanceScreen> createState() => _DicteeSeanceScreenState();
}

enum _Ecran { debut, question, fin }

class _DicteeSeanceScreenState extends State<DicteeSeanceScreen> {
  final _champ = TextEditingController();
  final _focus = FocusNode();

  _Ecran _ecran = _Ecran.debut;
  int _index = 0;
  late SaisieDictee _saisie;

  /// Découverte : le mot est montré avant d'être caché.
  bool _regarde = false;

  /// null tant que la voix n'a pas été vérifiée.
  EtatVoix? _etatVoix;

  final List<String> _essais = [];
  bool _note = false;
  int _premierCoup = 0;
  int _deuxieme = 0;
  final List<String> _rates = [];
  bool _etoile = false;

  ItemDictee get _item => widget.items[_index];
  bool get _decouverte => widget.activite == ActiviteDictee.decouvrir;
  bool get _voixUtilisable => _etatVoix?.peutLire ?? false;

  @override
  void initState() {
    super.initState();
    widget.voix.verifier(widget.dictee.langue).then((e) {
      if (mounted) setState(() => _etatVoix = e);
    });
  }

  @override
  void dispose() {
    unawaited(widget.voix.arreter());
    _champ.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Appelé directement depuis un appui (exigé par Safari sur iPad).
  void _dire({bool lent = false}) {
    if (_etatVoix != null && !_voixUtilisable) return;
    widget.voix.dire(_item.aDire, widget.dictee.langue, lent: lent).then((e) {
      if (mounted && e != EtatVoix.ok && e != _etatVoix) {
        setState(() => _etatVoix = e);
      }
    });
  }

  void _preparer() {
    _saisie = SaisieDictee(_item.attendu);
    _regarde = _decouverte;
    _essais.clear();
    _envoye = null;
    _note = false;
    _champ.clear();
  }

  void _commencer() {
    setState(() {
      _ecran = _Ecran.question;
      _index = 0;
      _preparer();
    });
    _dire();
    _donnerFocus();
  }

  void _donnerFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_regarde) _focus.requestFocus();
    });
  }

  /// Phrase : le texte reste dans le champ, Émile corrige seulement la faute.
  bool get _phrase => _item.type == TypeItem.phrase;

  /// Dernier texte compté comme essai ou recopie.
  String? _envoye;

  void _verifier() {
    // Verbes : accepter aussi « tu admires » quand seul le verbe est demandé.
    final texte = saisieForme(_item, _champ.text);
    // Phrase renvoyée sans changement (double appui) : rien n'est compté.
    final norme = normaliserSaisie(texte).texte;
    if (_phrase && norme == _envoye) {
      _donnerFocus();
      return;
    }
    final evenement = _saisie.valider(texte);
    if (evenement == EvenementSaisie.ignore) {
      _donnerFocus();
      return;
    }
    if (evenement == EvenementSaisie.juste ||
        evenement == EvenementSaisie.aReessayer ||
        evenement == EvenementSaisie.aRecopier) {
      _essais.add(texte);
    }
    _envoye = norme;
    _noter();
    switch (evenement) {
      case EvenementSaisie.juste:
        SoundService().playSuccess();
        SoundService().hapticSuccess();
        widget.onSuccess();
      case EvenementSaisie.aReessayer:
        SoundService().playError();
        SoundService().hapticError();
        widget.onFailure(); // le combo descend d'un cran
      case EvenementSaisie.aRecopier || EvenementSaisie.recopieFausse:
        SoundService().playError();
        SoundService().hapticError();
      case EvenementSaisie.recopieJuste:
        SoundService().playSuccess();
      case EvenementSaisie.ignore:
        break;
    }
    setState(() {
      if (!_phrase) _champ.clear();
    });
    if (_saisie.phase != PhaseSaisie.termine) _donnerFocus();
  }

  /// Note le résultat dans la mémoire, une seule fois, dès qu'il est connu.
  void _noter() {
    final r = _saisie.reussite;
    if (r == null || _note) return;
    _note = true;
    switch (r) {
      case ReussiteSaisie.premierCoup:
        _premierCoup++;
      case ReussiteSaisie.deuxiemeEssai:
        _deuxieme++;
      case ReussiteSaisie.rate:
        _rates.add(_item.attendu);
    }
    final memoire = MemoireService();
    if (_item.type == TypeItem.phrase) {
      final resultats = resultatsMotsPhrase(
        widget.dictee,
        _item.attendu,
        _essais.first,
        _essais.length > 1 ? _essais[1] : null,
      );
      for (final e in resultats.entries) {
        unawaited(memoire.enregistrer(e.key, e.value));
      }
    } else if (_decouverte) {
      widget.onDecouvert(_item.cle);
      final res = resultatDecouverte(memoire.memoire.etat(_item.cle), r);
      if (res != null) unawaited(memoire.enregistrer(_item.cle, res));
    } else {
      unawaited(memoire.enregistrer(_item.cle, resultatMemoire(r)));
    }
  }

  void _suivant() {
    if (_index + 1 >= widget.items.length) {
      unawaited(widget.voix.arreter());
      final etoile = widget.onTerminee(_rates.length);
      setState(() {
        _etoile = etoile;
        _ecran = _Ecran.fin;
      });
      return;
    }
    setState(() {
      _index++;
      _preparer();
    });
    _dire();
    _donnerFocus();
  }

  // ── Affichage ────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: LaboPalette.paper,
      appBar: AppBar(
        title: Text(
          _ecran == _Ecran.question
              ? '${widget.activite.nom} · ${_index + 1} / ${widget.items.length}'
              : widget.activite.nom,
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            color: Colors.white,
            fontSize: 18,
          ),
        ),
        backgroundColor: Theme.of(context).colorScheme.primary,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: SafeArea(
        child: Stack(
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: switch (_ecran) {
                    _Ecran.debut => _debut(),
                    _Ecran.question => _question(),
                    _Ecran.fin => _fin(),
                  },
                ),
              ),
            ),
            if (widget.confetti != null)
              ConfettiCouche(controller: widget.confetti!),
          ],
        ),
      ),
    );
  }

  Widget _bouton(
    String texte,
    VoidCallback? action, {
    Key? key,
    Color couleur = LaboPalette.encre,
  }) => ElevatedButton(
    key: key,
    onPressed: action,
    style: ElevatedButton.styleFrom(
      minimumSize: const Size.fromHeight(56),
      backgroundColor: couleur,
      foregroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    child: Text(
      texte,
      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
    ),
  );

  Widget _encadre(Color couleur, List<Widget> enfants) => Container(
    padding: const EdgeInsets.all(14),
    margin: const EdgeInsets.only(bottom: 12),
    decoration: BoxDecoration(
      color: couleur.withValues(alpha: 0.10),
      borderRadius: LaboShape.card,
      border: Border.all(color: couleur.withValues(alpha: 0.5), width: 1.5),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: enfants,
    ),
  );

  Widget? _avisVoix() {
    final e = _etatVoix;
    if (e == null) return null;
    var message = messageVoix(e, widget.dictee.langue);
    if (message == null) return null;
    if (!widget.activite.demandeVoix && !e.peutLire) {
      message = '$message Tu peux quand même faire cette activité sans le son.';
    }
    return _encadre(LaboPalette.warn, [
      Text('🔇 $message', style: const TextStyle(fontSize: 15)),
    ]);
  }

  Widget _regle() => _encadre(LaboPalette.encre, [
    const Text(
      '📏 La règle de la semaine',
      style: TextStyle(fontWeight: FontWeight.bold, color: LaboPalette.ink),
    ),
    const SizedBox(height: 4),
    Text(widget.dictee.regle, style: const TextStyle(fontSize: 15)),
  ]);

  List<Widget> _debut() {
    final n = widget.items.length;
    final quoi = switch (widget.activite) {
      ActiviteDictee.bilan => '$n phrase${n > 1 ? 's' : ''}',
      ActiviteDictee.verbes => '$n forme${n > 1 ? 's' : ''} de verbes',
      _ => '$n mot${n > 1 ? 's' : ''}',
    };
    final consigne = switch (widget.activite) {
      ActiviteDictee.decouvrir =>
        'Regarde bien le mot, cache-le, écris-le, puis vérifie.',
      ActiviteDictee.mots => 'Écoute le mot, puis écris-le.',
      ActiviteDictee.verbes => 'Complète la phrase avec le verbe au présent.',
      ActiviteDictee.bilan => 'Écoute la phrase, puis écris-la en entier.',
    };
    final pret = !widget.activite.demandeVoix || (_etatVoix?.peutLire ?? false);
    final avis = _avisVoix();
    return [
      Text(
        '${widget.activite.icone} $quoi',
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 26,
          fontWeight: FontWeight.w900,
          color: LaboPalette.ink,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        consigne,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 17),
      ),
      const SizedBox(height: 16),
      if (widget.dictee.regle.isNotEmpty) _regle(),
      ?avis,
      if (widget.activite.demandeVoix && _etatVoix == null)
        const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: Text('Je prépare la voix…', textAlign: TextAlign.center),
        ),
      if (pret)
        _bouton('Commencer', _commencer)
      else if (_etatVoix != null)
        _bouton('Revenir', () => Navigator.pop(context)),
    ];
  }

  Widget _boutonsEcoute() => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            key: const Key('reecouter'),
            onPressed: _dire,
            icon: const Icon(Icons.volume_up),
            label: Text(_decouverte && _regarde ? 'Écouter' : 'Réécouter'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => _dire(lent: true),
            icon: const Text('🐢', style: TextStyle(fontSize: 18)),
            label: const Text('Doucement'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
            ),
          ),
        ),
      ],
    ),
  );

  /// Texte avec les endroits à regarder surlignés.
  Widget _surligne(List<Segment> segments, {required bool bonTexte, Key? key}) {
    final taille = _item.type == TypeItem.phrase ? 21.0 : 30.0;
    return Text.rich(
      TextSpan(
        children: [
          for (final s in segments)
            TextSpan(
              text: s.texte,
              style: s.marque == Marque.juste
                  ? null
                  : TextStyle(
                      color: Colors.white,
                      backgroundColor: bonTexte
                          ? Colors.green.shade700
                          : (s.marque == Marque.manque
                                ? Colors.orange.shade800
                                : Colors.red.shade600),
                    ),
            ),
        ],
      ),
      key: key,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: taille,
        fontWeight: FontWeight.w700,
        color: LaboPalette.ink,
        height: 1.4,
      ),
    );
  }

  Widget _saisieTexte() => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      key: const Key('saisie_dictee'),
      controller: _champ,
      focusNode: _focus,
      // Aucune aide du clavier : c'est Émile qui écrit.
      autocorrect: false,
      enableSuggestions: false,
      spellCheckConfiguration: const SpellCheckConfiguration.disabled(),
      smartDashesType: SmartDashesType.disabled,
      smartQuotesType: SmartQuotesType.disabled,
      textCapitalization: TextCapitalization.none,
      autofillHints: const [],
      keyboardType: TextInputType.text,
      textInputAction: TextInputAction.done,
      minLines: 1,
      maxLines: _item.type == TypeItem.phrase ? 3 : 1,
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: _item.type == TypeItem.phrase ? 20 : 26),
      decoration: const InputDecoration(
        border: OutlineInputBorder(),
        filled: true,
        fillColor: Colors.white,
        hintText: 'Écris ici',
      ),
      // Garder le clavier ouvert après « OK ».
      onEditingComplete: () {},
      onSubmitted: (_) => _verifier(),
    ),
  );

  Widget _phraseATrou() => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(
      '${_item.avant}______${_item.apres}',
      textAlign: TextAlign.center,
      style: const TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: LaboPalette.ink,
      ),
    ),
  );

  List<Widget> _question() {
    final phase = _saisie.phase;
    final correction = _saisie.derniere;
    final avis = _avisVoix();
    final entete = <Widget>[
      ?avis,
      if (widget.activite == ActiviteDictee.verbes &&
          widget.dictee.regle.isNotEmpty)
        _regle(),
      if (_item.ancien)
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text(
            '🔁 Un mot d\'une autre semaine',
            textAlign: TextAlign.center,
          ),
        ),
    ];

    if (_regarde) {
      return [
        ...entete,
        Text(
          phase == PhaseSaisie.essai1 ? '👀 Regarde bien' : '👀 Regarde encore',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 18),
        ),
        const SizedBox(height: 20),
        Text(
          _item.attendu,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 38,
            fontWeight: FontWeight.w900,
            color: LaboPalette.ink,
          ),
        ),
        const SizedBox(height: 24),
        _boutonsEcoute(),
        _bouton('Je le cache et j\'écris', () {
          setState(() => _regarde = false);
          _donnerFocus();
        }),
      ];
    }

    return [
      ...entete,
      Text(
        _phrase &&
                (phase == PhaseSaisie.essai2 || phase == PhaseSaisie.recopie)
            ? 'Corrige la faute dans ta phrase.'
            : phase == PhaseSaisie.recopie
            ? 'Réécris-le juste'
            : (_decouverte ? 'Écris le mot de mémoire.' : _item.consigne),
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 12),
      _boutonsEcoute(),
      if (_item.type == TypeItem.forme && phase != PhaseSaisie.termine)
        _phraseATrou(),
      if (phase == PhaseSaisie.essai2 && correction != null)
        _encadre(LaboPalette.warn, [
          const Text(
            'Presque ! Voici ce que tu as écrit :',
            textAlign: TextAlign.center,
          ),
          _surligne(
            correction.saisi,
            bonTexte: false,
            key: const Key('faute_surlignee'),
          ),
          const SizedBox(height: 6),
          Text('💡 ${_item.indice}', textAlign: TextAlign.center),
        ]),
      if (phase == PhaseSaisie.recopie && correction != null) ...[
        _encadre(LaboPalette.warn, [
          const Text('Tu as écrit :', textAlign: TextAlign.center),
          _surligne(correction.saisi, bonTexte: false),
        ]),
        _encadre(LaboPalette.good, [
          const Text('Le bon texte :', textAlign: TextAlign.center),
          _surligne(
            correction.attendu,
            bonTexte: true,
            key: const Key('bon_texte'),
          ),
        ]),
      ],
      if (phase == PhaseSaisie.termine) ...[
        _encadre(LaboPalette.good, [
          Text(
            switch (_saisie.reussite!) {
              ReussiteSaisie.premierCoup => '✅ Bravo, tout juste !',
              ReussiteSaisie.deuxiemeEssai => '✅ Bravo, tu as corrigé !',
              ReussiteSaisie.rate => '👍 Tu le reverras bientôt.',
            },
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Text(
            _item.type == TypeItem.forme
                ? '${_item.avant}${_item.attendu}${_item.apres}'
                : _item.attendu,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
          ),
        ]),
        _bouton(
          _index + 1 >= widget.items.length ? 'Voir le résultat' : 'Suivant',
          _suivant,
          couleur: Colors.green.shade700,
        ),
      ] else ...[
        _saisieTexte(),
        _bouton('Vérifier', _verifier),
        if (_decouverte && phase == PhaseSaisie.essai2) ...[
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => setState(() => _regarde = true),
            child: const Text('👀 Regarder encore'),
          ),
        ],
        if (_saisie.peutPasser) ...[
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => setState(_saisie.passer),
            child: const Text('Continuer, on le reverra'),
          ),
        ],
      ],
    ];
  }

  List<Widget> _fin() => [
    const Text(
      '🎉',
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 56),
    ),
    const Text(
      'Séance terminée, bravo !',
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
    ),
    const SizedBox(height: 12),
    Text(
      'Du premier coup : $_premierCoup\nAu 2e essai : $_deuxieme',
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 17),
    ),
    const SizedBox(height: 12),
    if (_etoile)
      const Padding(
        padding: EdgeInsets.only(bottom: 12),
        child: Text(
          '⭐ Étoile gagnée !',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
      ),
    if (_rates.isNotEmpty)
      _encadre(LaboPalette.encre, [
        const Text(
          'À revoir bientôt :',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        for (final r in _rates)
          Text('• $r', style: const TextStyle(fontSize: 17)),
      ]),
    _bouton('Terminer', () => Navigator.pop(context)),
  ];
}
