import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';

import '../logic/anglais_cahier_logic.dart';
import '../logic/anglais_fautes_logic.dart';
import '../logic/chasse_fautes_logic.dart';
import '../logic/chasse_jeu_logic.dart';
import '../logic/dictee_cahier_logic.dart';
import '../logic/dictee_chemin.dart';
import '../logic/dictee_medailles_logic.dart';
import '../logic/dictee_suivi.dart';
import '../logic/texte_maths.dart';
import '../models/lesson_model.dart';
import '../services/ecran_allume.dart';
import '../services/sound_service.dart';
import '../services/voix.dart';
import '../services/voix_base.dart';
import '../theme.dart';
import '../widgets/medailles_dictee.dart';
import '../widgets/puce_mot.dart';
import 'chasse_fautes_screen.dart';
import 'papa_verifie_screen.dart';
import 'pin_gate.dart';

/// Séance de dictée sur cahier : Émile écrit à la main, l'appli dicte. Aucun
/// champ de saisie, aucun clavier, et le texte n'est jamais montré pendant la
/// dictée. Étapes : mots difficiles, dictée, je me relis, je me corrige, chasse aux fautes.
///
/// English test (`langue: en`) : il écrit les mots dans les 2 sens, se corrige,
/// puis chasse les mots anglais mal écrits.
class DicteeCahierScreen extends StatefulWidget {
  final DicteeModel dictee;
  final String titre;
  final List<MotDictee> motsPieges;
  final Voix voix;

  /// English test seulement : une étoile vient d'être gagnée (0 : mots écrits,
  /// 1 : correction faite, 2 : chasse aux fautes réussie). Le français passe
  /// par [onEtapeFinie] (une étoile par étape).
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

  /// Français : le diamant est « prêt » (mots de retour justes, Or à gagner).
  final bool Function()? diamantPret;

  /// « Papa vérifie » (facultatif) : les mots rouges corrigés par le parent ;
  /// rend les médailles à jour. Sans lui, le bouton n'est pas montré.
  final Future<MedaillesDictee> Function(List<String> rouges)? onPapaVerifie;

  /// Demande le code parent (celui de l'Espace Parent par défaut).
  final Future<bool> Function(BuildContext context)? demanderCode;

  /// Dictée de français commencée un autre jour (« J'arrête là »).
  final RepriseDictee? reprise;

  /// Garde où reprendre (null : oublie). Sans lui, pas de bouton « J'arrête
  /// là ».
  final void Function(RepriseDictee? reprise)? onReprise;

  /// Quelle étape du chemin fait cette séance (la dictée de phrases par
  /// défaut).
  final ModeCahier mode;

  /// L'étape du chemin est finie (écrite et corrigée), avec les mots ou
  /// groupes ratés (pour le bilan : aucun = sans faute). Sert à l'étoile de
  /// l'étape et à l'état du chemin.
  final void Function(List<String> rates)? onEtapeFinie;

  /// Dictée de mots : les « mots de retour » d'anciennes dictées, déjà glissés
  /// (sans annonce) parmi les mots de la séance.
  final List<MotDictee> motsRappel;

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
    this.etoilesAvant = const [false, false, false, false],
    this.medaillesAvant = const MedaillesDictee(),
    this.medaillesFin,
    this.diamantPret,
    this.onPapaVerifie,
    this.demanderCode,
    this.reprise,
    this.onReprise,
    this.mode = ModeCahier.complet,
    this.onEtapeFinie,
    this.motsRappel = const [],
  });

  @override
  State<DicteeCahierScreen> createState() => _DicteeCahierScreenState();
}

class _DicteeCahierScreenState extends State<DicteeCahierScreen> {
  late final int _graine =
      widget.graine ?? DateTime.now().millisecondsSinceEpoch;

  bool get _anglais => widget.dictee.langue == 'en';

  /// Graine STABLE (titre) : l'ordre des mots de l'étape « Écrire » doit être le
  /// même d'une séance à l'autre pour qu'une reprise retrouve son mot.
  late final List<QuestionAnglais> _questions = composerAnglais(
    widget.dictee,
    Random(widget.graine ?? graineStable(widget.titre)),
  );

  late SeanceCahier _s = _nouvelleSeance(_reprise);

  late RepriseDictee? _reprise = widget.reprise;

  /// English test, étape « Écrire » (les 2 sens, correction, chasse) : tout ce
  /// qui n'est pas « Apprendre ».
  bool get _ecrire => _anglais && widget.mode != ModeCahier.decouverte;

  bool get _modeComplet =>
      _ecrire || (!_anglais && widget.mode == ModeCahier.complet);
  bool get _modeMots => !_anglais && widget.mode == ModeCahier.motsDictes;

  SeanceCahier _nouvelleSeance(RepriseDictee? reprise) {
    if (_ecrire) return SeanceAnglais(_questions, reprise: reprise);
    if (_anglais) return seanceApprendre(widget.dictee, reprise: reprise);
    return switch (widget.mode) {
      ModeCahier.decouverte => seanceDecouverte(
        widget.dictee,
        reprise: reprise,
      ),
      ModeCahier.motsDictes => SeanceDicteeMots(
        motsPourDicteeDeMots(
          widget.dictee,
          widget.titre,
          rappels: widget.motsRappel,
        ),
        reprise: reprise,
      ),
      // Bilan : le texte validé (déjà dans widget.dictee.phrases), sans mots
      // difficiles ni précisions : on dicte directement, par groupes.
      ModeCahier.bilan => SeanceCahier(
        motsPieges: const [],
        phrases: phrasesDeLaDictee(widget.dictee),
        reprise: reprise,
      ),
      ModeCahier.complet => SeanceCahier(
        motsPieges: widget.motsPieges,
        phrases: phrasesDeLaDictee(widget.dictee),
        precisionsParent: widget.dictee.precisions,
        reprise: reprise,
      ),
    };
  }

  /// Séance au point de départ : rien à retenir (ou ce qui est déjà retenu
  /// reste tel quel).
  String _depart = '';
  String? _dernierSauve;

  /// Anglais : la voix française (celle de la dictée reste [_etatVoix]).
  EtatVoix? _etatVoixFr;

  /// Anglais sans traduction ni voix : le mot regardé est caché.
  bool _motCache = false;

  bool _commence = false;
  EtatVoix? _etatVoix;

  /// Étape 1 : 0 je regarde, 1 je cache et j'écris, 2 je vérifie.
  int _phaseMot = 0;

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
    // Il écrit sur son cahier sans toucher l'écran.
    EcranAllume.garder();
    _depart = jsonEncode(_s.instantane());
    widget.voix.verifier(_langue).then((e) {
      if (mounted) setState(() => _etatVoix = e);
    });
    if (_anglais) {
      widget.voix.verifier('fr').then((e) {
        if (mounted) setState(() => _etatVoixFr = e);
      });
    }
  }

  @override
  void dispose() {
    EcranAllume.relacher();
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

  /// Vrai si la voix peut lire (ou n'a pas encore répondu).
  bool _peutDire(String langue) =>
      (langue == _langue ? _etatVoix : _etatVoixFr)?.peutLire ?? true;

  /// Appelé directement depuis un appui (Safari).
  void _direEn(String texte, String langue) {
    if (texte.isEmpty || !_peutDire(langue)) return;
    unawaited(widget.voix.dire(texte, langue));
  }

  /// Anglais : dit le mot de la question courante. Un mot sans traduction est
  /// dicté en anglais.
  void _direQuestion() {
    final q = _questions[_s.phrase];
    if (!q.versAnglais || q.mot.traduction.isEmpty) {
      _direEn(q.mot.mot, 'en');
    } else {
      _direEn(q.mot.traduction, 'fr');
    }
  }

  /// Le texte de la séance (tout, ou ce qui reste, ou ce qu'il a écrit).
  String get _texteEntier => _s.phrasesDuJour.join(' ');

  void _maj(VoidCallback f) {
    setState(f);
    _sauver();
  }

  /// Sauvegarde automatique, locale, à chaque pas : découverte d'un mot,
  /// « Suivant », étape, phrase corrigée. Rien tant qu'il n'a pas avancé.
  void _sauver() {
    final onReprise = widget.onReprise;
    if (onReprise == null || !_commence) return;
    final RepriseDictee? r;
    if (_s.etape == EtapeCahier.fin && _s.partielle) {
      r = _s.repriseSuivante; // arrêt en fin de phrase, correction faite
    } else if (!_s.peutPauser) {
      r = null; // séance finie ou chasse (facultative) : plus rien à reprendre
    } else if (jsonEncode(_s.instantane()) == _depart && _reprise == null) {
      return; // pas encore avancé
    } else {
      r = _s.repriseEnCours;
    }
    final cle = jsonEncode([r?.phrase, r?.etat, r?.rouges, r?.difficiles]);
    if (cle == _dernierSauve) return;
    _dernierSauve = cle;
    onReprise(r);
  }

  void _suivantDictee() {
    final avant = _s.etoile1;
    _s.dicterSuivant();
    if (!avant && _s.etoile1) {
      SoundService().playSuccess();
      if (_anglais) widget.onEtoile(0);
    }
    if (_s.etape == EtapeCahier.dictee) {
      _dire(_s.groupeDit);
    } else {
      unawaited(widget.voix.arreter());
    }
    _maj(() {});
  }

  void _phraseSuivanteCorrection() {
    _s.phraseCorrectionSuivante();
    if (_s.etape != EtapeCahier.correction && _modeComplet) _envoyerRouges();
    if (_s.correctionFaite) _etoileCorrection();
    _maj(() {});
  }

  /// La correction est faite : place à la chasse aux fautes, sur le texte de
  /// SA dictée, en priorité sur ses mots rouges et ses mots difficiles ratés.
  void _versLaChasse() {
    if (_chasse != null) return;
    final t = _anglais
        ? fabriquerFautesAnglais(
            widget.dictee.mots,
            rouges: _s.rouges,
            seed: _graine,
          )
        : fabriquerFautes(
            _s.phrases,
            seed: _graine,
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
      if (_anglais) widget.onEtoile(2);
    }
    _maj(() {});
  }

  /// Après un arrêt, les mots rouges attendent la fin de la dictée.
  void _envoyerRouges() {
    if (_rougesEnvoyes || _s.partielle) return;
    _rougesEnvoyes = true;
    widget.onRouges(_s.rouges, List.of(_s.motsRates));
  }

  void _etoileCorrection() {
    SoundService().playSuccess();
    // Arrêt avant la fin : ni étoile ni chasse, on note où reprendre.
    if (_s.partielle) {
      widget.onReprise?.call(_s.repriseSuivante);
      return;
    }
    widget.onReprise?.call(null);
    if (!_modeComplet) {
      // Découverte ou dictée de mots : l'étape du chemin est finie.
      widget.onEtapeFinie?.call(List.of(_s.rouges));
      return;
    }
    if (_anglais) widget.onEtoile(1);
    widget.onEtapeFinie?.call(List.of(_s.rouges));
    _versLaChasse();
  }

  // ── « J'arrête là » ───────────────────────────────────────────────────────
  Future<bool> _confirmer(
    String titre,
    String texte, {
    required String oui,
    required String non,
  }) async {
    final reponse = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titre),
        content: Text(texte, style: const TextStyle(fontSize: 18)),
        actionsAlignment: MainAxisAlignment.center,
        actionsOverflowButtonSpacing: 8,
        actions: [
          OutlinedButton(
            key: const Key('cahier_confirmer_non'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(non, style: const TextStyle(fontSize: 18)),
          ),
          ElevatedButton(
            key: const Key('cahier_confirmer_oui'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(oui, style: const TextStyle(fontSize: 18)),
          ),
        ],
      ),
    );
    return reponse == true && mounted;
  }

  Future<void> _arreterLa() async {
    final ok = await _confirmer(
      'Tu t\'arrêtes là ?',
      'Finis d\'écrire ta phrase. Tu corriges ce que tu as écrit, et la '
          'prochaine fois on continue.',
      oui: 'Oui, j\'arrête',
      non: 'Non, je continue',
    );
    if (!ok) return;
    unawaited(widget.voix.arreter());
    _maj(_s.arreterIci);
  }

  /// « J'arrête là » : à la fin d'une phrase de la dictée, il corrige ce qu'il
  /// a écrit ; ailleurs, la séance est mise en pause là où il en est.
  Future<void> _arreter() async {
    if (_s.peutArreter) return _arreterLa();
    await _pause();
  }

  /// Pause : tout est déjà retenu, on revient à la page de la dictée.
  Future<void> _pause() async {
    final ok = await _confirmer(
      'Tu arrêtes ?',
      'Je retiens où tu en es. La prochaine fois, tu continues là.',
      oui: 'Oui, j\'arrête',
      non: 'Je continue',
    );
    if (!ok) return;
    unawaited(widget.voix.arreter());
    _sauver();
    if (mounted) Navigator.of(context).pop();
  }

  /// Le bouton retour (écran ou système) demande avant de quitter une séance
  /// commencée.
  bool get _quitterDemande =>
      _commence && widget.onReprise != null && _s.peutPauser;

  Future<void> _toutRecommencer() async {
    final ok = await _confirmer(
      'Tout recommencer ?',
      _anglais ? 'On reprend au premier mot.' : 'On reprend la dictée à la première phrase.',
      oui: 'Oui, au début',
      non: 'Non',
    );
    if (!ok) return;
    widget.onReprise?.call(null);
    setState(() {
      _reprise = null;
      _s = _nouvelleSeance(null);
      _depart = jsonEncode(_s.instantane());
      _dernierSauve = null;
      _phaseMot = 0;
      _relu = false;
    });
  }

  // ── Mise en page ─────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_quitterDemande,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_pause());
      },
      child: _page(context),
    );
  }

  Widget _page(BuildContext context) {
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
                children: [
                  ..._corps(),
                  if (_quitterDemande)
                    _gros(
                      'cahier_arreter',
                      '✋ J\'arrête là',
                      _arreter,
                      clair: true,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _titreEtape() {
    if (!_commence) {
      return _anglais
          ? (widget.mode == ModeCahier.decouverte
                ? 'Apprendre les mots'
                : 'English sur cahier')
          : switch (widget.mode) {
              ModeCahier.decouverte => 'Découvrir les mots',
              ModeCahier.motsDictes => 'Dictée de mots',
              ModeCahier.complet => 'Dictée sur cahier',
              ModeCahier.bilan => 'Dictée bilan',
            };
    }
    if (_anglais && !_ecrire) return '1. Apprendre les mots';
    if (_ecrire) {
      return switch (_s.etape) {
        EtapeCahier.correction || EtapeCahier.aReecrire => '2. Je me corrige',
        EtapeCahier.chasse => '3. Chasse aux fautes',
        EtapeCahier.fin => 'Bravo !',
        _ => '1. J\'écris les mots',
      };
    }
    if (widget.mode == ModeCahier.decouverte) return '1. Découvrir les mots';
    if (_modeMots) {
      return switch (_s.etape) {
        EtapeCahier.correction || EtapeCahier.aReecrire => '2. Je me corrige',
        EtapeCahier.fin => 'Bravo !',
        _ => '2. Dictée de mots',
      };
    }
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
      EtapeCahier.dictee => _ecrire ? _etapeEcrire() : _etapeDictee(),
      EtapeCahier.relecture => _etapeRelecture(),
      EtapeCahier.correction =>
        _ecrire ? _etapeCorrectionAnglais() : _etapeCorrection(),
      EtapeCahier.aReecrire =>
        _ecrire ? _etapeReecrireAnglais() : _etapeReecrire(),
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
    _consigne(
      _ecrire
          ? 'Écris les mots en anglais ou en français, puis corrige-toi.'
          : switch (widget.mode) {
              ModeCahier.decouverte =>
                'Je regarde le mot, je le cache, je l\'écris, je vérifie.',
              ModeCahier.motsDictes =>
                'Je dis un mot, tu l\'écris à la main, puis tu te corriges.',
              ModeCahier.complet =>
                'Je dicte, tu écris à la main, puis tu te corriges.',
              ModeCahier.bilan =>
                'Un texte jamais vu : je dicte par petits groupes, tu écris à '
                    'la main, puis tu te corriges.',
            },
      taille: 17,
    ),
    if (_reprise != null) _consigne('Tu en étais ${_s.ouEnEtait}.', taille: 18),
    _gros(
      'cahier_commencer',
      _reprise != null ? '▶️ Je continue' : 'C\'est parti',
      () {
        _maj(() => _commence = true);
        if (_ecrire && _s.etape == EtapeCahier.dictee) _direQuestion();
        if (!_anglais && _s.etape == EtapeCahier.dictee) _dire(_s.groupeDit);
      },
    ),
    if (_reprise != null)
      _gros(
        'cahier_recommencer',
        'Tout recommencer depuis le début',
        _toutRecommencer,
        clair: true,
      ),
  ];

  // ── Étape 1 : mots difficiles ────────────────────────────────────────────
  List<Widget> _etapeMots() {
    final mot = _s.motCourant.mot;
    final m = _s.motCourant;
    // English : l'emoji et la traduction aident à retenir le mot anglais.
    final indice = _anglais && _phaseMot != 1;
    return [
      _progression('Mot ${_s.indexMot + 1} sur ${_s.motsPieges.length}'),
      switch (_phaseMot) {
        0 => _consigne('1. Je regarde bien le mot.'),
        1 => _consigne('2. Je cache le mot et je l\'écris sur mon cahier.'),
        _ => _consigne('3. Je vérifie : est-il bien écrit ?'),
      },
      if (indice && m.emoji.isNotEmpty) _emoji(m.emoji),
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
      if (indice && m.traduction.trim().isNotEmpty)
        Text(
          m.traduction,
          key: const Key('cahier_traduction'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 20, color: LaboPalette.muted),
        ),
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
    if (_s.etape == EtapeCahier.dictee) {
      _dire(_s.groupeDit); // la dictée commence : le premier groupe
    } else if (_s.etape == EtapeCahier.fin && !_modeComplet) {
      SoundService().playSuccess();
      widget.onReprise?.call(null);
      widget.onEtapeFinie?.call(List.of(_s.motsRates));
    }
    _maj(() => _phaseMot = 0);
  }

  // ── Étape 2 : la dictée ──────────────────────────────────────────────────
  List<Widget> _etapeDictee() {
    return [
      _progression(
        _modeMots
            ? 'Mot ${_s.phrase + 1} sur ${_s.phrases.length}'
            : 'Phrase ${_s.phrase + 1} sur ${_s.phrases.length}',
      ),
      const SizedBox(height: 18),
      const Text(
        '👂✏️',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 72),
      ),
      _consigne(
        _modeMots
            ? 'J\'écoute le mot et je l\'écris sur mon cahier.'
            : 'J\'écoute et j\'écris sur mon cahier.',
      ),
      _avertissementVoix(),
      _gros(
        'cahier_repeter',
        '🔁 Répéter',
        () => _dire(_s.groupeDit),
        clair: true,
      ),
      _gros(
        'cahier_lent',
        '🐢 Plus lentement',
        () => _dire(_s.groupeDit, lent: true),
        clair: true,
      ),
      _gros('cahier_suivant', '➡️ Suivant', _suivantDictee),
      const SizedBox(height: 14),
      _consigne('Majuscule ? Point ?', taille: 15),
    ];
  }

  // ── English test ─────────────────────────────────────────────────────────
  Widget _emoji(String e) => Text(
    e,
    textAlign: TextAlign.center,
    style: const TextStyle(fontSize: 72),
  );

  Widget _voixAnglaiseAbsente() => _etatVoix != null && !_voixUtilisable
      ? const Text(
          'Pas de voix anglaise sur cet appareil.',
          key: Key('cahier_message_voix'),
          textAlign: TextAlign.center,
          style: TextStyle(color: LaboPalette.muted, fontSize: 14),
        )
      : const SizedBox.shrink();

  void _motSuivant() {
    final s = _s as SeanceAnglais;
    s.motEcrit();
    _motCache = false;
    if (s.etape == EtapeCahier.dictee) {
      _direQuestion();
    } else {
      unawaited(widget.voix.arreter());
      SoundService().playSuccess();
      widget.onEtoile(0);
    }
    _maj(() {});
  }

  List<Widget> _etapeEcrire() {
    final q = _questions[_s.phrase];
    final m = q.mot;
    final dicte = q.versAnglais && m.traduction.isEmpty;
    // Ni traduction ni voix anglaise : je regarde, je cache, j'écris.
    final regarder = dicte && !_peutDire('en');
    final langueDite = !q.versAnglais || dicte ? 'en' : 'fr';
    return [
      _progression('Mot ${_s.phrase + 1} sur ${_s.phrases.length}'),
      _consigne(
        regarder && !_motCache
            ? 'Regarde bien ce mot anglais, puis cache-le.'
            : 'Écris ce mot en ${q.versAnglais ? 'ANGLAIS' : 'FRANÇAIS'} '
                  'sur ton cahier.',
      ),
      if (q.versAnglais && m.emoji.isNotEmpty) _emoji(m.emoji),
      if (!q.versAnglais)
        _grosMot(m.mot)
      else if (!dicte)
        _grosMot(m.traduction)
      else if (regarder && !_motCache)
        _grosMot(m.mot)
      else
        _emoji(regarder ? '🙈' : '👂'),
      if (_peutDire(langueDite))
        _gros('cahier_repeter', '🔊 Écouter', _direQuestion, clair: true),
      _voixAnglaiseAbsente(),
      if (regarder && !_motCache)
        _gros('cahier_vu', 'Je l\'ai bien regardé', () {
          _maj(() => _motCache = true);
        })
      else
        _gros('cahier_suivant', 'J\'ai écrit ➡️', _motSuivant),
    ];
  }

  List<Widget> _etapeCorrectionAnglais() {
    final s = _s as SeanceAnglais;
    return [
      _consigne(
        'Compare avec ton cahier. Touche les mots que tu as ratés.',
        taille: 18,
      ),
      for (final (i, q) in _questions.indexed) _carteCorrection(s, i, q),
      _gros('cahier_phrase_suivante', 'J\'ai fini ✓', () {
        s.correctionTerminee();
        _envoyerRouges();
        if (s.correctionFaite) _etoileCorrection();
        _maj(() {});
      }),
    ];
  }

  Widget _carteCorrection(SeanceAnglais s, int i, QuestionAnglais q) {
    final rouge = s.entreeRouge(i);
    final autre = q.versAnglais ? q.mot.traduction : q.mot.mot;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: InkWell(
        key: Key('cahier_puce_$i'),
        borderRadius: BorderRadius.circular(18),
        onTap: () {
          s.basculerEntree(i);
          _maj(() {});
        },
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: rouge ? const Color(0xFFFFCDD2) : Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: rouge ? Colors.red.shade700 : Colors.grey.shade300,
              width: 2,
            ),
          ),
          child: Row(
            children: [
              if (q.mot.emoji.isNotEmpty)
                Text(q.mot.emoji, style: const TextStyle(fontSize: 32)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      q.attendu,
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        color: rouge ? Colors.red.shade800 : LaboPalette.ink,
                      ),
                    ),
                    if (autre.isNotEmpty)
                      Text(
                        autre,
                        style: const TextStyle(
                          fontSize: 17,
                          color: LaboPalette.muted,
                        ),
                      ),
                  ],
                ),
              ),
              if (_voixUtilisable)
                IconButton(
                  key: Key('cahier_ecouter_$i'),
                  icon: const Icon(Icons.volume_up),
                  onPressed: () => _direEn(q.mot.mot, 'en'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _etapeReecrireAnglais() {
    final entree = _s.motAReecrire.toLowerCase();
    final q = _questions.firstWhere((x) => x.ecrit.toLowerCase() == entree);
    final langue = q.versAnglais ? 'en' : 'fr';
    return [
      _progression('Mot ${_s.indexReecrire + 1} sur ${_s.aReecrire.length}'),
      _consigne(
        'Recopie ce mot ${q.versAnglais ? 'anglais' : 'français'} 2 fois '
        'sur ton cahier, sans faute.',
      ),
      if (q.mot.emoji.isNotEmpty) _emoji(q.mot.emoji),
      _grosMot(q.attendu, couleur: Colors.red.shade800),
      if (_peutDire(langue))
        _gros(
          'cahier_ecouter_mot',
          '🔊 Écouter',
          () => _direEn(q.attendu, langue),
          clair: true,
        ),
      _gros('cahier_reecrit', 'C\'est écrit 2 fois ✓', () {
        _s.motReecrit();
        if (_s.correctionFaite) _etoileCorrection();
        _maj(() {});
      }),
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
    final derniere = _s.phraseCorrection + 1 >= _s.fin;
    return [
      _progression(
        '${_modeMots ? 'Mot' : 'Phrase'} ${_s.phraseCorrection + 1} sur '
        '${_s.phrases.length}',
      ),
      _consigne(
        _modeMots
            ? 'Voici le bon mot. Touche-le si tu l\'as raté.'
            : 'Voici le bon texte. Touche les mots que tu as ratés.',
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
          runSpacing: 10,
          children: [
            for (final groupe in _s.grouper(_s.phraseACorriger))
              for (final i in groupe)
                _puce(
                  i,
                  morceaux[i],
                  debut: i == groupe.first,
                  fin: i == groupe.last,
                ),
          ],
        ),
      ),
      _gros(
        'cahier_phrase_suivante',
        derniere
            ? 'J\'ai fini ✓'
            : (_modeMots ? 'Mot suivant ➡️' : 'Phrase suivante ➡️'),
        _phraseSuivanteCorrection,
      ),
    ];
  }

  Widget _puce(
    int i,
    String morceau, {
    required bool debut,
    required bool fin,
  }) {
    final touchable = nettoyerMot(morceau).isNotEmpty;
    final rouge = _s.estRouge(_s.phraseCorrection, i);
    return PuceMot(
      key: Key('cahier_puce_$i'),
      onTap: touchable
          ? () {
              _s.basculerMot(i);
              _maj(() {});
            }
          : null,
      fond: rouge ? const Color(0xFFFFCDD2) : null,
      // Les mots d'un même groupe rouge se touchent.
      debut: debut,
      fin: fin,
      child: Text(
        morceau,
        style: TextStyle(
          fontSize: 26,
          fontWeight: FontWeight.w700,
          color: rouge ? Colors.red.shade800 : LaboPalette.ink,
        ),
      ),
    );
  }

  List<Widget> _etapeReecrire() {
    final mot = _s.motAReecrire;
    final groupe = mot.contains(' ');
    final quoi = groupe ? 'groupe' : 'mot';
    return [
      _progression(
        '${groupe ? 'Groupe' : 'Mot'} ${_s.indexReecrire + 1} sur '
        '${_s.aReecrire.length}',
      ),
      _consigne('Recopie ce $quoi 2 fois sur ton cahier, sans faute.'),
      _grosMot(mot, couleur: Colors.red.shade800),
      if (_voixUtilisable)
        _gros(
          'cahier_ecouter_mot',
          '🔊 Écouter',
          () => _dire(mot),
          clair: true,
        ),
      _gros('cahier_reecrit', 'C\'est écrit 2 fois ✓', () {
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
          decouper: _s.decouper,
          grouper: _s.grouper,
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

  /// Fin d'une séance arrêtée avant la fin de la dictée : pas d'étoile.
  List<Widget> _finPartielle() => [
    const Text(
      '👏',
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 64),
    ),
    _consigne('Bravo, c\'est corrigé !', taille: 24),
    _consigne(
      'La prochaine fois, on continue ${_s.aLUnite} ${_s.fin + 1} sur '
      '${_s.phrases.length}.',
    ),
    _consigne(
      'Les étoiles arrivent quand toute la dictée est finie.',
      taille: 16,
    ),
    _gros('cahier_terminer', 'Terminer', () => Navigator.of(context).pop()),
  ];

  /// Les 4 étoiles du français à la fin de la séance : celles déjà gagnées et
  /// celle de l'étape qui vient d'être finie.
  List<bool> get _etoilesFr {
    final e = [
      for (var i = 0; i < kNbEtoilesFr; i++)
        i < widget.etoilesAvant.length && widget.etoilesAvant[i],
    ];
    final i = switch (widget.mode) {
      ModeCahier.decouverte => kEtoileMots,
      ModeCahier.motsDictes => kEtoileDicteeMots,
      ModeCahier.complet => kEtoilePhrases,
      ModeCahier.bilan => kEtoileBilan,
    };
    e[i] = true;
    return e;
  }

  /// Fin d'une séance de français (toute étape) : 4 étoiles et médailles.
  List<Widget> _finFrancais() {
    final etoiles = _etoilesFr;
    final medaillesFin = widget.medaillesFin;
    if (medaillesFin != null) _medaillesFin ??= medaillesFin(etoiles);
    final medailles = _medaillesFin;
    const noms = ['Mots', 'Dictée de mots', 'Dictée de phrases', 'Dictée bilan'];
    final titre = switch (widget.mode) {
      ModeCahier.decouverte => 'Bravo, tu as découvert tous les mots !',
      ModeCahier.complet when _s.etoile3 =>
        'Bravo, tu as trouvé toutes les fautes !',
      ModeCahier.bilan when _s.rouges.isEmpty =>
        'Bravo, une dictée sans aucune faute !',
      _ => 'Bravo, c\'est corrigé !',
    };
    return [
      const SizedBox(height: 10),
      _consigne(titre, taille: 24),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          for (var i = 0; i < kNbEtoilesFr; i++)
            Column(
              key: Key('cahier_etoile_${i + 1}'),
              children: [
                Text(
                  etoiles[i] ? '⭐' : '☆',
                  style: TextStyle(
                    fontSize: 44,
                    color: etoiles[i] ? null : Colors.grey.shade400,
                  ),
                ),
                SizedBox(
                  width: 78,
                  child: Text(
                    noms[i],
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
        ],
      ),
      if (medailles != null) ...[
        const SizedBox(height: 18),
        MedaillesDicteeRangee(
          medailles: medailles,
          nouvelles: medailles.nouvellesPar(widget.medaillesAvant),
          diamantPret: widget.diamantPret?.call() ?? false,
        ),
      ],
      if (_rougesPapa != null) ...[
        const SizedBox(height: 10),
        Text(
          'Papa a vérifié : ${_rougesPapa!.length} mot'
          '${_rougesPapa!.length > 1 ? 's ou groupes' : ''} rouge'
          '${_rougesPapa!.length > 1 ? 's' : ''}.',
          key: const Key('papa_a_verifie'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 14, color: LaboPalette.muted),
        ),
      ],
      const SizedBox(height: 10),
      _gros('cahier_terminer', 'Terminer', () => Navigator.of(context).pop()),
      if (widget.onPapaVerifie != null && widget.mode == ModeCahier.complet)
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

  /// Fin de l'étape « Apprendre » de l'English test : pas d'étoile ni de
  /// médaille, seulement un bravo (l'étape est cochée dans le chemin).
  List<Widget> _finApprendre() => [
    const SizedBox(height: 10),
    const Text(
      '👀',
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 64),
    ),
    _consigne('Bravo, tu as appris tous les mots !', taille: 24),
    _gros('cahier_terminer', 'Terminer', () => Navigator.of(context).pop()),
  ];

  List<Widget> _fin() {
    if (_s.partielle) return _finPartielle();
    if (_anglais && !_ecrire) return _finApprendre();
    if (!_ecrire) return _finFrancais();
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
          etoile(
            'cahier_etoile_1',
            e1,
            _anglais ? 'Mots écrits' : 'Dictée écrite',
          ),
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
          '${_rougesPapa!.length > 1 ? 's ou groupes' : ''} rouge'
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
