import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myapp/logic/accueil_logic.dart';
import 'package:myapp/logic/correction_logic.dart';
import 'package:myapp/logic/dictee_logic.dart';
import 'package:myapp/logic/lecon_json_logic.dart';
import 'package:myapp/logic/memoire.dart';
import 'package:myapp/logic/sauvegarde.dart';
import 'package:myapp/logic/suivi_parent_logic.dart';
import 'package:myapp/logic/sync_logic.dart';
import 'package:myapp/logic/trophees_logic.dart';
import 'package:myapp/models/lesson_model.dart';
import 'package:myapp/services/gemini_lecon_service.dart';
import 'package:myapp/services/voix_base.dart';
import 'package:myapp/services/voix_windows.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dictee_exemple.dart';

/// Lecture d'une leçon comme le fait une appli 2.0.18 : champs inconnus
/// ignorés, document sans `json` ignoré.
Map<String, Object?>? _lu2018(Map<String, Object?> champs) {
  final raw = champs['json'];
  if (raw is! String || raw.trim().isEmpty) return null;
  final m = jsonDecode(raw) as Map<String, dynamic>;
  return {
    for (final k in ['titre', 'succes', 'astuces', 'exercices', 'quiz'])
      if (m[k] != null) k: m[k],
  };
}

LessonModel _ordinaire(String titre, {String? code, String niveau = 'CE2'}) =>
    LessonModel(
      titre: titre,
      code: code,
      niveau: niveau,
      astuces: const [FlashcardModel(question: 'Q', reponse: 'R')],
      exercices: const [],
      quiz: const [],
    );

ResultatFusionLecons _fusion(
  LessonModel locale,
  LeconSyncDistante distante, {
  Map<String, String> modifs = const {},
}) => fusionnerLecons(
  localesCustom: {
    'Français': [locale],
  },
  distantes: {distante.id: distante},
  suppressionsLocales: const {},
  titresBase: const {},
  modifsLocales: modifs,
  maintenantIso: '2026-11-25T10:00:00.000Z',
);

void main() {
  final d = dicteeSintra();

  group('format', () {
    test('la feuille d\'exemple : 24 mots, 18 formes, aller-retour exact', () {
      expect(d.mots.length, 24);
      expect(formesDe(d).length, 18);
      final lecon = leconSintra();
      final relue = LessonModel.fromJson(
        jsonDecode(jsonEncode(lecon.toJson())) as Map<String, dynamic>,
      );
      expect(jsonEncode(relue.toJson()), jsonEncode(lecon.toJson()));
      expect(relue.code, 'G5');
      expect(relue.dictee!.mots.first.mot, 'des gens');
    });

    test('une ancienne leçon est inchangée (ni code ni dictee)', () {
      final ancien = {
        'titre': 'Les tables',
        'astuces': [
          {'question': 'Q', 'reponse': 'R'},
        ],
        'exercices': <Object>[],
        'quiz': <Object>[],
      };
      final lecon = LessonModel.fromJson(ancien);
      expect(lecon.estDictee, isFalse);
      expect(lecon.toJson(), ancien);
      final importee = analyserJsonLecon(
        jsonEncode({'matiere': 'Mathématiques', ...ancien}),
      );
      expect(importee.lecon.code, isNull);
      expect(importee.lecon.dictee, isNull);
    });

    test('import : dictée sans exercices acceptée, sans mots refusée', () {
      final res = analyserJsonLecon(jsonEncode(jsonSintra()));
      expect(res.matiere, 'Français');
      expect(res.lecon.dictee!.mots.length, 24);
      final anglais = analyserJsonLecon(
        jsonEncode({
          'titre': 'Words',
          'dictee': {
            'langue': 'en',
            'mots': [
              {'mot': 'a cat', 'categorie': 'noun'},
            ],
          },
        }),
      );
      expect(anglais.matiere, 'Anglais');
      expect(anglais.lecon.dictee!.mots.single.categorie, 'nom');
      expect(
        () => analyserJsonLecon('{"titre":"X","dictee":{"mots":[]}}'),
        throwsFormatException,
      );
      expect(
        () => analyserJsonLecon('{"titre":"X","dictee":"oups"}'),
        throwsFormatException,
      );
    });

    test('lecture tolérante : une entrée abîmée ne fait rien planter', () {
      final lecon = LessonModel.fromJson({
        'titre': 'D',
        'astuces': <Object>[],
        'exercices': <Object>[],
        'quiz': <Object>[],
        'code': 12,
        'dictee': {
          'mots': [
            3,
            {'categorie': 'nom'},
            {'mot': 'avec', 'formes': 'x', 'contexte': 4},
          ],
          'phrases': [null, 'Avec toi.'],
        },
      });
      expect(lecon.code, isNull);
      expect(lecon.dictee!.mots.single.mot, 'avec');
      expect(lecon.dictee!.phrases, ['Avec toi.']);
    });

    test('Gemini (faux) : dictée demandée et lue, aucun vrai appel', () async {
      String? corps;
      final client = MockClient((req) async {
        corps = req.body;
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {'text': jsonEncode(jsonSintra())},
                    ],
                  },
                },
              ],
            }),
          ),
          200,
        );
      });
      final res = await genererLeconDepuisPhotos(
        apiKey: 'cle-de-test',
        photos: [
          PhotoLecon(
            octets: Uint8ListVide.valeur,
            mimeType: 'image/jpeg',
            nom: 'a.jpg',
          ),
        ],
        feuilleDictee: true,
        client: client,
      );
      expect(res.lecon.estDictee, isTrue);
      expect(corps, contains('feuille de DICTÉE'));
      expect(kPromptSystemeGeminiLecon, contains('"dictee"'));
      expect(kPromptSystemeGeminiLecon, isNot(contains('devinette ou règle')));
    });
  });

  group('correction lettre par lettre', () {
    test('indulgente sur majuscules, point, espaces, apostrophe, œ', () {
      expect(saisieJuste('des gens', '  Des   Gens. '), isTrue);
      expect(saisieJuste("l'arbre", 'L’ arbre'), isTrue);
      expect(saisieJuste('la sœur', 'la soeur'), isTrue);
      expect(saisieJuste('Les gens, ici.', 'les gens ici'), isTrue);
      expect(saisieJuste('le château', 'le cha\u0302teau'), isTrue);
    });

    test('accents, apostrophes, espaces entre mots et pluriel comptent', () {
      expect(saisieJuste('le château', 'le chateau'), isFalse);
      expect(saisieJuste("l'arbre", 'larbre'), isFalse);
      expect(saisieJuste('des gens', 'desgens'), isFalse);
      expect(saisieJuste('des gens', 'des gen'), isFalse);
      expect(saisieJuste('les contes', 'les comptes'), isFalse);
    });

    test('surlignage : lettre fausse, oubliée, en trop', () {
      final faux = comparerDictee('le château', 'le chateau');
      expect(faux.saisi, const [
        Segment('le ch', Marque.juste),
        Segment('a', Marque.faute),
        Segment('teau', Marque.juste),
      ]);
      expect(faux.attendu[1], const Segment('â', Marque.faute));

      final oubli = comparerDictee('des gens', 'des gen');
      expect(oubli.saisi.last, const Segment(kSigneManque, Marque.manque));
      expect(oubli.attendu.last, const Segment('s', Marque.faute));

      final enTrop = comparerDictee('avec', 'avecq');
      expect(enTrop.saisi.last, const Segment('q', Marque.faute));
      expect(enTrop.fautesAttendu, isNotEmpty);
    });

    test('déroulé : indice, 2e essai, recopie, jamais bloqué', () {
      final s = SaisieDictee('tous');
      expect(s.valider('   '), EvenementSaisie.ignore);
      expect(s.valider('tou'), EvenementSaisie.aReessayer);
      expect(s.reussite, isNull);
      expect(s.valider('toux'), EvenementSaisie.aRecopier);
      expect(s.reussite, ReussiteSaisie.rate);
      expect(s.valider('tout'), EvenementSaisie.recopieFausse);
      expect(s.peutPasser, isFalse);
      expect(s.valider('tout'), EvenementSaisie.recopieFausse);
      expect(s.peutPasser, isTrue);
      expect(s.valider('Tous'), EvenementSaisie.recopieJuste);
      expect(s.reussite, ReussiteSaisie.rate);

      final bon = SaisieDictee('tous')..valider('tou');
      expect(bon.valider('tous'), EvenementSaisie.juste);
      expect(bon.reussite, ReussiteSaisie.deuxiemeEssai);
    });
  });

  group('parcours', () {
    // 2026-11-23 est un lundi.
    DateTime jour(int semaine) => DateTime(2026, 11, 22 + semaine);
    final toutVu = {for (final m in d.mots) cleMot('fr', m.mot)};

    test('rien de découvert : découvrir, quel que soit le jour', () {
      for (var j = 1; j <= 7; j++) {
        expect(
          proposerActivite(jour(j), d, {}, Memoire()),
          ActiviteDictee.decouvrir,
        );
      }
    });

    test('activité selon le jour', () {
      final m = Memoire();
      ActiviteDictee a(int j, [Set<String>? vus]) =>
          proposerActivite(jour(j), d, vus ?? toutVu, m);
      expect(jour(1).weekday, DateTime.monday);
      final moitie = toutVu.take(12).toSet();
      expect(a(2, moitie), ActiviteDictee.decouvrir);
      expect(a(2), ActiviteDictee.mots);
      expect(a(3), ActiviteDictee.verbes);
      expect(a(4, moitie), ActiviteDictee.decouvrir);
      expect(a(5), ActiviteDictee.mots);
      expect(a(6), ActiviteDictee.verbes);
      expect(a(7), ActiviteDictee.bilan);
      expect(a(1), ActiviteDictee.mots);
      expect(activitesDisponibles(d), ActiviteDictee.values);
    });

    test('mots à découvrir : proposés chaque jour, jamais dictés avant', () {
      final m = Memoire();
      final cles = [for (final x in d.mots) cleMot('fr', x.mot)];
      final vus = cles.take(12).toSet();
      for (var j = 1; j <= 7; j++) {
        expect(proposerActivite(jour(j), d, vus, m), ActiviteDictee.decouvrir);
      }
      for (final c in vus) {
        m.enregistrer(c, c == cles[5] ? Resultat.rate : Resultat.premierCoup);
      }
      final items = composerSeance(
        ActiviteDictee.mots,
        d,
        vus: vus,
        memoire: m,
      );
      expect({for (final i in items) i.cle}, vus);
      expect(items.first.cle, cles[5], reason: 'le moins sûr d\'abord');
      // Rien d'appris : la dictée de mots demandée lance la découverte.
      ActiviteDictee lancer(ActiviteDictee a, Set<String> v, Memoire mem) =>
          activiteALancer(a, d, v, mem);
      expect(
        lancer(ActiviteDictee.mots, {}, Memoire()),
        ActiviteDictee.decouvrir,
      );
      expect(lancer(ActiviteDictee.mots, vus, m), ActiviteDictee.mots);
      expect(
        lancer(ActiviteDictee.bilan, {}, Memoire()),
        ActiviteDictee.bilan,
      );
    });

    test('feuille de plus de 12 mots : chaque séance prend tout', () {
      final m = Memoire(horloge: () => jour(2));
      final mots = {for (final x in d.mots) cleMot('fr', x.mot)};
      expect(mots.length, greaterThan(12));
      Set<String> cles(ActiviteDictee a) => {
        for (final i in composerSeance(a, d, vus: mots, memoire: m)) i.cle,
      };
      // Mots sûrs ou pas, déjà découverts ou pas : tous.
      for (final c in mots) {
        m.enregistrer(c, Resultat.premierCoup);
      }
      expect(cles(ActiviteDictee.decouvrir), mots);
      expect(cles(ActiviteDictee.mots), mots);

      expect(formesDe(d).length, 18);
      for (final f in formesDe(d).take(9)) {
        m.enregistrer(cleForme('fr', f.forme), Resultat.premierCoup);
      }
      expect(choisirFormes(d, m).length, 18);
      expect(
        composerSeance(ActiviteDictee.bilan, d, vus: {}, memoire: m).length,
        3,
      );
      final longue = DicteeModel(
        mots: d.mots,
        phrases: [for (var i = 0; i < 8; i++) 'Phrase $i.'],
      );
      expect(phrasesBilan(longue).length, 8);
    });

    test('dictée de mots : les moins sûrs d\'abord, quelques anciens', () {
      var maintenant = DateTime(2026, 11, 10);
      final m = Memoire(horloge: () => maintenant);
      final vieille = DicteeModel(
        mots: [
          for (final x in ['hibou', 'genou', 'caillou', 'chou', 'avec'])
            MotDictee(mot: x, categorie: 'nom'),
        ],
      );
      for (final x in vieille.mots) {
        m.enregistrer(cleMot('fr', x.mot), Resultat.premierCoup);
      }
      maintenant = DateTime(2026, 11, 26);
      for (final x in d.mots.take(20)) {
        m.enregistrer(cleMot('fr', x.mot), Resultat.premierCoup);
      }
      m.enregistrer(cleMot('fr', 'des gens'), Resultat.rate);
      final choix = choisirMots(d, [vieille], m, vus: {});
      final appris = motsAppris(d, {}, m).length;
      expect(appris, greaterThan(12));
      expect(choix.length, appris + kMaxAnciensMots);
      expect(choix.where((c) => c.ancien).length, kMaxAnciensMots);
      // « avec » est dans la liste de la semaine : pas compté comme ancien.
      expect(
        choix.where((c) => c.ancien).map((c) => c.mot.mot),
        isNot(contains('avec')),
      );
      // Le mot raté d'abord, aucun mot jamais vu.
      expect(choix.first.mot.mot, 'des gens');
      for (final c in choix) {
        expect(m.etat(c.cle), isNotNull);
      }
      final anglaise = DicteeModel(langue: 'en', mots: vieille.mots);
      expect(
        choisirMots(anglaise, [vieille], m, vus: {}).where((c) => c.ancien),
        isEmpty,
      );
    });

    test('verbes : phrase à trou, pronom élidé, secours sans phrase', () {
      final admirer = d.mots.firstWhere((x) => x.mot == 'admirer');
      final je = itemForme(
        'fr',
        FormeVerbe(admirer, 0, "j'admire", "J'admire le château."),
      );
      expect(je.attendu, 'admire');
      expect(je.avant, "J'");
      expect(je.apres, ' le château.');
      final nous = itemForme(
        'fr',
        FormeVerbe(admirer, 3, 'nous admirons', 'Phrase sans le verbe.'),
      );
      expect(nous.avant, 'Nous ');
      expect(nous.attendu, 'admirons');
      expect(decomposerForme('ils peuvent').verbe, 'peuvent');
      expect(decomposerForme('je peux').pronom, 'je');
      expect(decomposerForme('étonner').verbe, 'étonner');
      expect(decomposerForme('they are').verbe, 'are');
      for (final i in composerSeance(
        ActiviteDictee.verbes,
        d,
        vus: {},
        memoire: Memoire(),
      )) {
        expect(i.aDire.toLowerCase(), contains(i.attendu.toLowerCase()));
      }
    });

    test('dictée de la semaine : la plus récente ; jamais leçon du soir', () {
      final vieille = LeconRef(
        'Français',
        leconSintra(titre: 'Ancienne', ajoutee: '2026-11-17'),
      );
      final neuve = LeconRef(
        'Français',
        leconSintra(titre: 'Neuve', ajoutee: '2026-11-24'),
      );
      expect(dicteeCourante([neuve, vieille])!.lecon.titre, 'Neuve');
      final maths = LeconRef('Mathématiques', _ordinaire('Maths'));
      expect(dicteeCourante([maths]), isNull);
      expect(
        choisirLeconDuSoir(
          [maths, neuve],
          const {},
          derniereImportee: 'Neuve',
        )!.lecon.titre,
        'Maths',
      );
      expect(choisirLeconDuSoir([neuve], const {}), isNull);
    });

    test('étoiles', () {
      bool e(ActiviteDictee a, int r, bool tout) =>
          etoileSeance(a, rates: r, toutDecouvert: tout);
      expect(e(ActiviteDictee.decouvrir, 0, false), isFalse);
      expect(e(ActiviteDictee.decouvrir, 0, true), isTrue);
      expect(e(ActiviteDictee.mots, 0, false), isTrue);
      expect(e(ActiviteDictee.bilan, 1, true), isFalse);
      expect(e(ActiviteDictee.verbes, 0, true), isFalse);
    });
  });

  group('mémoire', () {
    test('renommer ou réimporter ne change pas les clés des mots', () {
      final avant = clesDeLecon(leconSintra());
      final apres = clesDeLecon(leconSintra(titre: 'Autre titre'));
      expect(apres, avant);
      expect(avant.length, 24 + 18);
      expect(cleMot('fr', 'Des  gens'), cleMot('fr', 'des gens'));
      expect(cleMot('fr', 'des gens'), isNot(cleMot('en', 'des gens')));
      expect(cleMot('fr', 'le château'), isNot(cleMot('fr', 'le chateau')));
    });

    test('les clés des leçons ordinaires sont inchangées', () {
      final l = _ordinaire('Les tables');
      expect(clesDeLecon(l), [
        cleQuestion('Les tables', TypeQuestion.astuce, 'Q'),
      ]);
    });

    test('découverte : un mot déjà suivi ne monte pas de boîte', () {
      expect(
        resultatDecouverte(null, ReussiteSaisie.premierCoup),
        Resultat.premierCoup,
      );
      const suivi = EtatQuestion(boite: 2, retour: '2026-11-01');
      expect(resultatDecouverte(suivi, ReussiteSaisie.premierCoup), isNull);
      expect(
        resultatDecouverte(suivi, ReussiteSaisie.rate),
        Resultat.deuxiemeEssai,
      );
    });

    test('bilan : seuls les mots de la phrase mal écrits sont ratés', () {
      const phrase = 'Les gens admirent les ruines.';
      final r = resultatsMotsPhrase(
        d,
        phrase,
        'les gens admire les ruine',
        'Les gens admirent les ruine',
      );
      expect(r[cleMot('fr', 'des gens')], Resultat.premierCoup);
      expect(r[cleMot('fr', 'les ruines')], Resultat.rate);
      expect(r[cleForme('fr', 'ils admirent')], Resultat.deuxiemeEssai);
      expect(r.containsKey(cleMot('fr', 'les contes')), isFalse);
    });

    test('maîtrise, badge, à revoir et suivi parent comptent les mots', () {
      var maintenant = DateTime(2026, 11, 1);
      final m = Memoire(horloge: () => maintenant);
      final lecon = leconSintra();
      for (final c in clesDeLecon(lecon).take(21)) {
        m.enregistrer(c, Resultat.premierCoup);
      }
      maintenant = DateTime(2026, 11, 5);
      expect(nbARevoirLecon(m, lecon), 21);
      expect(maitriseLecon(m, lecon), 0);
      final ref = LeconRef('Français', lecon);
      expect(badgePourLecon(ref, [true, true, true], memoire: m).partRevues, 0);
      final resume = calculerResumesLecons([ref], m).single;
      expect(resume.totalQuestions, 42);
      expect(resume.suivies, 21);
    });
  });

  group('synchronisation et sauvegarde', () {
    final lecon = leconSintra();
    final id = identifiantLeconSync('Français', lecon.titre);
    LeconSyncDistante envoi(LessonModel l) => LeconSyncDistante(
      id: id,
      matiere: 'Français',
      lecon: l,
      modifieLe: '2026-11-24T10:00:00.000Z',
    );

    test('une dictée est invisible pour une appli 2.0.18', () {
      final champs = envoi(lecon).toFirestoreFields();
      expect(champs['json'], '');
      expect(_lu2018(champs), isNull);
      final relue = LeconSyncDistante.tryFromFirestoreFields(id, champs)!;
      expect(relue.ancienFormat, isFalse);
      expect(jsonEncode(relue.lecon!.toJson()), jsonEncode(lecon.toJson()));
      // Une leçon ordinaire reste lisible par l'ancienne appli.
      expect(
        _lu2018(envoi(_ordinaire(lecon.titre)).toFirestoreFields()),
        isNotNull,
      );
    });

    test('dictée écrasée par une ancienne appli : gardée et renvoyée', () {
      final ancienne = LeconSyncDistante.tryFromFirestoreFields(id, {
        'matiere': 'Français',
        'json': jsonEncode(_ordinaire(lecon.titre).toJson()),
        'modifieLe': '2026-11-24T12:00:00.000Z',
        'supprimee': false,
      })!;
      expect(ancienne.ancienFormat, isTrue);
      final r = _fusion(lecon, ancienne);
      expect(r.localesFusionnees['Français']!.single.estDictee, isTrue);
      expect(r.aEnvoyer.single.lecon!.estDictee, isTrue);
      expect(r.aEnvoyer.single.modifieLe, '2026-11-25T10:00:00.000Z');
    });

    test('code et niveau effacés par une ancienne appli : rétablis', () {
      final locale = _ordinaire('L', code: 'G6', niveau: 'CM1');
      final idL = identifiantLeconSync('Français', 'L');
      final ancienne = LeconSyncDistante(
        id: idL,
        matiere: 'Français',
        lecon: _ordinaire('L'),
        modifieLe: '2026-11-24T12:00:00.000Z',
        ancienFormat: true,
      );
      final r = _fusion(locale, ancienne);
      final gardee = r.localesFusionnees['Français']!.single;
      expect(gardee.code, 'G6');
      expect(gardee.niveau, 'CM1');
      expect(r.aEnvoyer.single.lecon!.code, 'G6');
      expect(r.modifieLocalement, isFalse);

      // Une appli à jour qui retire le code est respectée.
      final recente = LeconSyncDistante(
        id: idL,
        matiere: 'Français',
        lecon: _ordinaire('L'),
        modifieLe: '2026-11-24T12:00:00.000Z',
      );
      final r2 = _fusion(locale, recente);
      expect(r2.localesFusionnees['Français']!.single.code, isNull);
      expect(r2.aEnvoyer, isEmpty);
    });

    test('anciens documents sans rien à réparer : aucun renvoi', () {
      final l = _ordinaire('L');
      final r = _fusion(
        l,
        LeconSyncDistante(
          id: identifiantLeconSync('Français', 'L'),
          matiere: 'Français',
          lecon: l,
          modifieLe: '2026-11-01T00:00:00.000Z',
          ancienFormat: true,
        ),
      );
      expect(r.aEnvoyer, isEmpty);
    });

    test('la mémoire des mots survit à la fusion de progression', () {
      final m = Memoire(horloge: () => DateTime(2026, 11, 24));
      m.enregistrer(cleMot('fr', 'des gens'), Resultat.premierCoup);
      ProgressionSync p(String mem, Map<String, List<String>> vus) =>
          ProgressionSync(
            diamants: 3,
            diamantsModifieLe: '',
            etoiles: const {},
            cartesDiamant: const {},
            seanceVus: vus,
            memoireJson: mem,
          );
      final r = fusionnerProgression(
        p(m.toJsonString(), {
          'Dictée': ['a'],
        }),
        p(Memoire().toJsonString(), {
          'Dictée': ['b'],
        }),
      ).fusionnee;
      expect(
        Memoire.lire(r.memoireJson).memoire.etat(cleMot('fr', 'des gens')),
        isNotNull,
      );
      expect(r.seanceVus['Dictée'], ['a', 'b']);
    });

    test('sauvegarde puis restauration : dictée, mémoire, mots vus', () async {
      final m = Memoire(horloge: () => DateTime(2026, 11, 24));
      m.enregistrer(cleMot('fr', 'des gens'), Resultat.rate);
      SharedPreferences.setMockInitialValues({
        'custom_lessons': jsonEncode({
          'Français': [lecon.toJson()],
        }),
        'memoire_v1': m.toJsonString(),
        'seance_vus_${lecon.titre}': [cleMot('fr', 'des gens')],
      });
      final prefs = await SharedPreferences.getInstance();
      final texte = await sauvegardeActuelle(prefs);
      await prefs.clear();
      await appliquerSauvegarde(validerSauvegarde(texte), prefs);
      expect(prefs.getString('memoire_v1'), m.toJsonString());
      expect(prefs.getStringList('seance_vus_${lecon.titre}'), hasLength(1));
      final relu = jsonDecode(prefs.getString('custom_lessons')!);
      expect(
        LessonModel.fromJson(
          (relu['Français'] as List).single as Map<String, dynamic>,
        ).dictee!.mots.length,
        24,
      );
    });
  });

  group('voix', () {
    test('Windows : le texte ne voyage que codé, le script est constant', () {
      const piege = "'; Remove-Item C:\\ ; \$(calc) \"";
      final env = environnementLecture(piege, 'fr"; calc', lent: true);
      expect(env['LABO_LANGUE'], 'fr');
      expect(env['LABO_VITESSE'], '-5');
      expect(RegExp(r'^[A-Za-z0-9+/=]+$').hasMatch(env['LABO_TEXTE']!), isTrue);
      expect(utf8.decode(base64Decode(env['LABO_TEXTE']!)), piege);
      expect(kScriptVoixWindows.contains('"'), isFalse);
      expect(kArgumentsPowerShell.last, kScriptVoixWindows);
      expect(languesPretes('PRET fr,en'), {'fr', 'en'});
      expect(languesPretes('PRET '), isEmpty);
      expect(languesPretes('autre'), isNull);
    });

    test('message clair quand la voix manque', () {
      expect(messageVoix(EtatVoix.ok, 'fr'), isNull);
      expect(
        messageVoix(EtatVoix.pasDeVoix, 'fr'),
        contains('Pas de voix française'),
      );
      expect(
        messageVoix(EtatVoix.pasDeVoix, 'en'),
        contains('Pas de voix anglaise'),
      );
      expect(EtatVoix.pasDeVoix.peutLire, isFalse);
      expect(EtatVoix.incertaine.peutLire, isTrue);
    });
  });
}
