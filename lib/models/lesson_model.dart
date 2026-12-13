import '../logic/pave_maths_logic.dart';
import '../logic/texte_maths.dart';

// ✅ FIX : Ajout d'un enum ExerciseType pour distinguer clairement les 3 modes
//          d'exercice au lieu de deviner via les champs remplis.
enum ExerciseType {
  numericBlanks, // Maths à trous : [?] → champ numérique
  textQcm, // Français QCM  : options textuelles
  singleInput, // Trou unique texte libre
  ordre, // Remettre des éléments dans l'ordre
  association, // Relier des paires 2 à 2
  classement, // Classer des éléments dans des catégories
}

class LessonModel {
  final String titre;
  final String niveau;
  final String? succes;

  /// Code de la fiche (ex. « Num4 », « G6 »). Facultatif.
  final String? code;

  /// Date d'ajout de la leçon (ISO-8601 UTC ou AAAA-MM-JJ). Facultatif.
  final String? dateAjout;

  /// Présent seulement pour une dictée de la semaine (ajout facultatif du
  /// format : les leçons ordinaires n'ont pas ce champ).
  final DicteeModel? dictee;
  final List<FlashcardModel> astuces;
  final List<ExerciseModel> exercices;
  final List<QuizModel> quiz;

  const LessonModel({
    required this.titre,
    this.niveau = 'CE2',
    this.succes,
    this.code,
    this.dateAjout,
    this.dictee,
    required this.astuces,
    required this.exercices,
    required this.quiz,
  });

  bool get estDictee => dictee != null;

  /// [code] : null garde le code actuel, une chaîne vide l'efface.
  LessonModel copyWith({
    String? titre,
    String? niveau,
    String? code,
    String? dateAjout,
    DicteeModel? dictee,
    List<ExerciseModel>? exercices,
  }) => LessonModel(
    titre: titre ?? this.titre,
    niveau: niveau ?? this.niveau,
    succes: succes,
    code: code == null ? this.code : _texteOuNull(code),
    dateAjout: dateAjout ?? this.dateAjout,
    dictee: dictee ?? this.dictee,
    astuces: astuces,
    exercices: exercices ?? this.exercices,
    quiz: quiz,
  );

  Map<String, dynamic> toJson() => {
    'titre': titre,
    if (niveau.trim().isNotEmpty && niveau.trim() != 'CE2')
      'niveau': niveau.trim(),
    if (succes != null && succes!.trim().isNotEmpty) 'succes': succes!.trim(),
    if (code != null && code!.trim().isNotEmpty) 'code': code!.trim(),
    if (dateAjout != null && dateAjout!.trim().isNotEmpty)
      'dateAjout': dateAjout!.trim(),
    'astuces': astuces.map((a) => a.toJson()).toList(),
    'exercices': exercices.map((e) => e.toJson()).toList(),
    'quiz': quiz.map((q) => q.toJson()).toList(),
    if (dictee != null) 'dictee': dictee!.toJson(),
  };

  factory LessonModel.fromJson(Map<String, dynamic> json) {
    final rawSucces = json['succes'];
    final succes = (rawSucces is String && rawSucces.trim().isNotEmpty)
        ? rawSucces.trim()
        : null;
    final rawNiveau = json['niveau'];
    final niveau = (rawNiveau is String && rawNiveau.trim().isNotEmpty)
        ? rawNiveau.trim()
        : 'CE2';
    return LessonModel(
      titre: json['titre'] as String,
      niveau: niveau,
      succes: succes,
      code: _texteOuNull(json['code']),
      dateAjout: _texteOuNull(json['dateAjout']),
      dictee: DicteeModel.tryFromJson(json['dictee']),
      astuces: (json['astuces'] as List)
          .map((a) => FlashcardModel.fromJson(a as Map<String, dynamic>))
          .toList(),
      exercices: (json['exercices'] as List)
          .map((e) => ExerciseModel.fromJson(e as Map<String, dynamic>))
          .toList(),
      quiz: (json['quiz'] as List)
          .map((q) => QuizModel.fromJson(q as Map<String, dynamic>))
          .toList(),
    );
  }
}

class FlashcardModel {
  final String question;
  final String reponse;

  const FlashcardModel({required this.question, required this.reponse});

  Map<String, dynamic> toJson() => {'question': question, 'reponse': reponse};

  factory FlashcardModel.fromJson(Map<String, dynamic> json) => FlashcardModel(
    question: json['question'] as String,
    reponse: json['reponse'] as String,
  );
}

class ExerciseModel {
  final String question;
  final String consigne;
  final String reponseAttendue;
  final List<String> reponsesMultiples;
  final List<String> options;
  final String astuceErreur;
  final String? typeExplicite;
  final List<String> reponsesAcceptees;
  final String? explication;

  const ExerciseModel({
    required this.question,
    required this.consigne,
    this.reponseAttendue = "",
    this.reponsesMultiples = const [],
    this.options = const [],
    required this.astuceErreur,
    this.typeExplicite,
    this.reponsesAcceptees = const [],
    this.explication,
  });

  // ✅ FIX : Getter qui détermine le type de façon explicite et centralisée.
  //          Plus besoin de répliquer cette logique dans chaque vue.
  ExerciseType get type {
    if (typeExplicite == 'ordre') return ExerciseType.ordre;
    if (typeExplicite == 'association') return ExerciseType.association;
    if (typeExplicite == 'classement') return ExerciseType.classement;
    if (typeExplicite == 'saisieMot' || typeExplicite == 'singleInput') {
      return ExerciseType.singleInput;
    }
    if (typeExplicite == 'textQcm' || typeExplicite == 'vraiFaux') {
      return ExerciseType.textQcm;
    }
    if (typeExplicite == 'numericBlanks') return ExerciseType.numericBlanks;
    if (options.isNotEmpty) return ExerciseType.textQcm;
    if (reponsesMultiples.isNotEmpty) return ExerciseType.numericBlanks;
    return ExerciseType.singleInput;
  }

  /// Vrai si la réponse attendue est un mot/texte (clavier texte, comparaison
  /// insensible à la casse) plutôt qu'un nombre ou une expression mathématique.
  bool get estSaisieMot {
    if (typeExplicite == 'saisieMot') return true;
    if (type != ExerciseType.singleInput) return false;
    final t = texteAffiche(reponseAttendue).trim();
    return t.isNotEmpty && !estReponseMathematique(t);
  }

  /// Vrai si cet exercice utilise le pavé numérique / mathématique.
  bool get utilisePaveMaths => exerciceUtilisePaveMaths(this);

  Map<String, dynamic> toJson() => {
    'question': question,
    'consigne': consigne,
    'reponseAttendue': reponseAttendue,
    'reponsesMultiples': reponsesMultiples,
    'options': options,
    'astuceErreur': astuceErreur,
    if (typeExplicite != null) 'type': typeExplicite,
    if (reponsesAcceptees.isNotEmpty) 'reponsesAcceptees': reponsesAcceptees,
    if (explication != null && explication!.trim().isNotEmpty)
      'explication': explication!.trim(),
  };

  factory ExerciseModel.fromJson(Map<String, dynamic> json) {
    final rawExp = json['explication'];
    final exp = (rawExp is String && rawExp.trim().isNotEmpty)
        ? rawExp.trim()
        : null;
    final rawType = json['type'];
    return ExerciseModel(
      question: json['question'] as String,
      consigne: json['consigne'] as String,
      reponseAttendue: json['reponseAttendue'] as String? ?? "",
      reponsesMultiples: List<String>.from(json['reponsesMultiples'] ?? []),
      options: List<String>.from(json['options'] ?? []),
      astuceErreur: json['astuceErreur'] as String,
      typeExplicite: rawType is String && rawType.trim().isNotEmpty
          ? rawType.trim()
          : null,
      reponsesAcceptees: List<String>.from(json['reponsesAcceptees'] ?? []),
      explication: exp,
    );
  }
}

class QuizModel {
  final String question;
  final List<String> options;
  final int indexCorrect;

  const QuizModel({
    required this.question,
    required this.options,
    required this.indexCorrect,
  });

  Map<String, dynamic> toJson() => {
    'question': question,
    'options': options,
    'indexCorrect': indexCorrect,
  };

  factory QuizModel.fromJson(Map<String, dynamic> json) => QuizModel(
    question: json['question'] as String,
    options: List<String>.from(json['options']),
    indexCorrect: json['indexCorrect'] as int,
  );
}

String? _texteOuNull(Object? v) =>
    v is String && v.trim().isNotEmpty ? v.trim() : null;

String _texte(Object? v) => v is String ? v.trim() : '';

List<String> _textes(Object? v) =>
    v is List ? [for (final e in v) _texte(e)] : const [];

// ── Dictée de la semaine ────────────────────────────────────────────────────

const List<String> kCategoriesDictee = [
  'nom',
  'adjectif',
  'verbe',
  'mot outil',
];

/// Nombre de personnes du présent (je, tu, il, nous, vous, ils).
const int kNbPersonnes = 6;

/// Ramène une catégorie écrite librement à une des [kCategoriesDictee].
String normaliserCategorie(String brut) {
  final c = brut.trim().toLowerCase();
  if (c.startsWith('nom') || c == 'noun') return 'nom';
  if (c.startsWith('adj')) return 'adjectif';
  if (c.startsWith('verb')) return 'verbe';
  return 'mot outil';
}

/// Phrase d'un verbe dont le sujet est un NOM (3e personne).
class PhraseNom {
  /// Phrase qui commence par le sujet, suivi du verbe conjugué.
  final String phrase;

  /// Pronom qui remplace le sujet (il, elle, ils, elles) ; vide si inconnu.
  final String pronom;

  const PhraseNom(this.phrase, {this.pronom = ''});

  Map<String, dynamic> toJson() => {
    'phrase': phrase,
    if (pronom.isNotEmpty) 'pronom': pronom,
  };

  /// Objet ou simple texte ; null si la phrase manque.
  static PhraseNom? tryFromJson(Object? json) {
    final phrase = _texte(json is Map ? json['phrase'] : json);
    if (phrase.isEmpty) return null;
    return PhraseNom(
      phrase,
      pronom: json is Map ? _texte(json['pronom']).toLowerCase() : '',
    );
  }
}

/// Un mot de la feuille de dictée.
class MotDictee {
  /// Le mot tel qu'écrit sur la feuille, avec son déterminant.
  final String mot;
  final String categorie;

  /// Courte phrase dite à voix haute (utile pour les homophones).
  final String contexte;

  /// Verbes seulement : présent aux 6 personnes, pronom compris (vide sinon).
  final List<String> formes;

  /// Verbes seulement : une courte phrase par forme, dans le même ordre.
  final List<String> phrasesFormes;

  /// Verbes seulement (facultatif, depuis 2.0.26) : phrases à sujet nom.
  final List<PhraseNom> phrasesNoms;

  /// Anglais seulement (facultatif, depuis 2.0.35) : traduction française et
  /// emoji servant d'indice.
  final String traduction;
  final String emoji;

  const MotDictee({
    required this.mot,
    required this.categorie,
    this.contexte = '',
    this.formes = const [],
    this.phrasesFormes = const [],
    this.phrasesNoms = const [],
    this.traduction = '',
    this.emoji = '',
  });

  bool get estVerbe => categorie == 'verbe';

  Map<String, dynamic> toJson() => {
    'mot': mot,
    'categorie': categorie,
    if (contexte.isNotEmpty) 'contexte': contexte,
    if (formes.isNotEmpty) 'formes': formes,
    if (phrasesFormes.isNotEmpty) 'phrasesFormes': phrasesFormes,
    if (phrasesNoms.isNotEmpty)
      'phrasesNoms': [for (final p in phrasesNoms) p.toJson()],
    if (traduction.isNotEmpty) 'traduction': traduction,
    if (emoji.isNotEmpty) 'emoji': emoji,
  };

  /// null si l'entrée n'a pas de mot (ne lève jamais d'exception).
  static MotDictee? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final mot = _texte(json['mot']);
    if (mot.isEmpty) return null;
    final noms = json['phrasesNoms'];
    return MotDictee(
      mot: mot,
      categorie: normaliserCategorie(_texte(json['categorie'])),
      contexte: _texte(json['contexte']),
      formes: _textes(json['formes']),
      phrasesFormes: _textes(json['phrasesFormes']),
      phrasesNoms: [
        if (noms is List)
          for (final p in noms) ?PhraseNom.tryFromJson(p),
      ],
      traduction: _texte(json['traduction']),
      emoji: _texte(json['emoji']),
    );
  }
}

/// Contenu d'une dictée de la semaine.
class DicteeModel {
  /// Règle de la semaine.
  final String regle;

  /// 'fr' ou 'en'.
  final String langue;
  final List<MotDictee> mots;

  /// Phrases de la dictée bilan blanche.
  final List<String> phrases;

  /// Jour d'ajout (AAAA-MM-JJ) : la plus récente est « la dictée de la
  /// semaine ».
  final String ajoutee;

  /// Jour de la dictée bilan à l'école (AAAA-MM-JJ, facultatif, depuis
  /// 2.0.26). Vide : le lundi qui suit [ajoutee].
  final String dateBilan;

  /// Précisions ajoutées par le parent, dites par la voix pendant la dictée
  /// (facultatif, depuis 2.0.42) : phrase exacte -> « ils, au pluriel ».
  final Map<String, String> precisions;

  const DicteeModel({
    this.regle = '',
    this.langue = 'fr',
    required this.mots,
    this.phrases = const [],
    this.ajoutee = '',
    this.dateBilan = '',
    this.precisions = const {},
  });

  DicteeModel copyWith({
    List<MotDictee>? mots,
    List<String>? phrases,
    String? dateBilan,
    Map<String, String>? precisions,
  }) => DicteeModel(
    regle: regle,
    langue: langue,
    mots: mots ?? this.mots,
    phrases: phrases ?? this.phrases,
    ajoutee: ajoutee,
    dateBilan: dateBilan ?? this.dateBilan,
    precisions: precisions ?? this.precisions,
  );

  Map<String, dynamic> toJson() => {
    'regle': regle,
    'langue': langue,
    'mots': [for (final m in mots) m.toJson()],
    if (phrases.isNotEmpty) 'phrases': phrases,
    if (ajoutee.isNotEmpty) 'ajoutee': ajoutee,
    if (dateBilan.isNotEmpty) 'dateBilan': dateBilan,
    if (precisions.isNotEmpty) 'precisions': precisions,
  };

  /// Lecture tolérante : ne lève jamais d'exception, pour qu'une entrée
  /// abîmée ne fasse pas disparaître toutes les leçons enregistrées.
  static DicteeModel? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final mots = json['mots'];
    return DicteeModel(
      regle: _texte(json['regle']),
      langue: _texte(json['langue']).toLowerCase().startsWith('en')
          ? 'en'
          : 'fr',
      mots: [
        if (mots is List)
          for (final m in mots) ?MotDictee.tryFromJson(m),
      ],
      phrases: [
        for (final p in _textes(json['phrases']))
          if (p.isNotEmpty) p,
      ],
      ajoutee: _texte(json['ajoutee']),
      dateBilan: _texte(json['dateBilan']),
      precisions: {
        if (json['precisions'] case final Map p)
          for (final e in p.entries)
            if (_texte(e.key).isNotEmpty && _texte(e.value).isNotEmpty)
              _texte(e.key): _texte(e.value),
      },
    );
  }
}
