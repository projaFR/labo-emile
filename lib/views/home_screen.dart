import 'dart:async';
import 'dart:convert';
import 'package:confetti/confetti.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data/database.dart';
import '../logic/accueil_logic.dart';
import '../logic/ce_soir_logic.dart';
import '../logic/anglais_fautes_logic.dart';
import '../logic/chasse_fautes_logic.dart';
import '../logic/chasse_jeu_logic.dart';
import '../logic/dictee_bilan.dart';
import '../logic/dictee_cahier_logic.dart';
import '../logic/dictee_chemin.dart';
import '../logic/dictee_medailles_logic.dart';
import '../logic/dictee_suivi.dart';
import '../logic/dictee_logic.dart';
import '../logic/edition_logic.dart';
import '../logic/lecon_json_logic.dart';
import '../logic/memoire.dart';
import '../logic/parcours_logic.dart';
import '../logic/renommage_logic.dart';
import '../logic/seance_logic.dart';
import '../logic/tables_logic.dart';
import '../logic/tri_lecons_logic.dart';
import '../logic/trophees_logic.dart';
import '../models/lesson_model.dart';
import '../services/dictee_donnees_service.dart';
import '../services/labo_sync_service.dart';
import '../services/memoire_service.dart';
import '../services/questions_masquees_service.dart';
import '../services/settings_service.dart';
import '../services/sound_service.dart';
import '../services/voix.dart';
import '../theme.dart';
import '../widgets/badge_rond.dart';
import '../widgets/confetti_couche.dart';
import '../widgets/dialogue_maj.dart';
import '../widgets/route_rapide.dart';
import 'aujourdhui_view.dart';
import 'chasse_fautes_screen.dart';
import 'dictee_bilan_view.dart';
import 'dictee_cahier_screen.dart';
import 'dictee_edition_view.dart';
import 'dictee_hub_screen.dart';
import 'exercise_view.dart';
import 'edition_lecon_view.dart';
import 'import_lecon_view.dart';
import 'lecon_hub_screen.dart';
import 'lecons_view.dart';
import 'parcours_screen.dart';
import 'parent_view.dart';
import 'pin_gate.dart';
import 'revision_view.dart';
import 'tables_hub_screen.dart';
import 'tables_seance_screen.dart';
import 'trophees_view.dart';

/// Conteneur de navigation : Aujourd'hui / Leçons / Trophées.
/// Garde l'état commun (leçons, étoiles, diamants, combo).
class HomeScreen extends StatefulWidget {
  /// Voix de la dictée (celle de la plateforme si absente).
  final Voix? voix;

  /// Jour courant, pour le parcours de dictée.
  final Horloge horloge;

  const HomeScreen({super.key, this.voix, this.horloge = DateTime.now});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  // Évitent d'ouvrir deux pages si l'enfant tape deux fois très vite.
  bool _navEnCours = false;
  bool _navParcours = false;
  int _currentIndex = 0;
  String? _matiereFiltre; // null = « Toutes »
  String? _derniereImportee;
  // Diamants : un ValueNotifier laisse le parcours compter ceux gagnés.
  final ValueNotifier<int> _diamantsNotif = ValueNotifier<int>(0);
  int get _totalDiamonds => _diamantsNotif.value;
  set _totalDiamonds(int v) => _diamantsNotif.value = v;
  int _currentCombo = 0;
  int _derniereRevisionSync = 0;

  late ConfettiController _confettiController;
  final Map<String, List<bool>> _lessonsRewards = {};
  final Map<String, int> _rangsBadgesConnus = {};

  /// Dictées : clés des mots déjà découverts, par titre.
  final Map<String, Set<String>> _motsVus = {};

  /// Médailles des dictées de français, par titre (copie du stockage local).
  final Map<String, MedaillesDictee> _medailles = {};
  List<EvaluationProgramme> _evaluations = [];
  ConfigTables _configTables = const ConfigTables();
  late final Voix _voix = widget.voix ?? creerVoix();

  // Copie indépendante de la base initiale — évite de polluer InitialDatabase.data
  // (qui est static final et partagé) avec les leçons custom.
  final Map<String, List<LessonModel>> _database = {
    for (final e in InitialDatabase.data.entries)
      e.key: List<LessonModel>.from(e.value),
  };

  // Titres des leçons initiales, capturés une fois pour toutes au démarrage.
  // Utilisé par _saveCustomLessons pour ne sauvegarder QUE les leçons ajoutées.
  late final Set<String> _initialTitles = {
    for (final lessons in InitialDatabase.data.values)
      for (final l in lessons) l.titre,
  };

  /// Leçons de base telles quelles (comparées par identité). Une leçon qui en
  /// remplace une sous le même titre n'en fait pas partie : elle s'enregistre.
  final Set<LessonModel> _leconsDeBase = {
    for (final lessons in InitialDatabase.data.values) ...lessons,
  };

  @override
  void initState() {
    super.initState();
    _confettiController = ConfettiController(
      duration: const Duration(seconds: 3),
    );
    _loadProgress();
    MemoireService().addListener(_surMemoire);
    MemoireService().charger();
    QuestionsMasqueesService().addListener(_surMasquees);
    QuestionsMasqueesService().charger();
    LaboSyncService().addListener(_surSync);
    unawaited(_demarrerSync());
    // Android seulement : une nouvelle version est-elle publiée ?
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(controlerMajAuDemarrage(context));
    });
  }

  Future<void> _demarrerSync() async {
    await LaboSyncService().initialiser();
    _derniereRevisionSync = LaboSyncService().revisionLocale;
    if (LaboSyncService().estConfigure) {
      await LaboSyncService().synchroniserMaintenant();
    }
  }

  void _surSync() {
    final sync = LaboSyncService();
    if (sync.revisionLocale != _derniereRevisionSync) {
      _derniereRevisionSync = sync.revisionLocale;
      _rechargerDepuisDisque();
    } else if (mounted) {
      setState(() {});
    }
  }

  void _surMemoire() {
    if (!mounted) return;
    BadgeLecon? nouveauBadge;
    for (final r in _toutes) {
      // Le badge d'une dictée suit ses médailles, pas la mémoire.
      if (r.lecon.estDictee) continue;
      final b = badgePourLecon(r, _etoilesDe(r.lecon.titre), memoire: _memoire);
      final prev = _rangsBadgesConnus[r.lecon.titre] ?? 0;
      if (b.niveau.rang > prev) {
        _rangsBadgesConnus[r.lecon.titre] = b.niveau.rang;
        if (b.debloque) nouveauBadge = b;
      }
    }
    setState(() {});
    if (nouveauBadge != null) {
      final b = nouveauBadge;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _celebrerBadgeLecon(b);
      });
    }
  }

  void _surMasquees() {
    _cacheQuestions = null;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    LaboSyncService().removeListener(_surSync);
    MemoireService().removeListener(_surMemoire);
    QuestionsMasqueesService().removeListener(_surMasquees);
    _confettiController.dispose();
    _diamantsNotif.dispose();
    SoundService().dispose();
    super.dispose();
  }

  // ── Données ──────────────────────────────────────────────────────────────
  List<LeconRef> get _toutes => aplatir(_database);

  // Gardé en cache : recalculé seulement quand les leçons changent
  // (chargement, import, suppression), pas à chaque reconstruction.
  List<RefQuestion>? _cacheQuestions;
  List<RefQuestion> get _toutesQuestions => _cacheQuestions ??= [
    for (final lessons in _database.values)
      for (final l in lessons)
        for (final q in questionsDeLecon(l))
          if (!QuestionsMasqueesService().estMasquee(q.cle)) q,
  ];

  Memoire get _memoire => MemoireService().memoire;

  List<bool> _etoilesDe(String titre) =>
      _lessonsRewards[titre] ?? [false, false, false];

  SharedPreferences? _prefs;

  void _loadProgress() async {
    final prefs = await SharedPreferences.getInstance();
    _prefs = prefs;
    // Une seule fois par appareil : les anciennes étoiles de dictée deviennent
    // une médaille Bronze « déjà faite » (voir CONTRAT_SYNC.md).
    if (await convertirDicteesSiBesoin(prefs)) {
      LaboSyncService().signalerChangementLocal();
    }
    if (!mounted) return;
    _chargerDepuis(prefs);
  }

  void _chargerDepuis(SharedPreferences prefs) {
    final deletedInitial =
        (prefs.getStringList('deleted_initial_lessons') ?? const []).toSet();

    // Retirer les leçons de base que le parent a explicitement supprimées
    if (deletedInitial.isNotEmpty) {
      for (final m in _database.keys.toList()) {
        _database[m]!.removeWhere((l) => deletedInitial.contains(l.titre));
        if (_database[m]!.isEmpty) _database.remove(m);
      }
    }

    // Recharger les leçons personnalisées sauvegardées
    final String? customJson = prefs.getString('custom_lessons');
    if (customJson != null) {
      try {
        final Map<String, dynamic> decoded = jsonDecode(customJson);
        decoded.forEach((matiere, lessonsJson) {
          final List<LessonModel> lessons = (lessonsJson as List)
              .map((l) => LessonModel.fromJson(l as Map<String, dynamic>))
              .toList();
          if (!_database.containsKey(matiere)) {
            _database[matiere] = [];
          }
          for (final lesson in lessons) {
            // Éviter les doublons avec les leçons initiales
            final alreadyExists = _database[matiere]!.any(
              (l) => l.titre == lesson.titre,
            );
            if (!alreadyExists) {
              _database[matiere]!.add(lesson);
            }
          }
        });
      } catch (_) {
        // JSON corrompu → on ignore, les leçons de base restent
      }
    }

    if (!mounted) return;
    setState(() {
      _cacheQuestions = null;
      _motsRougesCache = null;
      _derniereImportee = prefs.getString('derniere_lecon_importee');
      _totalDiamonds = prefs.getInt('emile_diamonds') ?? 0;
      _evaluations = lireEvaluations(prefs.getString(kCleEvaluations));
      _configTables = ConfigTables.lire(prefs.getString(kCleConfigTables));
      _database.forEach((matiere, lessons) {
        for (var l in lessons) {
          // Dictée de français (2.0.47) : 4 étoiles, une par étape (suivi).
          final etoiles = estDicteeFrancais(l)
              ? List<bool>.of(suiviStocke(prefs, l.titre).etoiles)
              : [
                  prefs.getBool('${l.titre}_star_astuces') ?? false,
                  prefs.getBool('${l.titre}_star_train') ?? false,
                  prefs.getBool('${l.titre}_star_quiz') ?? false,
                ];
          _lessonsRewards[l.titre] = etoiles;
          if (l.estDictee) {
            _medailles[l.titre] = medaillesStockees(prefs, l.titre);
          }
          if (l.estDictee) {
            _motsVus[l.titre] = {
              ...?prefs.getStringList('seance_vus_${l.titre}'),
            };
          }
          _rangsBadgesConnus[l.titre] = badgePourLecon(
            LeconRef(matiere, l),
            etoiles,
            memoire: _memoire,
          ).niveau.rang;
        }
      });
    });
  }

  /// Recharge la base et les récompenses depuis SharedPreferences (après synchro).
  void _rechargerDepuisDisque() {
    _database
      ..clear()
      ..addAll({
        for (final e in InitialDatabase.data.entries)
          e.key: List<LessonModel>.from(e.value),
      });
    _lessonsRewards.clear();
    _motsVus.clear();
    _medailles.clear();
    _evaluations = [];
    _configTables = const ConfigTables();
    // Sans attente quand c'est possible : personne ne doit voir (ni
    // enregistrer) des leçons à moitié relues.
    final prefs = _prefs;
    if (prefs == null) {
      _loadProgress();
    } else {
      _chargerDepuis(prefs);
    }
  }

  /// Après une restauration : repart des leçons de base et relit tout.
  Future<void> _rechargerApresRestauration() async {
    _currentCombo = 0;
    _matiereFiltre = null;
    await SettingsService().load();
    await MemoireService().charger(forcer: true);
    // Une sauvegarde d'avant 2.0.40 rapporte d'anciennes étoiles de dictée.
    await convertirDicteesSiBesoin(await SharedPreferences.getInstance());
    _rechargerDepuisDisque();
    LaboSyncService().signalerChangementLocal(remiseAZero: true);
  }

  Future<void> _saveCustomLessons() async {
    final prefs = await SharedPreferences.getInstance();
    // On ne sauvegarde pas les leçons de base restées telles quelles.
    final Map<String, List<Map<String, dynamic>>> toSave = {};
    _database.forEach((matiere, lessons) {
      final custom = lessons
          .where((l) => !_leconsDeBase.contains(l))
          .map((l) => l.toJson())
          .toList();
      if (custom.isNotEmpty) toSave[matiere] = custom;
    });
    final String encoded = jsonEncode(toSave);
    await prefs.setString('custom_lessons', encoded);
    // Vérification immédiate : relire pour s'assurer que c'est bien persisté
    final String? verify = prefs.getString('custom_lessons');
    if (verify != encoded && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('⚠️ Sauvegarde impossible sur ce navigateur.'),
          backgroundColor: LaboPalette.rouge,
          duration: Duration(seconds: 4),
        ),
      );
    }
  }

  // ── Récompenses (inchangées) ─────────────────────────────────────────────
  bool _estDicteeFr(String titre) {
    final d = _dicteeDe(titre);
    return d != null && d.langue != 'en';
  }

  /// Dictée de français : l'étoile [i] (une par étape finie) est gagnée. Le
  /// suivi est écrit tout de suite (jamais retiré) ; +5 diamants la première
  /// fois, comme les anciennes étoiles.
  void _etoileFr(String titre, int i) {
    final prefs = _prefs;
    if (prefs == null || !mounted) return;
    final avant = suiviStocke(prefs, titre);
    final apres = avant.avecEtoile(i);
    if (apres == avant) return;
    ecrireSuivi(prefs, titre, apres);
    setState(() {
      _lessonsRewards[titre] = List<bool>.of(apres.etoiles);
      _totalDiamonds += 5;
    });
    unawaited(
      prefs
          .setInt('emile_diamonds', _totalDiamonds)
          .then((_) => LaboSyncService().signalerChangementLocal()),
    );
    _majMedailles(titre);
    SoundService().playStar();
    _confettiController.play();
  }

  /// Écrit un suivi changé (chasse, bilan sans faute, mots de retour), recalcule
  /// les médailles et prévient la synchro.
  void _changerSuivi(
    String titre,
    SuiviDictee Function(SuiviDictee) f, {
    bool annoncer = false,
  }) {
    final prefs = _prefs;
    if (prefs == null) return;
    final avant = suiviStocke(prefs, titre);
    final apres = f(avant);
    if (apres != avant) {
      ecrireSuivi(prefs, titre, apres);
      LaboSyncService().signalerChangementLocal();
    }
    _majMedailles(titre, annoncer: annoncer);
  }

  /// Les mots de retour à glisser dans la dictée de mots de [titre] (une
  /// dictée plus tard : 4-5 mots, deux dictées plus tard : 3 mots). Le choix est
  /// mémorisé dans le suivi de la dictée d'origine.
  List<RappelPrevu> _planRetour(String titre) {
    final prefs = _prefs;
    if (prefs == null) return const [];
    final frs = [
      for (final r in _toutes)
        if (estDicteeFrancais(r.lecon)) r.lecon,
    ];
    final plan = planRetour(
      hote: titre,
      ordre: ordreDictees([for (final l in frs) (l.titre, l.dictee!.ajoutee)]),
      suiviDe: (t) => suiviStocke(prefs, t),
      motsDe: (t) {
        final d = _dicteeDe(t);
        return d == null ? const [] : [for (final m in motsDeLaFeuille(d)) m.mot];
      },
      rougesDe: (t) => {
        for (final m in motsRougesActuels(
          lireHistoriqueRouges(prefs.getString(cleMotsRouges(t))),
        ))
          m.toLowerCase(),
      },
    );
    var change = false;
    for (final p in plan) {
      if (!p.nouveau) continue;
      ecrireSuivi(
        prefs,
        p.source,
        suiviStocke(prefs, p.source).avecRetour(p.rang, p.retour),
      );
      change = true;
    }
    if (change) LaboSyncService().signalerChangementLocal();
    return plan;
  }

  /// Une étape du français est finie : son étoile, et selon l'étape le bilan
  /// sans faute (la première fois, ou refait un AUTRE jour) et les résultats
  /// des mots de retour. [rates] : mots ou groupes marqués à la correction.
  void _etapeFrFinie(
    String titre,
    ModeCahier mode,
    List<String> rates, {
    List<RappelPrevu> plan = const [],
    Iterable<String> dictes = const [],
  }) {
    final prefs = _prefs;
    if (prefs == null) return;
    final jour = jourLocal(widget.horloge());
    final avant = suiviStocke(prefs, titre);
    switch (mode) {
      case ModeCahier.decouverte:
        _etoileFr(titre, kEtoileMots);
      case ModeCahier.motsDictes:
        _etoileFr(titre, kEtoileDicteeMots);
        final maj = enregistrerRetour(
          plan: plan,
          suiviDe: (t) => suiviStocke(prefs, t),
          dictes: dictes,
          rouges: rates,
        );
        for (final e in maj.entries) {
          ecrireSuivi(prefs, e.key, e.value);
        }
        if (maj.isNotEmpty) {
          for (final t in maj.keys) {
            _majMedailles(t);
          }
          LaboSyncService().signalerChangementLocal();
        }
      case ModeCahier.complet:
        _etoileFr(titre, kEtoilePhrases);
      case ModeCahier.bilan:
        // Un bilan refait le MÊME jour ne compte pas pour l'Or : le premier
        // bilan, ou un autre jour. Le jour du dernier bilan reste sur l'appareil.
        final cle = 'dictee_bilan_jour_$titre';
        final dernier = prefs.getString(cle);
        final compte = !avant.etoiles[kEtoileBilan] || dernier != jour;
        unawaited(prefs.setString(cle, jour));
        _etoileFr(titre, kEtoileBilan);
        if (rates.isEmpty && compte) {
          _changerSuivi(titre, (s) => s.avecBilanSansFaute(jour), annoncer: true);
        } else {
          _majMedailles(titre, annoncer: true);
        }
    }
  }

  void _unlockLessonStar(String lessonTitle, int starIndex) async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      if (_lessonsRewards[lessonTitle] == null) {
        _lessonsRewards[lessonTitle] = [false, false, false];
      }
      if (!_lessonsRewards[lessonTitle]![starIndex]) {
        _lessonsRewards[lessonTitle]![starIndex] = true;
        _totalDiamonds += 5;
        Future.wait([
          prefs.setBool('${lessonTitle}_star_${_getStarKey(starIndex)}', true),
          prefs.setInt('emile_diamonds', _totalDiamonds),
        ]).then((_) => LaboSyncService().signalerChangementLocal());
        _majMedailles(lessonTitle);
        SoundService().playStar();
        _confettiController.play();
        final etoilesLecon = _lessonsRewards[lessonTitle]!;
        BadgeLecon? badgeDebloque;
        if (nombreEtapesFaites(etoilesLecon) >= 3) {
          final match = _toutes.where((r) => r.lecon.titre == lessonTitle);
          if (match.isNotEmpty) {
            final badge = badgePourLecon(
              match.first,
              etoilesLecon,
              memoire: _memoire,
            );
            _rangsBadgesConnus[lessonTitle] = badge.niveau.rang;
            if (badge.debloque) badgeDebloque = badge;
          }
        }
        if (badgeDebloque != null) {
          final b = badgeDebloque;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _celebrerBadgeLecon(b);
          });
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                "⭐ Étoile débloquée pour « $lessonTitle » ! (+5 💎)",
              ),
              backgroundColor: LaboPalette.warn,
              duration: const Duration(seconds: 3),
            ),
          );
        }
      }
    });
  }

  /// Paquet de cartes terminé : un diamant fixe, une seule fois par leçon et
  /// par jour (rejouer le même paquet ne rapporte rien de plus).
  Future<void> _awardDeckDiamond(String lessonTitle) async {
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now();
    final today = '${now.year}-${now.month}-${now.day}';
    final key = 'cartes_diamant_$lessonTitle';
    if (prefs.getString(key) == today) return;
    await prefs.setString(key, today);
    if (!mounted) return;
    _handleSuccess(1, combo: false);
  }

  String _getStarKey(int index) {
    if (index == 0) return "astuces";
    if (index == 1) return "train";
    return "quiz";
  }

  void _handleSuccess(int gain, {bool combo = true}) {
    final String badgeBefore = badgePour(_totalDiamonds);
    setState(() {
      if (gain == 1 && combo) {
        _currentCombo++;
        final int finalGain = (_currentCombo >= 5) ? 3 : 1;
        _totalDiamonds += finalGain;
      } else {
        _totalDiamonds += gain;
      }
      SharedPreferences.getInstance().then((prefs) async {
        await prefs.setInt('emile_diamonds', _totalDiamonds);
        LaboSyncService().signalerChangementLocal();
      });
    });
    final String badgeAfter = badgePour(_totalDiamonds);
    if (badgeAfter != badgeBefore) {
      _celebrateLevelUp(badgeAfter);
    }
  }

  void _handleFailure() {
    // Une erreur fait redescendre le combo d'un cran (au lieu de zéro).
    setState(() => _currentCombo = comboApresErreur(_currentCombo));
  }

  void _celebrateLevelUp(String newBadge) {
    SoundService().playPerfect();
    _confettiController.play();
    if (!mounted) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        backgroundColor: LaboPalette.nuit,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text("🎉", style: TextStyle(fontSize: 48)),
            const SizedBox(height: 12),
            const Text(
              "Nouveau niveau !",
              style: TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              newBadge,
              style: const TextStyle(
                color: LaboPalette.or,
                fontSize: 20,
                fontWeight: FontWeight.w900,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => Navigator.pop(context),
              style: ElevatedButton.styleFrom(
                backgroundColor: LaboPalette.or,
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(borderRadius: LaboShape.card),
              ),
              child: const Text(
                "Super ! 🚀",
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _celebrerBadgeLecon(BadgeLecon badge) {
    SoundService().playPerfect();
    _confettiController.play();
    if (!mounted) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        backgroundColor: LaboPalette.nuit,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.25, end: 1.0),
              duration: const Duration(milliseconds: 650),
              curve: Curves.elasticOut,
              builder: (_, scale, child) =>
                  Transform.scale(scale: scale, child: child),
              child: BadgeRond(
                diametre: 96,
                cleIcone: badge.cleIcone,
                niveau: badge.niveau,
                emoji: badge.emoji,
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              "Bravo, tu as eu la médaille !",
              style: TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              badge.nom,
              style: const TextStyle(
                color: LaboPalette.or,
                fontSize: 18,
                fontWeight: FontWeight.w900,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            Text(
              "Niveau ${badge.niveau.rang} · ${badge.niveau.libelle} (${badge.titreLecon})",
              style: const TextStyle(color: Colors.white70, fontSize: 13),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => Navigator.pop(context),
              style: ElevatedButton.styleFrom(
                backgroundColor: LaboPalette.or,
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(borderRadius: LaboShape.card),
              ),
              child: const Text(
                "Super ! 🚀",
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Révision ─────────────────────────────────────────────────────────────
  /// Récompense fixe, une seule fois par jour (pas de diamant par question).
  Future<int> _recompenseRevision() async {
    final prefs = await SharedPreferences.getInstance();
    final today = _memoire.aujourdhui;
    if (prefs.getString('revision_diamants_jour') == today) return 0;
    await prefs.setString('revision_diamants_jour', today);
    if (!mounted) return 0;
    _handleSuccess(kDiamantsRevision, combo: false);
    return kDiamantsRevision;
  }

  void _ouvrirRevision() {
    Navigator.of(context).push(
      RouteRapide(
        builder: (_) => RevisionView(
          questions: choisirQuestionsRevisionAvecEvaluations(
            memoire: _memoire,
            toutesQuestions: _toutesQuestions,
            lecons: _toutes,
            evaluations: _evaluations,
            aujourdhui: widget.horloge(),
          ),
          onTerminee: _recompenseRevision,
        ),
      ),
    );
  }

  void _ouvrirRevisionEvaluation(EvaluationImminente e) {
    final qs = questionsPourEvaluation(_memoire, _toutesQuestions, e.lecons);
    if (qs.isEmpty) {
      if (e.lecons.isNotEmpty) _ouvrirHub(e.lecons.first);
      return;
    }
    Navigator.of(context).push(
      RouteRapide(
        builder: (_) =>
            RevisionView(questions: qs, onTerminee: _recompenseRevision),
      ),
    );
  }

  Future<void> _ajouterEvaluation(EvaluationProgramme e) async {
    final maj = [
      for (final x in _evaluations)
        if (x.id != e.id) x,
      e,
    ];
    setState(() => _evaluations = maj);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kCleEvaluations, ecrireEvaluations(maj));
    LaboSyncService().signalerChangementLocal();
  }

  Future<void> _supprimerEvaluation(String id) async {
    final now = DateTime.now().toUtc().toIso8601String();
    final maj = [
      for (final x in _evaluations)
        x.id == id ? x.copyWith(supprimee: true, modifieLe: now) : x,
    ];
    setState(() => _evaluations = maj);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kCleEvaluations, ecrireEvaluations(maj));
    LaboSyncService().signalerChangementLocal();
  }

  Future<void> _majConfigTables(ConfigTables c) async {
    setState(() => _configTables = c);
    final prefs = await SharedPreferences.getInstance();
    if (!c.aSynchroniser) {
      await prefs.remove(kCleConfigTables);
    } else {
      await prefs.setString(kCleConfigTables, c.toJsonString());
    }
    LaboSyncService().signalerChangementLocal();
  }

  void _lancerTablesDuSoir() {
    final moment = _configTables.tableDuMoment;
    if (moment <= 0 || _navParcours) return;
    final questions = composerSeanceTables(
      tablesPrincipales: [moment],
      tablesRevision: _configTables.tablesApprises,
      memoire: _memoire,
    );
    if (questions.isEmpty) return;
    _navParcours = true;
    Navigator.of(context)
        .push(
          RouteRapide(
            builder: (_) => TablesSeanceScreen(
              titre: 'Table de $moment',
              questions: questions,
              confetti: _confettiController,
              onSuccess: () => _handleSuccess(1),
              onFailure: _handleFailure,
            ),
          ),
        )
        .then((_) {
          _navParcours = false;
          if (mounted) setState(() {});
        });
  }

  void _ouvrirTablesHub() {
    if (_navEnCours) return;
    _navEnCours = true;
    Navigator.of(context)
        .push(
          RouteRapide(
            builder: (_) => TablesHubScreen(
              config: _configTables,
              memoire: () => _memoire,
              confetti: _confettiController,
              onSuccess: () => _handleSuccess(1),
              onFailure: _handleFailure,
            ),
          ),
        )
        .then((_) {
          _navEnCours = false;
          if (mounted) setState(() {});
        });
  }

  /// « Réviser quand même » : les 12 questions les plus faibles, sans diamants.
  void _ouvrirRevisionLibre() {
    Navigator.of(context).push(
      RouteRapide(
        builder: (_) => RevisionView(
          questions: _memoire.plusFaibles(_toutesQuestions),
          onTerminee: () async => 0,
          libre: true,
        ),
      ),
    );
  }

  // ── Leçons ───────────────────────────────────────────────────────────────
  List<LeconRef> get _toutesDuNiveau {
    final niv = SettingsService().niveauActif;
    if (niv == 'Tous') return _toutes;
    return [
      for (final r in _toutes)
        if (r.lecon.niveau == niv) r,
    ];
  }

  LeconRef? get _leconDuSoir {
    final liste = _toutesDuNiveau;
    return choisirLeconDuSoir(
      liste.isNotEmpty ? liste : _toutes,
      _initialTitles,
      derniereImportee: _derniereImportee,
    );
  }

  /// Page d'une leçon (depuis « Leçons »).
  void _ouvrirHub(LeconRef r) {
    if (_navEnCours) return; // un 2e appui rapide n'ouvre pas deux pages
    _navEnCours = true;
    var courante = r; // change après une modification faite depuis la page
    Navigator.of(context)
        .push(
          RouteRapide(
            builder: (_) => StatefulBuilder(
              builder: (hubContext, majHub) {
                final r = courante;
                Future<void> modifier() async {
                  final nouvelle = await _modifierAvecCode(r);
                  if (nouvelle != null && hubContext.mounted) {
                    majHub(() => courante = nouvelle);
                  }
                }

                return r.lecon.estDictee
                    ? DicteeHubScreen(
                        key: ObjectKey(r.lecon),
                        onModifier: modifier,
                        lecon: r,
                        etoiles: () => _etoilesDe(r.lecon.titre),
                        memoire: () => _memoire,
                        vus: () => _motsVus[r.lecon.titre] ?? const {},
                        lancer: (_) => _lancerDicteeCahier(r),
                        lancerCahier: () => _lancerDicteeCahier(r),
                        lancerEtape: (e) => _lancerEtapeChemin(r, e),
                        cheminFait: () => _cheminDe(r.lecon.titre),
                        bilan: () => _bilanDe(r.lecon),
                        relireBilan: r.lecon.dictee!.langue == 'en'
                            ? null
                            : () => _relireBilan(r),
                        lancerChasse: (n) => _lancerChasse(r, n),
                        niveau2Debloque: () =>
                            _prefs?.getBool(cleChasseNiveau2(r.lecon.titre)) ??
                            false,
                        medailles: () => _medaillesDe(r.lecon.titre),
                        sansMotRouge: () => _sansMotRouge(r.lecon.titre),
                        diamantPret: () => _diamantPret(r.lecon.titre),
                        suivi: _prefs == null
                            ? null
                            : () => suiviStocke(_prefs!, r.lecon.titre),
                        classer: () => _lancerClassement(r),
                        horloge: widget.horloge,
                      )
                    : LeconHubScreen(
                        key: ObjectKey(r.lecon),
                        onModifier: modifier,
                        lecon: r,
                        etoiles: () => _etoilesDe(r.lecon.titre),
                        maitrise: () => maitriseLecon(_memoire, r.lecon),
                        nbARevoir: () => nbARevoirLecon(_memoire, r.lecon),
                        lancer: (etapes, {required complet}) =>
                            _lancerParcours(r, etapes, complet: complet),
                      );
              },
            ),
          ),
        )
        .then((_) {
          _navEnCours = false;
          if (mounted) setState(() {});
        });
  }

  /// Lance un parcours guidé (leçon complète ou étape isolée).
  Future<void> _lancerParcours(
    LeconRef r,
    List<int> etapes, {
    required bool complet,
    int depart = 0,
  }) {
    if (etapes.isEmpty) return Future.value();
    if (_navParcours) return Future.value();
    _navParcours = true;
    return Navigator.of(context)
        .push(
          RouteRapide(
            builder: (_) => ParcoursScreen(
              lesson: r.lecon,
              etapes: etapes,
              depart: depart,
              complet: complet,
              confetti: _confettiController,
              etoiles: () => _etoilesDe(r.lecon.titre),
              diamants: _diamantsNotif,
              onDiamondEarned: () => _awardDeckDiamond(r.lecon.titre),
              onEtoile: (i) => _unlockLessonStar(r.lecon.titre, i),
              onSuccess: _handleSuccess,
              onFailure: _handleFailure,
              onRetourAccueil: () {
                if (mounted) setState(() => _currentIndex = 0);
              },
            ),
          ),
        )
        .then((_) {
          _navParcours = false;
          if (mounted) setState(() {});
        });
  }

  // ── Dictée ───────────────────────────────────────────────────────────────
  LeconRef? get _dicteeDeLaSemaine =>
      dicteeCouranteParLangue(_toutesDuNiveau, 'fr') ??
      dicteeCouranteParLangue(_toutes, 'fr');

  LeconRef? get _anglaisDeLaSemaine =>
      dicteeCouranteParLangue(_toutesDuNiveau, 'en') ??
      dicteeCouranteParLangue(_toutes, 'en');

  /// Sur cahier (dictée et English test) : Émile écrit à la main. Les
  /// mots rouges sont gardés sur l'appareil (`dictee_rouges_<titre>`).
  Future<void> _lancerDicteeCahier(
    LeconRef r, {
    ModeCahier mode = ModeCahier.complet,
  }) async {
    var d = r.lecon.dictee!;
    final titre = r.lecon.titre;
    if (mode == ModeCahier.bilan) {
      // Jamais sans validation de Papa : le texte validé remplace les phrases.
      final b = _bilanDe(r.lecon);
      if (!bilanDisponible(b)) return;
      d = d.copyWith(phrases: phrasesDuBilan(b!.texte));
    }
    if (_navParcours) return;
    _navParcours = true;
    // Dictée de français arrêtée un autre jour (oubliée si le texte a changé).
    // La sauvegarde se fait à chaque pas, sur l'appareil seulement.
    final cle = cleRepriseDictee(titre, mode: mode);
    // Dictée de mots (français) : quelques mots d'anciennes dictées reviennent,
    // sans annonce, mélangés aux nouveaux (diamant).
    final plan = d.langue != 'en' && mode == ModeCahier.motsDictes
        ? _planRetour(titre)
        : const <RappelPrevu>[];
    final rappels = motsDeRappel(plan, _dicteeDe, d);
    final phrases = textesDuMode(d, titre, mode, rappels: rappels);
    final reprise = RepriseDictee.lire(_prefs?.getString(cle), phrases);
    if (reprise == null) await _prefs?.remove(cle);
    if (!mounted) {
      _navParcours = false;
      return;
    }
    await Navigator.of(context).push(
      RouteRapide(
        builder: (_) => DicteeCahierScreen(
          dictee: d,
          titre: titre,
          mode: mode,
          motsPieges: mode == ModeCahier.decouverte
              ? motsDeLaFeuille(d)
              : motsPiegesDeLaDictee(d, _memoire),
          voix: _voix,
          etoilesAvant: _etoilesDe(titre),
          medaillesAvant: _medaillesDe(titre),
          medaillesFin: (etoiles) => _majMedailles(titre, etoiles: etoiles),
          diamantPret: () => _diamantPret(titre),
          motsRappel: rappels,
          onPapaVerifie: (rouges) => _papaVerifie(titre, rouges),
          // English test : les 3 anciennes étoiles. Français : une étoile par
          // étape finie, voir [onEtapeFinie].
          onEtoile: (i) {
            if (d.langue == 'en') _unlockLessonStar(titre, i);
          },
          onEtapeFinie: (rates) {
            if (d.langue != 'en') {
              _etapeFrFinie(
                titre,
                mode,
                rates,
                plan: plan,
                dictes: [
                  for (final m in motsPourDicteeDeMots(
                    d,
                    titre,
                    rappels: rappels,
                  ))
                    m.mot,
                ],
              );
            }
            _marquerChemin(
              titre,
              d.langue == 'en'
                  ? (mode == ModeCahier.decouverte
                        ? EtapeChemin.apprendre
                        : EtapeChemin.ecrire)
                  : etapeDuMode(mode),
            );
          },
          onRouges: (rouges, difficiles) {
            if (mode == ModeCahier.complet) {
              _enregistrerMotsRouges(titre, rouges, difficiles);
            }
          },
          onChasse: (chasse, rouges) =>
              _enregistrerChasse(titre, chasse, rouges),
          reprise: reprise,
          onReprise: (r) => r == null
              ? _prefs?.remove(cle)
              : _prefs?.setString(cle, r.ecrire(phrases)),
        ),
      ),
    );
    _navParcours = false;
    if (mounted) setState(() {});
  }

  // ── Le chemin de la dictée (progression locale, rien de synchronisé) ─────
  Set<EtapeChemin> _cheminDe(String titre) =>
      lireChemin(_prefs?.getString(cleCheminDictee(titre)));

  Future<void> _marquerChemin(String titre, EtapeChemin etape) async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    final fait = lireChemin(prefs.getString(cleCheminDictee(titre)))
      ..add(etape);
    await prefs.setString(cleCheminDictee(titre), ecrireChemin(fait));
    if (mounted) setState(() {});
  }

  /// Ouvre une étape du chemin : toutes s'ouvrent, dans n'importe quel ordre.
  Future<void> _lancerEtapeChemin(LeconRef r, EtapeChemin e) {
    switch (e) {
      case EtapeChemin.decouvrir:
        return _lancerDicteeCahier(r, mode: ModeCahier.decouverte);
      case EtapeChemin.dicteeMots:
        return _lancerDicteeCahier(r, mode: ModeCahier.motsDictes);
      case EtapeChemin.dicteePhrases:
        return _lancerDicteeCahier(r);
      case EtapeChemin.chasse:
        return _lancerChasse(r, 1);
      case EtapeChemin.bilan:
        return _lancerDicteeCahier(r, mode: ModeCahier.bilan);
      case EtapeChemin.apprendre:
        return _lancerDicteeCahier(r, mode: ModeCahier.decouverte);
      case EtapeChemin.ecrire:
        return _lancerDicteeCahier(r);
    }
  }

  // ── Dictée bilan : texte local, à relire puis validé par Papa ───────────
  BilanDictee? _bilanDe(LessonModel l) {
    final d = l.dictee;
    if (d == null) return null;
    return bilanActuel(_prefs?.getString(cleBilanDictee(l.titre)), d);
  }

  Future<void> _relireBilan(LeconRef r) async {
    final ok = await demanderCodeParent(context);
    if (!ok || !mounted) return;
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    final titre = r.lecon.titre;
    final d = r.lecon.dictee!;
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DicteeBilanView(
          titre: titre,
          dictee: d,
          depart: _bilanDe(r.lecon),
          enregistrer: (b) async {
            if (b == null) {
              await prefs.remove(cleBilanDictee(titre));
            } else {
              await prefs.setString(cleBilanDictee(titre), b.ecrire());
            }
          },
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _enregistrerMotsRouges(
    String titre,
    List<String> rouges,
    List<String> difficiles,
  ) async {
    _motsRougesCache = null;
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    final cle = cleMotsRouges(titre);
    final maintenant = widget.horloge();
    await prefs.setString(
      cle,
      ajouterSeanceRouges(
        prefs.getString(cle),
        SeanceRouges(
          jour: jourLocal(maintenant),
          rouges: rouges,
          difficiles: difficiles,
          id: maintenant.toUtc().toIso8601String(),
        ),
      ),
    );
    _majMedailles(titre);
    LaboSyncService().signalerChangementLocal();
  }

  // ── Médailles de la dictée, « Papa vérifie » ─────────────────────────────
  MedaillesDictee _medaillesDe(String titre) =>
      _medailles[titre] ?? const MedaillesDictee();

  DicteeModel? _dicteeDe(String titre) {
    for (final r in _toutes) {
      if (r.lecon.titre == titre && r.lecon.estDictee) {
        return r.lecon.dictee;
      }
    }
    return null;
  }

  /// Français : les mots de retour sont justes mais l'Or manque encore.
  bool _diamantPret(String titre) {
    final prefs = _prefs;
    if (prefs == null || !_estDicteeFr(titre)) return false;
    return diamantPret(suiviStocke(prefs, titre), _medaillesDe(titre));
  }

  /// Vrai si la dictée n'a jamais eu de mot rouge.
  bool _sansMotRouge(String titre) {
    final h = lireHistoriqueRouges(_prefs?.getString(cleMotsRouges(titre)));
    return h.isNotEmpty && h.every((s) => s.rouges.isEmpty);
  }

  /// Le badge d'une leçon ; celui d'une dictée montre sa médaille.
  BadgeLecon _badgeLecon(LeconRef r) {
    final b = badgePourLecon(r, _etoilesDe(r.lecon.titre), memoire: _memoire);
    return r.lecon.estDictee
        ? badgeAvecNiveau(b, _medaillesDe(r.lecon.titre).niveau)
        : b;
  }

  /// Recalcule les médailles d'une dictée (une médaille gagnée
  /// n'est jamais perdue), les enregistre et prévient la synchro. Avec
  /// [annoncer], une nouvelle médaille est annoncée.
  MedaillesDictee _majMedailles(
    String titre, {
    List<bool>? etoiles,
    bool annoncer = false,
  }) {
    final prefs = _prefs;
    final d = _dicteeDe(titre);
    if (prefs == null || d == null) return _medaillesDe(titre);
    final avant = medaillesStockees(prefs, titre);
    // Français (2.0.47) : l'échelle suit le suivi, plus les mots rouges.
    final apres = d.langue != 'en'
        ? majMedaillesDicteeFr(prefs, titre, jour: jourLocal(widget.horloge()))
        : majMedaillesDictee(
            prefs,
            titre,
            etoiles ?? _etoilesDe(titre),
            jour: jourLocal(widget.horloge()),
            jourBilan: jourBilanDe(d),
          );
    _medailles[titre] = apres;
    final nouvelles = apres.nouvellesPar(avant);
    if (nouvelles.isNotEmpty) {
      LaboSyncService().signalerChangementLocal();
      if (annoncer && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${nouvelles.last.emoji} Médaille ${nouvelles.last.libelle} '
              'pour « $titre » !',
            ),
            backgroundColor: LaboPalette.warn,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
    return apres;
  }

  /// « Papa vérifie » : le parent a corrigé les mots rouges de la séance qui
  /// vient de finir. Les mots rouges (donc la Révision du jour) changent ;
  /// aucune étoile n'est retirée et aucune médaille perdue.
  Future<MedaillesDictee> _papaVerifie(
    String titre,
    List<String> rouges,
  ) async {
    _motsRougesCache = null;
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    final maintenant = widget.horloge();
    final cle = cleMotsRouges(titre);
    await prefs.setString(
      cle,
      remplacerRougesDerniereSeance(
        prefs.getString(cle),
        rouges,
        jour: jourLocal(maintenant),
        maj: maintenant.toUtc().toIso8601String(),
      ),
    );
    final m = _majMedailles(titre);
    LaboSyncService().signalerChangementLocal();
    if (mounted) setState(() {});
    return m;
  }

  /// Chasse aux fautes seule sur le texte de la dictée (niveau 1 ou 2), en
  /// priorité sur les mots rouges de la dernière séance.
  Future<void> _lancerChasse(LeconRef r, int niveau) async {
    final d = r.lecon.dictee!;
    final titre = r.lecon.titre;
    if (_navParcours) return;
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    if (!mounted) return;
    final historique = lireHistoriqueRouges(
      prefs.getString(cleMotsRouges(titre)),
    );
    final rouges = motsRougesActuels(historique);
    final graine = DateTime.now().millisecondsSinceEpoch;
    final texte = d.langue == 'en'
        ? fabriquerFautesAnglais(d.mots, rouges: rouges, seed: graine)
        : fabriquerFautes(
            phrasesDeLaDictee(d),
            seed: graine,
            rouges: rouges,
            difficiles: historique.isEmpty
                ? const []
                : historique.last.difficiles,
            motsRegle: motsDeLaRegle(d),
            regle: d.regle,
          );
    if (texte.fautes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Ce texte est trop court pour une chasse aux fautes.'),
        ),
      );
      return;
    }
    _navParcours = true;
    await Navigator.of(context).push(
      RouteRapide(
        builder: (_) => ChasseFautesScreen(
          titre: titre,
          texte: texte,
          niveau: niveau,
          onTerminee: (c) => _enregistrerChasse(titre, c, rouges),
        ),
      ),
    );
    _navParcours = false;
    if (mounted) setState(() {});
  }

  /// Une chasse est finie : le niveau 2 se débloque après une réussite au
  /// niveau 1, et chaque mot rouge de [rouges] touché par une faute est noté
  /// (jour, retrouvé du premier coup ou non). Données locales.
  Future<void> _enregistrerChasse(
    String titre,
    ChasseFautes c,
    List<String> rouges,
  ) async {
    _motsRougesCache = null;
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    if (debloqueNiveau2(c)) {
      await prefs.setBool(cleChasseNiveau2(titre), true);
    }
    if (c.reussie) {
      await _marquerChemin(titre, EtapeChemin.chasse);
      if (_estDicteeFr(titre)) {
        final jour = jourLocal(widget.horloge());
        final avant = suiviStocke(prefs, titre);
        final apres = avant.avecChasse(jour);
        if (apres != avant) ecrireSuivi(prefs, titre, apres);
      }
    }
    if (c.niveau == 2 && c.reussie) {
      await noterNiveau2Reussi(prefs, titre, jourLocal(widget.horloge()));
    }
    final cle = cleReussitesRouges(titre);
    var json = prefs.getString(cle);
    var change = false;
    for (final (mot, ok) in resultatsRouges(c, rouges)) {
      json = ajouterEssaiMotRouge(
        json,
        mot,
        jourLocal(widget.horloge()),
        reussi: ok,
      );
      change = true;
    }
    if (change) await prefs.setString(cle, json!);
    _majMedailles(titre, annoncer: true);
    LaboSyncService().signalerChangementLocal();
    if (mounted) setState(() {});
  }

  // ── Mots rouges dans la Révision du jour ─────────────────────────────────
  List<(MotRougeDu, TexteAvecFautes)>? _motsRougesCache;
  String _motsRougesJour = '';

  /// Les petites chasses de mots rouges à faire aujourd'hui (une phrase, une
  /// faute par mot) ; un mot qui ne permet aucune faute sûre est laissé de côté.
  List<(MotRougeDu, TexteAvecFautes)> get _motsRougesDuJour {
    final now = widget.horloge();
    final jour = jourLocal(now);
    final cache = _motsRougesCache;
    if (cache != null && _motsRougesJour == jour) return cache;
    final prefs = _prefs;
    final res = <(MotRougeDu, TexteAvecFautes)>[];
    if (prefs != null) {
      final historiques = <String, List<SeanceRouges>>{};
      final reussites = <String, Map<String, List<EssaiMotRouge>>>{};
      final dictees = <String, DicteeModel>{};
      for (final r in _toutes) {
        final d = r.lecon.dictee;
        if (d == null) continue;
        final titre = r.lecon.titre;
        final h = lireHistoriqueRouges(prefs.getString(cleMotsRouges(titre)));
        if (h.isEmpty) continue;
        historiques[titre] = h;
        reussites[titre] = lireReussitesRouges(
          prefs.getString(cleReussitesRouges(titre)),
        );
        dictees[titre] = d;
      }
      final dus = motsRougesDus(
        historiques: historiques,
        reussites: reussites,
        aujourdhui: jour,
        seuil: ajouterJours(now, -kJoursMotsRouges),
        max: 100,
      );
      for (final m in dus) {
        if (res.length >= kMotsRougesParJour) break;
        final d = dictees[m.titre]!;
        final graine = Object.hash(jour, m.mot);
        final t = d.langue == 'en'
            ? miniChasseRougeAnglais(d.mots, m.mot, seed: graine)
            : miniChasse(phrasesDeLaDictee(d), m.mot, seed: graine);
        if (t != null) res.add((m, t));
      }
    }
    _motsRougesJour = jour;
    return _motsRougesCache = res;
  }

  Future<void> _lancerMotsRouges() async {
    final liste = _motsRougesDuJour;
    if (liste.isEmpty || _navParcours) return;
    _navParcours = true;
    await Navigator.of(context).push(
      RouteRapide(
        builder: (_) => ChasseMotsRougesScreen(
          chasses: liste,
          onResultat: _enregistrerEssaiMotRouge,
        ),
      ),
    );
    _navParcours = false;
    _motsRougesCache = null;
    if (mounted) setState(() {});
  }

  Future<void> _enregistrerEssaiMotRouge(MotRougeDu m, bool reussi) async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    final cle = cleReussitesRouges(m.titre);
    await prefs.setString(
      cle,
      ajouterEssaiMotRouge(
        prefs.getString(cle),
        m.mot,
        jourLocal(widget.horloge()),
        reussi: reussi,
      ),
    );
    _majMedailles(m.titre, annoncer: true);
    LaboSyncService().signalerChangementLocal();
  }

  /// L'exercice à classer sur la règle de la semaine (sans étoile).
  Future<void> _lancerClassement(LeconRef r) async {
    final exercices = [
      for (final e in r.lecon.exercices)
        if (e.type == ExerciseType.classement) e,
    ];
    if (exercices.isEmpty || _navParcours) return;
    _navParcours = true;
    await Navigator.of(context).push(
      RouteRapide(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Classer avec la règle')),
          body: SafeArea(
            top: false,
            child: ExerciseView(
              lesson: r.lecon.copyWith(exercices: exercices),
              horsSeance: true,
              onSuccess: () => _handleSuccess(1),
              onFailure: _handleFailure,
              onPerfectScore: () {},
            ),
          ),
        ),
      ),
    );
    _navParcours = false;
    if (mounted) setState(() {});
  }

  // ── Modification d'une leçon ─────────────────────────────────────────────
  /// Depuis la liste ou la page d'une leçon : code parent d'abord.
  Future<LeconRef?> _modifierAvecCode(LeconRef r) async {
    final ok = await demanderCodeParent(context);
    if (!ok || !mounted) return null;
    return _modifierLecon(r);
  }

  /// Ouvre l'écran de modification puis enregistre. Renvoie la leçon
  /// enregistrée, ou null si rien n'a changé.
  Future<LeconRef?> _modifierLecon(LeconRef r) async {
    final titre = r.lecon.titre;
    final autres = {
      for (final x in _toutes)
        if (x.lecon.titre != titre) x.lecon.titre,
    };
    await MemoireService().charger();
    await QuestionsMasqueesService().charger();
    if (!mounted) return null;
    final res = await Navigator.of(context).push<ResultatEdition>(
      MaterialPageRoute(
        builder: (_) => r.lecon.estDictee
            ? DicteeEditionView(
                initiale: LeconImportee(r.matiere, r.lecon),
                titresInterdits: autres,
                complet: true,
              )
            : EditionLeconView(
                initiale: LeconImportee(r.matiere, r.lecon),
                titresInterdits: autres,
                suivies: {
                  ..._memoire.etats.keys,
                  ...QuestionsMasqueesService().masquees,
                },
              ),
      ),
    );
    if (res == null || !mounted) return null;

    return _enregistrerModification(r, res);
  }

  LeconRef? _trouverLecon(String titre) {
    for (final x in _toutes) {
      if (x.lecon.titre == titre) return x;
    }
    return null;
  }

  /// La synchro a changé la leçon pendant la correction : rien n'est
  /// enregistré, on repart de la version à jour.
  Future<LeconRef?> _repartirDeLaVersionAJour(String titre) async {
    if (!mounted) return null;
    final existe = _trouverLecon(titre) != null;
    final rouvrir = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('La leçon a changé entre-temps'),
        content: Text(
          existe
              ? '« $titre » a été modifiée ailleurs pendant ta correction. '
                    'Rien n\'a été enregistré : refais-la sur la version à '
                    'jour.'
              : '« $titre » a été renommée ou supprimée ailleurs pendant ta '
                    'correction. Rien n\'a été enregistré.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('FERMER'),
          ),
          if (existe)
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('ROUVRIR'),
            ),
        ],
      ),
    );
    final actuelle = _trouverLecon(titre);
    if (rouvrir != true || actuelle == null || !mounted) return null;
    return _modifierLecon(actuelle);
  }

  /// Remplace la leçon [ancienne] par sa version modifiée : tout ce qui dépend
  /// du titre et du texte des questions suit, ici et sur les autres appareils.
  Future<LeconRef?> _enregistrerModification(
    LeconRef ancienne,
    ResultatEdition res,
  ) async {
    final avant = ancienne.lecon;
    final apres = res.importee.lecon;
    final ancienTitre = avant.titre;
    final titre = apres.titre;
    final matiere = res.importee.matiere;
    final renommee = titre != ancienTitre;
    final deplacee = matiere != ancienne.matiere;
    if (!deplacee && jsonEncode(apres.toJson()) == jsonEncode(avant.toJson())) {
      return null;
    }
    final changements = changementsDeCles(
      avant,
      apres,
      origines: res.origines,
      aZero: res.aZero,
    );
    final le = DateTime.now().toUtc().toIso8601String();

    var perimee = false;
    var titrePris = false;
    await LaboSyncService().modifierLecons(() async {
      // Vérifié ici : plus rien ne peut changer jusqu'à l'enregistrement.
      final actuelle = _trouverLecon(ancienTitre);
      if (!mounted ||
          actuelle == null ||
          actuelle.matiere != ancienne.matiere ||
          jsonEncode(actuelle.lecon.toJson()) != jsonEncode(avant.toJson())) {
        perimee = true;
        return;
      }
      if (renommee &&
          titreDejaPris(titre, [
            for (final x in _toutes)
              if (x.lecon.titre != ancienTitre) x.lecon.titre,
          ])) {
        titrePris = true;
        return;
      }
      setState(() {
        _cacheQuestions = null;
        var place = false;
        for (final m in _database.keys.toList()) {
          final liste = _database[m]!;
          final i = liste.indexWhere((l) => l.titre == ancienTitre);
          if (i < 0) continue;
          if (m == matiere && !place) {
            liste[i] = apres;
            place = true;
          } else {
            liste.removeAt(i);
          }
        }
        if (!place) _database.putIfAbsent(matiere, () => []).add(apres);
        _database.removeWhere((_, liste) => liste.isEmpty);
        if (_matiereFiltre != null && !_database.containsKey(_matiereFiltre)) {
          _matiereFiltre = null;
        }
        if (renommee) {
          final etoiles = _lessonsRewards.remove(ancienTitre);
          if (etoiles != null) _lessonsRewards[titre] = etoiles;
          final rang = _rangsBadgesConnus.remove(ancienTitre);
          if (rang != null) _rangsBadgesConnus[titre] = rang;
          if (_derniereImportee == ancienTitre) _derniereImportee = titre;
          final motsVus = _motsVus.remove(ancienTitre);
          if (motsVus != null) _motsVus[titre] = motsVus;
        }
      });

      final prefs = await SharedPreferences.getInstance();
      // Noté en premier : la synchro fera suivre ce qui reste sous l'ancien
      // titre ou l'ancien texte.
      if (renommee) {
        await _annulerRenommage(prefs, titre);
        final renommages = lireRenommages(prefs.getString(kCleRenommages));
        renommages[ancienTitre] = Renommage(titre, le, {
          for (final (de, vers) in changements)
            if (vers.isNotEmpty) de: vers,
        });
        await prefs.setString(kCleRenommages, ecrireRenommages(renommages));
      }
      final anciennesCles = clesDesLecons([avant]);
      await _noterCorrections(
        prefs,
        // Une question qui prend une clé annule son ancienne correction.
        clesDesLecons([apres]).difference(anciennesCles),
        changements,
        le,
      );
      await _noterBaseRetiree(prefs, ancienTitre);
      if (renommee) await _deplacerClesDuTitre(prefs, ancienTitre, titre);

      final presentes = clesDesLecons([for (final x in _toutes) x.lecon]);
      await MemoireService().appliquerCorrections(changements, presentes);
      await QuestionsMasqueesService().appliquerCorrections(
        changements,
        presentes,
      );
      await _saveCustomLessons();
      if (renommee || deplacee) {
        LaboSyncService().signalerSuppressionLecon(
          ancienne.matiere,
          ancienTitre,
        );
      }
      LaboSyncService().signalerChangementLocal(
        matiereAjoutee: matiere,
        titreAjoute: titre,
      );
    });
    if (!mounted) return null;
    if (perimee) return _repartirDeLaVersionAJour(ancienTitre);
    if (titrePris) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Une autre leçon porte déjà ce titre.'),
          backgroundColor: LaboPalette.rouge,
        ),
      );
      return null;
    }
    setState(() => _cacheQuestions = null);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('✅ Leçon « $titre » enregistrée.'),
        backgroundColor: LaboPalette.good,
        duration: const Duration(seconds: 3),
      ),
    );
    return LeconRef(matiere, apres);
  }

  void _continuerLeconDuSoir() {
    final r = _leconDuSoir;
    if (r == null) return;
    final etapes = etapesDisponibles(r.lecon);
    _lancerParcours(
      r,
      etapes,
      complet: true,
      depart: departParcours(etapes, _etoilesDe(r.lecon.titre)),
    );
  }

  /// Ajouter une leçon : code parent d'abord, puis collage du JSON.
  Future<void> _ajouterLecon() async {
    final ok = await demanderCodeParent(context);
    if (!ok || !mounted) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => ImportLeconView(
        onLessonImported: _surImport,
        titresExistants: {for (final r in _toutes) r.lecon.titre},
        titresDictees: _titresDictees,
      ),
    );
  }

  Set<String> get _titresDictees => {
    for (final r in _toutes)
      if (r.lecon.estDictee) r.lecon.titre,
  };

  void _surImport(String matiere, LessonModel newLesson) {
    unawaited(
      LaboSyncService().modifierLecons(() => _importer(matiere, newLesson)),
    );
  }

  Future<void> _importer(String matiere, LessonModel newLesson) async {
    final lecon = newLesson.dateAjout == null
        ? newLesson.copyWith(
            dateAjout: DateTime.now().toUtc().toIso8601String(),
          )
        : newLesson;
    // Même titre sous une autre matière : l'ancien document de synchro doit
    // disparaître, sinon il reviendrait.
    final deplacees = [
      for (final r in _toutes)
        if (r.lecon.titre == lecon.titre &&
            r.matiere != matiere &&
            !_leconsDeBase.contains(r.lecon))
          r.matiere,
    ];
    for (final m in deplacees) {
      LaboSyncService().signalerSuppressionLecon(m, lecon.titre);
    }
    setState(() {
      _cacheQuestions = null;
      // Si une leçon du même titre existe déjà, on la remplace proprement
      // tout en conservant ses étoiles et son badge existants.
      for (final m in _database.keys.toList()) {
        _database[m]!.removeWhere((l) => l.titre == lecon.titre);
        if (_database[m]!.isEmpty) _database.remove(m);
      }
      if (!_database.containsKey(matiere)) _database[matiere] = [];
      _database[matiere]!.add(lecon);
      // Une dictée a sa propre carte : elle ne change pas la leçon du soir.
      if (!lecon.estDictee) _derniereImportee = lecon.titre;
      if (lecon.estDictee) _motsVus.putIfAbsent(lecon.titre, () => {});
      _lessonsRewards.putIfAbsent(lecon.titre, () => [false, false, false]);
    });
    final prefs = await SharedPreferences.getInstance();
    final titre = lecon.titre;
    if (!lecon.estDictee) {
      await prefs.setString('derniere_lecon_importee', titre);
    }
    await _noterBaseRetiree(prefs, titre);
    await _annulerRenommage(prefs, titre);
    await _noterCorrections(
      prefs,
      clesDesLecons([lecon]),
      const [],
      DateTime.now().toUtc().toIso8601String(),
    );
    _relireProgression(prefs, lecon);
    await _saveCustomLessons();
    LaboSyncService().signalerChangementLocal(
      matiereAjoutee: matiere,
      titreAjoute: titre,
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('✅ Leçon « $titre » sauvegardée !'),
          backgroundColor: LaboPalette.good,
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  /// Note les corrections de questions : celles des clés [reprises] par une
  /// question sont annulées, puis les [changements] sont ajoutés.
  Future<void> _noterCorrections(
    SharedPreferences prefs,
    Set<String> reprises,
    List<(String, String)> changements,
    String le,
  ) async {
    final corrections = lireCorrections(prefs.getString(kCleCorrections));
    var change = changements.isNotEmpty;
    for (final cle in reprises) {
      if (!corrections.containsKey(cle)) continue;
      corrections[cle] = Correction(cle, le);
      change = true;
    }
    for (final (de, vers) in changements) {
      corrections[de] = Correction(vers, le);
    }
    if (change) {
      await prefs.setString(kCleCorrections, ecrireCorrections(corrections));
    }
  }

  /// Une leçon de base renommée, remplacée ou supprimée ne doit pas revenir.
  Future<void> _noterBaseRetiree(SharedPreferences prefs, String titre) async {
    if (!_initialTitles.contains(titre)) return;
    final supprimees = {
      ...?prefs.getStringList('deleted_initial_lessons'),
      titre,
    };
    await prefs.setStringList(
      'deleted_initial_lessons',
      supprimees.toList()..sort(),
    );
  }

  /// Une leçon porte de nouveau [titre] : sa progression ne doit plus suivre un
  /// ancien renommage.
  Future<void> _annulerRenommage(SharedPreferences prefs, String titre) async {
    final r = lireRenommages(prefs.getString(kCleRenommages));
    if (r[titre]?.vers.isEmpty ?? true) return;
    r[titre] = Renommage('', DateTime.now().toUtc().toIso8601String());
    await prefs.setString(kCleRenommages, ecrireRenommages(r));
  }

  /// Relit la progression déjà enregistrée sous ce titre (leçon supprimée puis
  /// réimportée, par exemple).
  void _relireProgression(SharedPreferences prefs, LessonModel l) {
    if (!mounted) return;
    setState(() {
      final avant = _etoilesDe(l.titre);
      _lessonsRewards[l.titre] = estDicteeFrancais(l)
          ? List<bool>.of(suiviStocke(prefs, l.titre).etoiles)
          : [
              for (var i = 0; i < 3; i++)
                avant[i] ||
                    (prefs.getBool('${l.titre}_star_${_getStarKey(i)}') ??
                        false),
            ];
      if (l.estDictee) {
        _motsVus
            .putIfAbsent(l.titre, () => {})
            .addAll(prefs.getStringList('seance_vus_${l.titre}') ?? const []);
      }
    });
  }

  Future<void> _deplacerClesDuTitre(
    SharedPreferences prefs,
    String ancienTitre,
    String propre,
  ) async {
    for (final s in ['astuces', 'train', 'quiz']) {
      final v = prefs.getBool('${ancienTitre}_star_$s');
      if (v != null) {
        final deja = prefs.getBool('${propre}_star_$s') ?? false;
        await prefs.setBool('${propre}_star_$s', v || deja);
        await prefs.remove('${ancienTitre}_star_$s');
      }
    }
    final carte = prefs.getString('cartes_diamant_$ancienTitre');
    if (carte != null) {
      await prefs.setString('cartes_diamant_$propre', carte);
      await prefs.remove('cartes_diamant_$ancienTitre');
    }
    final vus = prefs.getStringList('seance_vus_$ancienTitre');
    if (vus != null) {
      await prefs.setStringList(
        'seance_vus_$propre',
        {...vus, ...?prefs.getStringList('seance_vus_$propre')}.toList(),
      );
      await prefs.remove('seance_vus_$ancienTitre');
    }
    final rouges = prefs.getString(cleMotsRouges(ancienTitre));
    if (rouges != null) {
      if (prefs.getString(cleMotsRouges(propre)) == null) {
        await prefs.setString(cleMotsRouges(propre), rouges);
      }
      await prefs.remove(cleMotsRouges(ancienTitre));
    }
    for (final cle in [cleReussitesRouges]) {
      final v = prefs.getString(cle(ancienTitre));
      if (v != null) {
        if (prefs.getString(cle(propre)) == null) {
          await prefs.setString(cle(propre), v);
        }
        await prefs.remove(cle(ancienTitre));
      }
    }
    final med = prefs.getString(cleMedaillesDictee(ancienTitre));
    if (med != null) {
      final fusion = MedaillesDictee.lire(med).fusion(
        MedaillesDictee.lire(prefs.getString(cleMedaillesDictee(propre))),
      );
      await prefs.setString(cleMedaillesDictee(propre), fusion.ecrire());
      await prefs.remove(cleMedaillesDictee(ancienTitre));
    }
    final suivi = prefs.getString(cleSuiviDictee(ancienTitre));
    if (suivi != null) {
      final fusion = SuiviDictee.lire(suivi).fusion(
        SuiviDictee.lire(prefs.getString(cleSuiviDictee(propre))),
      );
      await prefs.setString(cleSuiviDictee(propre), fusion.ecrire());
      await prefs.remove(cleSuiviDictee(ancienTitre));
    }
    final jours = prefs.getStringList(cleChasseNiveau2Reussie(ancienTitre));
    if (jours != null) {
      await prefs.setStringList(
        cleChasseNiveau2Reussie(propre),
        {
          ...jours,
          ...?prefs.getStringList(cleChasseNiveau2Reussie(propre)),
        }.toList()..sort(),
      );
      await prefs.remove(cleChasseNiveau2Reussie(ancienTitre));
    }
    final n2 = prefs.getBool(cleChasseNiveau2(ancienTitre));
    if (n2 != null) {
      if (n2) await prefs.setBool(cleChasseNiveau2(propre), true);
      await prefs.remove(cleChasseNiveau2(ancienTitre));
    }
    if (prefs.getString('derniere_lecon_importee') == ancienTitre) {
      await prefs.setString('derniere_lecon_importee', propre);
    }
  }

  void _remplacerLecon(String titre) {
    Navigator.pop(context); // ferme l'Espace Parent
    String niveauActuel = SettingsService().niveauActif == 'Tous'
        ? 'CE2'
        : SettingsService().niveauActif;
    for (final r in _toutes) {
      if (r.lecon.titre == titre) {
        niveauActuel = r.lecon.niveau;
        break;
      }
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => ImportLeconView(
        onLessonImported: _surImport,
        titreForce: titre,
        niveauForce: niveauActuel,
        titresExistants: {for (final r in _toutes) r.lecon.titre},
        titresDictees: _titresDictees,
      ),
    );
  }

  void _supprimerLecon(String titre) {
    Navigator.pop(context); // ferme l'Espace Parent
    unawaited(LaboSyncService().modifierLecons(() => _retirer(titre)));
  }

  Future<void> _retirer(String titre) async {
    final aSupprimerSync = <(String, String)>[];
    for (final m in _database.keys) {
      for (final l in _database[m]!) {
        if (l.titre == titre && !_leconsDeBase.contains(l)) {
          aSupprimerSync.add((m, l.titre));
        }
      }
    }
    setState(() {
      _cacheQuestions = null;
      for (final m in _database.keys.toList()) {
        _database[m]!.removeWhere((l) => l.titre == titre);
        if (_database[m]!.isEmpty) _database.remove(m);
      }
      _lessonsRewards.remove(titre);
      if (_matiereFiltre != null && !_database.containsKey(_matiereFiltre)) {
        _matiereFiltre = null;
      }
    });
    if (_initialTitles.contains(titre)) {
      await _noterBaseRetiree(await SharedPreferences.getInstance(), titre);
      LaboSyncService().signalerChangementLocal();
    }
    await _saveCustomLessons();
    for (final p in aSupprimerSync) {
      LaboSyncService().signalerSuppressionLecon(p.$1, p.$2);
    }
  }

  // ── Espace Parent ────────────────────────────────────────────────────────
  Future<void> _ouvrirParent() async {
    final ok = await demanderCodeParent(context);
    if (!ok || !mounted) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => ParentView(
        currentDiamonds: _totalDiamonds,
        lecons: _toutes,
        memoire: _memoire,
        infoMemoire: () {
          final refs = _toutesQuestions;
          return "${_memoire.nombreSuiviesParmi(refs)} questions suivies, "
              "${_memoire.nombreDues(refs)} à revoir aujourd'hui";
        },
        onResetMemoire: () async {
          await MemoireService().reinitialiser();
          LaboSyncService().signalerChangementLocal(remiseAZero: true);
        },
        onRestauree: _rechargerApresRestauration,
        onDiamondsChanged: (amount) {
          setState(() {
            final nouveau = _totalDiamonds + amount;
            _totalDiamonds = nouveau < 0 ? 0 : nouveau;
            SharedPreferences.getInstance().then((prefs) async {
              await prefs.setInt('emile_diamonds', _totalDiamonds);
              LaboSyncService().signalerChangementLocal(
                remiseAZero: amount < 0,
              );
            });
          });
        },
        onClearDiamonds: () {
          setState(() {
            _totalDiamonds = 0;
            _currentCombo = 0;
            _lessonsRewards.clear();
            // Ne PAS faire prefs.clear() — ça effacerait aussi les leçons custom !
            SharedPreferences.getInstance().then((prefs) async {
              await prefs.setInt('emile_diamonds', 0);
              // Supprimer toutes les étoiles sans toucher à custom_lessons
              for (final lessons in _database.values) {
                for (final l in lessons) {
                  await prefs.remove('${l.titre}_star_astuces');
                  await prefs.remove('${l.titre}_star_train');
                  await prefs.remove('${l.titre}_star_quiz');
                }
              }
              LaboSyncService().signalerChangementLocal(remiseAZero: true);
            });
          });
        },
        titresLecons: [for (final r in _toutes) r.lecon.titre],
        onDeleteLesson: _supprimerLecon,
        onModifyLesson: (titre) {
          Navigator.pop(context); // ferme l'Espace Parent
          for (final r in _toutes) {
            if (r.lecon.titre == titre) {
              _modifierLecon(r);
              break;
            }
          }
        },
        onReplaceLesson: _remplacerLecon,
        onNiveauChanged: () => setState(() {}),
        evaluations: _evaluations,
        onAjouterEvaluation: _ajouterEvaluation,
        onSupprimerEvaluation: _supprimerEvaluation,
        horloge: widget.horloge,
        configTables: _configTables,
        onConfigTablesChanged: _majConfigTables,
      ),
    );
  }

  Future<void> _synchroniserDepuisListe() async {
    final sync = LaboSyncService();
    final ok = await sync.synchroniserMaintenant();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? '☁️ Leçons et progrès synchronisés !'
              : (sync.erreur ?? 'La synchronisation a échoué.'),
        ),
        backgroundColor: ok ? LaboPalette.good : LaboPalette.rouge,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  // ── Écran ────────────────────────────────────────────────────────────────
  Widget _page() {
    switch (_currentIndex) {
      case 0:
        final soir = _leconDuSoir;
        final dictee = _dicteeDeLaSemaine;
        final activite = dictee == null
            ? null
            : proposerActivite(
                widget.horloge(),
                dictee.lecon.dictee!,
                _motsVus[dictee.lecon.titre] ?? const {},
              );
        final anglais = _anglaisDeLaSemaine;
        final etoilesSoir = soir == null
            ? const [false, false, false]
            : _etoilesDe(soir.lecon.titre);
        final nbARevoir = _memoire.nombreDues(_toutesQuestions);
        final urgentes = evaluationsImminentes(
          _evaluations,
          _toutes,
          widget.horloge(),
        );
        final programme = construireProgrammeCeSoir(
          evaluationsUrgentes: urgentes,
          aDictee: dictee != null,
          aTables: _configTables.tableDuMoment > 0,
          aAnglais: anglais != null,
          aLecon: soir != null,
          leconTerminee: nombreEtapesFaites(etoilesSoir) >= 3,
          nbARevoir: nbARevoir,
        );
        return AujourdhuiView(
          dictee: dictee,
          activiteDictee: activite,
          nbMotsARevoir: dictee == null
              ? 0
              : nbARevoirLecon(_memoire, dictee.lecon),
          onDictee: () {
            if (dictee != null) _lancerDicteeCahier(dictee);
          },
          onToutesDictee: () {
            if (dictee != null) _ouvrirHub(dictee);
          },
          niveauDictee: dictee == null
              ? NiveauBadge.verrouille
              : _medaillesDe(dictee.lecon.titre).niveau,
          anglais: anglais,
          niveauAnglais: anglais == null
              ? NiveauBadge.verrouille
              : _medaillesDe(anglais.lecon.titre).niveau,
          onAnglais: () {
            if (anglais != null) _lancerDicteeCahier(anglais);
          },
          onToutesAnglais: () {
            if (anglais != null) _ouvrirHub(anglais);
          },
          diamants: _totalDiamonds,
          leconDuSoir: soir,
          etoiles: etoilesSoir,
          nbARevoir: nbARevoir,
          nbSuivies: _memoire.nombreSuiviesParmi(_toutesQuestions),
          onContinuer: _continuerLeconDuSoir,
          onRevision: _ouvrirRevision,
          onRevisionLibre: _ouvrirRevisionLibre,
          nbMotsRouges: _motsRougesDuJour.length,
          onMotsRouges: _lancerMotsRouges,
          evaluationsUrgentes: urgentes,
          onReviserEvaluation: _ouvrirRevisionEvaluation,
          onOuvrirLeconEvaluation: _ouvrirHub,
          dureeEstimeeMinutes: programme.dureeEstimeeMinutes,
          configTables: _configTables,
          maitriseTableDuMoment: _configTables.tableDuMoment > 0
              ? maitriseTable(_memoire, _configTables.tableDuMoment)
              : 0,
          niveauTableDuMoment: _configTables.tableDuMoment > 0
              ? niveauBadgeTable(_memoire, _configTables.tableDuMoment)
              : NiveauBadge.verrouille,
          onLancerTables: _lancerTablesDuSoir,
          onOuvrirTables: _ouvrirTablesHub,
        );
      case 1:
        final sync = LaboSyncService();
        return LeconsView(
          toutes: _toutesDuNiveau,
          niveauActif: SettingsService().niveauActif,
          matiereChoisie: _matiereFiltre,
          onMatiere: (m) => setState(() => _matiereFiltre = m),
          etoilesDe: _etoilesDe,
          maitriseDe: (r) => maitriseLecon(_memoire, r.lecon),
          nbARevoirDe: (r) => nbARevoirLecon(_memoire, r.lecon),
          badgeDe: _badgeLecon,
          onOuvrir: _ouvrirHub,
          onModifier: _modifierAvecCode,
          onAjouter: _ajouterLecon,
          onParent: _ouvrirParent,
          syncConfiguree: sync.estConfigure,
          syncEnCours: sync.etat == EtatSyncLabo.synchronisation,
          onSynchroniser: _synchroniserDepuisListe,
          onOuvrirTables: _ouvrirTablesHub,
          maitriseTables: _configTables.tablesApprises.isEmpty
              ? null
              : maitriseGlobaleTables(_memoire, _configTables.tablesApprises),
          resumeTables: libelleResumeTables(_memoire, _configTables),
          triActif: TriLecons.depuisCode(SettingsService().triLecons),
          onTri: (t) {
            unawaited(SettingsService().setTriLecons(t.code));
            setState(() {});
          },
        );
      default:
        final toutes = _toutes;
        return TropheesView(
          stats: calculerStats(
            diamants: _totalDiamonds,
            combo: _currentCombo,
            etoilesParLecon: [
              for (final r in toutes) _etoilesDe(r.lecon.titre),
            ],
          ),
          badgesLecons: [for (final r in toutes) _badgeLecon(r)],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: LaboPalette.paper,
      body: SafeArea(
        child: Stack(
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: _page(),
              ),
            ),
            ConfettiCouche(controller: _confettiController),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (i) => setState(() => _currentIndex = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.today), label: 'Aujourd\'hui'),
          NavigationDestination(icon: Icon(Icons.menu_book), label: 'Leçons'),
          NavigationDestination(
            icon: Icon(Icons.emoji_events),
            label: 'Trophées',
          ),
        ],
      ),
    );
  }
}
