// Sans Flutter : dart --enable-asserts --packages=.dart_tool/package_config.json tool/verif_dictee_tombouctou.dart
// Cas réel (dictée « Tombouctou ») : groupes dictés, ponctuation, précisions,
// groupes rouges, chasse, anciens mots rouges et synchro.
import 'dart:convert';
import 'dart:io';

import 'package:myapp/logic/chasse_fautes_logic.dart';
import 'package:myapp/logic/chasse_jeu_logic.dart';
import 'package:myapp/logic/dictee_cahier_logic.dart';
import 'package:myapp/logic/sync_logic.dart';
import 'package:myapp/models/lesson_model.dart';

const phrases = [
  'Tombouctou est une incroyable cité de terre.',
  'Chaque année, des équipes de maçons consolident les façades des bâtiments '
      'que le désert menace.',
  'Ce lieu de passage pour les caravanes des commerçants était célèbre pour sa '
      'culture et sa tolérance.',
  'Dans les bibliothèques des mosquées, on trouve des manuscrits anciens et '
      'précieux qui évoquent la justice, la musique, l\'astronomie et la '
      'médecine.',
];

void ok(bool condition, String quoi) {
  if (!condition) {
    stderr.writeln('ÉCHEC : $quoi');
    exit(1);
  }
}

/// Le rang du morceau [mot] dans la phrase [p].
int rang(int p, String mot) =>
    motsDeLaPhrase(phrases[p]).indexWhere((m) => nettoyerMot(m) == mot);

void main() {
  // 1. Groupes dictés : selon le sens.
  final groupes = [for (final p in phrases) groupesDeMots(p)];
  for (final (i, g) in groupes.indexed) {
    stdout.writeln(g.join(' | '));
    ok(g.join(' ') == phrases[i], 'aucun mot perdu : $g');
    for (final x in g) {
      final mots = x.split(' ');
      ok(mots.length <= 7, 'au plus 7 mots : $x');
      ok(
        !const {
          'un', 'une', 'le', 'la', 'les', 'des', 'de', 'sa', 'ce', 'pour',
          'dans', 'et', 'que', 'qui', 'on', //
        }.contains(mots.last.toLowerCase()),
        'un déterminant ou une préposition reste avec la suite : $x',
      );
    }
  }
  ok(
    groupes[1].join('|') ==
        'Chaque année,|des équipes de maçons|consolident les façades des '
            'bâtiments|que le désert menace.',
    'phrase 2 : ${groupes[1]}',
  );
  ok(groupes[2].contains('Ce lieu de passage'), '${groupes[2]}');
  ok(groupes[3].first == 'Dans les bibliothèques des mosquées,', 'virgule');

  // 2. Ponctuation dite.
  ok(texteDicte('Chaque année,') == 'Chaque année, virgule', 'virgule');
  ok(
    texteDicte('que le désert menace.') == 'que le désert menace, point.',
    'point : ${texteDicte('que le désert menace.')}',
  );

  // 3. Précisions : aucune dans ce texte (le sens suffit).
  ok(precisionsDesPhrases(phrases, const {}).every((p) => p.isEmpty), 'aucune');
  ok(
    precisionAuto('Le soir, ils chantent devant la maison.') ==
        'ils, au pluriel',
    'rien ne permet de savoir',
  );
  ok(precisionAuto('Là-bas, elles dansaient.') == 'elles, au pluriel', 'ait');
  for (final sure in [
    'Il chante.',
    'Ils sont partis.',
    'Ils arrivent.',
    'Ils prennent le train.',
    'Ils finissent leur travail.',
    'Ils en mangent.',
    'Les enfants sortent et ils chantent.',
    'Paul et Léa jouent, puis ils rentrent.',
    'Ils chantent tous.',
    'Ils savent lire.',
    'Ils chantent et finissent.',
    'Ils chantent, puis partent.',
    'Des équipes de maçons consolident les façades.',
  ]) {
    ok(precisionAuto(sure).isEmpty, 'pas de précision : $sure');
  }
  // « meurt » et « meurent » se prononcent pareil : la précision reste.
  ok(precisionAuto('Ils meurent de soif.') == 'ils, au pluriel', 'meurent');
  ok(
    precisionAuto('Ils chantent.', precedente: 'Voici les oiseaux.').isEmpty,
    'la phrase d\'avant le dit',
  );
  final s = SeanceCahier(
    motsPieges: const [],
    phrases: const ['Le soir, ils chantent, puis rentrent.'],
  );
  final dits = <String>[];
  while (s.etape == EtapeCahier.dictee) {
    dits.add(s.groupeDit);
    s.dicterSuivant();
  }
  ok(
    dits.where((d) => d.endsWith('ils, au pluriel.')).length == 1,
    'dite une fois : $dits',
  );
  final parent = precisionsDesPhrases(const [
    'Ils chantent.',
    'Leurs amis rient.',
  ], const {'Ils chantent.': '-', 'Leurs amis rient.': 'leurs, au pluriel'});
  ok(parent[0] == '' && parent[1] == 'leurs, au pluriel', 'parent : $parent');

  // 4. Groupes rouges : ceux de la maîtresse.
  final corr = SeanceCahier(motsPieges: const [], phrases: phrases);
  while (corr.etape == EtapeCahier.dictee) {
    corr.dicterSuivant();
  }
  while (corr.etape == EtapeCahier.relecture) {
    corr.questionSuivante();
  }
  final touches = [
    ['incroyable'],
    ['maçons'],
    ['commerçants'],
    ['précieux', 'l\'astronomie'],
  ];
  for (var p = 0; p < phrases.length; p++) {
    for (final m in touches[p]) {
      corr.basculerMot(rang(p, m));
    }
    if (p == 0) {
      ok(corr.estRouge(0, rang(0, 'une')), 'tout le groupe est rouge');
      corr.basculerMot(rang(0, 'cité'));
      ok(!corr.estRouge(0, rang(0, 'une')), 'le groupe s\'enlève');
      corr.basculerMot(rang(0, 'une'));
    }
    corr.phraseCorrectionSuivante();
  }
  const attendus = [
    'une incroyable cité',
    'de maçons',
    'des commerçants',
    'précieux',
    'l\'astronomie',
  ];
  ok(corr.rouges.join('|') == attendus.join('|'), 'rouges : ${corr.rouges}');

  // 5. Chasse : les fautes typiques d'abord, sur les groupes rouges.
  final attendues = {
    'une incroyable cité': 'un',
    'de maçons': 'maçon',
    'des commerçants': null, // pluriel ou consonne double
    'précieux': 'précieus',
  };
  for (final e in attendues.entries) {
    final t = miniChasse(phrases, e.key, seed: 3);
    ok(t != null, 'petite chasse : ${e.key}');
    final f = t!.fautes.single;
    stdout.writeln('${e.key} -> ${f.fautif} ${f.choix}');
    ok(e.value == null || f.fautif == e.value, '${e.key} : ${f.fautif}');
    final c = ChasseFautes(t);
    ok(c.choisir(f, f.correct), 'bonne orthographe');
    final r = resultatsRouges(c, [e.key]);
    ok(r.length == 1 && r.single == (e.key, true), 'résultat noté : $r');
  }
  for (var seed = 0; seed < 30; seed++) {
    final t = fabriquerFautes(phrases, seed: seed, rouges: attendus);
    for (final f in t.fautes) {
      ok(f.choix.where((x) => x == f.correct).length == 1, 'une seule bonne');
      ok(f.fautif != f.correct && f.correct != 'Tombouctou', f.fautif);
    }
    ok(t.fautes.length >= 4, 'assez de fautes');
  }

  // Genre de l'adjectif : seulement avec un nom féminin sûr.
  for (final douteuse in [
    'La petite joue dans le jardin.',
    'La première arrive.',
    'Voici la dernière élève.',
    'La petite jette la balle.',
    'La petite porte le sac.',
  ]) {
    for (var seed = 0; seed < 40; seed++) {
      ok(
        fabriquerFautes([douteuse], seed: seed, n: 5).fautes.every(
          (f) => !const {'petit', 'premier', 'dernier'}.contains(f.fautif),
        ),
        'pas de faute de genre : $douteuse',
      );
    }
  }
  for (final (sure, mot, faux) in const [
    ('Voici la petite maison.', 'petite', 'petit'),
    ('Voici la ville ancienne.', 'ancienne', 'ancien'),
  ]) {
    final f = miniChasse([sure], mot);
    ok(f != null && f.fautes.single.fautif == faux, 'faute de genre : $sure');
  }

  // 6. Anciens mots rouges (mots seuls) : lisibles, rejoués, jamais perdus.
  final ancien = lireHistoriqueRouges(
    jsonEncode({
      'v': 1,
      'seances': [
        {'jour': '2026-12-10', 'rouges': ['commerçants', 'précieux']},
      ],
    }),
  );
  ok(ancien.single.rouges.length == 2, 'lus');
  ok(miniChasse(phrases, 'commerçants') != null, 'rejoué');
  ok(
    basculerRouge(phrases, const ['commerçants'], 2, rang(2, 'des'))
            .join('|') ==
        'commerçants|des commerçants',
    'Papa vérifie garde l\'ancien',
  );

  // 7. Précisions : champ facultatif, gardé à la synchro.
  const d = DicteeModel(
    mots: [MotDictee(mot: 'la cité', categorie: 'nom')],
    phrases: ['Ils chantent.'],
    precisions: {'Ils chantent.': 'ils, au pluriel'},
  );
  final relu = DicteeModel.tryFromJson(jsonDecode(jsonEncode(d.toJson())))!;
  ok(relu.precisions['Ils chantent.'] == 'ils, au pluriel', 'relu');
  ok(
    !const DicteeModel(mots: []).toJson().containsKey('precisions'),
    'absent sans précision',
  );
  final locale = LessonModel(
    titre: 'T',
    astuces: const [],
    exercices: const [],
    quiz: const [],
    dictee: d,
  );
  final vieille = locale.copyWith(
    dictee: const DicteeModel(
      mots: [MotDictee(mot: 'la cité', categorie: 'nom')],
      phrases: ['Ils chantent.'],
    ),
  );
  ok(
    reprendreChampsDictee(locale, vieille).dictee!.precisions.isNotEmpty,
    'remises après une ancienne appli',
  );

  // Schéma 3 (2.0.26 à 2.0.41) : seules les précisions sont remises ; un champ
  // vidé par le parent reste vide. Avant (schéma 2), tout est remis.
  const avecEmoji = DicteeModel(
    langue: 'en',
    mots: [
      MotDictee(mot: 'a bus', categorie: 'nom', traduction: 'un bus', emoji: 'B'),
    ],
    phrases: ['Ils chantent.'],
    precisions: {'Ils chantent.': 'ils, au pluriel'},
  );
  const vide = DicteeModel(
    langue: 'en',
    mots: [MotDictee(mot: 'a bus', categorie: 'nom')],
    phrases: ['Ils chantent.'],
  );
  final ici = locale.copyWith(dictee: avecEmoji);
  final id = identifiantLeconSync('Anglais', 'T');
  for (final (schema, emoji) in [(3, ''), (2, 'B')]) {
    final champs = LeconSyncDistante(
      id: id,
      matiere: 'Anglais',
      lecon: locale.copyWith(dictee: vide),
      modifieLe: '2026-12-13T10:00:00.000Z',
    ).toFirestoreFields()..['schema'] = schema;
    final r = fusionnerLecons(
      localesCustom: {
        'Anglais': [ici],
      },
      distantes: {id: LeconSyncDistante.tryFromFirestoreFields(id, champs)!},
      suppressionsLocales: const {},
      titresBase: const {},
      maintenantIso: '2026-12-13T11:00:00.000Z',
    );
    final d = r.localesFusionnees['Anglais']!.single.dictee!;
    ok(d.mots.single.emoji == emoji, 'schéma $schema, emoji : ${d.mots.single.emoji}');
    ok(d.mots.single.traduction.isEmpty == emoji.isEmpty, 'schéma $schema');
    ok(d.precisions.isNotEmpty, 'schéma $schema : précisions remises');
  }

  stdout.writeln('Dictée Tombouctou : OK');
}
