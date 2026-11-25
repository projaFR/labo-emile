import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../logic/lecon_json_logic.dart';

/// Alias officiel toujours pointé vers le dernier modèle Gemini Flash stable
/// (meilleur en rédaction française que Flash-Lite, avec découverte auto en repli).
const String kModeleGeminiLecon = 'gemini-flash-latest';

String _modeleGeminiActif = kModeleGeminiLecon;

/// Réinitialise le cache du modèle actif (utile pour les tests).
void reinitialiserModeleGeminiCache() {
  _modeleGeminiActif = kModeleGeminiLecon;
}

class _ModeleGeminiIndisponibleException implements Exception {
  final ErreurGeminiLecon erreurDirecte;
  const _ModeleGeminiIndisponibleException(this.erreurDirecte);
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
    if (id.contains('hydrogen')) score += 1350;
    if (id.contains('neon')) score += 1100;
    if (id.contains('flash')) score += 1000;
    if (id.contains('flash') && !id.contains('lite')) score += 350;
    if (id == 'gemini-flash-latest') score += 250;
    if (id == 'gemini-flash-lite-latest') score += 150;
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

/// Filtre court et lisible pour le menu « Choisir » (modèles stables uniquement,
/// max 6 choix).
List<String> filtrerModelesPourMenu(List<String> modeles) {
  final stables = modeles
      .where((m) => !m.contains('preview') && !m.contains('exp'))
      .toList();
  final source = stables.isNotEmpty ? stables : modeles;
  return source.take(6).toList();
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

  _verifierStatutHttpGemini(res.statusCode);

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

  const ErreurGeminiLecon(this.message);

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
  Duration timeout = const Duration(seconds: 120),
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

    final texte = await _appelerAvecRepliModele(
      client: c,
      apiKey: cle,
      contents: contents,
      modelePrefere: modelePrefere,
      timeout: timeout,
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
      final texteCorrige = await _appelerAvecRepliModele(
        client: c,
        apiKey: cle,
        contents: correctionContents,
        modelePrefere: modelePrefere,
        timeout: timeout,
        surUtilisation: surUtilisation,
      );
      try {
        return analyserJsonLecon(texteCorrige);
      } on FormatException catch (e2) {
        throw ErreurGeminiLecon(
          'Gemini a répondu un format invalide : ${e2.message}',
        );
      }
    }
  } finally {
    if (doitFermer) c.close();
  }
}

void _verifierStatutHttpGemini(
  int statusCode, {
  bool autoriserRepli = false,
  String body = '',
}) {
  if (statusCode == 401 || statusCode == 403) {
    throw const ErreurGeminiLecon(
      'Clé Gemini refusée. Vérifie ta clé dans l’Espace Parent.',
    );
  }
  if (statusCode == 400) {
    final bas = body.toLowerCase();
    final estCleInvalide = bas.contains('api_key_invalid') ||
        bas.contains('api key not valid') ||
        bas.contains('api key expired');
    if (estCleInvalide) {
      throw const ErreurGeminiLecon(
        'Clé Gemini refusée. Vérifie ta clé dans l’Espace Parent.',
      );
    }
    const err = ErreurGeminiLecon(
      'Ce modèle Gemini a refusé la requête (erreur 400).',
    );
    if (autoriserRepli) throw const _ModeleGeminiIndisponibleException(err);
    throw err;
  }
  if (statusCode == 404) {
    const err = ErreurGeminiLecon(
      'Aucun modèle Gemini compatible trouvé pour cette clé (erreur 404).',
    );
    if (autoriserRepli) throw const _ModeleGeminiIndisponibleException(err);
    throw err;
  }
  if (statusCode == 429) {
    const err = ErreurGeminiLecon(
      'Limite gratuite Gemini atteinte pour l’instant. Réessaie dans une minute.',
    );
    if (autoriserRepli) throw const _ModeleGeminiIndisponibleException(err);
    throw err;
  }
  if (statusCode < 200 || statusCode >= 300) {
    final err = ErreurGeminiLecon(
      'Gemini a renvoyé une erreur (code $statusCode). Réessaie.',
    );
    if (autoriserRepli && statusCode >= 500) {
      throw _ModeleGeminiIndisponibleException(err);
    }
    throw err;
  }
}

Future<String> _appelerAvecRepliModele({
  required http.Client client,
  required String apiKey,
  required List<Map<String, dynamic>> contents,
  String? modelePrefere,
  required Duration timeout,
  void Function(int jetons)? surUtilisation,
}) async {
  final timeoutParEssai =
      timeout.inSeconds > 25 ? const Duration(seconds: 25) : timeout;
  final pref = modelePrefere?.trim();
  final initial =
      (pref != null && pref.isNotEmpty) ? pref : _modeleGeminiActif;
  try {
    return await _appelerGemini(
      client: client,
      modele: initial,
      apiKey: apiKey,
      contents: contents,
      timeout: timeoutParEssai,
      autoriserRepli: true,
      surUtilisation: surUtilisation,
    );
  } on _ModeleGeminiIndisponibleException catch (premierEchec) {
    final candidats = await listerModelesGeminiCompatibles(
      client: client,
      apiKey: apiKey,
      timeout: timeoutParEssai,
      exclus: {initial},
    );
    var derniereErreur = premierEchec.erreurDirecte;
    for (final candidat in candidats.take(6)) {
      try {
        final reponse = await _appelerGemini(
          client: client,
          modele: candidat,
          apiKey: apiKey,
          contents: contents,
          timeout: timeoutParEssai,
          autoriserRepli: true,
          surUtilisation: surUtilisation,
        );
        _modeleGeminiActif = candidat;
        return reponse;
      } on _ModeleGeminiIndisponibleException catch (e) {
        derniereErreur = e.erreurDirecte;
        continue;
      }
    }
    throw derniereErreur;
  }
}

Future<String> _appelerGemini({
  required http.Client client,
  required String modele,
  required String apiKey,
  required List<Map<String, dynamic>> contents,
  required Duration timeout,
  bool autoriserRepli = false,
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
    const err = ErreurGeminiLecon(
      'Gemini a mis trop de temps à répondre. Réessaie dans un instant.',
    );
    if (autoriserRepli) throw const _ModeleGeminiIndisponibleException(err);
    throw err;
  } catch (_) {
    throw const ErreurGeminiLecon(
      'Impossible de joindre Gemini. Vérifie la connexion internet.',
    );
  }

  _verifierStatutHttpGemini(
    res.statusCode,
    autoriserRepli: autoriserRepli,
    body: res.body,
  );

  try {
    final json = jsonDecode(res.body) as Map<String, dynamic>;
    final usage = json['usageMetadata'];
    final jetons = usage is Map ? (usage['totalTokenCount'] as int?) ?? 0 : 0;
    surUtilisation?.call(jetons);
    final candidates = json['candidates'] as List?;
    if (candidates == null || candidates.isEmpty) {
      throw const ErreurGeminiLecon(
        'Gemini n’a retourné aucune leçon. Essaie avec une photo plus nette.',
      );
    }
    final first = candidates.first as Map<String, dynamic>;
    final content = first['content'] as Map<String, dynamic>?;
    final parts = content?['parts'] as List?;
    if (parts == null || parts.isEmpty) {
      throw const ErreurGeminiLecon(
        'Réponse Gemini vide. Essaie avec une photo plus nette.',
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
      throw const ErreurGeminiLecon(
        'Réponse Gemini vide. Essaie avec une photo plus nette.',
      );
    }
    return texte;
  } on ErreurGeminiLecon {
    rethrow;
  } catch (_) {
    throw const ErreurGeminiLecon(
      'Réponse de Gemini illisible. Réessaie.',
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
