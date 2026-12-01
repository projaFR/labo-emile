// Sans Flutter : dart --enable-asserts --packages=.dart_tool/package_config.json tool/verif_tables_tri.dart
import 'dart:convert';
import 'dart:io';

import 'package:myapp/logic/accueil_logic.dart';
import 'package:myapp/logic/lecon_json_logic.dart';
import 'package:myapp/logic/memoire.dart';
import 'package:myapp/logic/tables_logic.dart';
import 'package:myapp/logic/tri_lecons_logic.dart';
import 'package:myapp/logic/trophees_logic.dart';
import 'package:myapp/models/lesson_model.dart';

LessonModel _lecon(
  String titre, {
  String? code,
  String? dateAjout,
  DicteeModel? dictee,
}) => LessonModel(
  titre: titre,
  code: code,
  dateAjout: dateAjout,
  dictee: dictee,
  astuces: const [FlashcardModel(question: 'Q', reponse: 'R')],
  exercices: const [],
  quiz: const [],
);

void main() {
  // 1. Médailles des tables : Verrouillé -> Bronze -> Argent -> Or -> Diamant.
  var now = DateTime(2026, 12, 1);
  final memVide = Memoire(horloge: () => now);
  assert(niveauBadgeTable(memVide, 6) == NiveauBadge.verrouille);
  assert(
    libelleResumeTables(memVide, const ConfigTables()) ==
        'Tables de 2 à 10 · Bronze → Diamant',
  );
  assert(
    libelleResumeTables(memVide, const ConfigTables(tableDuMoment: 6)) ==
        'Table de 6 · À découvrir',
  );

  // 10/10 ratés : pas de Bronze.
  final memRates = Memoire(horloge: () => now);
  for (var i = 1; i <= 10; i++) {
    memRates.enregistrer(cleFaitTable(7, i), Resultat.rate);
  }
  assert(niveauBadgeTable(memRates, 7) == NiveauBadge.verrouille);

  // 7/10 réussis : encore verrouillé ; 8/10 dès le jour 1 : Bronze !
  final mem = Memoire(horloge: () => now);
  for (var i = 1; i <= 7; i++) {
    mem.enregistrer(cleFaitTable(6, i), Resultat.premierCoup);
  }
  assert(niveauBadgeTable(mem, 6) == NiveauBadge.verrouille);
  mem.enregistrer(cleFaitTable(6, 8), Resultat.premierCoup);
  assert(niveauBadgeTable(mem, 6) == NiveauBadge.bronze);
  assert(
    libelleResumeTables(mem, const ConfigTables(tableDuMoment: 6)) ==
        'Table de 6 · Bronze',
  );
  assert(
    libelleResumeTables(mem, const ConfigTables()) ==
        '1/9 médailles (Bronze → Diamant)',
  );

  // 5/10 en boîte 2 -> Argent.
  now = now.add(const Duration(days: 2));
  for (var i = 1; i <= 5; i++) {
    mem.enregistrer(cleFaitTable(6, i), Resultat.premierCoup);
  }
  assert(niveauBadgeTable(mem, 6) == NiveauBadge.argent);

  // 5/10 en boîte 3 -> Or.
  now = now.add(const Duration(days: 3));
  for (var i = 1; i <= 5; i++) {
    mem.enregistrer(cleFaitTable(6, i), Resultat.premierCoup);
  }
  assert(niveauBadgeTable(mem, 6) == NiveauBadge.or);

  // 9/10 en boîte 3 -> Diamant.
  for (var i = 6; i <= 10; i++) {
    mem.enregistrer(cleFaitTable(6, i), Resultat.premierCoup);
  }
  now = now.add(const Duration(days: 3));
  for (var i = 6; i <= 9; i++) {
    mem.enregistrer(cleFaitTable(6, i), Resultat.premierCoup);
  }
  now = now.add(const Duration(days: 3));
  for (var i = 6; i <= 9; i++) {
    mem.enregistrer(cleFaitTable(6, i), Resultat.premierCoup);
  }
  assert(niveauBadgeTable(mem, 6) == NiveauBadge.diamant);

  // Commutativité 3×4 == 4×3 sur la table de 4.
  final memComm = Memoire(horloge: () => now);
  memComm.enregistrer(cleFaitTable(3, 4), Resultat.premierCoup);
  for (var i = 1; i <= 8; i++) {
    if (i != 3) {
      memComm.enregistrer(cleFaitTable(4, i), Resultat.premierCoup);
    }
  }
  assert(niveauBadgeTable(memComm, 4) == NiveauBadge.bronze);

  // 2. dateAjout rétrocompatible sur LessonModel & analyserJsonLecon.
  final lSansDate = LessonModel.fromJson({
    'titre': 'Ancienne',
    'astuces': const [],
    'exercices': const [],
    'quiz': const [],
  });
  assert(lSansDate.dateAjout == null);
  assert(!lSansDate.toJson().containsKey('dateAjout'));

  final lAvecDate = lSansDate.copyWith(dateAjout: '2026-12-01T12:00:00Z');
  assert(lAvecDate.toJson()['dateAjout'] == '2026-12-01T12:00:00Z');
  assert(
    LessonModel.fromJson(lAvecDate.toJson()).dateAjout ==
        '2026-12-01T12:00:00Z',
  );

  final imp = analyserJsonLecon(
    jsonEncode({
      'titre': 'Num 4',
      'dateAjout': '2026-12-01T18:30:00Z',
      'astuces': [
        {'question': 'Q', 'reponse': 'R'},
      ],
      'exercices': const [],
      'quiz': const [],
    }),
  );
  assert(imp.lecon.dateAjout == '2026-12-01T18:30:00Z');

  // 3. Les 5 modes de tri de trierLecons.
  final dictee = DicteeModel(
    ajoutee: '2026-11-29',
    mots: const [MotDictee(mot: 'maison', categorie: 'nom')],
  );
  final source = [
    LeconRef(
      'Mathématiques',
      _lecon('Num 10 - Décimaux', code: 'Num 10', dateAjout: '2026-11-10T09:00:00Z'),
    ),
    LeconRef(
      'Français',
      _lecon('Dictée S8', dictee: dictee),
    ),
    LeconRef(
      'Français',
      _lecon('G2 - Le nom', code: 'G2', dateAjout: '2026-11-25T09:00:00Z'),
    ),
    LeconRef(
      'Mathématiques',
      _lecon('Num 4 - Fractions', code: 'Num 4'),
    ),
    LeconRef(
      'Français',
      _lecon('Écriture des nombres'),
    ),
  ];

  int revoir(LeconRef r) => switch (r.lecon.titre) {
    'Num 4 - Fractions' => 5,
    'G2 - Le nom' => 2,
    _ => 0,
  };
  double maitrise(LeconRef r) => switch (r.lecon.titre) {
    'Écriture des nombres' => 0.1,
    'Num 10 - Décimaux' => 0.9,
    _ => 0.5,
  };

  final recent = trierLecons(
    source,
    TriLecons.recent,
    nbARevoirDe: revoir,
    maitriseDe: maitrise,
  );
  assert(
    recent.map((r) => r.lecon.titre).join('|') ==
        'Dictée S8|G2 - Le nom|Num 10 - Décimaux|Écriture des nombres|Num 4 - Fractions',
  );

  final numero = trierLecons(
    source,
    TriLecons.numero,
    nbARevoirDe: revoir,
    maitriseDe: maitrise,
  );
  assert(
    numero.map((r) => r.lecon.titre).join('|') ==
        'G2 - Le nom|Num 4 - Fractions|Num 10 - Décimaux|Dictée S8|Écriture des nombres',
  );

  final matiere = trierLecons(
    source,
    TriLecons.matiere,
    nbARevoirDe: revoir,
    maitriseDe: maitrise,
  );
  assert(
    matiere.map((r) => r.lecon.titre).join('|') ==
        'G2 - Le nom|Dictée S8|Écriture des nombres|Num 4 - Fractions|Num 10 - Décimaux',
  );

  final titre = trierLecons(
    source,
    TriLecons.titre,
    nbARevoirDe: revoir,
    maitriseDe: maitrise,
  );
  assert(
    titre.map((r) => r.lecon.titre).join('|') ==
        'Dictée S8|Écriture des nombres|G2 - Le nom|Num 4 - Fractions|Num 10 - Décimaux',
  );

  final aRevoir = trierLecons(
    source,
    TriLecons.aRevoir,
    nbARevoirDe: revoir,
    maitriseDe: maitrise,
  );
  assert(
    aRevoir.map((r) => r.lecon.titre).join('|') ==
        'Num 4 - Fractions|G2 - Le nom|Écriture des nombres|Dictée S8|Num 10 - Décimaux',
  );

  // Source intacte.
  assert(source.first.lecon.titre == 'Num 10 - Décimaux');

  stdout.writeln('OK: toutes les assertions des tables et du tri ont reussi.');
}
