// Sans Flutter : dart --enable-asserts --packages=.dart_tool/package_config.json tool/verif_dictee_regle.dart
// La liste de mots et la règle « c, ç ou qu » (sans le texte de la fiche).
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myapp/logic/dictee_logic.dart';
import 'package:myapp/logic/lecon_json_logic.dart';
import 'package:myapp/logic/memoire.dart';
import 'package:myapp/models/lesson_model.dart';
import 'package:myapp/services/gemini_lecon_service.dart';

const _regle =
    'La lettre c fait le son [k] devant les consonnes et les voyelles a, o et '
    'u (ex. Tombouctou).\n'
    'Pour faire le son [s] devant a, o et u, j’écris ç (ex. conçue).\n'
    'Pour faire le son [s] devant e et i, j’écris c (ex. la cité).\n'
    'Pour faire le son [k] devant e et i, j’écris qu (ex. l’Afrique).';

/// Chaque mot de la liste et sa boîte attendue (null : non classé).
const _noms = <String, String?>{
  'une cité': kSonCDoux,
  'la terre': null,
  'une année': null,
  'des équipes': kSonQu,
  'un maçon': kSonCedille,
  'les façades': kSonCedille,
  'des bâtiments': null,
  'le désert': null,
  'un lieu': null,
  'le passage': null,
  'les caravanes': kSonCDur,
  'les commerçants': null, // c [k] et ç : ambigu
  'la culture': kSonCDur,
  'la tolérance': kSonCDoux,
  'les bibliothèques': kSonQu,
  'une mosquée': kSonQu,
  'des manuscrits': kSonCDur,
  'la justice': kSonCDoux,
  'la musique': kSonQu,
  'l’astronomie': null,
  'la médecine': kSonCDoux,
};
const _adjectifs = <String, String?>{
  'incroyable': kSonCDur,
  'célèbre': kSonCDoux,
  'anciens': kSonCDoux,
  'précieux': kSonCDoux,
};
const _verbes = <String, String?>{
  'consolider': kSonCDur,
  'menacer': kSonCDoux,
  'trouver': null,
  'évoquer': kSonQu,
  'il était': null,
};
const _outils = <String, String?>{'chaque': kSonQu};

const _pronoms = ['je', 'tu', 'il', 'nous', 'vous', 'ils'];

Map<String, Object?> _verbe(String infinitif, List<String> formes) => {
  'mot': infinitif,
  'categorie': 'verbe',
  'formes': formes,
  'phrasesFormes': [for (final f in formes) '$f ici.'],
};

Map<String, Object?> _reponse() {
  const conjugues = {
    'consolider': [
      'consolide',
      'consolides',
      'consolide',
      'consolidons',
      'consolidez',
      'consolident',
    ],
    'menacer': [
      'menace',
      'menaces',
      'menace',
      'menaçons',
      'menacez',
      'menacent',
    ],
    'trouver': [
      'trouve',
      'trouves',
      'trouve',
      'trouvons',
      'trouvez',
      'trouvent',
    ],
    'évoquer': [
      'évoque',
      'évoques',
      'évoque',
      'évoquons',
      'évoquez',
      'évoquent',
    ],
    // Réponse imparfaite : la forme figée a été « conjuguée ».
    'il était': ['étais', 'étais', 'était', 'étions', 'étiez', 'étaient'],
  };
  return {
    'matiere': 'Français',
    'titre': 'Tombouctou : c, ç ou qu ?',
    'astuces': [],
    'quiz': [],
    // Réponse imparfaite : boîtes fausses, mot hors liste, exercice bancal.
    'exercices': [
      {
        'type': 'classement',
        'question': 'Range.',
        'consigne': 'Range.',
        'astuceErreur': '',
        'options': ['un marchand', 'les commerçants', 'un maçon'],
        'reponsesMultiples': [kSonCDur, kSonCDur, kSonCDur],
      },
      {
        'type': 'classement',
        'question': 'Bancal.',
        'options': ['une cité'],
        'reponsesMultiples': [],
      },
    ],
    'dictee': {
      'regle': _regle,
      'langue': 'fr',
      'phrases': ['La cité est célèbre.'],
      'mots': [
        for (final m in _noms.keys) {'mot': m, 'categorie': 'nom'},
        for (final m in _adjectifs.keys) {'mot': m, 'categorie': 'adjectif'},
        for (final e in conjugues.entries)
          _verbe(e.key, [
            for (var i = 0; i < 6; i++) '${_pronoms[i]} ${e.value[i]}',
          ]),
        for (final m in _outils.keys) {'mot': m, 'categorie': 'mot outil'},
      ],
    },
  };
}

LessonModel _dicteeAutreRegle(String regle, List<ExerciseModel> exercices) =>
    LessonModel(
      titre: 'Autre',
      astuces: const [],
      quiz: const [],
      exercices: exercices,
      dictee: DicteeModel(
        regle: regle,
        mots: const [
          MotDictee(mot: 'une rose', categorie: 'nom'),
          MotDictee(mot: 'la classe', categorie: 'nom'),
          MotDictee(mot: 'le poisson', categorie: 'nom'),
          MotDictee(mot: 'la maison', categorie: 'nom'),
        ],
      ),
    );

Future<void> main() async {
  var assertsActifs = false;
  assert(assertsActifs = true);
  if (!assertsActifs) {
    stderr.writeln('Lance avec --enable-asserts');
    exit(1);
  }
  final attendu = {..._noms, ..._adjectifs, ..._verbes, ..._outils};

  // 1. Classement de la règle, mot par mot.
  for (final e in attendu.entries) {
    final boite = categorieSelonRegle(_regle, 'fr', e.key);
    assert(boite == e.value, '${e.key} : $boite au lieu de ${e.value}');
  }
  for (final mot in ['un sac', 'blanc', 'des bancs', 'cinq', 'accès']) {
    assert(categorieSelonRegle(_regle, 'fr', mot) == null, mot);
  }
  assert(
    categorieSelonRegle('Le pluriel prend un s.', 'fr', 'une cité') == null,
  );
  assert(sonsDeLaRegle(_regle, 'en') == null);
  assert(!sonsDeLaRegle('J’écris c ou ç.', 'fr')!.contains(kSonQu));

  // 2. Import : forme figée, aucun mot hors liste, boîtes recalculées.
  final importee = preparerDicteeImportee(
    analyserJsonLecon(jsonEncode(_reponse())).lecon,
  );
  final d = importee.dictee!;
  assert(d.regle == _regle);
  assert(d.mots.length == attendu.length);
  final fige = d.mots.singleWhere((m) => m.mot == 'il était');
  assert(fige.formes.isEmpty && fige.phrasesFormes.isEmpty);
  assert(formesDe(d).every((f) => f.verbe.mot != 'il était'));
  assert(
    composerSeance(
          ActiviteDictee.decouvrir,
          d,
          memoire: Memoire(),
        ).where((i) => i.type == TypeItem.tableau).length ==
        4,
  );
  for (final m in ['menacer', 'être', 'faire attention', 's’en aller']) {
    assert(!formeFigee(m, 'fr'), m);
  }
  for (final m in ['il était', 'était', 'il y a', 'c’est']) {
    assert(formeFigee(m, 'fr'), m);
  }
  final classes = <String, String>{};
  for (final e in importee.exercices) {
    assert(e.type == ExerciseType.classement);
    assert(e.options.length == e.reponsesMultiples.length);
    assert(e.options.length >= 2 && e.options.length <= kMaxMotsParSerie);
    assert(e.reponsesMultiples.toSet().length >= 2);
    for (var i = 0; i < e.options.length; i++) {
      assert(!classes.containsKey(e.options[i]));
      classes[e.options[i]] = e.reponsesMultiples[i];
    }
  }
  assert(classes.length == attendu.values.nonNulls.length);
  for (final e in classes.entries) {
    assert(attendu[e.key] == e.value, e.key);
  }
  assert(
    importee.exercices.map((e) => e.question).toSet().length ==
        importee.exercices.length,
  );
  // Le JSON garde le format habituel et se relit.
  final relue = analyserJsonLecon(jsonEncode(importee.toJson())).lecon;
  assert(jsonEncode(relue.toJson()) == jsonEncode(importee.toJson()));
  assert(clesDictee(d).length == clesDeLecon(relue).length);

  // 3. Autre règle : la proposition est filtrée sur la liste.
  final autre = preparerDicteeImportee(
    _dicteeAutreRegle('La lettre s fait [z] entre deux voyelles ; ss : [s].', [
      const ExerciseModel(
        question: 'Range.',
        consigne: 'Mets dans la boîte.',
        astuceErreur: 'Écoute.',
        typeExplicite: 'classement',
        options: [
          'rose',
          'la classe',
          'le poisson',
          'un désert',
          'la maison',
          'la maison',
        ],
        reponsesMultiples: [
          's = [z]',
          'ss = [s]',
          'ss = [s]',
          's = [z]',
          's = [z]',
          'ss = [s]',
        ],
      ),
    ]),
  );
  final serie = autre.exercices.single;
  assert(serie.options.join('|') == 'une rose|la classe|le poisson');
  assert(serie.consigne == 'Mets dans la boîte.');
  assert(
    preparerDicteeImportee(_dicteeAutreRegle('Rien.', [])).exercices.isEmpty,
  );

  // 4. Une vieille dictée est relue à l'identique, sans exercice ajouté.
  final vieille = {
    'titre': 'Vieille',
    'astuces': [],
    'exercices': [],
    'quiz': [],
    'dictee': {
      'regle': 'Les verbes en -er.',
      'langue': 'fr',
      'mots': [
        {'mot': 'des contes', 'categorie': 'nom'},
      ],
    },
  };
  assert(
    jsonEncode(LessonModel.fromJson(vieille).toJson()) == jsonEncode(vieille),
  );

  // 5. Verbes : « nous menaçons » et « nous évoquons » favorisés.
  assert(regleCompte(_regle, 'fr', 'nous menaçons'));
  assert(regleCompte(_regle, 'fr', 'nous évoquons'));
  assert(!regleCompte(_regle, 'fr', 'ils menacent'));
  assert(!regleCompte(_regle, 'fr', 'nous trouvons'));
  assert(regleCompte('g, ge ou gu ?', 'fr', 'nous mangeons'));
  final jour = DateTime(2026, 11, 30);
  for (var graine = 0; graine < 200; graine++) {
    for (final bilan in ['2026-12-04', '2026-12-07']) {
      final dictee = d.copyWith(dateBilan: bilan);
      final memoire = Memoire(horloge: () => jour);
      final r = Random(graine);
      final vus = <String>{};
      for (var soir = 0; soir < 3; soir++) {
        final choix = formesDuSoir(dictee, memoire: memoire, vus: vus, rng: r);
        assert(choix.length == 4 * kFormesParVerbe);
        if (soir == 0) {
          for (final v in ['menacer', 'évoquer']) {
            assert(
              choix.any((f) => f.verbe.mot == v && f.personne == 3),
              '$v graine $graine',
            );
          }
        }
        vus.addAll([for (final f in choix) cleForme('fr', f.forme)]);
      }
      // Trois soirs : les six personnes de chaque verbe ont été posées.
      assert(
        formesDe(dictee).every((f) => vus.contains(cleForme('fr', f.forme))),
      );
    }
    // Un seul soir : les 3e personnes d'abord.
    final seul = formesDuSoir(
      d.copyWith(dateBilan: '2026-12-02'),
      memoire: Memoire(horloge: () => jour),
      rng: Random(graine),
    );
    assert(seul.every((f) => f.personne == 2 || f.personne == 5));
  }

  // 6. La demande envoyée à Gemini (client simulé, aucun appel réel).
  var envoye = '';
  await genererLeconDepuisPhotos(
    apiKey: 'cle-fictive',
    photos: [
      for (final n in ['liste', 'fiche'])
        PhotoLecon(
          octets: Uint8List.fromList([1]),
          mimeType: 'image/jpeg',
          nom: n,
        ),
    ],
    feuilleDictee: true,
    modeleUnique: 'modele-test',
    client: MockClient.streaming((req, corps) async {
      envoye = await corps.bytesToString();
      final texte = jsonEncode({
        'candidates': [
          {
            'content': {
              'parts': [
                {'text': jsonEncode(_reponse())},
              ],
            },
            'finishReason': 'STOP',
          },
        ],
      });
      return http.StreamedResponse(
        Stream.value(utf8.encode('data: $texte\n\n')),
        200,
      );
    }),
  );
  assert(envoye.contains('fiche de lecture'));
  for (final bout in [
    'UNIQUEMENT de la liste',
    'À retenir',
    'il était',
    'classement',
  ]) {
    assert(kPromptSystemeGeminiLecon.contains(bout), bout);
  }

  stdout.writeln('OK : règle, classement, formes figées, verbes, Gemini.');
  for (final e in importee.exercices) {
    stdout.writeln(e.question);
    for (var i = 0; i < e.options.length; i++) {
      stdout.writeln('  ${e.options[i]} -> ${e.reponsesMultiples[i]}');
    }
  }
}
