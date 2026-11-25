// La feuille réelle « La ville de Sintra », telle que Gemini doit la rendre.
import 'dart:typed_data';

import 'package:myapp/models/lesson_model.dart';

class Uint8ListVide {
  static final Uint8List valeur = Uint8List.fromList(const [0xFF, 0xD8, 0xFF]);
}

const String kTitreSintra = 'La ville de Sintra : le pluriel des noms';

const List<String> _noms = [
  'des gens',
  'les pays',
  'les monuments',
  'les formes',
  'les couleurs',
  'les palais',
  'les contes',
  'les fées',
  'les ruines',
  'le château',
  'la région',
  'les jardins',
  'les curieux',
  'leurs grottes',
  'leurs passages',
];

Map<String, dynamic> _verbe(String infinitif, List<String> formes) => {
  'mot': infinitif,
  'categorie': 'verbe',
  'formes': formes,
  'phrasesFormes': [
    for (final f in formes)
      '${f[0].toUpperCase()}${f.substring(1)} ce château.',
  ],
};

Map<String, dynamic> jsonSintra({
  String titre = kTitreSintra,
  String ajoutee = '',
}) => {
  'matiere': 'Français',
  'titre': titre,
  'code': 'G5',
  'astuces': <Object>[],
  'exercices': <Object>[],
  'quiz': <Object>[],
  'dictee': {
    'regle': 'Au pluriel, les noms prennent souvent un s.',
    'langue': 'fr',
    'mots': [
      for (final n in _noms) {'mot': n, 'categorie': 'nom'},
      for (final a in ['rondes', 'éclatantes', 'secrets'])
        {'mot': a, 'categorie': 'adjectif'},
      _verbe('admirer', [
        "j'admire",
        'tu admires',
        'il admire',
        'nous admirons',
        'vous admirez',
        'ils admirent',
      ]),
      _verbe('pouvoir', [
        'je peux',
        'tu peux',
        'il peut',
        'nous pouvons',
        'vous pouvez',
        'ils peuvent',
      ]),
      _verbe('étonner', [
        "j'étonne",
        'tu étonnes',
        'il étonne',
        'nous étonnons',
        'vous étonnez',
        'ils étonnent',
      ]),
      for (final o in ['tous', 'depuis', 'avec'])
        {'mot': o, 'categorie': 'mot outil'},
    ],
    'phrases': [
      'Les gens admirent les ruines.',
      'Tous les jardins ont des couleurs éclatantes.',
      'Les fées visitent leurs grottes depuis le château.',
    ],
    if (ajoutee.isNotEmpty) 'ajoutee': ajoutee,
  },
};

LessonModel leconSintra({String titre = kTitreSintra, String ajoutee = ''}) =>
    LessonModel.fromJson(jsonSintra(titre: titre, ajoutee: ajoutee));

DicteeModel dicteeSintra() => leconSintra().dictee!;
