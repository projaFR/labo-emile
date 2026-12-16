import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../widgets/pave_maths.dart';
import '../widgets/texte_maths_widget.dart';
import '../logic/pave_maths_logic.dart';
import '../logic/texte_maths.dart';
import '../theme.dart';
import '../logic/parcours_logic.dart';
import '../logic/seance_logic.dart';
import '../models/lesson_model.dart';
import '../logic/memoire.dart';
import '../services/labo_sync_service.dart';
import '../services/memoire_service.dart';
import '../services/ordre_seance_service.dart';
import '../services/questions_masquees_service.dart';
import '../services/sound_service.dart';
import 'pin_gate.dart';
import '../services/ecran_allume.dart';

class ExerciseView extends StatefulWidget {
  final LessonModel lesson;
  final VoidCallback onSuccess;
  final VoidCallback onFailure;
  final VoidCallback onPerfectScore;

  /// Mode « Révision du jour » : la leçon ne contient que l'exercice à
  /// réviser ; pas de séance ni d'étoile, et cette fonction est appelée
  /// quand on touche « SUIVANT ».
  final VoidCallback? surFin;

  /// Mode « parcours » : appelée une seule fois à la fin de la séance, avec
  /// le résultat ; la vue n'affiche alors pas son propre écran de fin.
  final void Function(ResultatEtape)? surResultat;

  /// Mode test parent : parcourt tous les exercices de la leçon sans
  /// attribuer de diamants, d'étoiles ni modifier la mémoire d'Émile.
  final bool modeTestParent;

  /// Tous les exercices de la leçon, sans tirage ni liste « déjà vus » (dictée :
  /// `seance_vus_*` y retient les mots découverts, à ne pas écraser).
  final bool horsSeance;

  const ExerciseView({
    super.key,
    required this.lesson,
    required this.onSuccess,
    required this.onFailure,
    required this.onPerfectScore,
    this.surFin,
    this.surResultat,
    this.modeTestParent = false,
    this.horsSeance = false,
  });

  @override
  State<ExerciseView> createState() => _ExerciseViewState();
}

class _ExerciseViewState extends State<ExerciseView> {
  int _currentIndex = 0;
  bool _isSubmitted = false; // l'exercice est terminé (juste ou réponse montrée)
  bool _isCorrect = false;
  int _attempt = 1; // 1er ou 2e essai
  bool _showHint = false; // indice affiché (après une 1re erreur)
  int _failedFinal = 0; // exercices finis « réponse montrée » dans la séance
  int _nbPremier = 0; // résultats de la séance, pour le parcours
  int _nbDeuxieme = 0;
  final List<String> _ratees = [];
  bool _resultatEnvoye = false;

  // ── Séance : indices (dans la leçon) des exercices tirés ──────────────────
  List<int> _sessionIndices = [];
  Set<int> _vus = {};
  bool _loading = true;
  bool _hasRemaining = false;

  String get _prefsKey => 'seance_vus_${widget.lesson.titre}';

  // ── Options QCM mélangées pour la question courante ───────────────────────
  List<String> _shuffledOptions = [];

  // ── Trous numériques ──────────────────────────────────────────────────────
  final List<TextEditingController> _controllers = [];
  final List<FocusNode> _focusNodes = [];
  final FocusNode _clavierMathFocus = FocusNode();
  int _activeMathField = 0;

  // ── QCM ───────────────────────────────────────────────────────────────────
  List<String> _selectedOptions = [];
  int _activeSlot = 0;

  // ── Ordre (indices sélectionnés dans _shuffledOptions) ────────────────────
  final List<int> _ordreChoisisIndices = [];

  // ── Association (paires) & Classement (catégories) ────────────────────────
  int? _assocGaucheActif;
  final Map<int, int> _assocPaires = {};
  final GlobalKey _assocStackKey = GlobalKey();
  List<GlobalKey> _assocKeysGauche = [];
  List<GlobalKey> _assocKeysDroite = [];
  final ValueNotifier<List<_PaireLigne>> _lignesAssocNotif =
      ValueNotifier<List<_PaireLigne>>(const []);
  int? _classementItemActif;
  final Map<int, String> _classementChoix = {};
  List<String> _categoriesClassement = [];

  static const String _hole = '[?]';

  // ── Exercice courant (via les indices de la séance) ───────────────────────
  ExerciseModel get _currentExercise =>
      widget.lesson.exercices[_sessionIndices[_currentIndex]];

  @override
  void initState() {
    super.initState();
    if (!widget.modeTestParent) EcranAllume.garder();
    _startSession();
  }

  @override
  void didUpdateWidget(covariant ExerciseView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lesson != widget.lesson) {
      _startSession();
    }
  }

  @override
  void dispose() {
    _lignesAssocNotif.dispose();
    _clavierMathFocus.dispose();
    _disposeInputs();
    if (!widget.modeTestParent) EcranAllume.relacher();
    super.dispose();
  }

  /// Tire une nouvelle séance de 10 exercices (en tenant compte de ceux déjà
  /// vus lors des séances précédentes de cette leçon).
  Future<void> _startSession() async {
    final lesson = widget.lesson;
    if (widget.surFin != null ||
        widget.modeTestParent ||
        widget.horsSeance) {
      // Révision du jour ou test parent : on ne touche pas aux séances (seance_vus_*).
      // (Appelé depuis initState ou didUpdateWidget : pas de setState.)
      _sessionIndices = [
        for (var i = 0; i < lesson.exercices.length; i++)
          if (!widget.horsSeance ||
              !QuestionsMasqueesService().estMasquee(
                cleQuestion(
                  lesson.titre,
                  TypeQuestion.exercice,
                  lesson.exercices[i].question,
                ),
              ))
            i,
      ];
      _vus = {};
      _currentIndex = 0;
      _failedFinal = 0;
      _nbPremier = 0;
      _nbDeuxieme = 0;
      _ratees.clear();
      _resultatEnvoye = false;
      _hasRemaining = false;
      _initCurrentExercise();
      _loading = false;
      return;
    }
    if (mounted && !_loading) setState(() => _loading = true);
    Set<int> vus = {};
    try {
      final prefs = await SharedPreferences.getInstance();
      vus = (prefs.getStringList(_prefsKey) ?? [])
          .map(int.tryParse)
          .whereType<int>()
          .toSet();
    } catch (_) {}
    if (!mounted || lesson != widget.lesson) return;
    final tirage = tirerSeance(lesson.exercices.length, vus);
    final indicesFiltres = tirage.indices.where((i) {
      final cle = cleQuestion(
        lesson.titre,
        TypeQuestion.exercice,
        lesson.exercices[i].question,
      );
      return !QuestionsMasqueesService().estMasquee(cle);
    }).toList();
    setState(() {
      // Au hasard dans chaque palier, les faciles d'abord.
      _sessionIndices = OrdreSeance.melanger(
        'exercices_${lesson.titre}',
        indicesFiltres,
        id: (i) => lesson.exercices[i].question,
        palier: (i) => palierExercice(i, lesson.exercices.length),
      );
      _vus = tirage.vusApres;
      _currentIndex = 0;
      _failedFinal = 0;
      _nbPremier = 0;
      _nbDeuxieme = 0;
      _ratees.clear();
      _resultatEnvoye = false;
      _hasRemaining = _vus.length < lesson.exercices.length;
      _initCurrentExercise();
      _loading = false;
    });
  }

  Future<void> _saveSeen() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _prefsKey,
        _vus.map((i) => i.toString()).toList(),
      );
      LaboSyncService().signalerChangementLocal();
    } catch (_) {}
  }

  void _disposeInputs() {
    for (final c in _controllers) {
      c.dispose();
    }
    for (final f in _focusNodes) {
      f.dispose();
    }
    _controllers.clear();
    _focusNodes.clear();
  }

  void _initCurrentExercise() {
    _disposeInputs();
    _isSubmitted = false;
    _isCorrect = false;
    _attempt = 1;
    _showHint = false;
    _activeSlot = 0;
    _activeMathField = 0;

    if (_sessionIndices.isEmpty || _currentIndex >= _sessionIndices.length) {
      return;
    }

    final currentEx = _currentExercise;
    final int nbTrous = currentEx.question.split(_hole).length - 1;

    // ✅ Slot virtuel pour QCM sans [?] (stocke la réponse choisie)
    final int nbSlots = (currentEx.type == ExerciseType.textQcm && nbTrous == 0)
        ? 1
        : nbTrous;
    _selectedOptions = List.filled(nbSlots, '');

    // ✅ Options mélangées aléatoirement pour chaque question QCM (sauf Vrai/Faux)
    _ordreChoisisIndices.clear();
    _assocGaucheActif = null;
    _assocPaires.clear();
    _assocKeysGauche = [];
    _assocKeysDroite = [];
    _lignesAssocNotif.value = const [];
    _classementItemActif = null;
    _classementChoix.clear();
    _categoriesClassement = [];
    if (currentEx.type == ExerciseType.textQcm) {
      if (currentEx.typeExplicite == 'vraiFaux') {
        _shuffledOptions = currentEx.options.isNotEmpty
            ? List<String>.from(currentEx.options)
            : ['Vrai', 'Faux'];
      } else {
        _shuffledOptions = List<String>.from(currentEx.options)
          ..shuffle(Random());
      }
    } else if (currentEx.type == ExerciseType.ordre) {
      final base = currentEx.options.isNotEmpty
          ? currentEx.options
          : currentEx.reponsesMultiples;
      _shuffledOptions = List<String>.from(base)..shuffle(Random());
    } else if (currentEx.type == ExerciseType.association) {
      _shuffledOptions = List<String>.from(currentEx.reponsesMultiples)
        ..shuffle(Random());
      _assocKeysGauche = List.generate(
        currentEx.options.length,
        (_) => GlobalKey(),
      );
      _assocKeysDroite = List.generate(
        _shuffledOptions.length,
        (_) => GlobalKey(),
      );
    } else if (currentEx.type == ExerciseType.classement) {
      _categoriesClassement =
          [for (final c in currentEx.reponsesMultiples) c.trim()]
              .toSet()
              .toList();
      _shuffledOptions = List<String>.from(currentEx.options);
    } else {
      _shuffledOptions = [];
      final int nbChamps = nbTrous > 0 ? nbTrous : 1;
      for (int i = 0; i < nbChamps; i++) {
        _controllers.add(TextEditingController());
        _focusNodes.add(FocusNode());
      }
      if (currentEx.utilisePaveMaths) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_isSubmitted) {
            _clavierMathFocus.requestFocus();
          }
        });
      }
    }
  }

  void _insererCaractereMath(String s) {
    if (_isSubmitted || _controllers.isEmpty) return;
    final idx = _activeMathField.clamp(0, _controllers.length - 1);
    final c = _controllers[idx];
    final res = insererDansTexte(c.text, c.selection.baseOffset, s);
    setState(() {
      _activeMathField = idx;
      c.value = TextEditingValue(
        text: res.texte,
        selection: TextSelection.collapsed(offset: res.curseur),
      );
    });
  }

  void _effacerCaractereMath() {
    if (_isSubmitted || _controllers.isEmpty) return;
    final idx = _activeMathField.clamp(0, _controllers.length - 1);
    final c = _controllers[idx];
    final res = effacerDansTexte(c.text, c.selection.baseOffset);
    setState(() {
      _activeMathField = idx;
      c.value = TextEditingValue(
        text: res.texte,
        selection: TextSelection.collapsed(offset: res.curseur),
      );
    });
  }

  void _actionValiderPave(ExerciseModel currentEx) {
    if (_isSubmitted || _controllers.isEmpty) return;
    final idx = _activeMathField.clamp(0, _controllers.length - 1);
    final valeurs = [for (final c in _controllers) c.text];
    final prochain = prochainChampVide(valeurs, idx);
    if (_controllers.length > 1 && prochain >= 0) {
      if (_controllers[idx].text.trim().isNotEmpty) {
        setState(() => _activeMathField = prochain);
      }
      return;
    }
    if (valeurs.every((v) => v.trim().isNotEmpty)) {
      _validateNumericAnswers(currentEx);
    }
  }

  static const Set<String> _caracteresClavierMath = {
    '0',
    '1',
    '2',
    '3',
    '4',
    '5',
    '6',
    '7',
    '8',
    '9',
    ',',
    '.',
    '/',
    '-',
    '−',
    '+',
    '×',
    '÷',
    '*',
    '<',
    '>',
    '=',
    '≤',
    '≥',
    '≠',
    '(',
    ')',
    '%',
    '°',
    '²',
    '³',
    '√',
    'π',
    ' ',
  };

  KeyEventResult _surToucheMath(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (_loading || _currentIndex >= _sessionIndices.length) {
      return KeyEventResult.ignored;
    }
    final currentEx = _currentExercise;
    if (!currentEx.utilisePaveMaths) return KeyEventResult.ignored;

    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.backspace ||
        key == LogicalKeyboardKey.delete) {
      _effacerCaractereMath();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.tab) {
      if (_controllers.length > 1 && !_isSubmitted) {
        final shift = HardwareKeyboard.instance.isShiftPressed;
        final delta = shift ? -1 : 1;
        setState(() {
          _activeMathField =
              (_activeMathField + delta + _controllers.length) %
              _controllers.length;
        });
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (_isSubmitted) {
        _nextQuestion();
      } else {
        _actionValiderPave(currentEx);
      }
      return KeyEventResult.handled;
    }

    final char = event.character;
    if (char != null &&
        char.length == 1 &&
        _caracteresClavierMath.contains(char)) {
      _insererCaractereMath(char == '*' ? '×' : char);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // ── Validation trous numériques ────────────────────────────────────────────
  void _validateNumericAnswers(ExerciseModel currentEx) {
    if (_isSubmitted) return;
    if (!currentEx.utilisePaveMaths) {
      FocusScope.of(context).unfocus();
    }

    bool allGood;
    if (currentEx.reponsesMultiples.isNotEmpty) {
      final paveMaths = currentEx.utilisePaveMaths;
      allGood = _controllers.length >= currentEx.reponsesMultiples.length;
      for (int i = 0; i < _controllers.length && allGood; i++) {
        if (i >= currentEx.reponsesMultiples.length) {
          allGood = false;
          break;
        }
        final saisi = _controllers[i].text;
        final attendu = currentEx.reponsesMultiples[i];
        final ok = paveMaths
            ? memeReponseMath(saisi, attendu)
            : reponseNormalisee(saisi) == reponseNormalisee(attendu);
        if (!ok) {
          allGood = false;
        }
      }
    } else if (currentEx.estSaisieMot) {
      allGood = _controllers.isNotEmpty &&
          _estReponseMotValide(_controllers[0].text, currentEx);
    } else {
      allGood =
          _controllers.isNotEmpty &&
          (memeReponseMath(_controllers[0].text, currentEx.reponseAttendue) ||
              currentEx.reponsesAcceptees.any(
                (r) => memeReponseMath(_controllers[0].text, r),
              ));
    }

    _appliquerResultat(allGood);
  }

  String _normaliserTexte(String s) {
    var t = reponseNormalisee(s)
        .replaceAll('’', "'")
        .replaceAll('‘', "'")
        .replaceAll(RegExp(r'^[\s.,!?]+|[\s.,!?]+$'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .toLowerCase();
    return t;
  }

  String _sansArticle(String norm) => norm
      .replaceFirst(RegExp(r"^(l'|le |la |les |un |une |des )"), '')
      .trim();

  bool _estReponseMotValide(String saisie, ExerciseModel ex) {
    final norm = _normaliserTexte(saisie);
    if (norm.isEmpty) return false;
    final normSansArt = _sansArticle(norm);
    bool match(String cible) {
      final c = _normaliserTexte(cible);
      if (c.isEmpty) return false;
      if (norm == c) return true;
      final cSansArt = _sansArticle(c);
      return cSansArt.isNotEmpty && normSansArt == cSansArt;
    }

    if (match(ex.reponseAttendue)) return true;
    return ex.reponsesAcceptees.any(match);
  }

  // ── Sélection d'une case QCM ───────────────────────────────────────────────
  void _activateSlot(int slotIndex) {
    if (_isSubmitted) return;
    setState(() => _activeSlot = slotIndex);
  }

  // ── Remplissage d'une case QCM ────────────────────────────────────────────
  void _fillSlot(String option) {
    if (_isSubmitted) return;
    setState(() {
      _selectedOptions[_activeSlot] = option;
    });
  }

  String _libelleTypeTest(ExerciseModel ex) {
    if (ex.typeExplicite == 'vraiFaux') return 'Vrai/Faux';
    switch (ex.type) {
      case ExerciseType.numericBlanks:
        return 'Calcul';
      case ExerciseType.textQcm:
        return 'QCM';
      case ExerciseType.singleInput:
        return ex.estSaisieMot ? 'Mot' : 'Nombre';
      case ExerciseType.ordre:
        return 'Ordre';
      case ExerciseType.association:
        return 'Relier';
      case ExerciseType.classement:
        return 'Classer';
    }
  }

  // ── Validation QCM ────────────────────────────────────────────────────────
  void _validateQcm(ExerciseModel currentEx) {
    if (_isSubmitted) return;
    if (_selectedOptions.contains('')) return;

    bool allGood;
    if (_selectedOptions.length == 1) {
      allGood = memeReponse(_selectedOptions[0], currentEx.reponseAttendue);
    } else {
      allGood = true;
      for (int i = 0; i < _selectedOptions.length; i++) {
        final expected = i < currentEx.reponsesMultiples.length
            ? currentEx.reponsesMultiples[i]
            : '';
        if (!memeReponse(_selectedOptions[i], expected)) {
          allGood = false;
          break;
        }
      }
    }

    _appliquerResultat(allGood);
  }

  // ── Validation Ordre ──────────────────────────────────────────────────────
  void _validateOrdre(ExerciseModel currentEx) {
    if (_isSubmitted) return;
    if (_ordreChoisisIndices.length != currentEx.reponsesMultiples.length) {
      return;
    }
    var allGood = true;
    for (int i = 0; i < currentEx.reponsesMultiples.length; i++) {
      final choisi = _shuffledOptions[_ordreChoisisIndices[i]];
      if (!memeReponse(choisi, currentEx.reponsesMultiples[i])) {
        allGood = false;
        break;
      }
    }
    _appliquerResultat(allGood);
  }

  void _validateAssociation(ExerciseModel currentEx) {
    if (_isSubmitted) return;
    if (_assocPaires.length != currentEx.options.length) return;
    var allGood = true;
    for (int i = 0; i < currentEx.options.length; i++) {
      final idxDroite = _assocPaires[i];
      if (idxDroite == null) {
        allGood = false;
        break;
      }
      final choisi = _shuffledOptions[idxDroite];
      if (!memeReponse(choisi, currentEx.reponsesMultiples[i])) {
        allGood = false;
        break;
      }
    }
    _appliquerResultat(allGood);
  }

  void _validateClassement(ExerciseModel currentEx) {
    if (_isSubmitted) return;
    if (_classementChoix.length != currentEx.options.length) return;
    var allGood = true;
    for (int i = 0; i < currentEx.options.length; i++) {
      final choisi = _classementChoix[i] ?? '';
      if (!memeReponse(choisi, currentEx.reponsesMultiples[i])) {
        allGood = false;
        break;
      }
    }
    _appliquerResultat(allGood);
  }

  /// Applique le résultat d'un essai : juste, 2e essai avec indice, ou
  /// bonne réponse montrée.
  void _appliquerResultat(bool estJuste) {
    final res = resoudreEssai(estJuste: estJuste, essai: _attempt);
    // Mémoire par question : on note le résultat final (juste ou montrée),
    // sauf en mode test parent.
    if (res != ResultatEssai.reessayer && !widget.modeTestParent) {
      MemoireService().enregistrer(
        cleQuestion(
          widget.lesson.titre,
          TypeQuestion.exercice,
          _currentExercise.question,
        ),
        res == ResultatEssai.montrerReponse
            ? Resultat.rate
            : (_attempt == 1 ? Resultat.premierCoup : Resultat.deuxiemeEssai),
      );
    }
    if (res == ResultatEssai.juste) {
      if (_attempt == 1) {
        _nbPremier++;
      } else {
        _nbDeuxieme++;
      }
    } else if (res == ResultatEssai.montrerReponse) {
      _ratees.add(texteCourt(_currentExercise.question));
    }
    setState(() {
      switch (res) {
        case ResultatEssai.juste:
          _isSubmitted = true;
          _isCorrect = true;
          SoundService().playSuccess();
          SoundService().hapticSuccess();
          widget.onSuccess();
          break;
        case ResultatEssai.reessayer:
          // Indice, puis on vide les cases pour un 2e essai.
          SoundService().playError();
          SoundService().hapticError();
          widget.onFailure(); // le combo descend d'un cran
          _attempt = 2;
          _showHint = true;
          for (final c in _controllers) {
            c.clear();
          }
          _selectedOptions = List.filled(_selectedOptions.length, '');
          _activeSlot = 0;
          _activeMathField = 0;
          _ordreChoisisIndices.clear();
          _assocGaucheActif = null;
          _assocPaires.clear();
          _lignesAssocNotif.value = const [];
          _classementItemActif = null;
          _classementChoix.clear();
          break;
        case ResultatEssai.montrerReponse:
          _isSubmitted = true;
          _isCorrect = false;
          _failedFinal++;
          SoundService().playError();
          SoundService().hapticError();
          break;
      }
    });
    if (res == ResultatEssai.reessayer && _currentExercise.utilisePaveMaths) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_isSubmitted) {
          _clavierMathFocus.requestFocus();
        }
      });
    }
  }

  void _nextQuestion() {
    if (widget.surFin != null) {
      widget.surFin!();
      return;
    }
    setState(() {
      _currentIndex++;
      if (_currentIndex < _sessionIndices.length) {
        _initCurrentExercise();
      } else {
        // Fin de séance : on retient les exercices vus, et l'étoile est
        // donnée si tout est juste (au besoin au 2e essai), sauf en test parent.
        if (!widget.modeTestParent && !widget.horsSeance) {
          _saveSeen();
        }
        final etoile = etoileExercices(_failedFinal);
        if (etoile && !widget.modeTestParent) {
          widget.onPerfectScore();
        }
        _envoyerResultat(etoile);
      }
    });
  }

  /// Mode parcours : remonte le résultat une seule fois, hors construction.
  void _envoyerResultat(bool etoile) {
    final cb = widget.surResultat;
    if (cb == null || _resultatEnvoye) return;
    _resultatEnvoye = true;
    final r = ResultatEtape(
      premierCoup: _nbPremier,
      deuxiemeEssai: _nbDeuxieme,
      rates: _failedFinal,
      etoile: etoile,
      aRetravailler: List.of(_ratees),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) cb(r);
    });
  }

  // ── Question avec cases intégrées ─────────────────────────────────────────
  Widget _buildQuestionWithSlots(ExerciseModel currentEx) {
    final List<String> parts = sansTrouDansFormule(
      currentEx.question,
    ).split(_hole);
    final bool isQcm = currentEx.type == ExerciseType.textQcm;
    final int nbTrous = parts.length - 1;
    final List<Widget> widgets = [];

    for (int i = 0; i < parts.length; i++) {
      if (parts[i].isNotEmpty) {
        widgets.add(
          TexteMaths(
            parts[i],
            dessinerTout: true,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: LaboPalette.ink,
            ),
          ),
        );
      }

      // Affiche une case par [?], ou un champ unique à la suite pour une
      // question numérique sans [?] (ex. « Combien de faces possède un cube ? »).
      final bool hasSlot = isQcm
          ? i < nbTrous
          : (nbTrous > 0
              ? i < _controllers.length
              : i == 0 && _controllers.isNotEmpty);

      if (hasSlot) {
        if (isQcm) {
          final String chosen = _selectedOptions[i];
          final bool filled = chosen.isNotEmpty;
          final bool isActive = (_activeSlot == i) && !_isSubmitted;

          Color borderColor;
          Color chipColor;
          Color textColor;

          if (_isSubmitted) {
            bool slotCorrect;
            if (_selectedOptions.length == 1) {
              slotCorrect = memeReponse(chosen, currentEx.reponseAttendue);
            } else {
              final expected = i < currentEx.reponsesMultiples.length
                  ? currentEx.reponsesMultiples[i]
                  : '';
              slotCorrect = memeReponse(chosen, expected);
            }
            chipColor = slotCorrect
                ? Colors.green.shade100
                : Colors.red.shade100;
            borderColor = slotCorrect ? LaboPalette.good : LaboPalette.rouge;
            textColor = slotCorrect
                ? Colors.green.shade800
                : Colors.red.shade800;
          } else if (isActive) {
            chipColor = Colors.blue.shade50;
            borderColor = LaboPalette.encre;
            textColor = Colors.blue.shade800;
          } else if (filled) {
            chipColor = Colors.orange.shade50;
            borderColor = Colors.orange.shade300;
            textColor = Colors.orange.shade800;
          } else {
            chipColor = Colors.grey.shade100;
            borderColor = Colors.grey.shade400;
            textColor = Colors.grey.shade400;
          }

          widgets.add(
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 4.0,
                vertical: 2.0,
              ),
              child: GestureDetector(
                onTap: () => _activateSlot(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  constraints: const BoxConstraints(minWidth: 64),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: chipColor,
                    borderRadius: LaboShape.button,
                    border: Border.all(
                      color: borderColor,
                      width: isActive ? 2.5 : 1.5,
                    ),
                    boxShadow: isActive
                        ? [
                            BoxShadow(
                              color: Colors.blue.withValues(alpha: 0.2),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ]
                        : null,
                  ),
                  child: TexteMaths(
                    filled ? chosen : '?',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: textColor,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
          );
        } else if (currentEx.utilisePaveMaths) {
          final isActive = !_isSubmitted && _activeMathField == i;
          final bool champCorrect =
              currentEx.reponsesMultiples.isNotEmpty &&
                  i < currentEx.reponsesMultiples.length
              ? memeReponseMath(
                  _controllers[i].text,
                  currentEx.reponsesMultiples[i],
                )
              : _isCorrect;
          final Color bordCouleur = _isSubmitted
              ? (champCorrect ? LaboPalette.good : LaboPalette.rouge)
              : (isActive ? LaboPalette.encre : Colors.grey);
          final double bordLargeur = _isSubmitted || isActive ? 2.5 : 2.0;
          final double largeur = ((_controllers[i].text.length * 13.0) + 42.0)
              .clamp(80.0, 180.0);
          final bordure = OutlineInputBorder(
            borderRadius: LaboShape.button,
            borderSide: BorderSide(color: bordCouleur, width: bordLargeur),
          );
          widgets.add(
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6.0),
              child: SizedBox(
                width: largeur,
                height: 46,
                child: TextField(
                  controller: _controllers[i],
                  focusNode: _focusNodes[i],
                  canRequestFocus: false,
                  readOnly: true,
                  showCursor: isActive,
                  enableInteractiveSelection: false,
                  enabled: !_isSubmitted,
                  keyboardType: TextInputType.none,
                  onTap: _isSubmitted
                      ? null
                      : () {
                          setState(() => _activeMathField = i);
                          _clavierMathFocus.requestFocus();
                        },
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: LaboPalette.encre,
                  ),
                  decoration: InputDecoration(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    border: bordure,
                    enabledBorder: bordure,
                    focusedBorder: bordure,
                    disabledBorder: bordure,
                    fillColor: isActive ? Colors.blue.shade50 : Colors.white,
                    filled: true,
                  ),
                ),
              ),
            ),
          );
        } else {
          final estMot = currentEx.estSaisieMot;
          // Le clavier des nombres n'a pas toujours la barre de fraction.
          final fraction = [
            currentEx.reponseAttendue,
            ...currentEx.reponsesMultiples,
          ].any((r) => reponseNormalisee(r).contains('/'));
          widgets.add(
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6.0),
              child: SizedBox(
                width: estMot ? 180 : 72,
                height: 46,
                child: TextField(
                  controller: _controllers[i],
                  focusNode: _focusNodes[i],
                  enabled: !_isSubmitted,
                  keyboardType:
                      estMot || fraction
                          ? TextInputType.text
                          : TextInputType.number,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: i < _controllers.length - 1
                      ? TextInputAction.next
                      : TextInputAction.done,
                  onSubmitted: (_) {
                    if (i < _focusNodes.length - 1) {
                      _focusNodes[i + 1].requestFocus();
                    } else {
                      _validateNumericAnswers(currentEx);
                    }
                  },
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: LaboPalette.encre,
                  ),
                  decoration: InputDecoration(
                    contentPadding: EdgeInsets.zero,
                    border: OutlineInputBorder(
                      borderRadius: LaboShape.button,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: LaboShape.button,
                      borderSide: BorderSide(
                        color: _isSubmitted
                            ? (_isCorrect ? LaboPalette.good : LaboPalette.rouge)
                            : Colors.grey,
                        width: 2,
                      ),
                    ),
                    fillColor: Colors.white,
                    filled: true,
                  ),
                ),
              ),
            ),
          );
        }
      }
    }

    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 8,
      children: widgets,
    );
  }

  Widget _infoBox(String text, Color bg, Color fg) => Container(
    margin: const EdgeInsets.only(top: 10),
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(10),
    ),
    child: TexteMaths(
      text,
      dessinerTout: true,
      textAlign: TextAlign.center,
      style: TextStyle(color: fg, fontWeight: FontWeight.bold),
    ),
  );

  Future<void> _signalerQuestion() async {
    final ok = await demanderCodeParent(context);
    if (!ok || !mounted) return;
    final ex = _currentExercise;
    final cle = cleQuestion(
      widget.lesson.titre,
      TypeQuestion.exercice,
      ex.question,
    );
    await QuestionsMasqueesService().masquer(cle);
    if (!mounted) return;
    setState(() {
      _sessionIndices.removeAt(_currentIndex);
      if (_currentIndex < _sessionIndices.length) {
        _initCurrentExercise();
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Question masquée (réaffichable dans Espace Parent).'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  // ── Build ──────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    if (widget.lesson.exercices.isEmpty) {
      return const Center(child: Text("📝 Pas d'exercices."));
    }

    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_currentIndex >= _sessionIndices.length) {
      if (widget.surResultat != null) return const SizedBox.shrink();
      final bool etoile = etoileExercices(_failedFinal);
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text(
                '🏆 Séance terminée !',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: LaboPalette.encre,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                etoile
                    ? 'Tout est juste, bravo !'
                    : 'Bien joué ! Tu as fini ta séance. '
                          'Les réponses montrées reviendront bientôt.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15, color: Colors.black54),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                // Hors séance, le tirage est immédiat : il faut redessiner.
                onPressed: widget.horsSeance
                    ? () => setState(() {
                        _startSession();
                      })
                    : _startSession,
                child: Text(
                  _hasRemaining
                      ? 'Séance suivante (nouveaux exercices)'
                      : 'Refaire une séance',
                ),
              ),
            ],
          ),
        ),
      );
    }

    final currentEx = _currentExercise;
    final bool isVraiFaux =
        currentEx.type == ExerciseType.textQcm &&
        currentEx.typeExplicite == 'vraiFaux';
    final bool isQcm = currentEx.type == ExerciseType.textQcm;
    final bool isOrdre = currentEx.type == ExerciseType.ordre;
    final bool isAssociation = currentEx.type == ExerciseType.association;
    final bool isClassement = currentEx.type == ExerciseType.classement;
    final bool isPaveMaths = currentEx.utilisePaveMaths;
    final int nbTrous = currentEx.question.split(_hole).length - 1;
    final bool hasVisibleSlots = isQcm && nbTrous > 0;
    final bool allSlotsFilled = !_selectedOptions.contains('');
    final bool allOrdrePlaced =
        _ordreChoisisIndices.length == currentEx.reponsesMultiples.length;
    final bool allAssocPaired = _assocPaires.length == currentEx.options.length;
    final bool allClassementPlaced =
        _classementChoix.length == currentEx.options.length;
    final bool canValidate = isQcm
        ? allSlotsFilled
        : (isOrdre
              ? allOrdrePlaced
              : (isAssociation
                    ? allAssocPaired
                    : (isClassement ? allClassementPlaced : true)));

    final valeursMaths = [for (final c in _controllers) c.text];
    final idxMaths = _controllers.isEmpty
        ? 0
        : _activeMathField.clamp(0, _controllers.length - 1);
    final prochainVide = prochainChampVide(valeursMaths, idxMaths);
    final aAutreChampVide = _controllers.length > 1 && prochainVide >= 0;
    final tousRemplisMaths =
        _controllers.isNotEmpty &&
        valeursMaths.every((v) => v.trim().isNotEmpty);
    final actifVideMaths =
        _controllers.isEmpty || _controllers[idxMaths].text.trim().isEmpty;

    return Focus(
      focusNode: _clavierMathFocus,
      onKeyEvent: _surToucheMath,
      child: LayoutBuilder(
      builder: (context, constraints) {
        // Adapte les tailles selon l'espace vertical disponible
        final double availH = constraints.maxHeight;
        final bool isCompact = availH < 560;   // seuil rehaussé pour couvrir plus d'écrans
        final double btnH = isCompact ? 36.0 : 46.0;
        final double btnSpacing = isCompact ? 4.0 : 8.0;
        final double innerPad = isCompact ? 8.0 : 16.0;
        final double gap1 = isCompact ? 6.0 : 20.0;
        final double gap2 = isCompact ? 8.0 : 24.0;
        final double outerPad = isCompact ? 6.0 : 12.0;
        final double btnFontSize = isCompact ? 13.0 : 14.0;
        final double consoleFontSize = isCompact ? 11.0 : 13.0;

        return SingleChildScrollView(
          padding: EdgeInsets.all(outerPad),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.modeTestParent) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.amber.shade50,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.amber.shade300),
                  ),
                  child: const Text(
                    '🧪 Mode test parent — aucun point ni mémoire enregistré',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: LaboPalette.ink,
                    ),
                  ),
                ),
                SizedBox(
                  height: 36,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _sessionIndices.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 6),
                    itemBuilder: (_, idx) {
                      final ex = widget.lesson.exercices[_sessionIndices[idx]];
                      final actif = idx == _currentIndex;
                      return ChoiceChip(
                        label: Text(
                          '${idx + 1}. ${_libelleTypeTest(ex)}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight:
                                actif ? FontWeight.bold : FontWeight.normal,
                            color: actif ? Colors.white : LaboPalette.ink,
                          ),
                        ),
                        selected: actif,
                        selectedColor: LaboPalette.encre,
                        onSelected: (_) => setState(() {
                          _currentIndex = idx;
                          _initCurrentExercise();
                        }),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 6),
              ],
              if (widget.surFin == null)
              Text(
                'Exercice ${_currentIndex + 1} / ${_sessionIndices.length}',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  color: LaboPalette.muted,
                  fontSize: 13,
                ),
                textAlign: TextAlign.center,
              ),
              if (widget.surFin == null) SizedBox(height: outerPad * 0.67),
              Card(
                color: LaboPalette.paper,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: const BorderSide(color: LaboPalette.line, width: 2),
                ),
                child: Padding(
                  padding: EdgeInsets.all(innerPad),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                          Row(
                            children: [
                              const SizedBox(width: 28),
                              Expanded(
                                child: TexteMaths(
                                  currentEx.consigne,
                                  dessinerTout: true,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: consoleFontSize,
                                    color: LaboPalette.encre,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (widget.surFin == null)
                                IconButton(
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 28,
                                    minHeight: 28,
                                  ),
                                  tooltip: 'Signaler / masquer (parent)',
                                  icon: const Icon(
                                    Icons.flag_outlined,
                                    size: 16,
                                    color: LaboPalette.muted,
                                  ),
                                  onPressed: _signalerQuestion,
                                )
                              else
                                const SizedBox(width: 28),
                            ],
                          ),
                          SizedBox(height: gap1),
                          _buildQuestionWithSlots(currentEx),
                          SizedBox(height: gap2),

                          // Zone interactive Ordre
                          if (isOrdre) ...[
                            Container(
                              width: double.infinity,
                              constraints: const BoxConstraints(minHeight: 62),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.blue.shade50.withValues(alpha: 0.6),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: LaboPalette.encre.withValues(alpha: 0.35),
                                  width: 1.5,
                                ),
                              ),
                              child: _ordreChoisisIndices.isEmpty
                                  ? const Center(
                                      child: Text(
                                        '👆 Clique sur les étiquettes dans le bon ordre',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w500,
                                          color: LaboPalette.muted,
                                        ),
                                      ),
                                    )
                                  : Wrap(
                                      spacing: 6,
                                      runSpacing: 8,
                                      alignment: WrapAlignment.center,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        for (var pos = 0;
                                            pos < _ordreChoisisIndices.length;
                                            pos++) ...[
                                          if (pos > 0)
                                            const Icon(
                                              Icons.arrow_forward,
                                              size: 14,
                                              color: LaboPalette.encre,
                                            ),
                                          InputChip(
                                            avatar: CircleAvatar(
                                              backgroundColor: LaboPalette.encre,
                                              child: Text(
                                                '${pos + 1}',
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  color: Colors.white,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ),
                                            label: TexteMaths(
                                              _shuffledOptions[
                                                  _ordreChoisisIndices[pos]],
                                              style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                color: LaboPalette.encre,
                                              ),
                                            ),
                                            backgroundColor: Colors.white,
                                            side: const BorderSide(
                                              color: LaboPalette.encre,
                                              width: 1.5,
                                            ),
                                            onPressed: _isSubmitted
                                                ? null
                                                : () => setState(() {
                                                      _ordreChoisisIndices
                                                          .removeAt(pos);
                                                    }),
                                          ),
                                        ],
                                      ],
                                    ),
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              alignment: WrapAlignment.center,
                              children: [
                                for (var idx = 0;
                                    idx < _shuffledOptions.length;
                                    idx++)
                                  ActionChip(
                                    elevation: _ordreChoisisIndices.contains(idx)
                                        ? 0
                                        : 2,
                                    label: TexteMaths(
                                      _shuffledOptions[idx],
                                      style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                        color: _ordreChoisisIndices.contains(idx)
                                            ? Colors.grey
                                            : LaboPalette.ink,
                                      ),
                                    ),
                                    backgroundColor:
                                        _ordreChoisisIndices.contains(idx)
                                            ? Colors.grey.shade200
                                            : Colors.white,
                                    side: BorderSide(
                                      color: _ordreChoisisIndices.contains(idx)
                                          ? Colors.transparent
                                          : LaboPalette.line,
                                    ),
                                    onPressed: _isSubmitted ||
                                            _ordreChoisisIndices.contains(idx)
                                        ? null
                                        : () => setState(() {
                                              _ordreChoisisIndices.add(idx);
                                            }),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                          ],

                          // Zone interactive Association (paires)
                          if (isAssociation) ...[
                            _buildAssociationWidget(currentEx),
                            const SizedBox(height: 8),
                          ],

                          // Zone interactive Classement (catégories)
                          if (isClassement) ...[
                            _buildClassementWidget(currentEx),
                            const SizedBox(height: 8),
                          ],

                          // Boutons Vrai / Faux (2 grandes cartes côte à côte)
                          if (isVraiFaux)
                            Row(
                              children: [
                                for (var i = 0;
                                    i < _shuffledOptions.length;
                                    i++) ...[
                                  if (i > 0) const SizedBox(width: 12),
                                  Expanded(
                                    child: _buildCarteVraiFaux(
                                      option: _shuffledOptions[i],
                                      estVrai: _shuffledOptions[i]
                                              .trim()
                                              .toLowerCase() ==
                                          'vrai',
                                      estSelectionnee: _selectedOptions.any(
                                        (s) => memeReponse(
                                          s,
                                          _shuffledOptions[i],
                                        ),
                                      ),
                                      estBonne: memeReponse(
                                        _shuffledOptions[i],
                                        currentEx.reponseAttendue,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            )
                          // Boutons options QCM (mélangés)
                          else if (isQcm)
                            ..._shuffledOptions.map((option) {
                              final bool isSelected = _selectedOptions.any(
                                (s) => memeReponse(s, option),
                              );

                              Color? btnColor;
                              Color? textColor;
                              if (_isSubmitted) {
                                final bool isCorrectOption =
                                    currentEx.reponsesMultiples.isNotEmpty
                                    ? currentEx.reponsesMultiples.any(
                                        (r) => memeReponse(r, option),
                                      )
                                    : memeReponse(
                                        option,
                                        currentEx.reponseAttendue,
                                      );
                                final bool wasChosen = _selectedOptions.any(
                                  (s) => memeReponse(s, option),
                                );
                                if (isCorrectOption) {
                                  btnColor = Colors.green.shade100;
                                  textColor = Colors.green.shade900;
                                } else if (wasChosen) {
                                  btnColor = Colors.red.shade100;
                                  textColor = Colors.red.shade900;
                                }
                              } else if (isSelected) {
                                btnColor = Colors.blue.shade50;
                                textColor = Colors.blue.shade800;
                              }

                              return Padding(
                                padding: EdgeInsets.only(bottom: btnSpacing),
                                child: SizedBox(
                                  width: double.infinity,
                                  height: contientFormule(option) ? null : btnH,
                                  child: OutlinedButton(
                                    onPressed: _isSubmitted
                                        ? null
                                        : () => _fillSlot(option),
                                    style: OutlinedButton.styleFrom(
                                      minimumSize: contientFormule(option)
                                          ? Size(64, btnH)
                                          : null,
                                      backgroundColor: btnColor ?? Colors.white,
                                      side: BorderSide(
                                        color: isSelected && !_isSubmitted
                                            ? LaboPalette.encre
                                            : Colors.black12,
                                        width: isSelected && !_isSubmitted ? 2 : 1,
                                      ),
                                    ),
                                    child: TexteMaths(
                                      option,
                                      style: TextStyle(
                                        fontSize: btnFontSize,
                                        fontWeight: isSelected && !_isSubmitted
                                            ? FontWeight.bold
                                            : FontWeight.normal,
                                        color: textColor,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }),

                          if (_showHint && !_isSubmitted)
                            _infoBox(
                              '💡 Indice : ${currentEx.astuceErreur.trim().isEmpty ? "Relis bien la question, tu as un 2e essai." : currentEx.astuceErreur}',
                              Colors.blue.shade50,
                              Colors.blue.shade900,
                            ),
                          if (_isSubmitted && _isCorrect)
                            _infoBox(
                              '${_attempt == 2 ? 'Bravo, tu as trouvé ! 🎉' : 'Bravo ! 🎉'}'
                              '${(currentEx.explication ?? '').isEmpty ? '' : '\n${currentEx.explication}'}',
                              Colors.green.shade50,
                              Colors.green.shade900,
                            ),
                          if (_isSubmitted && !_isCorrect)
                            _infoBox(
                              'La bonne réponse : ${texteBonneReponse(currentEx)}'
                              '${(currentEx.explication ?? currentEx.astuceErreur).trim().isEmpty ? "" : "\n💡 ${(currentEx.explication ?? currentEx.astuceErreur).trim()}"}',
                              Colors.amber.shade50,
                              Colors.brown.shade800,
                            ),
                        ],
                      ),
                    ),
                  ),
              const SizedBox(height: 10),
              if (isPaveMaths && !_isSubmitted)
                PaveMaths(
                  key: const Key('pave_maths_exercice'),
                  onTouche: _insererCaractereMath,
                  onEffacer: _effacerCaractereMath,
                  onValider: (aAutreChampVide && !actifVideMaths) ||
                          (!aAutreChampVide && tousRemplisMaths)
                      ? () => _actionValiderPave(currentEx)
                      : null,
                  libelleValider: aAutreChampVide ? 'Suivant →' : 'Valider',
                  effacerActif:
                      _controllers.isNotEmpty &&
                      _controllers[idxMaths].text.isNotEmpty,
                  afficherSignesMaths: true,
                  ouvrirSignesAvances:
                      exerciceNecessiteSignesAvances(currentEx),
                  resetCle: (widget.lesson, _currentIndex, currentEx),
                  compact: isCompact,
                  couleurValider:
                      tousRemplisMaths ? LaboPalette.good : LaboPalette.encre,
                )
              else
                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: ElevatedButton(
                    onPressed: _isSubmitted
                        ? _nextQuestion
                        : (canValidate
                              ? () => isQcm
                                    ? _validateQcm(currentEx)
                                    : (isOrdre
                                          ? _validateOrdre(currentEx)
                                          : (isAssociation
                                                ? _validateAssociation(currentEx)
                                                : (isClassement
                                                      ? _validateClassement(
                                                          currentEx,
                                                        )
                                                      : _validateNumericAnswers(
                                                          currentEx,
                                                        ))))
                              : null),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _isSubmitted
                          ? LaboPalette.encre
                          : (canValidate ? LaboPalette.good : Colors.grey.shade400),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: LaboShape.card,
                      ),
                    ),
                    child: Text(
                      _isSubmitted
                          ? 'SUIVANT ➡️'
                          : (hasVisibleSlots && !allSlotsFilled
                                ? 'REMPLIS TOUTES LES CASES 👆'
                                : '🚀 VALIDER MA RÉPONSE'),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 6),
            ],
          ),
        );
      },
    ),
    );
  }

  static const List<Color> _couleursPaires = [
    Color(0xFF2563EB),
    Color(0xFF16A34A),
    Color(0xFFD97706),
    Color(0xFF9333EA),
    Color(0xFFDB2777),
  ];

  Widget _buildCarteVraiFaux({
    required String option,
    required bool estVrai,
    required bool estSelectionnee,
    required bool estBonne,
  }) {
    final baseCouleur = estVrai ? LaboPalette.good : LaboPalette.rouge;
    Color fond = Colors.white;
    Color bord = baseCouleur.withValues(alpha: 0.35);
    double epaisseur = 1.5;

    if (_isSubmitted) {
      if (estBonne) {
        fond = Colors.green.shade50;
        bord = LaboPalette.good;
        epaisseur = 2.5;
      } else if (estSelectionnee) {
        fond = Colors.red.shade50;
        bord = LaboPalette.rouge;
        epaisseur = 2.5;
      }
    } else if (estSelectionnee) {
      fond = baseCouleur.withValues(alpha: 0.12);
      bord = baseCouleur;
      epaisseur = 2.5;
    }

    return InkWell(
      onTap: _isSubmitted ? null : () => _fillSlot(option),
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
        decoration: BoxDecoration(
          color: fond,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: bord, width: epaisseur),
        ),
        child: Column(
          children: [
            Icon(
              estVrai ? Icons.check_circle_rounded : Icons.cancel_rounded,
              size: 32,
              color: baseCouleur,
            ),
            const SizedBox(height: 6),
            TexteMaths(
              option,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: baseCouleur,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _planifierMajLignesAssoc() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final stackBox =
          _assocStackKey.currentContext?.findRenderObject() as RenderBox?;
      if (stackBox == null || !stackBox.hasSize) return;
      final nouvelles = <_PaireLigne>[];
      for (final e in _assocPaires.entries) {
        final i = e.key;
        final j = e.value;
        if (i < 0 ||
            i >= _assocKeysGauche.length ||
            j < 0 ||
            j >= _assocKeysDroite.length) {
          continue;
        }
        final boxG =
            _assocKeysGauche[i].currentContext?.findRenderObject() as RenderBox?;
        final boxD =
            _assocKeysDroite[j].currentContext?.findRenderObject() as RenderBox?;
        if (boxG == null || boxD == null || !boxG.hasSize || !boxD.hasSize) {
          continue;
        }
        final debut = stackBox.globalToLocal(
          boxG.localToGlobal(Offset(boxG.size.width, boxG.size.height / 2)),
        );
        final fin = stackBox.globalToLocal(
          boxD.localToGlobal(Offset(0, boxD.size.height / 2)),
        );
        nouvelles.add(
          _PaireLigne(
            debut: debut,
            fin: fin,
            couleur: _couleursPaires[i % _couleursPaires.length],
          ),
        );
      }
      _lignesAssocNotif.value = nouvelles;
    });
  }

  Widget _buildAssociationWidget(ExerciseModel ex) {
    final n = ex.options.length;
    final aide = _assocGaucheActif != null
        ? '👉 Maintenant touche son binôme à droite !'
        : (_assocPaires.length == n
              ? '✅ Toutes les paires sont reliées !'
              : '👆 Touche une carte à gauche, puis sa paire à droite');
    _planifierMajLignesAssoc();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          aide,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: _assocGaucheActif != null
                ? LaboPalette.encre
                : LaboPalette.muted,
          ),
        ),
        const SizedBox(height: 8),
        Stack(
          key: _assocStackKey,
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: ValueListenableBuilder<List<_PaireLigne>>(
                  valueListenable: _lignesAssocNotif,
                  builder: (_, lignes, __) => CustomPaint(
                    painter: _LignesAssociationPainter(lignes),
                  ),
                ),
              ),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: Colors.blue.shade50.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.blue.shade200.withValues(alpha: 0.6),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < n; i++)
                          Padding(
                            padding: EdgeInsets.only(
                              bottom: i == n - 1 ? 0 : 8,
                            ),
                            child: KeyedSubtree(
                              key: i < _assocKeysGauche.length
                                  ? _assocKeysGauche[i]
                                  : null,
                              child: _boutonPaire(
                                texte: ex.options[i],
                                numero:
                                    _assocPaires.containsKey(i) ? i + 1 : null,
                                actif: _assocGaucheActif == i,
                                couleur: _assocPaires.containsKey(i)
                                    ? _couleursPaires[
                                        i % _couleursPaires.length]
                                    : null,
                                onTap: _isSubmitted
                                    ? null
                                    : () => setState(() {
                                          if (_assocPaires.containsKey(i)) {
                                            _assocPaires.remove(i);
                                          }
                                          _assocGaucheActif =
                                              _assocGaucheActif == i ? null : i;
                                        }),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 38),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: Colors.amber.shade50.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.amber.shade200.withValues(alpha: 0.7),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var j = 0; j < _shuffledOptions.length; j++)
                          Builder(
                            builder: (_) {
                              final gaucheLie = _assocPaires.entries
                                  .where((e) => e.value == j)
                                  .map((e) => e.key)
                                  .firstOrNull;
                              return Padding(
                                padding: EdgeInsets.only(
                                  bottom:
                                      j == _shuffledOptions.length - 1 ? 0 : 8,
                                ),
                                child: KeyedSubtree(
                                  key: j < _assocKeysDroite.length
                                      ? _assocKeysDroite[j]
                                      : null,
                                  child: _boutonPaire(
                                    texte: _shuffledOptions[j],
                                    numero: gaucheLie != null
                                        ? gaucheLie + 1
                                        : null,
                                    actif: false,
                                    couleur: gaucheLie != null
                                        ? _couleursPaires[
                                            gaucheLie % _couleursPaires.length]
                                        : null,
                                    onTap: _isSubmitted
                                        ? null
                                        : () => setState(() {
                                              if (_assocGaucheActif != null) {
                                                _assocPaires.removeWhere(
                                                  (_, val) => val == j,
                                                );
                                                _assocPaires[
                                                    _assocGaucheActif!] = j;
                                                _assocGaucheActif = null;
                                              } else if (gaucheLie != null) {
                                                _assocPaires.remove(gaucheLie);
                                              }
                                            }),
                                  ),
                                ),
                              );
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  Widget _boutonPaire({
    required String texte,
    required int? numero,
    required bool actif,
    required Color? couleur,
    required VoidCallback? onTap,
  }) {
    final bord = actif
        ? LaboPalette.encre
        : (couleur ?? Colors.black12);
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        backgroundColor: actif
            ? Colors.blue.shade50
            : (couleur?.withValues(alpha: 0.08) ?? Colors.white),
        side: BorderSide(color: bord, width: actif || couleur != null ? 2 : 1),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (numero != null && couleur != null) ...[
            CircleAvatar(
              radius: 10,
              backgroundColor: couleur,
              child: Text(
                '$numero',
                style: const TextStyle(
                  fontSize: 11,
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: TexteMaths(
              texte,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: LaboPalette.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildClassementWidget(ExerciseModel ex) {
    final nonPlaces = <int>[
      for (var i = 0; i < ex.options.length; i++)
        if (!_classementChoix.containsKey(i)) i,
    ];
    final aide = _classementItemActif != null
        ? '👉 Maintenant touche la boîte pour « ${ex.options[_classementItemActif!]} » !'
        : (nonPlaces.isEmpty
              ? '✅ Tous les mots sont rangés !'
              : '👆 Touche un mot ci-dessous, puis sa boîte');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TexteMaths(
          aide,
          dessinerTout: true,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: _classementItemActif != null
                ? LaboPalette.encre
                : LaboPalette.muted,
          ),
        ),
        const SizedBox(height: 8),
        for (var idxCat = 0; idxCat < _categoriesClassement.length; idxCat++)
          Builder(
            builder: (_) {
              final cat = _categoriesClassement[idxCat];
              final couleur = _couleursPaires[idxCat % _couleursPaires.length];
              final places = <int>[
                for (var i = 0; i < ex.options.length; i++)
                  if (_classementChoix[i] == cat) i,
              ];
              return GestureDetector(
                onTap: _isSubmitted || _classementItemActif == null
                    ? null
                    : () => setState(() {
                          _classementChoix[_classementItemActif!] = cat;
                          _classementItemActif = null;
                        }),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _classementItemActif != null
                        ? couleur.withValues(alpha: 0.12)
                        : couleur.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _classementItemActif != null
                          ? couleur
                          : couleur.withValues(alpha: 0.4),
                      width: _classementItemActif != null ? 2 : 1.5,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.inventory_2_rounded,
                              size: 16, color: couleur),
                          const SizedBox(width: 6),
                          Expanded(
                            child: TexteMaths(
                              cat,
                              dessinerTout: true,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: couleur,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: couleur.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '${places.length}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: couleur,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (places.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final i in places)
                              InputChip(
                                label: TexteMaths(
                                  ex.options[i],
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                backgroundColor: Colors.white,
                                side: BorderSide(color: couleur),
                                onPressed: _isSubmitted
                                    ? null
                                    : () => setState(() {
                                          _classementChoix.remove(i);
                                        }),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        const SizedBox(height: 6),
        if (nonPlaces.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              for (final i in nonPlaces)
                ChoiceChip(
                  elevation: 2,
                  label: TexteMaths(
                    ex.options[i],
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: _classementItemActif == i
                          ? Colors.white
                          : LaboPalette.ink,
                    ),
                  ),
                  selectedColor: LaboPalette.encre,
                  backgroundColor: Colors.white,
                  selected: _classementItemActif == i,
                  onSelected: _isSubmitted
                      ? null
                      : (_) => setState(() {
                            _classementItemActif =
                                _classementItemActif == i ? null : i;
                          }),
                ),
            ],
          ),
      ],
    );
  }
}

class _PaireLigne {
  final Offset debut;
  final Offset fin;
  final Color couleur;

  const _PaireLigne({
    required this.debut,
    required this.fin,
    required this.couleur,
  });
}

class _LignesAssociationPainter extends CustomPainter {
  final List<_PaireLigne> lignes;

  const _LignesAssociationPainter(this.lignes);

  @override
  void paint(Canvas canvas, Size size) {
    for (final l in lignes) {
      final paint = Paint()
        ..color = l.couleur
        ..strokeWidth = 3.5
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;

      final midX = (l.debut.dx + l.fin.dx) / 2;
      final path = Path()
        ..moveTo(l.debut.dx, l.debut.dy)
        ..cubicTo(midX, l.debut.dy, midX, l.fin.dy, l.fin.dx, l.fin.dy);
      canvas.drawPath(path, paint);

      final dotPaint = Paint()
        ..color = l.couleur
        ..style = PaintingStyle.fill;
      canvas.drawCircle(l.debut, 4.5, dotPaint);
      canvas.drawCircle(l.fin, 4.5, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _LignesAssociationPainter oldDelegate) =>
      oldDelegate.lignes != lignes;
}
