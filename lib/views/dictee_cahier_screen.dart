import 'dart:async';

import 'package:flutter/material.dart';

import '../logic/chasse_fautes_logic.dart';
import '../logic/chasse_jeu_logic.dart';
import '../logic/dictee_cahier_logic.dart';
import '../logic/dictee_medailles_logic.dart';
import '../logic/texte_maths.dart';
import '../models/lesson_model.dart';
import '../services/sound_service.dart';
import '../services/voix.dart';
import '../services/voix_base.dart';
import '../theme.dart';
import '../widgets/medailles_dictee.dart';
import 'chasse_fautes_screen.dart';
import 'papa_verifie_screen.dart';
import 'pin_gate.dart';

/// Séance de dictée sur cahier : Émile écrit à la main, l'appli dicte. Aucun
/// champ de saisie, aucun clavier, et le texte n'est jamais montré pendant la
/// dictée. Étapes : mots difficiles, dictée, je me relis, je me corrige, chasse aux fautes.
class DicteeCahierScreen extends StatefulWidget {
  final DicteeModel dictee;
  final String titre;
  final List<MotDictee> motsPieges;
  final Voix voix;

  /// Une étoile vient d'être gagnée (0 : dictée écrite, 1 : correction faite,
  /// 2 : chasse aux fautes réussie).
  final void Function(int etoile) onEtoile;

  /// La correction est marquée : mots rouges (sans doublon) et mots difficiles
  /// ratés à l'étape 1. Appelé une seule fois par séance.
  final void Function(List<String> rouges, List<String> difficiles) onRouges;

  /// La chasse de l'étape 5 est finie (réussie ou non) : la chasse et les mots
  /// rouges de la séance (pour noter ceux qui ont été retrouvés).
  final void Function(ChasseFautes chasse, List<String> rouges)? onChasse;

  /// Graine des fautes inventées (l'heure si absente ; fixée dans les tests).
  final int? graine;

  /// Étoiles déjà gagnées (pour l'écran final).
  final List<bool> etoilesAvant;

  /// Médailles de la dictée avant la séance (pour montrer les nouvelles).
  final MedaillesDictee medaillesAvant;

  /// La séance est finie : les médailles de la dictée avec les étoiles de la
  /// séance (calculées et enregistrées par l'appelant). Sans lui, pas de
  /// médailles à l'écran final.
  final MedaillesDictee Function(List<bool> etoiles)? medaillesFin;

  /// « Papa vérifie » (facultatif) : les mots rouges corrigés par le parent ;
  /// rend les médailles à jour. Sans lui, le bouton n'est pas montré.
  final Future<MedaillesDictee> Function(List<String> rouges)? onPapaVerifie;

  /// Demande le code parent (celui de l'Espace Parent par défaut).
  final Future<bool> Function(BuildContext context)? demanderCode;

  const DicteeCahierScreen({
    super.key,
    required this.dictee,
    required this.titre,
    required this.motsPieges,
    required this.voix,
    required this.onEtoile,
    required this.onRouges,
    this.onChasse,
    this.graine,
    this.etoilesAvant = const [false, false, false],
    this.medaillesAvant = const MedaillesDictee(),
    this.medaillesFin,
    this.onPapaVerifie,
    this.demanderCode,
  });

  @override
  State<DicteeCahierScreen> createState() => _DicteeCahierScreenState();
}

class _DicteeCahierScreenState extends State<DicteeCahierScreen> {
  late final SeanceCahier _s = SeanceCahier(
    motsPieges: widget.motsPieges,
    phrases: phrasesDeLaDictee(widget.dictee),
  );

  bool _commence = false;
  EtatVoix? _etatVoix;

  /// Étape 1 : 0 je regarde, 1 je cache et j'écris, 2 je vérifie.
  int _phaseMot = 0;

  /// Étape 2 : le texte entier a déjà été lu, la dictée a commencé.
  bool _texteEcoute = false;
  bool _dicteeEnCours = false;

  /// Étape 3 : la relecture du texte est passée, les questions commencent.
  bool _relu = false;

  bool _rougesEnvoyes = false;

  /// Écran final : médailles (calculées une fois) et mots rouges corrigés par
  /// « Papa vérifie ».
  MedaillesDictee? _medaillesFin;
  List<String>? _rougesPapa;

  /// Étape 5 : la chasse aux fautes (fabriquée une fois la correction faite).
  ChasseFautes? _chasse;

  bool get _voixUtilisable => _etatVoix?.peutLire ?? false;
  String get _langue => widget.dictee.langue;

  @override
  void initState() {
    super.initState();
    widget.voix.verifier(_langue).then((e) {
      if (mounted) setState(() => _etatVoix = e);
    });
  }

  @override
  void dispose() {
    unawaited(widget.voix.arreter());
    super.dispose();
  }

  /// Appelé directement depuis un appui (exigé par Safari sur iPad).
  void _dire(String texte, {bool lent = false}) {
    if (_etatVoix != null && !_voixUtilisable) return;
    widget.voix.dire(texteAffiche(texte), _langue, lent: lent).then((e) {
      if (mounted && e != EtatVoix.ok && e != _etatVoix) {
        setState(() => _etatVoix = e);
      }
    });
  }

  String get _texteEntier => _s.phrases.join(' ');

  void _maj(VoidCallback f) => setState(f);

  void _suivantDictee() {
    final avant = _s.etoile1;
    _s.dicterSuivant();
    if (!avant && _s.etoile1) {
      SoundService().playSuccess();
      widget.onEtoile(0);
    }
    if (_s.etape == EtapeCahier.dictee) {
      _dire(_s.groupeCourant);
    } else {
      unawaited(widget.voix.arreter());
    }
    _maj(() {});
  }

  void _phraseSuivanteCorrection() {
    _s.phraseCorrectionSuivante();
    if (_s.etape != EtapeCahier.correction) _envoyerRouges();
    if (_s.correctionFaite) _etoileCorrection();
    _maj(() {});
  }

  /// La correction est faite : place à la chasse aux fautes, sur le texte de
  /// SA dictée, en priorité sur ses mots rouges et ses mots difficiles ratés.
  void _versLaChasse() {
    if (_chasse != null) return;
    final t = fabriquerFautes(
      _s.phrases,
      seed: widget.graine ?? DateTime.now().millisecondsSinceEpoch,
      rouges: _s.rouges,
      difficiles: _s.motsRates,
      motsRegle: motsDeLaRegle(widget.dictee),
      regle: widget.dictee.regle,
    );
    if (t.fautes.isEmpty) return; // pas de faute sûre : la séance finit là
    _chasse = ChasseFautes(t);
    _s.passerALaChasse();
  }

  void _chasseFinie() {
    final c = _chasse!;
    _s.chasseTerminee(reussie: c.reussie);
    widget.onChasse?.call(c, _s.rouges);
    if (c.reussie) {
      SoundService().playSuccess();
      widget.onEtoile(2);
    }
    _maj(() {});
  }

  void _envoyerRouges() {
    if (_rougesEnvoyes) return;
    _rougesEnvoyes = true;
    widget.onRouges(_s.rouges, List.of(_s.motsRates));
  }

  void _etoileCorrection() {
    SoundService().playSuccess();
    widget.onEtoile(1);
    _versLaChasse();
  }

  // ── Mise en page ─────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: LaboPalette.paper,
      appBar: AppBar(
        title: Text(
          _titreEtape(),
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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: _corps(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _titreEtape() {
    if (!_commence) return 'Dictée sur cahier';
    return switch (_s.etape) {
      EtapeCahier.mots => '1. Mots difficiles',
      EtapeCahier.dictee => '2. La dictée',
      EtapeCahier.relecture => '3. Je me relis',
      EtapeCahier.correction || EtapeCahier.aReecrire => '4. Je me corrige',
      EtapeCahier.chasse => '5. Chasse aux fautes',
      EtapeCahier.fin => 'Bravo !',
    };
  }

  List<Widget> _corps() {
    if (!_commence) return _accueil();
    return switch (_s.etape) {
      EtapeCahier.mots => _etapeMots(),
      EtapeCahier.dictee => _etapeDictee(),
      EtapeCahier.relecture => _etapeRelecture(),
      EtapeCahier.correction => _etapeCorrection(),
      EtapeCahier.aReecrire => _etapeReecrire(),
      EtapeCahier.chasse => _etapeChasse(),
      EtapeCahier.fin => _fin(),
    };
  }

  Widget _gros(
    String cle,
    String texte,
    VoidCallback? onTap, {
    Color? couleur,
    bool clair = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: ElevatedButton(
        key: Key(cle),
        onPressed: onTap,
        style: ElevatedButton.styleFrom(
          minimumSize: const Size.fromHeight(68),
          backgroundColor: clair ? Colors.white : (couleur ?? LaboPalette.good),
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
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }

  Widget _consigne(String t, {double taille = 20}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Text(
      t,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: taille,
        fontWeight: FontWeight.w600,
        color: LaboPalette.ink,
      ),
    ),
  );

  Widget _grosMot(String mot, {Color couleur = LaboPalette.ink}) => Container(
    margin: const EdgeInsets.symmetric(vertical: 14),
    padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 12),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: Colors.grey.shade300, width: 2),
    ),
    child: Text(
      mot,
      key: const Key('cahier_mot_affiche'),
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 42,
        fontWeight: FontWeight.w900,
        color: couleur,
      ),
    ),
  );

  Widget _progression(String t) => Text(
    t,
    textAlign: TextAlign.center,
    style: const TextStyle(color: LaboPalette.muted, fontSize: 15),
  );

  Widget _avertissementVoix() {
    final m = _etatVoix == null ? null : messageVoix(_etatVoix!, _langue);
    if (m == null) return const SizedBox.shrink();
    return Container(
      key: const Key('cahier_message_voix'),
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF3E0),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(m, style: const TextStyle(fontSize: 16)),
    );
  }

  // ── Accueil de la séance ─────────────────────────────────────────────────
  List<Widget> _accueil() => [
    const Text(
      '📓✏️',
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 64),
    ),
    _consigne(widget.titre, taille: 22),
    _consigne('Prends ton cahier et ton crayon.'),
    _consigne('Je dicte, tu écris à la main, puis tu te corriges.', taille: 17),
    _gros('cahier_commencer', 'C\'est parti', () {
      _maj(() => _commence = true);
    }),
  ];

  // ── Étape 1 : mots difficiles ────────────────────────────────────────────
  List<Widget> _etapeMots() {
    final mot = _s.motCourant.mot;
    return [
      _progression('Mot ${_s.indexMot + 1} sur ${_s.motsPieges.length}'),
      switch (_phaseMot) {
        0 => _consigne('1. Je regarde bien le mot.'),
        1 => _consigne('2. Je cache le mot et je l\'écris sur mon cahier.'),
        _ => _consigne('3. Je vérifie : est-il bien écrit ?'),
      },
      if (_phaseMot == 1)
        Container(
          key: const Key('cahier_mot_cache'),
          margin: const EdgeInsets.symmetric(vertical: 14),
          padding: const EdgeInsets.symmetric(vertical: 28),
          decoration: BoxDecoration(
            color: Colors.grey.shade300,
            borderRadius: BorderRadius.circular(24),
          ),
          child: const Text(
            '🙈',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 48),
          ),
        )
      else
        _grosMot(mot),
      if (_phaseMot == 0) ...[
        if (_voixUtilisable)
          _gros(
            'cahier_ecouter_mot',
            '🔊 Écouter',
            () => _dire(mot),
            clair: true,
          ),
        _gros('cahier_vu', 'Je l\'ai bien regardé', () {
          _maj(() => _phaseMot = 1);
        }),
      ] else if (_phaseMot == 1)
        _gros('cahier_ecrit', 'J\'ai écrit', () {
          _maj(() => _phaseMot = 2);
        })
      else ...[
        _gros('cahier_mot_ok', '✓ C\'est juste', () => _repondreMot(true)),
        _gros(
          'cahier_mot_ko',
          '✗ Il y a une faute',
          () => _repondreMot(false),
          couleur: Colors.deepOrange,
        ),
      ],
    ];
  }

  void _repondreMot(bool juste) {
    _s.repondreMot(juste: juste);
    _maj(() => _phaseMot = 0);
  }

  // ── Étape 2 : la dictée ──────────────────────────────────────────────────
  List<Widget> _etapeDictee() {
    if (!_dicteeEnCours) {
      return [
        _consigne('D\'abord, j\'écoute tout le texte.'),
        _avertissementVoix(),
        _gros(
          'cahier_ecouter_texte',
          _texteEcoute ? '🔊 Écouter encore' : '🔊 Écouter le texte',
          _etatVoix != null && !_voixUtilisable
              ? null
              : () {
                  _dire(_texteEntier);
                  _maj(() => _texteEcoute = true);
                },
          clair: _texteEcoute,
        ),
        if (_texteEcoute)
          _gros('cahier_commencer_dictee', '✏️ Je commence à écrire', () {
            _maj(() => _dicteeEnCours = true);
            _dire(_s.groupeCourant);
          }),
      ];
    }
    return [
      _progression('Phrase ${_s.phrase + 1} sur ${_s.phrases.length}'),
      const SizedBox(height: 18),
      const Text(
        '👂✏️',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 72),
      ),
      _consigne('J\'écoute et j\'écris sur mon cahier.'),
      _avertissementVoix(),
      _gros(
        'cahier_repeter',
        '🔁 Répéter',
        () => _dire(_s.groupeCourant),
        clair: true,
      ),
      _gros(
        'cahier_lent',
        '🐢 Plus lentement',
        () => _dire(_s.groupeCourant, lent: true),
        clair: true,
      ),
      _gros('cahier_suivant', '➡️ Suivant', _suivantDictee),
      const SizedBox(height: 14),
      _consigne('Majuscule ? Point ?', taille: 15),
    ];
  }

  // ── Étape 3 : je me relis ────────────────────────────────────────────────
  List<Widget> _etapeRelecture() {
    if (!_relu) {
      return [
        const Text(
          '👀',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 64),
        ),
        _consigne('Je relis ma dictée sur mon cahier, pendant que j\'écoute.'),
        _avertissementVoix(),
        _gros(
          'cahier_relire',
          '🔊 Écouter le texte',
          _etatVoix != null && !_voixUtilisable
              ? null
              : () => _dire(_texteEntier),
          clair: true,
        ),
        _gros('cahier_relu', 'J\'ai relu', () => _maj(() => _relu = true)),
      ];
    }
    return [
      _progression(
        'Question ${_s.question + 1} sur ${kQuestionsRelecture.length}',
      ),
      const SizedBox(height: 10),
      _consigne(kQuestionsRelecture[_s.question], taille: 24),
      _consigne(
        'Je regarde mon cahier. Si je vois une erreur, je la corrige.',
        taille: 16,
      ),
      _gros('cahier_question_ok', 'C\'est vérifié ✓', () {
        _s.questionSuivante();
        _maj(() {});
      }),
    ];
  }

  // ── Étape 4 : je me corrige ──────────────────────────────────────────────
  List<Widget> _etapeCorrection() {
    final morceaux = motsDeLaPhrase(_s.phraseACorriger);
    final derniere = _s.phraseCorrection + 1 >= _s.phrases.length;
    return [
      _progression(
        'Phrase ${_s.phraseCorrection + 1} sur ${_s.phrases.length}',
      ),
      _consigne(
        'Voici le bon texte. Touche les mots que tu as ratés.',
        taille: 18,
      ),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Colors.grey.shade300, width: 2),
        ),
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 10,
          children: [for (final (i, m) in morceaux.indexed) _puce(i, m)],
        ),
      ),
      _gros(
        'cahier_phrase_suivante',
        derniere ? 'J\'ai fini ✓' : 'Phrase suivante ➡️',
        _phraseSuivanteCorrection,
      ),
    ];
  }

  Widget _puce(int i, String morceau) {
    final touchable = nettoyerMot(morceau).isNotEmpty;
    final rouge = _s.estRouge(_s.phraseCorrection, i);
    return InkWell(
      key: Key('cahier_puce_$i'),
      borderRadius: BorderRadius.circular(14),
      onTap: touchable
          ? () {
              _s.basculerMot(i);
              _maj(() {});
            }
          : null,
      child: Container(
        constraints: const BoxConstraints(minHeight: 52, minWidth: 40),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: rouge ? const Color(0xFFFFCDD2) : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          border: rouge
              ? Border.all(color: Colors.red.shade700, width: 2)
              : null,
        ),
        child: Text(
          morceau,
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w700,
            color: rouge ? Colors.red.shade800 : LaboPalette.ink,
          ),
        ),
      ),
    );
  }

  List<Widget> _etapeReecrire() {
    final mot = _s.motAReecrire;
    return [
      _progression('Mot ${_s.indexReecrire + 1} sur ${_s.aReecrire.length}'),
      _consigne('Réécris ce mot une fois sur ton cahier, sans faute.'),
      _grosMot(mot, couleur: Colors.red.shade800),
      if (_voixUtilisable)
        _gros(
          'cahier_ecouter_mot',
          '🔊 Écouter',
          () => _dire(mot),
          clair: true,
        ),
      _gros('cahier_reecrit', 'C\'est écrit ✓', () {
        _s.motReecrit();
        if (_s.correctionFaite) _etoileCorrection();
        _maj(() {});
      }),
    ];
  }

  // ── Étape 5 : chasse aux fautes ──────────────────────────────────────────
  List<Widget> _etapeChasse() => [
    ChasseFautesPanneau(chasse: _chasse!, onFin: _chasseFinie),
  ];

  // ── Fin ──────────────────────────────────────────────────────────────────
  /// « Papa vérifie » : code parent, puis le parent touche les mots du texte.
  /// Aucune étoile n'est retirée.
  Future<void> _papaVerifie() async {
    final demander = widget.demanderCode ?? demanderCodeParent;
    if (!await demander(context) || !mounted) return;
    final res = await Navigator.of(context).push<List<String>>(
      MaterialPageRoute(
        builder: (_) => PapaVerifieScreen(
          phrases: _s.phrases,
          rouges: _rougesPapa ?? _s.rouges,
        ),
      ),
    );
    if (res == null || !mounted) return;
    final m = await widget.onPapaVerifie!(res);
    if (!mounted) return;
    setState(() {
      _rougesPapa = res;
      _medaillesFin = m;
    });
  }

  List<Widget> _fin() {
    final e1 = _s.etoile1 || widget.etoilesAvant[0];
    final e2 = _s.etoile2 || widget.etoilesAvant[1];
    final e3 = _s.etoile3 || widget.etoilesAvant[2];
    final medaillesFin = widget.medaillesFin;
    if (medaillesFin != null) {
      _medaillesFin ??= medaillesFin([e1, e2, e3]);
    }
    final medailles = _medaillesFin;
    Widget etoile(String cle, bool gagnee, String texte) => Column(
      key: Key(cle),
      children: [
        Text(
          gagnee ? '⭐' : '☆',
          style: TextStyle(
            fontSize: 56,
            color: gagnee ? null : Colors.grey.shade400,
          ),
        ),
        SizedBox(
          width: 100,
          child: Text(
            texte,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13),
          ),
        ),
      ],
    );
    return [
      const SizedBox(height: 10),
      _consigne(
        _s.etoile3
            ? 'Bravo, tu as trouvé toutes les fautes !'
            : _s.etoile2
            ? 'Bravo, tu as tout corrigé !'
            : 'Séance terminée.',
        taille: 24,
      ),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          etoile('cahier_etoile_1', e1, 'Dictée écrite'),
          etoile('cahier_etoile_2', e2, 'Correction faite'),
          etoile('cahier_etoile_3', e3, 'Chasse aux fautes'),
        ],
      ),
      if (medailles != null) ...[
        const SizedBox(height: 18),
        MedaillesDicteeRangee(
          medailles: medailles,
          nouvelles: medailles.nouvellesPar(widget.medaillesAvant),
        ),
      ],
      if (_rougesPapa != null) ...[
        const SizedBox(height: 10),
        Text(
          'Papa a vérifié : ${_rougesPapa!.length} mot'
          '${_rougesPapa!.length > 1 ? 's' : ''} rouge'
          '${_rougesPapa!.length > 1 ? 's' : ''}.',
          key: const Key('papa_a_verifie'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 14, color: LaboPalette.muted),
        ),
      ],
      const SizedBox(height: 10),
      _gros('cahier_terminer', 'Terminer', () => Navigator.of(context).pop()),
      if (widget.onPapaVerifie != null)
        TextButton(
          key: const Key('papa_verifie'),
          onPressed: _papaVerifie,
          child: const Text(
            '👨 Papa vérifie',
            style: TextStyle(fontSize: 13, color: LaboPalette.muted),
          ),
        ),
    ];
  }
}
