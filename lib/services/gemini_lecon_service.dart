import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../logic/dictee_bilan.dart';
import '../logic/dictee_logic.dart';
import '../logic/texte_maths.dart';
import '../logic/lecon_json_logic.dart';
import '../models/lesson_model.dart';

/// Modèle général recommandé par Google (photos et documents), essayé d'abord.
const String kModeleGeminiPrincipal = 'gemini-4-hydrogen';

/// Alias officiel toujours pointé vers le dernier modèle Gemini Flash stable
/// (meilleur en rédaction française que Flash-Lite).
const String kModeleGeminiLecon = 'gemini-flash-latest';

/// Alias stable Flash-Lite : plus rapide mais moins bien rédigé, en secours.
const String kModeleGeminiRapide = 'gemini-flash-lite-latest';

/// Autre Flash-Lite, si l'alias est à court de quota.
const String _modeleGeminiRapideBis = 'gemini-3.5-flash-lite';

/// Délai maximal d'un essai (un modèle qui réfléchit est lent).
const Duration kDelaiEssaiGemini = Duration(minutes: 5);

/// Attente totale maximale, tous essais compris.
const Duration kDelaiTotalGemini = Duration(minutes: 8);

/// Un modèle qui n'a pas envoyé un seul octet après ce temps est abandonné
/// s'il reste un autre modèle à essayer.
const Duration kSilenceMaxGemini = Duration(minutes: 2);

/// Attente maximale du bouton « Tester ».
const Duration kDelaiTestGemini = Duration(minutes: 2);

/// Nombre maximal d'essais par demande, pour ménager le quota gratuit.
const int kMaxEssaisGemini = 4;

/// Demandes de phrases en plus, au maximum, pour les mots absents d'une dictée.
const int kMaxRelancesCouverture = 2;

/// Attente totale maximale du bouton « Compléter les phrases ».
const Duration kDelaiCompletionGemini = Duration(minutes: 3);

/// Nom de modèle Flash stable (ni préversion, ni expérience, ni nom de code) :
/// avec [kModeleGeminiPrincipal], les seuls essayés d'office en « Automatique ».
final RegExp _regModeleStable = RegExp(
  r'^gemini-(?:(\d+(?:\.\d+)?)-)?flash(-lite)?(-latest|-\d{3})?$',
);

/// Modèles qui réfléchissent beaucoup par défaut et acceptent le niveau
/// « low » : Hydrogen et les Flash 3.x (alias compris), jamais Flash-Lite.
final RegExp _regReflexionReglable = RegExp(
  r'^gemini-(?:4-hydrogen|flash-latest|3(?:\.\d+)?-flash(?!-lite)(?:-.+)?)$',
);

/// Réglage de réflexion à envoyer à [modele], ou `null` s'il n'en faut pas.
/// Les résumés de réflexion montrent que le modèle travaille (ils sont écartés
/// de la réponse).
Map<String, dynamic>? reflexionGemini(String modele) =>
    _regReflexionReglable.hasMatch(modele)
    ? const {'thinkingLevel': 'low', 'includeThoughts': true}
    : null;

bool _estLite(String modele) => modele.contains('-lite');

/// « 12 s » ou « 2 min 05 s ».
String dureeLisible(Duration d) {
  final s = d.inSeconds;
  if (s < 60) return '$s s';
  return '${s ~/ 60} min ${(s % 60).toString().padLeft(2, '0')} s';
}

/// Suivi et commandes d'une demande en cours : le parent peut l'annuler ou
/// passer au modèle suivant. Un objet par demande.
class ControleGemini {
  /// Appelé quand [modele], [recoit] ou [peutPasser] change.
  void Function()? surChangement;

  /// Modèle en cours d'essai.
  String? modele;

  /// Le modèle en cours a commencé à répondre.
  bool recoit = false;

  /// Un autre modèle est prêt à prendre la suite.
  bool peutPasser = false;

  /// Mots à placer pendant le complément des phrases d'une dictée (0 avant).
  int motsAPlacer = 0;

  final Completer<void> _annulation = Completer<void>();
  void Function()? _passer;

  bool get annule => _annulation.isCompleted;

  void annuler() {
    if (!annule) _annulation.complete();
  }

  void passerAuSuivant() {
    if (!peutPasser) return;
    peutPasser = false;
    _passer?.call();
    surChangement?.call();
  }

  void _verifier() {
    if (annule) throw const GenerationAnnulee();
  }

  void _essai(String nom, bool suite) {
    modele = nom;
    recoit = false;
    peutPasser = suite;
    surChangement?.call();
  }

  void _donnees() {
    if (recoit) return;
    recoit = true;
    surChangement?.call();
  }
}

/// Échec d'un essai avec un modèle. La [priorite] la plus haute désigne la
/// cause la plus utile à montrer ; [arret] interdit d'essayer un autre modèle.
class _EchecEssai implements Exception {
  final String code;
  final String message;
  final int priorite;
  final bool arret;

  /// Ligne technique courte (type d'exception + début du message), sans clé.
  final String? technique;
  const _EchecEssai(
    this.code,
    this.message,
    this.priorite, {
    this.arret = false,
    this.technique,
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

/// Ordre du mode « Automatique » : la qualité d'abord ([kModeleGeminiPrincipal],
/// puis les Flash stables, alias en tête, du plus récent au plus ancien),
/// Flash-Lite seulement en secours. Un modèle testé « quota ou payant » passe
/// après tous les autres. Préversions, autres noms de code et modèles Pro ne
/// sont pas pris d'office (gratuité et tenue inconnues) : le parent les choisit
/// après les avoir comparés. [disponibles] vide : liste inconnue, les trois
/// noms sûrs.
List<String> ordreAutomatiqueGemini(
  Iterable<String> disponibles, {
  Set<String> enQuota = const {},
}) {
  final retenus = disponibles.isEmpty
      ? {kModeleGeminiPrincipal, kModeleGeminiLecon, kModeleGeminiRapide}
      : disponibles
            .where(
              (m) =>
                  m == kModeleGeminiPrincipal || _regModeleStable.hasMatch(m),
            )
            .toSet();
  double rang(String id) => id.endsWith('-latest')
      ? double.infinity
      : double.tryParse(_regModeleStable.firstMatch(id)?.group(1) ?? '') ?? 0;
  int groupe(String id) =>
      id == kModeleGeminiPrincipal ? 0 : (_estLite(id) ? 2 : 1);
  final tries = retenus.toList()
    ..sort((a, b) {
      if (groupe(a) != groupe(b)) return groupe(a) - groupe(b);
      final version = rang(b).compareTo(rang(a));
      return version != 0 ? version : a.compareTo(b);
    });
  // « -001 » double le nom court quand celui-ci est proposé.
  tries.removeWhere((m) {
    final court = m.replaceFirst(RegExp(r'-\d{3}$'), '');
    return court != m && retenus.contains(court);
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
    } catch (e) {
      throw erreurInattendueGemini(e, apiKey: apiKey);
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

  /// Temps de réponse (`null` pour les anciens résultats).
  final Duration? duree;

  /// Ligne technique courte à recopier (`null` pour les anciens résultats).
  final String? technique;

  const TestModeleGemini(
    this.etat,
    this.code,
    this.date, [
    this.duree,
    this.technique,
  ]);

  Map<String, dynamic> toJson() => {
    'etat': etat.name,
    'code': code,
    'date': date.toIso8601String(),
    if (duree != null) 'dureeMs': duree!.inMilliseconds,
    if (technique != null) 'technique': technique,
  };

  static TestModeleGemini? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final etat = EtatModeleGemini.values.asNameMap()[json['etat']];
    final date = DateTime.tryParse('${json['date']}');
    if (etat == null || date == null) return null;
    final ms = json['dureeMs'];
    return TestModeleGemini(
      etat,
      '${json['code'] ?? ''}',
      date,
      ms is int ? Duration(milliseconds: ms) : null,
      json['technique'] is String ? json['technique'] as String : null,
    );
  }
}

enum _Interruption { delai, silence, passage }

class _Interrompu implements Exception {
  final _Interruption cause;
  const _Interrompu(this.cause);
}

/// La connexion a lâché après le début de la réponse.
class _ReponseCoupee implements Exception {
  const _ReponseCoupee();
}

/// Longueur maximale de la ligne technique.
const int kLongueurTechniqueGemini = 100;

/// Ligne technique lisible : type de l'exception et début du message, sans clé
/// API, sans adresse complète (seulement le site), sur 100 caractères au plus.
String ligneTechniqueGemini(Object erreur, {String apiKey = ''}) {
  if (erreur is _ReponseCoupee) return 'ReponseCoupee';
  var texte = '${erreur.runtimeType}: $erreur';
  final cle = apiKey.trim();
  if (cle.length >= 4) texte = texte.replaceAll(cle, '…');
  texte = texte
      .replaceAllMapped(
        RegExp(r'https?://([^/\s?,;)]+)[^\s,;)]*'),
        (m) => m[1]!,
      )
      .replaceAll(RegExp(r'AIza[\w-]{8,}'), '…')
      .replaceAll(RegExp(r'key=[^&\s]+', caseSensitive: false), 'key=…')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (texte.length > kLongueurTechniqueGemini) {
    texte = '${texte.substring(0, kLongueurTechniqueGemini - 1)}…';
  }
  return texte;
}

/// Range un échec qui n'est pas un code HTTP : réseau, réponse coupée, délai,
/// certificat ou erreur inattendue de l'appli.
_EchecEssai _echecInattendu(
  Object erreur, {
  String apiKey = '',
  bool arret = true,
}) {
  final brut = '${erreur.runtimeType} $erreur'.toLowerCase();
  bool a(List<String> mots) => mots.any(brut.contains);
  final technique = ligneTechniqueGemini(erreur, apiKey: apiKey);
  _EchecEssai fait(String code, String message) =>
      _EchecEssai(code, message, 90, arret: arret, technique: technique);
  if (erreur is _ReponseCoupee) {
    return _EchecEssai(
      _echecCoupure.code,
      _echecCoupure.message,
      _echecCoupure.priorite,
      technique: technique,
    );
  }
  if (a(['handshake', 'certificate', 'tlsexception', 'sslexception'])) {
    return fait(
      'certificat',
      'La connexion sécurisée avec Google a échoué (certificat ou sécurité). '
          'Vérifie la date et l’heure de l’appareil, le Wi-Fi public, le VPN ou '
          'l’antivirus.',
    );
  }
  if (erreur is TimeoutException || a(['timeout', 'timed out'])) {
    return fait('délai dépassé', _messageDelaiGemini);
  }
  if (a([
    'connection closed',
    'connection reset',
    'connection terminated',
    'broken pipe',
  ])) {
    return fait(
      'réponse coupée',
      'La connexion s’est coupée pendant la réponse de Gemini. Réessaie.',
    );
  }
  if (a(['failed to fetch', 'xmlhttprequest', 'networkerror'])) {
    return fait(
      'navigateur : failed to fetch',
      'Le navigateur n’a pas pu joindre Google (« Failed to fetch »). Soit le '
          'réseau est coupé, soit le navigateur bloque la demande (VPN, '
          'bloqueur de pub, pare-feu). Vérifie la connexion, puis réessaie.',
    );
  }
  if (erreur is http.ClientException ||
      a([
        'socketexception',
        'failed host lookup',
        'network is unreachable',
        'connection refused',
        'no address associated',
      ])) {
    return fait(
      'réseau injoignable',
      'Impossible de joindre Google (pas d’Internet, DNS ou réseau bloqué). '
          'Vérifie la connexion internet, puis réessaie.',
    );
  }
  return fait(
    'erreur appli',
    'Erreur inattendue dans l’appli (pas liée à ta connexion). Recopie la '
        'ligne technique pour la signaler.',
  );
}

/// Erreur lisible pour un échec imprévu hors des essais par modèle.
ErreurGeminiLecon erreurInattendueGemini(Object erreur, {String apiKey = ''}) {
  final echec = _echecInattendu(erreur, apiKey: apiKey);
  return ErreurGeminiLecon(echec.message, details: echec.technique);
}

/// Envoie une demande et lit la réponse au fil de l'eau. La requête est
/// réellement interrompue à l'annulation, au passage au modèle suivant, après
/// [timeout], ou après [silenceMax] sans un seul octet reçu.
Future<({int statut, String corps})> _demander({
  required http.Client client,
  required Uri uri,
  required String apiKey,
  required String corps,
  required Duration timeout,
  Duration? silenceMax,
  ControleGemini? controle,
}) async {
  controle?._verifier();
  final abandon = Completer<void>();
  final fin = Completer<({int statut, String corps})>();
  void echouer(Object erreur) {
    if (!fin.isCompleted) fin.completeError(erreur);
  }

  final total = Timer(
    timeout,
    () => echouer(const _Interrompu(_Interruption.delai)),
  );
  final silence = silenceMax == null || silenceMax >= timeout
      ? null
      : Timer(
          silenceMax,
          () => echouer(const _Interrompu(_Interruption.silence)),
        );
  controle?._passer = () => echouer(const _Interrompu(_Interruption.passage));
  controle?._annulation.future.then((_) => echouer(const GenerationAnnulee()));

  StreamSubscription<List<int>>? lecture;
  Future<void> envoyer() async {
    final demande =
        http.AbortableRequest('POST', uri, abortTrigger: abandon.future)
          ..headers['Content-Type'] = 'application/json'
          ..headers['x-goog-api-key'] = apiKey
          ..bodyBytes = utf8.encode(corps);
    final reponse = await client.send(demande);
    if (fin.isCompleted) {
      // Arrivée trop tard : on la referme aussitôt.
      reponse.stream.listen(null, onError: (_) {}).cancel().ignore();
      return;
    }
    final octets = <int>[];
    lecture = reponse.stream.listen(
      (morceau) {
        if (morceau.isEmpty) return;
        silence?.cancel();
        controle?._donnees();
        octets.addAll(morceau);
      },
      onError: (Object _) => echouer(const _ReponseCoupee()),
      onDone: () {
        if (fin.isCompleted) return;
        fin.complete((
          statut: reponse.statusCode,
          corps: utf8.decode(octets, allowMalformed: true),
        ));
      },
      cancelOnError: true,
    );
  }

  envoyer().catchError((Object e) => echouer(e));
  try {
    return await fin.future;
  } finally {
    total.cancel();
    silence?.cancel();
    controle?._passer = null;
    // Sans effet si la réponse est complète, coupe la connexion sinon.
    abandon.complete();
    lecture?.cancel().ignore();
  }
}

/// Le refus 400 vient peut-être du réglage de réflexion (pas de la clé).
bool _refusPossibleReflexion(int statut, String corps) =>
    statut == 400 && _echecHttp(statut, corps)?.arret == false;

/// Une seule toute petite demande texte pour savoir si [modele] répond (une
/// seconde sans réglage de réflexion s'il le refuse).
Future<TestModeleGemini> testerModeleGemini({
  required http.Client client,
  required String apiKey,
  required String modele,
  Duration timeout = kDelaiTestGemini,
  ControleGemini? controle,
}) async {
  final chrono = Stopwatch()..start();
  TestModeleGemini resultat(
    EtatModeleGemini etat,
    String code, [
    String? technique,
  ]) => TestModeleGemini(etat, code, DateTime.now(), chrono.elapsed, technique);
  Future<({int statut, String corps})> envoyer(
    Map<String, dynamic>? reflexion,
  ) => _demander(
    client: client,
    uri: Uri.https(
      'generativelanguage.googleapis.com',
      '/v1beta/models/$modele:generateContent',
    ),
    apiKey: apiKey.trim(),
    corps: jsonEncode({
      'contents': [
        {
          'role': 'user',
          'parts': [
            {'text': 'Réponds : ok'},
          ],
        },
      ],
      if (reflexion != null) 'generationConfig': {'thinkingConfig': reflexion},
    }),
    timeout: timeout - chrono.elapsed,
    controle: controle,
  );
  try {
    final reflexion = reflexionGemini(modele);
    var res = await envoyer(reflexion);
    if (reflexion != null && _refusPossibleReflexion(res.statut, res.corps)) {
      res = await envoyer(null);
    }
    final statut = res.statut;
    if (statut >= 200 && statut < 300) {
      return resultat(EtatModeleGemini.disponible, '$statut');
    }
    final payant =
        statut == 402 ||
        statut == 429 ||
        ((statut == 400 || statut == 403) &&
            res.corps.toLowerCase().contains('billing'));
    return resultat(
      payant ? EtatModeleGemini.quota : EtatModeleGemini.erreur,
      '$statut',
    );
  } on GenerationAnnulee {
    rethrow;
  } on _Interrompu {
    return resultat(EtatModeleGemini.erreur, 'délai dépassé');
  } catch (e) {
    final echec = _echecInattendu(e, apiKey: apiKey);
    return resultat(EtatModeleGemini.erreur, echec.code, echec.technique);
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

/// La demande a été arrêtée par le parent.
class GenerationAnnulee extends ErreurGeminiLecon {
  const GenerationAnnulee()
    : super('Création annulée. Rien n’a été enregistré.');
}

/// Consigne pédagogique complète donnée à Gemini pour fabriquer la leçon.
const String kPromptSystemeGeminiLecon = '''
Tu es un professeur des écoles bienveillant et rigoureux (cycle 2, niveau CE2, pour Émile, 8 ans).
À partir de la ou des photos d'une leçon de classe, fabrique une leçon complète pour l'application « Le Labo d'Émile ».

Règles strictes :
1. Réponds UNIQUEMENT avec un objet JSON valide, sans texte ni commentaire autour.
   Rédige toutes les questions, consignes et réponses dans un français naturel, fluide et simple d'enseignant de CE2 (pas de tournures lourdes ni de traduction littérale).
   FORMULES DE MATHS : écris-les en LaTeX entre deux "\$", simples et de niveau CE2 (fraction "\$\\\\frac{4}{7}\$", "\$3 \\\\times 4\$", "\$12 \\\\div 3\$"). Dans le JSON, la barre oblique inverse est TOUJOURS doublée. Le reste est en texte normal, sans aucune commande LaTeX hors des "\$".
   Les réponses que l'enfant TAPE ("reponseAttendue" et "reponsesMultiples" des exercices à écrire, "reponsesAcceptees") restent en texte normal, sans "\$" : "4/7", "12".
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
4. FEUILLE DE DICTÉE (liste de mots à apprendre) : NE FABRIQUE NI astuces ni quiz, et au plus l'exercice à classer décrit plus bas.
   Les photos peuvent montrer DEUX documents différents, dans n'importe quel ordre. Reconnais chacun :
   * la LISTE de mots à apprendre, souvent en colonnes (noms, adjectifs, verbes, mots outils) ;
   * la FICHE de lecture (facultative) : un texte sur un thème et un encadré « À retenir » avec la règle d'orthographe de la classe.
   Les mots à apprendre viennent UNIQUEMENT de la liste : n'ajoute AUCUN mot pris dans le texte ou dans l'encadré de la fiche.
   Utilise UNIQUEMENT ce format :
   {"matiere": "Français", "titre": "...", "code": "...", "astuces": [], "exercices": [], "quiz": [],
    "dictee": {"langue": "fr", "regle": "...", "phrases": ["...", "..."],
      "mots": [
        {"mot": "des contes", "categorie": "nom", "contexte": "Les contes de fées sont jolis."},
        {"mot": "admirer", "categorie": "verbe", "contexte": "Il faut admirer le château.",
         "formes": ["j'admire", "tu admires", "il admire", "nous admirons", "vous admirez", "ils admirent"],
         "phrasesFormes": ["J'admire la mer.", "Tu admires la mer.", "Il admire la mer.", "Nous admirons la mer.", "Vous admirez la mer.", "Ils admirent la mer."],
         "phrasesNoms": [{"phrase": "La fée admire le château.", "pronom": "elle"}, {"phrase": "Les gens admirent les palais.", "pronom": "ils"}]}
      ]}}
   - "matiere" : "Français", ou "Anglais" avec "langue": "en" pour une liste de mots anglais (dans ce cas : "regle" = thème court comme "Les transports", chaque mot a aussi "traduction" en français comme "le bus" et "emoji" comme "🚌", et "phrases": [] sauf s'il y a de vraies phrases anglaises sur la feuille).
   - "titre" : le titre de la feuille (avec le code au début s'il y en a un).
   - "regle" : s'il y a un encadré « À retenir », recopie TOUT son contenu fidèlement, mot pour mot, avec tous ses exemples, sans résumer ni couper (un retour à la ligne entre deux points ; les sons restent entre crochets, comme [k]). Sans cet encadré : la règle de la semaine, en une ou deux phrases simples (celle de la feuille, sinon celle que le titre annonce).
   - "mots" : TOUS les mots de la liste, dans l'ordre, sans en oublier ni en ajouter. Lis chaque colonne.
     * "mot" : recopié EXACTEMENT comme sur la feuille, AVEC son déterminant (ex : "des gens", "leurs grottes"), accents et apostrophes compris.
     * "categorie" : "nom", "adjectif", "verbe" ou "mot outil", selon la colonne de la feuille.
     * "contexte" : une phrase de moins de 10 mots qui contient le mot et lève toute ambiguïté (homophones comme contes/comptes).
     * Dans la colonne des verbes, une forme déjà conjuguée ou une expression figée (ex : "il était") se recopie telle quelle, "categorie": "verbe", SANS "formes", "phrasesFormes" ni "phrasesNoms" : ne la conjugue pas et ne la remplace pas par son infinitif.
     * verbes seulement : "formes" = présent aux 6 personnes avec le pronom (je, tu, il, nous, vous, ils), et "phrasesFormes" = 6 phrases très courtes, dans le même ordre, chacune contenant exactement la forme (pronom suivi du verbe).
     * verbes seulement, en plus : "phrasesNoms" = 2 phrases très courtes dont le sujet est un NOM (jamais un pronom) : la première au singulier (verbe conjugué comme avec "il"), la seconde au pluriel (verbe conjugué comme avec "ils"). La phrase COMMENCE par le sujet, suivi immédiatement du verbe. Réutilise des noms de la feuille. "pronom" : le pronom qui remplace ce sujet ("il", "elle", "ils" ou "elles").
   - "phrases" : la dictée bilan blanche. Des phrases courtes de CE2 (12 mots au plus), autant que nécessaire (compte environ une phrase pour 3 mots, soit souvent 8 à 12 phrases), qui emploient TOUS les mots de la liste, chacun au moins une fois, sans en oublier un seul (noms et adjectifs peuvent s'accorder ; verbes conjugués au PRÉSENT uniquement, jamais au futur ni au passé ; seule une expression figée de la liste, comme "il était", se recopie telle quelle). Emploie chaque verbe de la liste, et au moins une phrase a un NOM au pluriel pour sujet d'un verbe. Vérifie mot par mot avant de répondre.
   - Avec une fiche de lecture : les "phrases", les "contexte" et les phrases des verbes s'inspirent du sujet de son texte (sans le recopier), mais n'emploient que des mots de la liste et des mots très simples de CE2 (aucun mot difficile pris dans le texte). Les "phrases" couvrent toujours tous les mots de la liste.
   - "exercices" : SEULEMENT si la règle permet de ranger des mots de la liste selon leur écriture ou leur son (ex : "ç fait [s]", "c fait [s]", "qu fait [k]", "c fait [k]"), mets UN exercice : {"type": "classement", "question": "Range les mots selon la règle de la semaine.", "consigne": "Touche un mot, puis sa boîte.", "options": ["une cité", "un maçon"], "reponsesMultiples": ["c fait [s]", "ç fait [s]"], "astuceErreur": "..."}. "options" : uniquement des mots de la liste, recopiés exactement ; "reponsesMultiples" : la boîte de chacun, dans le même ordre (2 à 4 boîtes). Un mot qui irait dans plusieurs boîtes, ou dans aucune clairement, n'est PAS mis. Si la règle ne s'y prête pas : "exercices": [].
   - Orthographe irréprochable : l'enfant apprendra exactement ce que tu écris.
''';

/// Consigne donnée à Gemini pour les seules phrases qui manquent à une dictée.
const String kPromptSystemeGeminiPhrases = '''
Tu es un professeur des écoles (niveau CE2). Tu complètes une dictée : on te donne des mots qui ne sont encore dans aucune phrase.
Règles strictes :
- Réponds UNIQUEMENT avec un objet JSON valide : {"phrases": ["...", "..."]}.
- Écris des phrases courtes et simples de CE2, de 12 mots au plus.
- Emploie TOUS les mots demandés, chacun au moins une fois ; plusieurs mots par phrase si elle reste naturelle.
- Noms et adjectifs peuvent s'accorder. Verbes conjugués au PRÉSENT uniquement (jamais au futur ni au passé). Une expression figée se recopie telle quelle.
- Ne répète aucune phrase déjà écrite. Hors des mots demandés, n'utilise que des mots très simples.
- Orthographe irréprochable : l'enfant apprendra exactement ce que tu écris.
''';

String _demandePhrases(DicteeModel d, List<MotDictee> manquants) => [
  'Les phrases sont en ${d.langue == 'en' ? 'anglais' : 'français'}.',
  'Mots à employer :',
  for (final m in manquants)
    if (m.estVerbe && formeFigee(m.mot, d.langue))
      '- ${m.mot} (expression figée, à recopier telle quelle)'
    else if (m.estVerbe && m.formes.any((f) => f.trim().isNotEmpty))
      '- ${m.mot} (verbe ; au présent : ${m.formes.join(', ')})'
    else
      '- ${m.mot} (${m.categorie})',
  if (phrasesBilan(d).isNotEmpty) ...[
    'Phrases déjà écrites :',
    for (final p in phrasesBilan(d)) '- $p',
  ],
].join('\n');

/// Les phrases d'une réponse de complément, ou `null` si elle est illisible.
List<String>? _lirePhrases(String texte) {
  try {
    final json = jsonDecode(nettoyerJsonLecon(texte));
    final phrases = (json as Map)['phrases'] as List;
    return [
      for (final p in phrases)
        if (p is String) p,
    ];
  } catch (_) {
    return null;
  }
}

/// Résultat d'un complément : les phrases à ajouter (même après un échec en
/// route), l'éventuelle erreur, et si une demande a échoué sans réponse.
typedef CompletionDictee = ({
  List<String> ajoutees,
  ErreurGeminiLecon? erreur,
  bool appelEchoue,
});

/// Demande à Gemini, en texte seul, des phrases pour les mots de [dictee]
/// qu'aucune phrase n'emploie ([kMaxRelancesCouverture] demandes au plus). Ne
/// lève jamais d'exception : la dictée déjà obtenue n'est jamais perdue.
Future<CompletionDictee> completerPhrasesDictee({
  required String apiKey,
  required DicteeModel dictee,
  String? modelePrefere,
  String? premierModele,
  Set<String> modelesEnQuota = const {},
  http.Client? client,
  Stopwatch? chrono,
  Duration timeout = kDelaiCompletionGemini,
  Duration delaiParEssai = kDelaiEssaiGemini,
  Duration delaiSilence = kSilenceMaxGemini,
  ControleGemini? controle,
  void Function(int jetons)? surUtilisation,
}) async {
  final c = client ?? http.Client();
  final temps = chrono ?? (Stopwatch()..start());
  final pref = modelePrefere?.trim() ?? '';
  var premier = premierModele;
  var courante = dictee;
  final ajoutees = <String>[];
  ErreurGeminiLecon? erreur;
  var appelEchoue = false;
  try {
    for (var i = 0; i < kMaxRelancesCouverture; i++) {
      final manquants = motsNonCouverts(courante);
      if (manquants.isEmpty) break;
      controle?.motsAPlacer = manquants.length;
      controle?.surChangement?.call();
      final (texte, modele) = await _appelerAvecRepliModele(
        client: c,
        apiKey: apiKey.trim(),
        systeme: kPromptSystemeGeminiPhrases,
        contents: [
          {
            'role': 'user',
            'parts': [
              {'text': _demandePhrases(courante, manquants)},
            ],
          },
        ],
        modeleChoisi: pref.isEmpty ? null : pref,
        premier: premier,
        modelesEnQuota: modelesEnQuota,
        chrono: temps,
        delaiTotal: timeout,
        delaiParEssai: delaiParEssai,
        delaiSilence: delaiSilence,
        controle: controle,
        surUtilisation: surUtilisation,
      );
      premier = modele;
      final phrases = _lirePhrases(texte);
      if (phrases == null) {
        erreur = const ErreurGeminiLecon('Réponse de Gemini illisible.');
        continue;
      }
      erreur = null;
      ajoutees.addAll(phrasesUtiles(courante, phrases));
      courante = dictee.copyWith(phrases: [...dictee.phrases, ...ajoutees]);
    }
  } on ErreurGeminiLecon catch (e) {
    erreur = e;
    appelEchoue = true;
  } catch (_) {
    erreur = const ErreurGeminiLecon('Impossible de compléter les phrases.');
    appelEchoue = true;
  } finally {
    if (client == null) c.close();
  }
  return (ajoutees: ajoutees, erreur: erreur, appelEchoue: appelEchoue);
}

/// Consigne donnée à Gemini pour le texte de la dictée bilan.
const String kPromptSystemeGeminiBilan = '''
Tu es un professeur des écoles. Tu écris le texte d'une dictée bilan pour un élève de CE2 : un texte INÉDIT, que l'élève n'a jamais vu.
Règles strictes :
- Réponds UNIQUEMENT avec un objet JSON valide : {"texte": "..."}.
- Le texte fait exactement 4 phrases LONGUES (environ 15 mots chacune), soit environ 60 mots en tout.
- Emploie TOUS les mots de la liste donnée, chacun au moins une fois, écrits comme dans la liste (on peut accorder un nom ou un adjectif, ou conjuguer un verbe). Une expression figée se recopie telle quelle.
- Le texte raconte une petite histoire ou décrit un lieu, avec un sens suivi du début à la fin, et ne ressemble à aucune phrase déjà écrite.
- Vocabulaire et grammaire de CE1/CE2 : pas de mot rare ni de tournure compliquée. Hors des mots de la liste, n'emploie que des mots simples.
- Ponctuation soignée : chaque phrase se termine par un point, avec quelques virgules qui aident à la dicter par groupes de sens.
- Orthographe irréprochable : l'enfant apprendra exactement ce que tu écris.
''';

String _demandeBilan(
  DicteeModel d, {
  List<String> aReprendre = const [],
  String? precedent,
}) => [
  'Le texte est en français.',
  if (d.regle.trim().isNotEmpty) 'Règle de la semaine : ${d.regle.trim()}',
  'Mots de la liste à employer :',
  for (final m in d.mots)
    if (m.mot.trim().isNotEmpty) '- ${m.mot.trim()}',
  if (phrasesBilan(d).isNotEmpty) ...[
    'Phrases déjà vues en dictée (n\'en reprends aucune) :',
    for (final p in phrasesBilan(d)) '- $p',
  ],
  if (precedent != null) ...[
    'Ta proposition précédente ne convenait pas :',
    precedent,
    'Recommence avec un autre texte : exactement 4 phrases longues, environ 60 mots'
        '${aReprendre.isEmpty ? '' : ', en employant bien ces mots : ${aReprendre.join(', ')}'}.',
  ],
].join('\n');

/// Résultat de la fabrication du texte bilan : le texte (même imparfait, c'est
/// Papa qui relit) ou l'erreur, jamais une exception.
typedef FabricationBilan = ({String? texte, ErreurGeminiLecon? erreur});

/// Demande à Gemini le texte de la dictée bilan de [dictee] : une demande, puis
/// UNE relance au plus si le contrôle du code (4 phrases, environ 60 mots, mots
/// de la liste présents) trouve un problème. Garde le meilleur des deux essais.
/// Ne lève jamais d'exception : une panne ne bloque ni l'import ni l'appli.
Future<FabricationBilan> fabriquerTexteBilan({
  required String apiKey,
  required DicteeModel dictee,
  String? modelePrefere,
  Set<String> modelesEnQuota = const {},
  http.Client? client,
  Duration timeout = kDelaiCompletionGemini,
  Duration delaiParEssai = kDelaiEssaiGemini,
  Duration delaiSilence = kSilenceMaxGemini,
  ControleGemini? controle,
  void Function(int jetons)? surUtilisation,
}) async {
  final c = client ?? http.Client();
  final temps = Stopwatch()..start();
  final pref = modelePrefere?.trim() ?? '';
  String? meilleur;
  var scoreMeilleur = 1 << 30;
  ErreurGeminiLecon? erreur;
  String? premier;
  try {
    String? precedent;
    var manquants = <String>[];
    for (var i = 0; i < 2; i++) {
      final (texte, modele) = await _appelerAvecRepliModele(
        client: c,
        apiKey: apiKey.trim(),
        systeme: kPromptSystemeGeminiBilan,
        contents: [
          {
            'role': 'user',
            'parts': [
              {
                'text': _demandeBilan(
                  dictee,
                  aReprendre: manquants,
                  precedent: precedent,
                ),
              },
            ],
          },
        ],
        modeleChoisi: pref.isEmpty ? null : pref,
        premier: premier,
        modelesEnQuota: modelesEnQuota,
        chrono: temps,
        delaiTotal: timeout,
        delaiParEssai: delaiParEssai,
        delaiSilence: delaiSilence,
        controle: controle,
        surUtilisation: surUtilisation,
      );
      premier = modele;
      final t = lireTexteBilan(texte);
      if (t == null) {
        erreur = const ErreurGeminiLecon('Réponse de Gemini illisible.');
        continue;
      }
      erreur = null;
      final r = controlerBilan(dictee, t);
      final score =
          (r.phrasesOk ? 0 : 1) + (r.longueurOk ? 0 : 1) + r.manquants.length;
      if (score < scoreMeilleur) {
        meilleur = t;
        scoreMeilleur = score;
      }
      if (r.ok) break;
      precedent = t;
      manquants = r.manquants;
    }
  } on ErreurGeminiLecon catch (e) {
    erreur = e;
  } catch (_) {
    erreur = const ErreurGeminiLecon('Impossible de fabriquer le texte bilan.');
  } finally {
    if (client == null) c.close();
  }
  return (texte: meilleur, erreur: meilleur == null ? erreur : null);
}

/// Envoie les [photos] à Gemini et renvoie la leçon validée prête à importer.
/// Les mots d'une dictée absents des phrases sont redemandés à Gemini
/// ([completerPhrasesDictee] ; [surEchecCompletion] si une demande échoue).
/// Avec [modeleUnique] (comparaison) : ce modèle seul, une seule demande, sans
/// repli, correction ni complément.
Future<LeconImportee> genererLeconDepuisPhotos({
  required String apiKey,
  required List<PhotoLecon> photos,
  String commentaireParent = '',
  bool feuilleDictee = false,
  bool listeAnglais = false,
  String? modelePrefere,
  String? modeleUnique,
  Set<String> modelesEnQuota = const {},
  http.Client? client,
  Duration timeout = kDelaiTotalGemini,
  Duration delaiParEssai = kDelaiEssaiGemini,
  Duration delaiSilence = kSilenceMaxGemini,
  ControleGemini? controle,
  void Function(int jetons)? surUtilisation,
  void Function(ErreurGeminiLecon erreur)? surEchecCompletion,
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
    final demande = listeAnglais
        ? 'Ces photos sont une liste de mots d\'ANGLAIS à apprendre (English '
              'test du vendredi) : renvoie le JSON au format dictée (champ '
              '"dictee") avec "matiere": "Anglais", "langue": "en", "regle" '
              'égal au thème court, pour chaque mot sa "traduction" en '
              'français et un "emoji" clair, et "phrases": [] (sauf s\'il y '
              'a de vraies phrases anglaises sur la feuille).'
        : feuilleDictee
        ? 'Ces photos sont la feuille de DICTÉE de la semaine (la liste de '
              'mots à apprendre et, parfois, la fiche de lecture avec son '
              'encadré « À retenir ») : renvoie le JSON au format dictée '
              '(champ "dictee").'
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
      delaiSilence: delaiSilence,
      controle: controle,
      surUtilisation: surUtilisation,
    );

    controle?._verifier();
    Future<LeconImportee> completer(LeconImportee res, String repondu) async {
      final d = res.lecon.dictee;
      if (d == null ||
          modeleUnique != null ||
          (d.langue == 'en' && d.phrases.isEmpty)) {
        return res;
      }
      final suite = await completerPhrasesDictee(
        apiKey: cle,
        dictee: d,
        modelePrefere: choisi,
        premierModele: repondu,
        modelesEnQuota: modelesEnQuota,
        client: c,
        chrono: chrono,
        timeout: timeout,
        delaiParEssai: delaiParEssai,
        delaiSilence: delaiSilence,
        controle: controle,
        surUtilisation: surUtilisation,
      );
      if (suite.appelEchoue) surEchecCompletion?.call(suite.erreur!);
      if (suite.ajoutees.isEmpty) return res;
      return LeconImportee(
        res.matiere,
        res.lecon.copyWith(
          dictee: d.copyWith(phrases: [...d.phrases, ...suite.ajoutees]),
        ),
      );
    }

    final LeconImportee lue;
    try {
      lue = analyserJsonLecon(reparerEchappementsLatex(texte));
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
        delaiSilence: delaiSilence,
        controle: controle,
        surUtilisation: surUtilisation,
      );
      controle?._verifier();
      final LeconImportee corrigee;
      try {
        corrigee = analyserJsonLecon(reparerEchappementsLatex(texteCorrige));
      } on FormatException catch (e2) {
        throw ErreurGeminiLecon(
          'Gemini a répondu un format invalide : ${e2.message}',
          details: '$modeleCorrige : format invalide',
        );
      }
      return await completer(corrigee, modeleCorrige);
    }
    return await completer(lue, modele);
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
    402 => const _EchecEssai(
      '402',
      'Crédit épuisé sur le compte de facturation lié à cette clé '
          '(erreur 402).',
      85,
      arret: true,
    ),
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
    503 => const _EchecEssai(
      '503',
      'Gemini est surchargé en ce moment (erreur 503). Réessaie dans quelques '
          'minutes.',
      60,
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

/// Essaie les modèles dans l'ordre (réponse à corriger, choix du parent,
/// Hydrogen, Flash, Flash-Lite, puis [ordreAutomatiqueGemini] sur la liste de
/// la clé) et renvoie la réponse et le modèle qui l'a donnée. Un Flash-Lite a
/// toujours son tour : la dernière place et la fin du temps lui sont réservées.
Future<(String, String)> _appelerAvecRepliModele({
  required http.Client client,
  required String apiKey,
  required List<Map<String, dynamic>> contents,
  required String? modeleChoisi,
  String systeme = kPromptSystemeGeminiLecon,
  String? premier,
  String? modeleUnique,
  required Set<String> modelesEnQuota,
  required Stopwatch chrono,
  required Duration delaiTotal,
  required Duration delaiParEssai,
  required Duration delaiSilence,
  ControleGemini? controle,
  void Function(int jetons)? surUtilisation,
}) async {
  final file = modeleUnique != null
      ? [modeleUnique]
      : <String>{
          ?premier,
          ?modeleChoisi,
          for (final m in [kModeleGeminiPrincipal, kModeleGeminiLecon])
            if (!modelesEnQuota.contains(m)) m,
          [kModeleGeminiRapide, _modeleGeminiRapideBis].firstWhere(
            (m) => !modelesEnQuota.contains(m),
            orElse: () => kModeleGeminiRapide,
          ),
        }.toList();
  final essais = <_Essai>[];
  var listeDemandee = modeleUnique != null;
  var suivant = 0;
  // Temps gardé pour le secours, et minimum utile pour un nouvel essai.
  final reserve = delaiTotal ~/ 5;
  final minimum = delaiTotal ~/ 20;

  while (essais.length < kMaxEssaisGemini) {
    controle?._verifier();
    final reste = delaiTotal - chrono.elapsed;
    // Pas de nouvel essai sans un temps raisonnable : il coûterait du quota.
    if (reste <= Duration.zero || (essais.isNotEmpty && reste < minimum)) {
      break;
    }
    if (suivant >= file.length) {
      if (listeDemandee) break;
      listeDemandee = true;
      var decouverts = const <ModeleGemini>[];
      try {
        final liste = listerModelesGeminiCompatibles(
          client: client,
          apiKey: apiKey,
          timeout: _plusCourt(reste, const Duration(seconds: 15)),
        );
        decouverts = await Future.any([
          liste,
          if (controle != null)
            controle._annulation.future.then(
              (_) => throw const GenerationAnnulee(),
            ),
        ]);
      } on GenerationAnnulee {
        rethrow;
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
    final liteAttendu =
        modeleUnique == null &&
        !essais.any((e) => _estLite(e.modele) && e.echec.code != '404');
    final secours = liteAttendu ? file.indexWhere(_estLite, suivant) : -1;
    if (secours > suivant &&
        (essais.length == kMaxEssaisGemini - 1 ||
            (essais.isNotEmpty && reste <= reserve + minimum))) {
      file.insert(suivant, file.removeAt(secours));
    }
    final modele = file[suivant++];
    var limite = _plusCourt(reste, delaiParEssai);
    if (liteAttendu &&
        !_estLite(modele) &&
        file.indexWhere(_estLite, suivant) >= 0 &&
        reste > reserve) {
      limite = _plusCourt(limite, reste - reserve);
    }
    final suite =
        modeleUnique == null &&
        essais.length + 1 < kMaxEssaisGemini &&
        suivant < file.length;
    controle?._essai(modele, suite);
    // Un 403 ne condamne la clé que sur un alias sûr, tant que rien d'autre
    // n'a été observé : ailleurs, il ne condamne que le modèle.
    final cleSuspecte =
        modeleUnique == null &&
        modele != modeleChoisi &&
        (modele == kModeleGeminiLecon || modele == kModeleGeminiRapide) &&
        essais.every((e) => e.echec.code == '403');
    final debut = chrono.elapsed;
    try {
      final texte = await _appelerGemini(
        client: client,
        modele: modele,
        apiKey: apiKey,
        systeme: systeme,
        contents: contents,
        timeout: limite,
        silenceMax: suite ? delaiSilence : null,
        premier: cleSuspecte,
        controle: controle,
        surUtilisation: surUtilisation,
      );
      return (texte, modele);
    } on _EchecEssai catch (e) {
      essais.add((modele: modele, echec: e, duree: chrono.elapsed - debut));
      if (e.arret) break;
    }
  }
  if (modeleUnique != null && essais.isNotEmpty) {
    final (modele: _, :echec, :duree) = essais.first;
    throw ErreurGeminiLecon(
      echec.code == '404'
          ? 'Ce modèle n’est pas disponible pour cette clé (erreur 404).'
          : echec.message,
      details: _ligneEssai(modeleUnique, echec, duree),
    );
  }
  throw _erreurFinale(essais, modeleChoisi);
}

String _ligneEssai(String modele, _EchecEssai echec, Duration duree) =>
    '$modele : ${echec.code} (${dureeLisible(duree)})'
    '${echec.technique == null ? '' : '\n  ${echec.technique}'}';

typedef _Essai = ({String modele, _EchecEssai echec, Duration duree});

Duration _plusCourt(Duration a, Duration b) => a < b ? a : b;

/// Message final : la cause la plus utile (celle du modèle choisi à la main
/// s'il y en a un), puis la liste des essais.
ErreurGeminiLecon _erreurFinale(List<_Essai> essais, String? modeleChoisi) {
  if (essais.isEmpty) return const ErreurGeminiLecon(_messageDelaiGemini);
  final details = [
    for (final e in essais) _ligneEssai(e.modele, e.echec, e.duree),
  ].join('\n');
  var cause = essais.first.echec;
  for (final e in essais) {
    if (e.echec.priorite > cause.priorite) cause = e.echec;
  }
  var message = cause.message;
  for (final e in essais) {
    if (e.modele != modeleChoisi) continue;
    final raison = e.echec.code == '404'
        ? 'Il n’est plus disponible pour cette clé (erreur 404).'
        : e.echec.message;
    message =
        'Le modèle choisi « ${e.modele} » n’a pas marché. $raison\n'
        'Tu peux repasser sur « Automatique » avec le bouton « Choisir ».';
    break;
  }
  return ErreurGeminiLecon(message, details: details);
}

/// Un essai avec [modele], réponse en flux. Si le modèle refuse le réglage de
/// réflexion (400), une seconde demande part sans lui.
Future<String> _appelerGemini({
  required http.Client client,
  required String modele,
  required String apiKey,
  required String systeme,
  required List<Map<String, dynamic>> contents,
  required Duration timeout,
  required Duration? silenceMax,
  required bool premier,
  ControleGemini? controle,
  void Function(int jetons)? surUtilisation,
}) async {
  final uri = Uri.https(
    'generativelanguage.googleapis.com',
    '/v1beta/models/$modele:streamGenerateContent',
    {'alt': 'sse'},
  );
  final chrono = Stopwatch()..start();
  Future<({int statut, String corps})> envoyer(
    Map<String, dynamic>? reflexion,
  ) => _demander(
    client: client,
    uri: uri,
    apiKey: apiKey,
    corps: jsonEncode({
      'systemInstruction': {
        'parts': [
          {'text': systeme},
        ],
      },
      'contents': contents,
      'generationConfig': {
        'responseMimeType': 'application/json',
        'temperature': 0.3,
        'thinkingConfig': ?reflexion,
      },
    }),
    timeout: timeout - chrono.elapsed,
    silenceMax: silenceMax,
    controle: controle,
  );

  var refus = false;
  // Le premier refus reste visible dans la liste des essais.
  _EchecEssai avecRefus(_EchecEssai e) => refus
      ? _EchecEssai(
          '400 avec réglage de réflexion, puis ${e.code}',
          e.message,
          e.priorite,
          arret: e.arret,
          technique: e.technique,
        )
      : e;

  try {
    final reflexion = reflexionGemini(modele);
    var res = await envoyer(reflexion);
    if (reflexion != null && _refusPossibleReflexion(res.statut, res.corps)) {
      refus = true;
      res = await envoyer(null);
    }
    final echec = _echecHttp(res.statut, res.corps, premier: premier);
    if (echec != null) throw echec;
    return _texteReponse(res.corps, surUtilisation);
  } on GenerationAnnulee {
    rethrow;
  } on _EchecEssai catch (e) {
    throw avecRefus(e);
  } on _Interrompu catch (e) {
    throw avecRefus(switch (e.cause) {
      _Interruption.delai => const _EchecEssai(
        'délai dépassé',
        _messageDelaiGemini,
        70,
      ),
      _Interruption.silence => const _EchecEssai(
        'aucune réponse',
        _messageDelaiGemini,
        70,
      ),
      _Interruption.passage => const _EchecEssai(
        'passé à ta demande',
        'Tu es passé au modèle suivant.',
        5,
      ),
    });
  } on _ReponseCoupee catch (e) {
    throw avecRefus(_echecInattendu(e, apiKey: apiKey));
  } catch (e) {
    throw avecRefus(
      _echecInattendu(
        e,
        apiKey: apiKey,
        // Après une longue attente, le modèle suivant garde sa chance.
        arret: chrono.elapsed < const Duration(seconds: 30),
      ),
    );
  }
}

const _EchecEssai _echecCoupure = _EchecEssai(
  'réponse coupée',
  'La réponse de Gemini a été coupée en route. Réessaie.',
  75,
);

/// Texte d'une réponse : flux « data: … » (alt=sse) ou objet JSON simple.
String _texteReponse(String corps, void Function(int jetons)? surUtilisation) {
  final texte = StringBuffer();
  var jetons = 0;
  var terminee = false;
  var flux = false;
  try {
    final lignes = [
      for (final l in const LineSplitter().convert(corps))
        if (l.startsWith('data:')) l.substring(5),
    ];
    flux = lignes.isNotEmpty;
    for (final brut in flux ? lignes : [corps]) {
      final json = jsonDecode(brut) as Map<String, dynamic>;
      final erreur = json['error'];
      if (erreur is Map) {
        final code = erreur['code'];
        throw _echecHttp(code is int ? code : 500, brut, premier: false) ??
            _echecCoupure;
      }
      final usage = json['usageMetadata'];
      if (usage is Map) {
        jetons = (usage['totalTokenCount'] as int?) ?? jetons;
      }
      final candidates = json['candidates'] as List?;
      if (candidates == null || candidates.isEmpty) continue;
      final first = candidates.first as Map<String, dynamic>;
      if (first['finishReason'] != null) terminee = true;
      final content = first['content'] as Map<String, dynamic>?;
      for (final part in content?['parts'] as List? ?? const []) {
        // La réflexion du modèle ne fait pas partie de la réponse.
        if (part is Map && part['text'] is String && part['thought'] != true) {
          texte.write(part['text'] as String);
        }
      }
    }
  } on _EchecEssai {
    rethrow;
  } catch (_) {
    throw const _EchecEssai(
      'réponse illisible',
      'Réponse de Gemini illisible. Réessaie.',
      65,
    );
  }
  surUtilisation?.call(jetons);
  // Un flux sans raison de fin s'est arrêté en cours de route.
  if (flux && !terminee) throw _echecCoupure;
  final propre = texte.toString().trim();
  if (propre.isEmpty) {
    throw const _EchecEssai(
      'réponse vide',
      'Gemini n’a retourné aucune leçon. Essaie avec une photo plus nette.',
      65,
    );
  }
  return propre;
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
