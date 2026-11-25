import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../logic/lecon_json_logic.dart';

/// Alias officiel toujours pointé vers le dernier modèle Gemini Flash stable
/// (meilleur en rédaction française que Flash-Lite).
const String kModeleGeminiLecon = 'gemini-flash-latest';

/// Alias stable Flash-Lite : plus rapide mais moins bien rédigé, en secours.
const String kModeleGeminiRapide = 'gemini-flash-lite-latest';

/// Délai maximal d'un essai (une dictée complète est un gros JSON).
const Duration kDelaiEssaiGemini = Duration(seconds: 90);

/// Attente totale maximale, tous essais compris.
const Duration kDelaiTotalGemini = Duration(seconds: 180);

/// Nombre maximal d'essais par demande, pour ménager le quota gratuit.
const int kMaxEssaisGemini = 4;

/// Nom de modèle Flash stable (ni préversion, ni expérience, ni nom de code) :
/// les seuls essayés d'office en mode « Automatique ».
final RegExp _regModeleStable = RegExp(
  r'^gemini-(?:(\d+(?:\.\d+)?)-)?flash(-lite)?(-latest|-\d{3})?$',
);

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

/// Modèle renvoyé par l'API pour la clé (identifiant et nom affiché).
class ModeleGemini {
  final String id;
  final String nom;

  const ModeleGemini(this.id, this.nom);
}

/// Mots d'un identifiant qui désignent un modèle inutile ici (fabrication
/// d'images, de son, de vidéo, de musique, agents spécialisés…).
const Set<String> _motsExclusModeleGemini = {
  'image',
  'imagen',
  'banana',
  'veo',
  'video',
  'omni',
  'lyria',
  'music',
  'tts',
  'audio',
  'live',
  'transcribe',
  'translate',
  'aqa',
  'robotics',
  'antigravity',
  'customtools',
};

/// Fragments exclus, dont les petits modèles qui ne lisent pas les images.
const List<String> _fragmentsExclusModeleGemini = [
  'embedding',
  'deep-research',
  'computer-use',
  'custom-tools',
  'gemma-2',
  'gemma-3-1b',
  'gemma-3n',
  'shieldgemma',
  'codegemma',
  'functiongemma',
];

bool _modeleUtile(String id) {
  final bas = id.toLowerCase();
  if (_fragmentsExclusModeleGemini.any(bas.contains)) return false;
  return !bas.split(RegExp(r'[-_.]')).any(_motsExclusModeleGemini.contains);
}

/// Tous les modèles de `/v1beta/models` utilisables ici : `generateContent`
/// et lecture d'images. Aucun nom n'est deviné ni écarté parce qu'inconnu.
List<ModeleGemini> modelesGeminiDepuisListe(List<dynamic> modelsJson) {
  final trouves = <String, ModeleGemini>{};
  for (final item in modelsJson) {
    if (item is! Map) continue;
    final rawName = item['name'];
    final methods = item['supportedGenerationMethods'];
    if (rawName is! String || methods is! List) continue;
    if (!methods.contains('generateContent')) continue;
    final id = rawName.startsWith('models/')
        ? rawName.substring('models/'.length)
        : rawName;
    if (id.isEmpty || !_modeleUtile(id)) continue;
    final affiche = item['displayName'];
    final nom = affiche is String ? affiche.trim() : '';
    trouves[id] = ModeleGemini(id, nom.isEmpty ? id : nom);
  }
  return trouves.values.toList();
}

/// Ordre du mode « Automatique » : la qualité de rédaction d'abord (alias Flash
/// stable, puis autres Flash stables du plus récent au plus ancien),
/// Flash-Lite seulement en secours. Un modèle testé « quota ou payant » passe
/// après tous les autres. Préversions, noms de code et modèles Pro ne sont pas
/// pris d'office (gratuité et tenue inconnues) : le parent les choisit après
/// les avoir comparés. [disponibles] vide : liste inconnue, les deux alias.
List<String> ordreAutomatiqueGemini(
  Iterable<String> disponibles, {
  Set<String> enQuota = const {},
}) {
  final stables = disponibles.isEmpty
      ? {kModeleGeminiLecon, kModeleGeminiRapide}
      : disponibles.where(_regModeleStable.hasMatch).toSet();
  double rang(String id) => id.endsWith('-latest')
      ? double.infinity
      : double.tryParse(_regModeleStable.firstMatch(id)?.group(1) ?? '') ?? 0;
  int lite(String id) => id.contains('-lite') ? 1 : 0;
  final tries = stables.toList()
    ..sort((a, b) {
      if (lite(a) != lite(b)) return lite(a) - lite(b);
      final version = rang(b).compareTo(rang(a));
      return version != 0 ? version : a.compareTo(b);
    });
  // « -001 » double le nom court quand celui-ci est proposé.
  tries.removeWhere((m) {
    final court = m.replaceFirst(RegExp(r'-\d{3}$'), '');
    return court != m && stables.contains(court);
  });
  return [
    ...tries.where((m) => !enQuota.contains(m)),
    ...tries.where(enQuota.contains),
  ];
}

/// Ordre du menu : les Flash stables en tête, puis tout le reste.
List<ModeleGemini> trierModelesPourMenu(List<ModeleGemini> modeles) {
  final parId = {for (final m in modeles) m.id: m};
  final tete = modeles.isEmpty
      ? const <String>[]
      : ordreAutomatiqueGemini(parId.keys);
  final reste = [
    for (final m in modeles)
      if (!tete.contains(m.id)) m,
  ]..sort((a, b) => b.id.compareTo(a.id));
  return [for (final id in tete) parId[id]!, ...reste];
}

/// Interroge `/v1beta/models` (toutes les pages) pour la clé donnée.
Future<List<ModeleGemini>> listerModelesGeminiCompatibles({
  required http.Client client,
  required String apiKey,
  required Duration timeout,
}) async {
  final chrono = Stopwatch()..start();
  final bruts = <dynamic>[];
  String? page;
  // Borne de sécurité : jamais de pagination sans fin.
  for (var i = 0; i < 20; i++) {
    final uri = Uri.https(
      'generativelanguage.googleapis.com',
      '/v1beta/models',
      {'pageSize': '1000', 'pageToken': ?page},
    );
    final http.Response res;
    try {
      res = await client
          .get(uri, headers: {'x-goog-api-key': apiKey})
          .timeout(timeout - chrono.elapsed);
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
      final json = jsonDecode(utf8.decode(res.bodyBytes));
      if (json is! Map<String, dynamic>) break;
      final models = json['models'];
      if (models is List) bruts.addAll(models);
      final suite = json['nextPageToken'];
      if (suite is! String || suite.isEmpty) break;
      page = suite;
    } catch (_) {
      break;
    }
  }
  return modelesGeminiDepuisListe(bruts);
}

/// Résultat du bouton « Tester » d'un modèle.
enum EtatModeleGemini { disponible, quota, erreur }

class TestModeleGemini {
  final EtatModeleGemini etat;

  /// Code technique court (statut HTTP ou raison), jamais la réponse brute.
  final String code;
  final DateTime date;

  const TestModeleGemini(this.etat, this.code, this.date);

  Map<String, dynamic> toJson() => {
    'etat': etat.name,
    'code': code,
    'date': date.toIso8601String(),
  };

  static TestModeleGemini? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final etat = EtatModeleGemini.values.asNameMap()[json['etat']];
    final date = DateTime.tryParse('${json['date']}');
    if (etat == null || date == null) return null;
    return TestModeleGemini(etat, '${json['code'] ?? ''}', date);
  }
}

/// Une seule toute petite demande texte pour savoir si [modele] répond.
Future<TestModeleGemini> testerModeleGemini({
  required http.Client client,
  required String apiKey,
  required String modele,
  Duration timeout = const Duration(seconds: 45),
}) async {
  TestModeleGemini resultat(EtatModeleGemini etat, String code) =>
      TestModeleGemini(etat, code, DateTime.now());
  try {
    final res = await client
        .post(
          Uri.https(
            'generativelanguage.googleapis.com',
            '/v1beta/models/$modele:generateContent',
          ),
          headers: {
            'Content-Type': 'application/json',
            'x-goog-api-key': apiKey.trim(),
          },
          body: jsonEncode({
            'contents': [
              {
                'role': 'user',
                'parts': [
                  {'text': 'Réponds : ok'},
                ],
              },
            ],
          }),
        )
        .timeout(timeout);
    final statut = res.statusCode;
    if (statut >= 200 && statut < 300) {
      return resultat(EtatModeleGemini.disponible, '$statut');
    }
    final payant =
        statut == 402 ||
        statut == 429 ||
        ((statut == 400 || statut == 403) &&
            res.body.toLowerCase().contains('billing'));
    return resultat(
      payant ? EtatModeleGemini.quota : EtatModeleGemini.erreur,
      '$statut',
    );
  } on TimeoutException {
    return resultat(EtatModeleGemini.erreur, 'délai dépassé');
  } catch (_) {
    return resultat(EtatModeleGemini.erreur, 'pas de connexion');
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
/// Avec [modeleUnique] (comparaison) : ce modèle seul, une seule demande, sans
/// repli ni correction.
Future<LeconImportee> genererLeconDepuisPhotos({
  required String apiKey,
  required List<PhotoLecon> photos,
  String commentaireParent = '',
  bool feuilleDictee = false,
  String? modelePrefere,
  String? modeleUnique,
  Set<String> modelesEnQuota = const {},
  http.Client? client,
  Duration timeout = kDelaiTotalGemini,
  Duration delaiParEssai = kDelaiEssaiGemini,
  void Function(int jetons)? surUtilisation,
}) async {
  final cle = apiKey.trim();
  if (cle.isEmpty) {
    throw const ErreurGeminiLecon("Configure d'abord ta clé Gemini gratuite.");
  }
  if (photos.isEmpty) {
    throw const ErreurGeminiLecon('Ajoute au moins une photo de la leçon.');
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
      modeleUnique: modeleUnique,
      modelesEnQuota: modelesEnQuota,
      chrono: chrono,
      delaiTotal: timeout,
      delaiParEssai: delaiParEssai,
      surUtilisation: surUtilisation,
    );

    try {
      return analyserJsonLecon(texte);
    } on FormatException catch (e) {
      if (modeleUnique != null) {
        throw ErreurGeminiLecon(
          'Gemini a répondu un format invalide : ${e.message}',
          details: '$modele : format invalide',
        );
      }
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
        modelesEnQuota: modelesEnQuota,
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
  final cleInvalide =
      bas.contains('api_key_invalid') ||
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

/// Essaie les modèles dans l'ordre (réponse à corriger, choix du parent, alias
/// Flash, puis [ordreAutomatiqueGemini] sur la liste de la clé) et renvoie la
/// réponse et le modèle qui l'a donnée.
Future<(String, String)> _appelerAvecRepliModele({
  required http.Client client,
  required String apiKey,
  required List<Map<String, dynamic>> contents,
  required String? modeleChoisi,
  String? premier,
  String? modeleUnique,
  required Set<String> modelesEnQuota,
  required Stopwatch chrono,
  required Duration delaiTotal,
  required Duration delaiParEssai,
  void Function(int jetons)? surUtilisation,
}) async {
  final file = modeleUnique != null
      ? [modeleUnique]
      : <String>{
          ?premier,
          ?modeleChoisi,
          if (!modelesEnQuota.contains(kModeleGeminiLecon)) kModeleGeminiLecon,
        }.toList();
  final essais = <(String, _EchecEssai)>[];
  var listeDemandee = modeleUnique != null;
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
      var decouverts = const <ModeleGemini>[];
      try {
        decouverts = await listerModelesGeminiCompatibles(
          client: client,
          apiKey: apiKey,
          timeout: _plusCourt(reste, const Duration(seconds: 15)),
        );
      } on ErreurGeminiLecon {
        // La liste ne sert qu'au secours : son échec ne masque rien.
      }
      file.addAll(
        ordreAutomatiqueGemini(
          decouverts.map((m) => m.id),
          enQuota: modelesEnQuota,
        ).where((m) => !file.contains(m)).toList(),
      );
      continue;
    }
    // Plus le temps que pour un essai complet : il revient au secours rapide.
    if (essais.isNotEmpty &&
        reste <= delaiParEssai &&
        !modelesEnQuota.contains(kModeleGeminiRapide)) {
      final secours = file.indexOf(kModeleGeminiRapide, suivant);
      if (secours > suivant) {
        file.insert(suivant, file.removeAt(secours));
      }
    }
    final modele = file[suivant++];
    try {
      final texte = await _appelerGemini(
        client: client,
        modele: modele,
        apiKey: apiKey,
        contents: contents,
        timeout: _plusCourt(reste, delaiParEssai),
        // Un 403 sur un modèle choisi ne condamne pas la clé.
        premier:
            essais.isEmpty && modeleUnique == null && modele != modeleChoisi,
        surUtilisation: surUtilisation,
      );
      return (texte, modele);
    } on _EchecEssai catch (e) {
      essais.add((modele, e));
      if (e.arret) break;
    }
  }
  if (modeleUnique != null && essais.isNotEmpty) {
    final echec = essais.first.$2;
    throw ErreurGeminiLecon(
      echec.code == '404'
          ? 'Ce modèle n’est pas disponible pour cette clé (erreur 404).'
          : echec.message,
      details: '$modeleUnique : ${echec.code}',
    );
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
      // La réflexion éventuelle du modèle ne fait pas partie de la réponse.
      if (part is Map && part['text'] is String && part['thought'] != true) {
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
