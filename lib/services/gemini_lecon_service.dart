import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../logic/lecon_json_logic.dart';

/// Alias officiel toujours pointé vers le dernier modèle Gemini Flash stable
/// (meilleur en rédaction française que Flash-Lite).
const String kModeleGeminiLecon = 'gemini-flash-latest';

/// Alias stable Flash-Lite : plus rapide, essayé en premier pour une dictée.
const String kModeleGeminiRapide = 'gemini-flash-lite-latest';

/// Délai maximal d'un essai (une dictée complète est un gros JSON).
const Duration kDelaiEssaiGemini = Duration(seconds: 90);

/// Attente totale maximale, tous essais compris.
const Duration kDelaiTotalGemini = Duration(seconds: 180);

/// Nombre maximal d'essais par demande, pour ménager le quota gratuit.
const int kMaxEssaisGemini = 4;

/// Nom de modèle Flash stable (ni préversion, ni expérience, ni nom de code).
final RegExp _regModeleStable = RegExp(
  r'^gemini-(?:(\d+(?:\.\d+)?)-)?flash(-lite)?(-latest|-\d{3})?$',
);

/// Dernier modèle stable qui a répondu après l'échec d'un autre.
String? _modeleGeminiActif;

/// Réinitialise le cache du modèle actif (utile pour les tests).
void reinitialiserModeleGeminiCache() {
  _modeleGeminiActif = null;
}

/// Échec d'un essai avec un modèle. La [priorite] la plus haute désigne la
/// cause la plus utile à montrer ; [arret] interdit d'essayer un autre modèle.
class _EchecEssai implements Exception {
  final String code;
  final String message;
  final int priorite;
  final bool arret;
  const _EchecEssai(
    this.code,
    this.message,
    this.priorite, {
    this.arret = false,
  });
}

const List<String> _motsExclusModeleGemini = [
  'embedding',
  'imagen',
  'veo',
  'tts',
  'audio',
  'live',
  'aqa',
  'gemma',
  'learnlm',
  'robotics',
  'computer-use',
  'thinking',
  'image',
  'transcribe',
  'lyria',
  'banana',
  'deep-research',
  'antigravit',
  'custom-tools',
  'omni',
];

/// Classe les modèles retournés par `/v1beta/models` pour choisir le meilleur
/// modèle multimodal rapide supportant `generateContent`.
List<String> classerModelesGeminiDisponibles(
  List<dynamic> modelsJson, {
  Set<String> exclus = const {},
}) {
  final regVersion = RegExp(r'(\d+(?:\.\d+)?)');
  final candidats = <({String id, int score})>[];

  for (final item in modelsJson) {
    if (item is! Map) continue;
    final rawName = item['name'];
    final methods = item['supportedGenerationMethods'];
    if (rawName is! String || methods is! List) continue;
    if (!methods.contains('generateContent')) continue;

    final id = rawName.startsWith('models/')
        ? rawName.substring('models/'.length)
        : rawName;
    if (id.isEmpty || exclus.contains(id)) {
      continue;
    }
    if (_motsExclusModeleGemini.any(id.contains)) continue;

    var score = 0;
    if (id.startsWith('gemini-')) score += 20;
    if (id.contains('flash')) score += 1000;
    if (id.contains('flash') && !id.contains('lite')) score += 350;
    if (_regModeleStable.hasMatch(id)) score += 2000;
    if (id == kModeleGeminiLecon) score += 10000;
    if (id == kModeleGeminiRapide) score += 9000;
    if (!id.contains('preview') && !id.contains('exp')) score += 200;
    final m = regVersion.firstMatch(id);
    if (m != null) {
      final ver = double.tryParse(m.group(1)!) ?? 0;
      score += (ver * 20).round();
    }
    candidats.add((id: id, score: score));
  }

  candidats.sort((a, b) {
    final diff = b.score.compareTo(a.score);
    return diff != 0 ? diff : b.id.compareTo(a.id);
  });
  return [for (final c in candidats) c.id];
}

/// Menu « Choisir » : 6 modèles Flash stables au plus (jamais de préversion ni
/// de nom de code), avec l'alias Flash puis un Flash-Lite en tête.
List<String> filtrerModelesPourMenu(List<String> modeles) {
  double version(String id) => double.tryParse(
    _regModeleStable.firstMatch(id)?.group(1) ?? '',
  ) ?? 0;
  bool estLite(String id) => id.contains('-lite');

  final stables = modeles.where(_regModeleStable.hasMatch).toList()
    // Versions récentes d'abord ; à version égale, Flash avant Flash-Lite.
    ..sort((a, b) {
      final v = version(b).compareTo(version(a));
      if (v != 0) return v;
      if (estLite(a) != estLite(b)) return estLite(a) ? 1 : -1;
      return a.compareTo(b);
    });
  // « -001 » double le nom court quand celui-ci est proposé.
  stables.removeWhere((m) {
    final court = m.replaceFirst(RegExp(r'-\d{3}$'), '');
    return court != m && stables.contains(court);
  });
  final lites = stables.where(estLite);
  final lite = stables.contains(kModeleGeminiRapide)
      ? kModeleGeminiRapide
      : (lites.isEmpty ? null : lites.first);
  return <String>{
    if (stables.contains(kModeleGeminiLecon)) kModeleGeminiLecon,
    ?lite,
    ...stables,
  }.take(6).toList();
}

/// Libellé lisible d'un modèle (« Flash-Lite » bien visible).
String libelleModeleGemini(String id) {
  final m = _regModeleStable.firstMatch(id);
  if (m == null) return id;
  final nom = m.group(2) == null ? 'Flash' : 'Flash-Lite (rapide)';
  if (m.group(3) == '-latest') return '$nom · dernière version';
  final version = m.group(1);
  return version == null ? id : '$nom · version $version';
}

/// Interroge `/v1beta/models` pour découvrir les modèles compatibles disponibles.
Future<List<String>> listerModelesGeminiCompatibles({
  required http.Client client,
  required String apiKey,
  required Duration timeout,
  Set<String> exclus = const {},
}) async {
  final uri = Uri.https('generativelanguage.googleapis.com', '/v1beta/models');
  final http.Response res;
  try {
    res = await client
        .get(uri, headers: {'x-goog-api-key': apiKey})
        .timeout(timeout);
  } on TimeoutException {
    throw const ErreurGeminiLecon(
      'Gemini a mis trop de temps à répondre. Réessaie dans un instant.',
    );
  } catch (_) {
    throw const ErreurGeminiLecon(
      'Impossible de joindre Gemini. Vérifie la connexion internet.',
    );
  }

  final echec = _echecHttp(res.statusCode, res.body);
  if (echec != null) throw ErreurGeminiLecon(echec.message);

  try {
    final json = jsonDecode(res.body);
    if (json is! Map<String, dynamic>) return const [];
    final models = json['models'];
    if (models is! List) return const [];
    return classerModelesGeminiDisponibles(models, exclus: exclus);
  } catch (_) {
    return const [];
  }
}

/// Photo sélectionnée ou prise pour générer une leçon.
class PhotoLecon {
  final Uint8List octets;
  final String mimeType;
  final String nom;

  const PhotoLecon({
    required this.octets,
    required this.mimeType,
    required this.nom,
  });
}

/// Erreur lisible en français lors de la génération d'une leçon avec Gemini.
class ErreurGeminiLecon implements Exception {
  final String message;

  /// Une ligne « modèle : code » par essai (jamais la clé ni la réponse brute).
  final String? details;

  const ErreurGeminiLecon(this.message, {this.details});

  @override
  String toString() => message;
}

/// Consigne pédagogique complète donnée à Gemini pour fabriquer la leçon.
const String kPromptSystemeGeminiLecon = '''
Tu es un professeur des écoles bienveillant et rigoureux (cycle 2, niveau CE2, pour Émile, 8 ans).
À partir de la ou des photos d'une leçon de classe, fabrique une leçon complète pour l'application « Le Labo d'Émile ».

Règles strictes :
1. Réponds UNIQUEMENT avec un objet JSON valide, sans texte ni commentaire autour.
   Rédige toutes les questions, consignes et réponses dans un français naturel, fluide et simple d'enseignant de CE2 (pas de tournures lourdes ni de traduction littérale).
2. Champs attendus :
   - "matiere" : une parmi ["Mathématiques", "Français", "Sciences", "Histoire", "Géographie", "Anglais"].
   - "titre" : titre CLASSIQUE et scolaire de la leçon (ex : "Le pluriel des noms en -ou", "Multiplier par 10, 100, 1000"). Si la feuille porte un code de leçon (ex : G6, Num 7, Calc 3, O4), mets-le au début du titre (ex : "Num 7 - Les fractions").
   - "succes" : 1 emoji suivi d'un espace puis d'un petit nom de badge RIGOLO et valorisant lié au thème de la leçon (ex : "🦉 Dompteur de Hiboux à Genoux", "🚀 Pilote des Grands Nombres").
   - "code" : le code de la leçon écrit sur la feuille (ex : "G6", "Num4"), ou "" s'il n'y en a pas.
   - "astuces" : liste de flashcards {"question": "...", "reponse": "..."} :
       * Couvre TOUTES les notions présentes dans la leçon (et UNIQUEMENT les notions du cours, sans rien inventer hors du support).
       * Adapte le nombre de cartes à la longueur réelle du cours (aucun nombre fixe : 2 à 3 cartes si la leçon est très courte, davantage si la leçon contient beaucoup de notions).
       * Chaque recto ("question") doit être une question COMPLÈTE et 100 % AUTONOME (les cartes sont mélangées et revues plus tard) : inclus toujours le sujet explicite dans la question (ex : "Combien de faces possède un cube ?" — JAMAIS "Et combien a-t-il de faces ?" ni "Hibou" tout seul).
   - "exercices" : liste de 10 exercices de difficulté progressive (découverte, entraînement, défi), tous reliés aux notions de la leçon :
       * Pour une réponse numérique / calcul :
         - mets un ou plusieurs "[?]" dans "question",
         - laisse "options" vide ("options": []),
         - s'il y a 1 seul "[?]", remplis "reponseAttendue" (nombre sans espaces, ex : "1000"),
         - s'il y a 2 "[?]" ou plus, remplis "reponsesMultiples" avec autant d'éléments exacts que de "[?]".
       * Pour un mot précis à écrire (UNIQUEMENT s'il y a 1 seul mot évident et sans ambiguïté, ex : orthographe ou conjugaison : "Des [?] (hibou)") :
         - mets "type": "saisieMot", 1 "[?]" dans "question",
         - laisse "options" vide ("options": []),
         - mets le mot unique attendu dans "reponseAttendue" (ex : "hiboux"),
         - ajoute "reponsesAcceptees": [...] s'il y a d'autres écritures justes.
         - INTERDIT d'utiliser "saisieMot" pour une définition, une phrase ou une question ouverte où plusieurs formulations sont possibles (utilise plutôt QCM, vraiFaux, association, classement ou ordre).
       * Pour une affirmation Vrai ou Faux :
         - mets "type": "vraiFaux", "options": ["Vrai", "Faux"], et "reponseAttendue": "Vrai" ou "Faux".
       * Pour remettre des nombres ou des mots dans l'ordre :
         - mets "type": "ordre", laisse "options": [], et mets la liste dans le BON ordre dans "reponsesMultiples" (au moins 3 éléments).
       * Pour associer des paires 2 à 2 :
         - mets "type": "association", mets les éléments de gauche dans "options" et leurs correspondants dans le MÊME ordre dans "reponsesMultiples".
       * Pour classer des éléments dans 2 ou 3 catégories :
         - mets "type": "classement", mets les éléments dans "options" et la catégorie attendue de chacun dans le MÊME ordre dans "reponsesMultiples".
       * Pour une règle ou du français (QCM) :
         - mets 0 ou 1 "[?]" dans "question",
         - fournis exactement 4 "options",
         - mets dans "reponseAttendue" la copie exacte de la bonne option.
         - INTERDIT d'inventer des mots mal orthographiés dans les options (utilise d'autres vrais mots français ou des erreurs de règle plausibles).
       * Champs de chaque exercice : "question", "consigne", "reponseAttendue", "reponsesMultiples", "options", "astuceErreur", et facultativement "type", "reponsesAcceptees", "explication" (courte explication affichée après la réponse).
       * "astuceErreur" : indice court (moins de 15 mots) qui aide à réfléchir sans jamais donner la réponse.
   - "quiz" : liste de 5 questions courtes (lisibles en moins de 5 s) pour le Défi Chrono :
       {"question": "...", "options": ["...", "...", "...", "..."], "indexCorrect": 0} (indexCorrect entre 0 et 3).
3. VARIÉTÉ ENTRE LES 3 PARTIES (TRÈS IMPORTANT) :
   Les parties "astuces", "exercices" et "quiz" s'enchaînent pendant la séance :
   - INTERDIT de réutiliser les mêmes énoncés, les mêmes nombres (en maths), les mêmes phrases ou les mêmes exemples (en français, histoire, sciences…) d'une partie à l'autre.
   - Chaque partie doit travailler les mêmes notions du cours mais avec des exemples, des chiffres, des phrases ou des angles différents.
4. FEUILLE DE DICTÉE (liste de mots à apprendre) : NE FABRIQUE NI exercices ni quiz. Utilise UNIQUEMENT ce format :
   {"matiere": "Français", "titre": "...", "code": "...", "astuces": [], "exercices": [], "quiz": [],
    "dictee": {"langue": "fr", "regle": "...", "phrases": ["...", "..."],
      "mots": [
        {"mot": "des contes", "categorie": "nom", "contexte": "Les contes de fées sont jolis."},
        {"mot": "admirer", "categorie": "verbe", "contexte": "Il faut admirer le château.",
         "formes": ["j'admire", "tu admires", "il admire", "nous admirons", "vous admirez", "ils admirent"],
         "phrasesFormes": ["J'admire la mer.", "Tu admires la mer.", "Il admire la mer.", "Nous admirons la mer.", "Vous admirez la mer.", "Ils admirent la mer."]}
      ]}}
   - "matiere" : "Français", ou "Anglais" avec "langue": "en" pour une liste de mots anglais.
   - "titre" : le titre de la feuille (avec le code au début s'il y en a un).
   - "regle" : la règle de la semaine, en une ou deux phrases simples (celle de la feuille, sinon celle que le titre annonce).
   - "mots" : TOUS les mots de la feuille, dans l'ordre, sans en oublier ni en ajouter. Lis chaque colonne.
     * "mot" : recopié EXACTEMENT comme sur la feuille, AVEC son déterminant (ex : "des gens", "leurs grottes"), accents et apostrophes compris.
     * "categorie" : "nom", "adjectif", "verbe" ou "mot outil", selon la colonne de la feuille.
     * "contexte" : une phrase de moins de 10 mots qui contient le mot et lève toute ambiguïté (homophones comme contes/comptes).
     * verbes seulement : "formes" = présent aux 6 personnes avec le pronom (je, tu, il, nous, vous, ils), et "phrasesFormes" = 6 phrases très courtes, dans le même ordre, chacune contenant exactement la forme (pronom suivi du verbe).
   - "phrases" : 3 à 5 phrases simples de CE2 (12 mots au plus), qui réemploient le plus de mots de la liste, avec des verbes au présent. Ce sera la dictée bilan blanche.
   - Orthographe irréprochable : l'enfant apprendra exactement ce que tu écris.
''';

/// Envoie les [photos] à Gemini et renvoie la leçon validée prête à importer.
Future<LeconImportee> genererLeconDepuisPhotos({
  required String apiKey,
  required List<PhotoLecon> photos,
  String commentaireParent = '',
  bool feuilleDictee = false,
  String? modelePrefere,
  http.Client? client,
  Duration timeout = kDelaiTotalGemini,
  Duration delaiParEssai = kDelaiEssaiGemini,
  void Function(int jetons)? surUtilisation,
}) async {
  final cle = apiKey.trim();
  if (cle.isEmpty) {
    throw const ErreurGeminiLecon(
      "Configure d'abord ta clé Gemini gratuite.",
    );
  }
  if (photos.isEmpty) {
    throw const ErreurGeminiLecon(
      'Ajoute au moins une photo de la leçon.',
    );
  }

  final c = client ?? http.Client();
  final doitFermer = client == null;
  try {
    final precision = commentaireParent.trim();
    final demande = feuilleDictee
        ? 'Ces photos sont la feuille de DICTÉE de la semaine : renvoie le '
              'JSON au format dictée (champ "dictee").'
        : 'Crée la leçon complète au format JSON à partir de ces photos.';
    final consigne = precision.isEmpty
        ? demande
        : '$demande\nPrécision du parent : $precision';

    final parts = <Map<String, dynamic>>[
      for (final p in photos)
        {
          'inlineData': {
            'mimeType': p.mimeType,
            'data': base64Encode(p.octets),
          },
        },
      {'text': consigne},
    ];

    final contents = <Map<String, dynamic>>[
      {'role': 'user', 'parts': parts},
    ];

    final pref = modelePrefere?.trim() ?? '';
    final choisi = pref.isEmpty ? null : pref;
    // Le chrono est commun à la création et à son éventuelle correction.
    final chrono = Stopwatch()..start();
    final (texte, modele) = await _appelerAvecRepliModele(
      client: c,
      apiKey: cle,
      contents: contents,
      modeleChoisi: choisi,
      feuilleDictee: feuilleDictee,
      chrono: chrono,
      delaiTotal: timeout,
      delaiParEssai: delaiParEssai,
      surUtilisation: surUtilisation,
    );

    try {
      return analyserJsonLecon(texte);
    } on FormatException catch (e) {
      // Un seul essai de correction automatique si le format JSON présente une anomalie.
      final correctionContents = <Map<String, dynamic>>[
        ...contents,
        {
          'role': 'model',
          'parts': [
            {'text': texte},
          ],
        },
        {
          'role': 'user',
          'parts': [
            {
              'text':
                  'Ta réponse JSON ne passe pas le contrôle technique (${e.message}). '
                  'Corrige uniquement le format et renvoie uniquement le JSON complet valide.',
            },
          ],
        },
      ];
      final (texteCorrige, modeleCorrige) = await _appelerAvecRepliModele(
        client: c,
        apiKey: cle,
        contents: correctionContents,
        modeleChoisi: choisi,
        // La correction repart du modèle qui vient de répondre.
        premier: modele,
        feuilleDictee: feuilleDictee,
        chrono: chrono,
        delaiTotal: timeout,
        delaiParEssai: delaiParEssai,
        surUtilisation: surUtilisation,
      );
      try {
        return analyserJsonLecon(texteCorrige);
      } on FormatException catch (e2) {
        throw ErreurGeminiLecon(
          'Gemini a répondu un format invalide : ${e2.message}',
          details: '$modeleCorrige : format invalide',
        );
      }
    }
  } finally {
    if (doitFermer) c.close();
  }
}

/// Traduit un statut HTTP en échec lisible, ou `null` si tout va bien.
/// Un 403 après un premier essai ne condamne que le modèle, pas la clé.
_EchecEssai? _echecHttp(int statut, String body, {bool premier = true}) {
  if (statut >= 200 && statut < 300) return null;
  final bas = statut == 400 ? body.toLowerCase() : '';
  final cleInvalide = bas.contains('api_key_invalid') ||
      bas.contains('api key not valid') ||
      bas.contains('api key expired');
  if (statut == 401 || (statut == 403 && premier) || cleInvalide) {
    return _EchecEssai(
      '$statut',
      'Clé Gemini refusée. Vérifie ta clé dans l’Espace Parent.',
      100,
      arret: true,
    );
  }
  return switch (statut) {
    403 => const _EchecEssai(
      '403',
      'Ce modèle Gemini n’est pas autorisé pour cette clé (erreur 403).',
      20,
    ),
    404 => const _EchecEssai(
      '404',
      'Aucun modèle Gemini compatible trouvé pour cette clé (erreur 404).',
      10,
    ),
    429 => const _EchecEssai(
      '429',
      'Limite gratuite Gemini atteinte pour l’instant. Réessaie dans une '
          'minute.',
      80,
    ),
    400 => const _EchecEssai(
      '400',
      'Gemini a refusé la demande (erreur 400). Réessaie avec une autre photo.',
      50,
    ),
    _ => _EchecEssai(
      '$statut',
      'Gemini a renvoyé une erreur (code $statut). Réessaie.',
      60,
      arret: statut < 500,
    ),
  };
}

const String _messageDelaiGemini =
    'Gemini a mis trop de temps à répondre. Réessaie dans un instant.';

/// Essaie les modèles dans l'ordre (choix manuel, puis alias stables, puis
/// modèles stables découverts) et renvoie la réponse et le modèle qui l'a
/// donnée.
Future<(String, String)> _appelerAvecRepliModele({
  required http.Client client,
  required String apiKey,
  required List<Map<String, dynamic>> contents,
  required String? modeleChoisi,
  String? premier,
  required bool feuilleDictee,
  required Stopwatch chrono,
  required Duration delaiTotal,
  required Duration delaiParEssai,
  void Function(int jetons)? surUtilisation,
}) async {
  // Dictée : la réussite d'abord (modèle rapide, liste vérifiée par le parent).
  // Leçon : la qualité de rédaction d'abord.
  final alias = feuilleDictee
      ? const [kModeleGeminiRapide, kModeleGeminiLecon]
      : const [kModeleGeminiLecon, kModeleGeminiRapide];
  final file = <String>{
    ?premier,
    ?modeleChoisi,
    ?_modeleGeminiActif,
    ...alias,
  }.toList();
  final essais = <(String, _EchecEssai)>[];
  var listeDemandee = false;
  var suivant = 0;

  while (essais.length < kMaxEssaisGemini) {
    final reste = delaiTotal - chrono.elapsed;
    // Pas de nouvel essai sans un temps raisonnable : il coûterait du quota.
    if (reste <= Duration.zero ||
        (essais.isNotEmpty && reste < delaiParEssai ~/ 3)) {
      break;
    }
    if (suivant >= file.length) {
      if (listeDemandee) break;
      listeDemandee = true;
      try {
        final decouverts = await listerModelesGeminiCompatibles(
          client: client,
          apiKey: apiKey,
          timeout: _plusCourt(reste, const Duration(seconds: 15)),
        );
        file.addAll(
          decouverts.where(
            (m) => _regModeleStable.hasMatch(m) && !file.contains(m),
          ),
        );
      } on ErreurGeminiLecon {
        // La liste ne sert qu'au secours : son échec ne masque rien.
      }
      continue;
    }
    final modele = file[suivant++];
    try {
      final texte = await _appelerGemini(
        client: client,
        modele: modele,
        apiKey: apiKey,
        contents: contents,
        timeout: _plusCourt(reste, delaiParEssai),
        premier: essais.isEmpty,
        surUtilisation: surUtilisation,
      );
      if (essais.isNotEmpty && _regModeleStable.hasMatch(modele)) {
        _modeleGeminiActif = modele;
      }
      return (texte, modele);
    } on _EchecEssai catch (e) {
      essais.add((modele, e));
      if (modele == _modeleGeminiActif) _modeleGeminiActif = null;
      if (e.arret) break;
    }
  }
  throw _erreurFinale(essais, modeleChoisi);
}

Duration _plusCourt(Duration a, Duration b) => a < b ? a : b;

/// Message final : la cause la plus utile (celle du modèle choisi à la main
/// s'il y en a un), puis la liste des essais.
ErreurGeminiLecon _erreurFinale(
  List<(String, _EchecEssai)> essais,
  String? modeleChoisi,
) {
  if (essais.isEmpty) return const ErreurGeminiLecon(_messageDelaiGemini);
  final details = [
    for (final (modele, echec) in essais) '$modele : ${echec.code}',
  ].join('\n');
  var cause = essais.first.$2;
  for (final (_, echec) in essais) {
    if (echec.priorite > cause.priorite) cause = echec;
  }
  var message = cause.message;
  for (final (modele, echec) in essais) {
    if (modele != modeleChoisi) continue;
    final raison = echec.code == '404'
        ? 'Il n’est plus disponible pour cette clé (erreur 404).'
        : echec.message;
    message =
        'Le modèle choisi « $modele » n’a pas marché. $raison\n'
        'Tu peux repasser sur « Automatique » avec le bouton « Choisir ».';
    break;
  }
  return ErreurGeminiLecon(message, details: details);
}

Future<String> _appelerGemini({
  required http.Client client,
  required String modele,
  required String apiKey,
  required List<Map<String, dynamic>> contents,
  required Duration timeout,
  required bool premier,
  void Function(int jetons)? surUtilisation,
}) async {
  final uri = Uri.https(
    'generativelanguage.googleapis.com',
    '/v1beta/models/$modele:generateContent',
  );
  final corps = jsonEncode({
    'systemInstruction': {
      'parts': [
        {'text': kPromptSystemeGeminiLecon},
      ],
    },
    'contents': contents,
    'generationConfig': {
      'responseMimeType': 'application/json',
      'temperature': 0.3,
    },
  });

  final http.Response res;
  try {
    res = await client
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'x-goog-api-key': apiKey,
          },
          body: corps,
        )
        .timeout(timeout);
  } on TimeoutException {
    throw const _EchecEssai('délai dépassé', _messageDelaiGemini, 70);
  } catch (_) {
    throw const _EchecEssai(
      'pas de connexion',
      'Impossible de joindre Gemini. Vérifie la connexion internet.',
      90,
      arret: true,
    );
  }

  final echec = _echecHttp(res.statusCode, res.body, premier: premier);
  if (echec != null) throw echec;

  try {
    final json = jsonDecode(res.body) as Map<String, dynamic>;
    final usage = json['usageMetadata'];
    final jetons = usage is Map ? (usage['totalTokenCount'] as int?) ?? 0 : 0;
    surUtilisation?.call(jetons);
    final candidates = json['candidates'] as List?;
    if (candidates == null || candidates.isEmpty) {
      throw const _EchecEssai(
        'réponse vide',
        'Gemini n’a retourné aucune leçon. Essaie avec une photo plus nette.',
        65,
        arret: true,
      );
    }
    final first = candidates.first as Map<String, dynamic>;
    final content = first['content'] as Map<String, dynamic>?;
    final parts = content?['parts'] as List?;
    if (parts == null || parts.isEmpty) {
      throw const _EchecEssai(
        'réponse vide',
        'Réponse Gemini vide. Essaie avec une photo plus nette.',
        65,
        arret: true,
      );
    }
    final buffer = StringBuffer();
    for (final part in parts) {
      if (part is Map && part['text'] is String) {
        buffer.write(part['text'] as String);
      }
    }
    final texte = buffer.toString().trim();
    if (texte.isEmpty) {
      throw const _EchecEssai(
        'réponse vide',
        'Réponse Gemini vide. Essaie avec une photo plus nette.',
        65,
        arret: true,
      );
    }
    return texte;
  } on _EchecEssai {
    rethrow;
  } catch (_) {
    throw const _EchecEssai(
      'réponse illisible',
      'Réponse de Gemini illisible. Réessaie.',
      65,
      arret: true,
    );
  }
}

/// Détecte le type MIME d'une image d'après ses premiers octets ou son nom.
String detecterMimeType(String nom, List<int> octets) {
  if (octets.length >= 3 &&
      octets[0] == 0xFF &&
      octets[1] == 0xD8 &&
      octets[2] == 0xFF) {
    return 'image/jpeg';
  }
  if (octets.length >= 4 &&
      octets[0] == 0x89 &&
      octets[1] == 0x50 &&
      octets[2] == 0x4E &&
      octets[3] == 0x47) {
    return 'image/png';
  }
  if (octets.length >= 12 &&
      octets[0] == 0x52 &&
      octets[1] == 0x49 &&
      octets[2] == 0x46 &&
      octets[3] == 0x46 &&
      octets[8] == 0x57 &&
      octets[9] == 0x45 &&
      octets[10] == 0x42 &&
      octets[11] == 0x50) {
    return 'image/webp';
  }
  final bas = nom.toLowerCase();
  if (bas.endsWith('.png')) return 'image/png';
  if (bas.endsWith('.webp')) return 'image/webp';
  return 'image/jpeg';
}

/// Version masquée affichable à l'écran sans exposer le secret.
String masquerCleGemini(String? cle) {
  final propre = cle?.trim() ?? '';
  if (propre.isEmpty) return 'Aucune clé configurée';
  if (propre.length < 6) return 'Clé configurée';
  return 'Clé configurée (••••${propre.substring(propre.length - 4)})';
}
