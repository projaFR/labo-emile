// Sans Flutter : dart --enable-asserts --packages=.dart_tool/package_config.json tool/verif_dictee_cahier.dart
// Dictée sur cahier : déroulé, mots rouges enregistrés, deux étoiles.
import 'dart:convert';
import 'dart:io';

import 'package:myapp/logic/dictee_cahier_logic.dart';
import 'package:myapp/logic/dictee_logic.dart';
import 'package:myapp/logic/memoire.dart';
import 'package:myapp/models/lesson_model.dart';

const _phrases = [
  'Les gens admirent les ruines.',
  'Tous les jardins ont des couleurs éclatantes, depuis le château.',
  'Ils visitent leurs grottes.',
];

DicteeModel _dictee({List<String> phrases = _phrases}) => DicteeModel(
  mots: const [
    MotDictee(mot: 'les ruines', categorie: 'nom'),
    MotDictee(mot: 'le château', categorie: 'nom'),
    MotDictee(mot: 'leurs grottes', categorie: 'nom'),
  ],
  phrases: phrases,
);

SeanceCahier _seance({List<String> phrases = _phrases}) {
  final d = _dictee(phrases: phrases);
  return SeanceCahier(
    motsPieges: motsPiegesDeLaDictee(d, Memoire()),
    phrases: phrasesDeLaDictee(d),
  );
}

/// Passe l'étape des mots (tous justes) et la dictée.
void _jusquALaRelecture(SeanceCahier s) {
  while (s.etape == EtapeCahier.mots) {
    s.repondreMot(juste: true);
  }
  while (s.etape == EtapeCahier.dictee) {
    s.dicterSuivant();
  }
}

void _jusquALaCorrection(SeanceCahier s) {
  _jusquALaRelecture(s);
  assert(s.etape == EtapeCahier.relecture);
  for (var i = 0; i < kQuestionsRelecture.length; i++) {
    assert(s.etape == EtapeCahier.relecture);
    s.questionSuivante();
  }
  assert(s.etape == EtapeCahier.correction);
}

void main() {
  // 1. Groupes de mots : au plus 4 mots, coupés après une virgule, aucun vide.
  final g = groupesDeMots(_phrases[1]);
  assert(g.join(' ') == _phrases[1]);
  assert(g.every((x) => x.split(' ').length <= 4), '$g');
  assert(g.any((x) => x.endsWith(',')), 'coupe à la virgule : $g');
  assert(groupesDeMots('Bonjour.').length == 1);
  assert(
    !groupesDeMots('Un deux trois quatre cinq.').any((x) => x == 'cinq.'),
    'pas de dernier groupe d\'un seul mot',
  );
  assert(groupesDeMots('   ').isEmpty);

  // 2. Mots difficiles : les moins sûrs d'abord, au plus 8.
  final grosse = DicteeModel(
    mots: [
      for (var i = 0; i < 12; i++) MotDictee(mot: 'mot$i', categorie: 'nom'),
    ],
  );
  assert(motsPiegesDeLaDictee(grosse, Memoire()).length == 8);
  final m = Memoire();
  m.enregistrer(cleMot('fr', 'mot0'), Resultat.premierCoup);
  final ordre = motsPiegesDeLaDictee(grosse, m).map((x) => x.mot).toList();
  assert(ordre.first == 'mot1' && !ordre.contains('mot0'), '$ordre');

  // 3. Déroulé complet : mots (un raté), dictée, relecture, correction.
  var s = _seance();
  assert(s.etape == EtapeCahier.mots && s.motsPieges.length == 3);
  s.repondreMot(juste: true);
  s.repondreMot(juste: false);
  s.repondreMot(juste: true);
  assert(s.motsRates.length == 1);
  assert(s.etape == EtapeCahier.dictee);
  assert(!s.etoile1 && !s.etoile2);
  final nbGroupes = s.groupes.fold<int>(0, (a, x) => a + x.length);
  var pas = 0;
  while (s.etape == EtapeCahier.dictee) {
    assert(!s.etoile1, 'pas d\'étoile avant la fin de la dictée');
    s.dicterSuivant();
    pas++;
  }
  assert(pas == nbGroupes, 'un appui par groupe : $pas / $nbGroupes');
  assert(s.etape == EtapeCahier.relecture && s.etoile1 && !s.etoile2);
  for (var i = 0; i < kQuestionsRelecture.length; i++) {
    assert(s.etape == EtapeCahier.relecture);
    assert(s.question == i);
    s.questionSuivante();
  }
  assert(s.etape == EtapeCahier.correction);

  // 4. Correction : « les » touché deux fois (phrases 1 et 2), « ruines » aussi
  // touché puis retouché (donc enlevé). Mots rouges sans doublon.
  s.basculerMot(1); // gens
  s.basculerMot(3); // les
  s.basculerMot(4); // ruines.
  s.basculerMot(4); // retouché : plus rouge
  assert(s.estRouge(0, 1) && s.estRouge(0, 3) && !s.estRouge(0, 4));
  s.phraseCorrectionSuivante();
  assert(s.etape == EtapeCahier.correction && s.phraseCorrection == 1);
  s.basculerMot(1); // les
  s.basculerMot(2); // jardins
  s.basculerMot(5); // couleurs
  s.basculerMot(6); // éclatantes, : ponctuation retirée
  s.phraseCorrectionSuivante();
  s.phraseCorrectionSuivante(); // phrase 3, rien de raté
  assert(s.etape == EtapeCahier.aReecrire);
  assert(!s.etoile2, 'pas d\'étoile 2 avant la réécriture');
  assert(
    s.rouges.join('|') == 'gens|les|jardins|couleurs|éclatantes',
    s.rouges.join('|'),
  );
  assert(s.aReecrire.length == 5);
  for (var i = 0; i < 5; i++) {
    assert(!s.etoile2);
    s.motReecrit();
  }
  assert(s.etape == EtapeCahier.fin && s.etoile1 && s.etoile2);

  // 5. Aucune étoile ne dépend du nombre de mots rouges : 0 rouge ou 15 rouges,
  // mêmes deux étoiles.
  final zero = _seance();
  _jusquALaCorrection(zero);
  for (var p = 0; p < zero.phrases.length; p++) {
    zero.phraseCorrectionSuivante();
  }
  assert(zero.etape == EtapeCahier.fin && zero.rouges.isEmpty);
  assert(zero.etoile1 && zero.etoile2, 'rien déclaré : mêmes étoiles');
  final beaucoup = _seance();
  _jusquALaCorrection(beaucoup);
  for (var p = 0; p < beaucoup.phrases.length; p++) {
    final n = motsDeLaPhrase(beaucoup.phraseACorriger).length;
    for (var i = 0; i < n; i++) {
      beaucoup.basculerMot(i);
    }
    beaucoup.phraseCorrectionSuivante();
  }
  assert(
    beaucoup.etape == EtapeCahier.aReecrire && beaucoup.rouges.length > 10,
  );
  while (beaucoup.etape == EtapeCahier.aReecrire) {
    beaucoup.motReecrit();
  }
  assert(beaucoup.etoile1 && beaucoup.etoile2);

  // 6. Sans réécriture finie, pas d'étoile 2 ; sans dictée finie, pas d'étoile 1.
  final coupee = _seance();
  _jusquALaCorrection(coupee);
  coupee.basculerMot(0);
  for (var p = 0; p < coupee.phrases.length; p++) {
    coupee.phraseCorrectionSuivante();
  }
  assert(coupee.etape == EtapeCahier.aReecrire && !coupee.etoile2);
  final tot = _seance();
  tot.repondreMot(juste: true);
  assert(!tot.etoile1 && !tot.etoile2);

  // 7. Ponctuation et mots non touchables.
  assert(nettoyerMot('jardins,') == 'jardins');
  assert(nettoyerMot('« l\'école »') == 'l\'école');
  assert(nettoyerMot('—').isEmpty);
  final tiret = SeanceCahier(motsPieges: const [], phrases: ['Oui — non.']);
  assert(tiret.etape == EtapeCahier.dictee, 'pas de mots : on dicte');
  _jusquALaRelecture(tiret);
  for (var i = 0; i < 3; i++) {
    tiret.questionSuivante();
  }
  tiret.basculerMot(1); // le tiret
  assert(!tiret.estRouge(0, 1) && tiret.rouges.isEmpty);

  // 8. Cas limites : sans phrases, on s'arrête après les mots.
  final sansTexte = SeanceCahier(motsPieges: _dictee().mots, phrases: const []);
  while (sansTexte.etape == EtapeCahier.mots) {
    sansTexte.repondreMot(juste: true);
  }
  assert(sansTexte.etape == EtapeCahier.fin && !sansTexte.etoile1);
  // Pas de phrases de bilan : les courtes phrases des mots servent de texte.
  final contexte = DicteeModel(
    mots: const [
      MotDictee(mot: 'un lieu', categorie: 'nom', contexte: 'Un lieu calme.'),
    ],
  );
  assert(phrasesDeLaDictee(contexte).single == 'Un lieu calme.');

  // 9. Mots rouges enregistrés : historique tolérant, borné, ancien format ok.
  assert(lireHistoriqueRouges(null).isEmpty);
  assert(lireHistoriqueRouges('pas du json').isEmpty);
  assert(lireHistoriqueRouges('{"seances": 3}').isEmpty);
  assert(cleMotsRouges('Titre') == 'dictee_rouges_Titre');
  String? stock;
  stock = ajouterSeanceRouges(
    stock,
    const SeanceRouges(
      jour: '2026-12-14',
      rouges: ['gens', 'les'],
      difficiles: ['le château'],
    ),
  );
  stock = ajouterSeanceRouges(
    stock,
    const SeanceRouges(jour: '2026-12-16', rouges: ['gens']),
  );
  final h = lireHistoriqueRouges(stock);
  assert(h.length == 2 && h.first.difficiles.single == 'le château');
  assert(motsRougesActuels(h).single == 'gens');
  assert(jsonDecode(stock) is Map);
  for (var i = 0; i < 40; i++) {
    stock = ajouterSeanceRouges(
      stock,
      SeanceRouges(jour: '2027-01-${i + 1}', rouges: ['m$i']),
    );
  }
  assert(lireHistoriqueRouges(stock).length == 30);
  assert(lireHistoriqueRouges(stock).last.rouges.single == 'm39');

  // 10. Le format des leçons et des étoiles n'a pas bougé : une leçon de dictée
  // se relit à l'identique.
  final l = LessonModel(
    titre: 'T',
    astuces: const [FlashcardModel(question: 'Q', reponse: 'R')],
    exercices: const [],
    quiz: const [],
    dictee: _dictee(),
  );
  final j = jsonEncode(l.toJson());
  assert(jsonEncode(LessonModel.fromJson(jsonDecode(j)).toJson()) == j);
  s = _seance();
  stdout.writeln('OK : dictée sur cahier (déroulé, mots rouges, 2 étoiles)');
}
