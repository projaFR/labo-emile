/// La dictée bilan (étape 5 du chemin) : un texte INÉDIT d'environ 60 mots, en
/// 4 longues phrases, qui reprend les mots de la liste. Dart pur.
///
/// OÙ C'EST STOCKÉ : sur l'appareil seulement, dans la clé locale
/// `dictee_bilan_<titre>` (comme la progression du chemin). Rien n'est ajouté
/// aux leçons (`custom_lessons`, `labo_lecons`) ni aux `dictees` synchronisées :
/// le format des leçons ne change pas et une appli 2.0.42 n'en voit rien.
///
/// ÉTATS : « à relire » (fabriqué par Gemini ou écrit, jamais montré à Émile)
/// puis « validé » (par Papa, derrière le code parent). Seul un bilan validé
/// est visible d'Émile.
///
/// CONTRÔLE (fait par le code, jamais par Gemini) :
///  - 4 phrases ;
///  - environ 60 mots (de [kBilanMotsMin] à [kBilanMotsMax]) ;
///  - chaque mot de la liste y figure : comparaison sans tenir compte de la
///    casse, avec les accents ; le déterminant de la feuille est ignoré ; un
///    pluriel simple (s, x, aux/al, eaux/eau) est accepté ; un verbe peut être
///    conjugué (formes de la feuille, sinon même début de mot).
/// Un problème n'interdit pas la validation : Papa doit la CONFIRMER
/// explicitement (une seule règle, simple).
library;

import 'dart:convert';

import '../models/lesson_model.dart';

const int kBilanPhrases = 4;
const int kBilanMotsMin = 50;
const int kBilanMotsMax = 70;

/// Le texte bilan d'une dictée et son état, tels que gardés sur l'appareil.
class BilanDictee {
  final String texte;

  /// Validé par Papa : seul état visible d'Émile.
  final bool valide;

  /// Empreinte de la liste de mots pour laquelle il a été fait : si la feuille
  /// change, l'ancien bilan est ignoré.
  final int empreinte;

  const BilanDictee({
    required this.texte,
    this.valide = false,
    required this.empreinte,
  });

  BilanDictee copieAvec({String? texte, bool? valide}) => BilanDictee(
    texte: texte ?? this.texte,
    valide: valide ?? this.valide,
    empreinte: empreinte,
  );

  String ecrire() =>
      jsonEncode({'texte': texte, 'valide': valide, 'empreinte': empreinte});

  /// Lecture tolérante : null si absent ou illisible (ne lève jamais).
  static BilanDictee? lire(String? json) {
    if (json == null || json.isEmpty) return null;
    try {
      final v = jsonDecode(json);
      if (v is! Map) return null;
      final t = v['texte'];
      final e = v['empreinte'];
      if (t is! String || t.trim().isEmpty || e is! int) return null;
      return BilanDictee(texte: t, valide: v['valide'] == true, empreinte: e);
    } catch (_) {
      return null;
    }
  }
}

/// Clé locale du bilan : ni synchronisée ni dans les leçons.
String cleBilanDictee(String titre) => 'dictee_bilan_$titre';

/// Empreinte de la liste de mots (sans tenir compte de l'ordre).
int empreinteListe(DicteeModel d) {
  final mots = [
    for (final m in d.mots)
      if (m.mot.trim().isNotEmpty) m.mot.trim().toLowerCase(),
  ]..sort();
  var h = 11;
  for (final c in mots.join('|').codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return h;
}

/// Le bilan gardé pour CETTE feuille : null s'il n'y en a pas, s'il est
/// illisible ou si la liste de mots a changé depuis.
BilanDictee? bilanActuel(String? json, DicteeModel d) {
  final b = BilanDictee.lire(json);
  if (b == null || b.empreinte != empreinteListe(d)) return null;
  return b;
}

/// Visible d'Émile ? Seulement validé (et lisible en phrases).
bool bilanVisibleEmile(BilanDictee? b) =>
    b != null && b.valide && phrasesDuBilan(b.texte).isNotEmpty;

// ── Découpage et contrôle ───────────────────────────────────────────────────

/// Les phrases d'un texte (coupées après . ! ? …).
List<String> phrasesDuBilan(String texte) => [
  for (final p
      in texte
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim()
          .split(RegExp(r'(?<=[.!?…])\s+')))
    if (p.trim().isNotEmpty) p.trim(),
];

final RegExp _horsLettres = RegExp(r'[^\p{L}]+', unicode: true);

List<String> _jetons(String texte) => [
  for (final t in texte.toLowerCase().split(_horsLettres))
    if (t.isNotEmpty) t,
];

/// Nombre de mots du texte.
int nombreDeMotsBilan(String texte) =>
    texte.trim().split(RegExp(r'\s+')).where((m) => m.isNotEmpty).length;

const Set<String> _determinants = {
  'un',
  'une',
  'le',
  'la',
  'les',
  'l',
  'des',
  'du',
  'de',
  'd',
  'au',
  'aux',
  'mon',
  'ma',
  'mes',
  'ton',
  'ta',
  'tes',
  'son',
  'sa',
  'ses',
  'notre',
  'nos',
  'votre',
  'vos',
  'leur',
  'leurs',
  'ce',
  'cet',
  'cette',
  'ces',
  'quelques',
};

bool _memeForme(String t, String ref) {
  if (t == ref) return true;
  String sg(String x) {
    if (x.endsWith('eaux')) return x.substring(0, x.length - 1);
    if (x.endsWith('aux')) return '${x.substring(0, x.length - 3)}al';
    if (x.length > 2 && (x.endsWith('s') || x.endsWith('x'))) {
      return x.substring(0, x.length - 1);
    }
    return x;
  }

  return sg(t) == sg(ref);
}

bool _contient(
  List<String> texte,
  List<String> motif,
  bool Function(String, String) egal,
) {
  if (motif.isEmpty) return true;
  for (var i = 0; i + motif.length <= texte.length; i++) {
    var ok = true;
    for (var j = 0; j < motif.length; j++) {
      if (!egal(texte[i + j], motif[j])) {
        ok = false;
        break;
      }
    }
    if (ok) return true;
  }
  return false;
}

/// Le mot de la feuille figure-t-il dans [texte] ?
bool motPresentDansTexte(MotDictee m, String texte) {
  final jetons = _jetons(texte);
  var coeur = _jetons(m.mot);
  if (coeur.isEmpty) return true;
  if (coeur.length > 1 && _determinants.contains(coeur.first)) {
    coeur = coeur.sublist(1);
  }
  if (_contient(jetons, coeur, _memeForme)) return true;
  if (m.estVerbe) {
    // Formes de la feuille (« je chante », « ils chantent ») : le dernier mot.
    for (final f in m.formes) {
      final j = _jetons(f);
      if (j.isNotEmpty && jetons.contains(j.last)) return true;
    }
    // Sans formes : même début que l'infinitif.
    if (coeur.length == 1 && coeur.first.length >= 5) {
      final racine = coeur.first.substring(0, coeur.first.length - 2);
      if (jetons.any((t) => t.startsWith(racine))) return true;
    }
  }
  return false;
}

/// Les mots de la feuille absents de [texte] (sans doublon, dans l'ordre).
List<String> motsAbsentsDuBilan(DicteeModel d, String texte) {
  final vus = <String>{};
  return [
    for (final m in d.mots)
      if (m.mot.trim().isNotEmpty &&
          vus.add(m.mot.trim().toLowerCase()) &&
          !motPresentDansTexte(m, texte))
        m.mot.trim(),
  ];
}

/// Résultat du contrôle d'un texte bilan.
class ControleBilan {
  final int phrases;
  final int mots;
  final List<String> manquants;

  const ControleBilan({
    required this.phrases,
    required this.mots,
    required this.manquants,
  });

  bool get phrasesOk => phrases == kBilanPhrases;
  bool get longueurOk => mots >= kBilanMotsMin && mots <= kBilanMotsMax;
  bool get motsOk => manquants.isEmpty;
  bool get ok => phrasesOk && longueurOk && motsOk;

  /// Les problèmes, dits simplement (vide si tout va bien).
  List<String> get problemes => [
    if (!phrasesOk)
      '$phrases phrase${phrases > 1 ? 's' : ''} au lieu de $kBilanPhrases',
    if (!longueurOk) '$mots mots (environ 60 voulus)',
    if (!motsOk)
      'mot${manquants.length > 1 ? 's' : ''} absent${manquants.length > 1 ? 's' : ''} : ${manquants.join(', ')}',
  ];
}

ControleBilan controlerBilan(DicteeModel d, String texte) => ControleBilan(
  phrases: phrasesDuBilan(texte).length,
  mots: nombreDeMotsBilan(texte),
  manquants: motsAbsentsDuBilan(d, texte),
);

/// Lit la réponse de Gemini : {"texte": "..."} ou, à défaut, le texte brut.
/// Rend null si rien d'utilisable.
String? lireTexteBilan(String reponse) {
  var t = reponse.trim();
  if (t.isEmpty) return null;
  t = t.replaceAll(RegExp(r'^```(?:json)?\s*|\s*```$'), '').trim();
  if (t.startsWith('{')) {
    try {
      final v = jsonDecode(t);
      final x = v is Map ? v['texte'] : null;
      return x is String && x.trim().isNotEmpty
          ? x.replaceAll(RegExp(r'\s+'), ' ').trim()
          : null;
    } catch (_) {
      return null;
    }
  }
  return t.replaceAll(RegExp(r'\s+'), ' ').trim();
}
