// Refonte du parcours de dictée (2.0.26) : calendrier, verbes, sujets noms,
// couverture de la dictée bilan, synchro des nouveaux champs.
import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/logic/dictee_logic.dart';
import 'package:myapp/logic/memoire.dart';
import 'package:myapp/logic/sauvegarde.dart';
import 'package:myapp/logic/sync_logic.dart';
import 'package:myapp/models/lesson_model.dart';
import 'package:myapp/services/gemini_lecon_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dictee_exemple.dart';

/// La feuille d'exemple avec les nouveaux champs et un bilan qui couvre tout.
Map<String, dynamic> jsonSintraComplet({
  String ajoutee = '2026-11-23',
  String dateBilan = '',
}) {
  final json = jsonSintra(ajoutee: ajoutee);
  final dictee = json['dictee'] as Map<String, dynamic>;
  const noms = {
    'admirer': [
      {'phrase': 'La fée admire les ruines.', 'pronom': 'elle'},
      {'phrase': 'Les gens admirent les palais.', 'pronom': 'ils'},
    ],
    'pouvoir': [
      {'phrase': 'La fée peut entrer.', 'pronom': 'elle'},
      {'phrase': 'Les curieux peuvent venir.', 'pronom': 'ils'},
    ],
    'étonner': [
      {'phrase': 'Le château étonne la région.', 'pronom': 'il'},
      {'phrase': 'Les jardins étonnent les gens.', 'pronom': 'ils'},
    ],
  };
  dictee['mots'] = [
    for (final m in dictee['mots'] as List)
      {
        ...m as Map<String, dynamic>,
        if (noms[m['mot']] != null) 'phrasesNoms': noms[m['mot']],
      },
  ];
  dictee['phrases'] = [
    'Les gens admirent les palais et les monuments.',
    'Tous les curieux peuvent voir les formes rondes.',
    'Les couleurs éclatantes étonnent les pays.',
    'Les fées des contes ont leurs passages secrets.',
    'Depuis le château, la région a des jardins.',
    'Les ruines sont près de leurs grottes, avec nous.',
  ];
  if (dateBilan.isNotEmpty) dictee['dateBilan'] = dateBilan;
  return json;
}

DicteeModel complete({String ajoutee = '2026-11-23', String dateBilan = ''}) =>
    LessonModel.fromJson(
      jsonSintraComplet(ajoutee: ajoutee, dateBilan: dateBilan),
    ).dictee!;

void main() {
  // 2026-11-23 est un lundi.
  DateTime nov(int j) => DateTime(2026, 11, j);
  Set<String> toutVu(DicteeModel d) => {
    for (final m in d.mots) cleMot(d.langue, m.mot),
  };

  group('calendrier', () {
    test('bilan : le lundi qui suit l\'ajout, quel que soit le jour', () {
      for (var j = 23; j <= 29; j++) {
        expect(dateDuBilan(complete(ajoutee: '2026-11-$j')), nov(30));
      }
      expect(
        dateDuBilan(complete(ajoutee: '2026-11-30')),
        DateTime(2026, 12, 7),
      );
      expect(dateDuBilan(complete(dateBilan: '2026-11-27')), nov(27));
      expect(dateDuBilan(complete(ajoutee: '')), isNull);
      expect(dateDuBilan(complete(dateBilan: '2026-02-31')), nov(30));
      expect(libelleJour(nov(30)), 'lundi 30 novembre');
    });

    List<ActiviteDictee> semaine(DicteeModel d, int de, int a) => [
      for (var j = de; j <= a; j++) proposerActivite(nov(j), d, toutVu(d)),
    ];
    const m = ActiviteDictee.mots;
    const v = ActiviteDictee.verbes;
    const b = ActiviteDictee.bilan;
    const dec = ActiviteDictee.decouvrir;

    test('feuille ajoutée le lundi : chaque soir de la semaine', () {
      final d = complete();
      expect(proposerActivite(nov(23), d, {}), dec);
      // mardi … dimanche (veille), puis lundi du bilan et après.
      expect(semaine(d, 24, 29), [m, v, m, v, m, b]);
      expect(semaine(d, 30, 30), [m]);
      expect(proposerActivite(DateTime(2026, 12, 3), d, toutVu(d)), m);
    });

    test('feuille ajoutée chaque autre jour : peu de soirs', () {
      DicteeModel a(int j) => complete(ajoutee: '2026-11-$j');
      expect(semaine(a(24), 25, 29), [m, v, m, v, b]);
      expect(semaine(a(25), 26, 29), [m, v, m, b]);
      expect(semaine(a(26), 27, 29), [m, v, b]);
      expect(semaine(a(27), 28, 29), [m, b]);
      for (var j = 23; j <= 29; j++) {
        expect(proposerActivite(nov(j), a(j), {}), dec, reason: 'ajout le $j');
      }
      // Ajoutée la veille : découvrir, puis le bilan le même soir.
      expect(semaine(a(29), 29, 29), [b]);
    });

    test('soir manqué, découverte inachevée, veille', () {
      final d = complete();
      final moitie = toutVu(d).take(12).toSet();
      expect(proposerActivite(nov(25), d, moitie), dec);
      expect(proposerActivite(nov(29), d, moitie), b);
      expect(proposerActivite(nov(29), d, {}), dec);
    });

    test('date choisie, date passée, ancienne dictée sans date', () {
      final mardi = complete(dateBilan: '2026-11-24');
      expect(proposerActivite(nov(23), mardi, {}), dec);
      expect(proposerActivite(nov(23), mardi, toutVu(mardi)), b);
      final passee = complete(dateBilan: '2026-11-20');
      expect(proposerActivite(nov(25), passee, toutVu(passee)), m);
      final sans = complete(ajoutee: '');
      for (var j = 23; j <= 29; j++) {
        expect(proposerActivite(nov(j), sans, {}), dec);
        expect(proposerActivite(nov(j), sans, toutVu(sans)), m);
      }
      final loin = complete(dateBilan: '2026-12-07');
      final soirs = [
        for (var j = 0; j < 13; j++)
          proposerActivite(DateTime(2026, 11, 24 + j), loin, toutVu(loin)),
      ];
      expect(soirs.where((x) => x == v).length, 2);
      expect(soirs.last, b);
    });
  });

  group('séances', () {
    test('découverte : les mots puis les tableaux des 3 verbes', () {
      final d = complete();
      final items = composerSeance(
        ActiviteDictee.decouvrir,
        d,
        memoire: Memoire(),
      );
      expect(items.where((i) => i.type == TypeItem.mot).length, 24);
      final tableaux = items.where((i) => i.type == TypeItem.tableau).toList();
      expect(tableaux.length, 3);
      for (final t in tableaux) {
        expect(t.lignes.length, 6);
        expect(t.decouvre, cleMot('fr', t.attendu));
      }
      // Un verbe n'est « découvert » qu'avec son tableau.
      expect(items.where((i) => i.decouvre.isNotEmpty).length, 24);
      final admirer = tableaux.firstWhere((t) => t.attendu == 'admirer');
      expect(admirer.regulierEr, isTrue);
      expect([for (final l in admirer.lignes) l.terminaison], kTerminaisonsEr);
      final pouvoir = tableaux.firstWhere((t) => t.attendu == 'pouvoir');
      expect(pouvoir.regulierEr, isFalse);
      expect(
        [for (final l in pouvoir.lignes) l.terminaison],
        ['x', 'x', 't', 'ons', 'ez', 'ent'],
      );
      expect(
        admirer.lignes.map((l) => l.cle),
        d.mots
            .firstWhere((x) => x.mot == 'admirer')
            .formes
            .map((f) => cleForme('fr', f)),
      );
    });

    test('dictée de mots : une forme par verbe, toujours en phrase', () {
      final d = complete();
      var avecNom = 0;
      for (var g = 0; g < 60; g++) {
        final items = composerSeance(
          ActiviteDictee.mots,
          d,
          memoire: Memoire(),
          rng: Random(g),
        );
        final formes = items.where((i) => i.type == TypeItem.forme).toList();
        expect(formes.length, 3);
        expect(formes.map((i) => i.consigne).toSet().length, 3);
        for (final i in formes) {
          expect(i.avant.length + i.apres.length, greaterThan(3));
          expect(clesDictee(d), contains(i.cle));
          if (i.sujet.isNotEmpty) avecNom++;
        }
      }
      expect(avecNom, greaterThan(0));
    });

    test('verbes : 18 formes, la moitié des 3e personnes avec un nom', () {
      final d = complete();
      for (var g = 0; g < 20; g++) {
        final items = composerSeance(
          ActiviteDictee.verbes,
          d,
          memoire: Memoire(),
          rng: Random(g),
        );
        expect(items.length, 18);
        expect(
          {for (final i in items) i.cle},
          {for (final f in formesDe(d)) cleForme('fr', f.forme)},
        );
        final noms = items.where((i) => i.sujet.isNotEmpty).toList();
        expect(noms.length, 3);
        expect(
          noms.map((i) => i.pronom).toSet().difference({'il', 'ils'}),
          isEmpty,
        );
        expect(noms.map((i) => i.pronom).toSet(), {'il', 'ils'});
      }
    });

    test('ancienne dictée sans phrases à nom : pronoms, sans erreur', () {
      final d = dicteeSintra();
      for (final a in [ActiviteDictee.mots, ActiviteDictee.verbes]) {
        final items = composerSeance(a, d, memoire: Memoire());
        expect(items, isNotEmpty);
        expect(items.every((i) => i.sujet.isEmpty), isTrue);
      }
    });

    test('indice après une erreur de terminaison : chercher le sujet', () {
      final d = complete();
      final admirer = d.mots.firstWhere((x) => x.mot == 'admirer');
      final ils = itemForme('fr', formeAvecNom(admirer, 5)!);
      expect(ils.avant, 'Les gens ');
      expect(ils.attendu, 'admirent');
      expect(ils.cle, cleForme('fr', 'ils admirent'));
      const attendu = 'Qui fait l\'action ? les gens = ils → -ent';
      expect(ils.indicePour('admire'), attendu);
      expect(ils.indicePour('admires'), attendu);
      expect(ils.indicePour('ils admiren'), attendu);
      expect(ils.indicePour('admmirent'), ils.indice);
      final pouvoir = d.mots.firstWhere((x) => x.mot == 'pouvoir');
      final peuvent = itemForme('fr', formeAvecNom(pouvoir, 5)!);
      expect(peuvent.indicePour('peut'), contains('les curieux = ils → -ent'));
      final tu = itemForme(
        'fr',
        FormeVerbe(admirer, 1, 'tu admires', 'Tu admires la mer.'),
      );
      expect(tu.sujet, isEmpty);
      expect(tu.indicePour('admire'), 'Qui fait l\'action ? « tu » → -es');
      // Pronom absent de la dictée : déduit du petit mot.
      final sans = itemForme(
        'fr',
        FormeVerbe(admirer, 2, 'il admire', 'La reine admire la mer.'),
      );
      expect(sans.indicePour('admires'), contains('la reine = elle → -e'));
    });

    test('sujet nom : reconnu seulement devant le verbe', () {
      expect(sujetNom('La fée ne peut pas.', 'peut'), 'La fée');
      expect(sujetNom('Il peut venir.', 'peut'), isNull);
      expect(sujetNom('J\'admire la mer.', 'admire'), isNull);
      expect(sujetNom('Peut-être.', 'peut'), isNull);
      expect(sujetNom('La fée admire.', 'admirent'), isNull);
      expect(sujetNom('L\'oiseau peut voler.', 'peut'), 'L\'oiseau');
    });
  });

  group('couverture de la dictée bilan', () {
    test('la feuille d\'exemple : tout est couvert ; sinon les manquants', () {
      expect(motsNonCouverts(complete()), isEmpty);
      final ancienne = motsNonCouverts(dicteeSintra()).map((m) => m.mot);
      expect(ancienne, containsAll(['les palais', 'pouvoir', 'secrets']));
      expect(ancienne, isNot(contains('admirer')));
      expect(ancienne, isNot(contains('des gens')));
    });

    bool emploie(
      String mot,
      String categorie,
      String phrase, [
      List<String> formes = const [],
    ]) => phraseEmploie(
      phrase,
      MotDictee(mot: mot, categorie: categorie, formes: formes),
      'fr',
    );

    test('accents, pluriels, féminins, élisions, composés, verbes', () {
      expect(emploie('le château', 'nom', 'Des châteaux.'), isTrue);
      expect(emploie('le château', 'nom', 'Le chateau.'), isFalse);
      expect(emploie('les contes', 'nom', 'Un conte.'), isTrue);
      expect(emploie('les contes', 'nom', 'Les comptes.'), isFalse);
      expect(emploie('un animal', 'nom', 'Des animaux.'), isTrue);
      expect(emploie('l\'arbre', 'nom', 'Un arbre.'), isTrue);
      expect(emploie('un arbre', 'nom', 'L’arbre est là.'), isTrue);
      expect(emploie('éclatantes', 'adjectif', 'Il est éclatant.'), isTrue);
      expect(emploie('heureux', 'adjectif', 'Elle est heureuse.'), isTrue);
      expect(emploie('rondes', 'adjectif', 'Un rond.'), isTrue);
      expect(emploie('un arc-en-ciel', 'nom', 'Deux arcs-en-ciel.'), isTrue);
      expect(emploie('un arc-en-ciel', 'nom', 'Un arc dans le ciel.'), isFalse);
      expect(
        emploie('une pomme de terre', 'nom', 'Des pommes de terre.'),
        isTrue,
      );
      expect(emploie('tous', 'mot outil', 'Tout va bien.'), isFalse);
      expect(emploie('lorsque', 'mot outil', 'Lorsqu\'il vient.'), isTrue);
      expect(emploie('aujourd\'hui', 'mot outil', 'Aujourd’hui.'), isTrue);
      expect(emploie('la sœur', 'nom', 'Ma soeur.'), isTrue);
      expect(emploie('avec', 'mot outil', 'Un avecque.'), isFalse);
      const pouvoir = ['je peux', 'tu peux', 'il peut'];
      expect(emploie('pouvoir', 'verbe', 'Tu peux.', pouvoir), isTrue);
      expect(emploie('pouvoir', 'verbe', 'Il faut pouvoir.', pouvoir), isTrue);
      expect(emploie('pouvoir', 'verbe', 'La peur.', pouvoir), isFalse);
      expect(emploie('chanter', 'verbe', 'Nous chantons.'), isTrue);
      expect(
        emploie('se laver', 'verbe', 'Je me lave.', ['je me lave']),
        isTrue,
      );
    });
  });

  group('nouveaux champs', () {
    final lecon = LessonModel.fromJson(
      jsonSintraComplet(dateBilan: '2026-11-27'),
    );

    /// La même dictée telle qu'une 2.0.25 la connaît.
    Map<String, dynamic> vue2025({String ajoutee = '2026-11-23'}) {
      final json = jsonSintraComplet(ajoutee: ajoutee);
      for (final m in (json['dictee'] as Map)['mots'] as List) {
        (m as Map).remove('phrasesNoms');
      }
      return json;
    }

    final id = identifiantLeconSync('Français', lecon.titre);
    String enc(LessonModel l) => jsonEncode(l.toJson());

    test('aller-retour exact, mêmes clés de mémoire', () {
      final relue = LessonModel.fromJson(
        jsonDecode(enc(lecon)) as Map<String, dynamic>,
      );
      expect(enc(relue), enc(lecon));
      expect(relue.dictee!.dateBilan, '2026-11-27');
      expect(relue.dictee!.mots[18].phrasesNoms.last.pronom, 'ils');
      expect(clesDictee(relue.dictee!), clesDictee(dicteeSintra()));
      expect(
        enc(LessonModel.fromJson(vue2025())),
        isNot(anyOf(contains('dateBilan'), contains('phrasesNoms'))),
      );
      // Entrées abîmées : ignorées.
      final m = MotDictee.tryFromJson({
        'mot': 'pouvoir',
        'phrasesNoms': [3, {}, 'La fée peut.'],
      })!;
      expect(m.phrasesNoms.single.phrase, 'La fée peut.');
      expect(kPromptSystemeGeminiLecon, contains('"phrasesNoms"'));
      expect(kPromptSystemeGeminiLecon, contains('TOUS les mots de la liste'));
    });

    /// Document réécrit par une 2.0.25 : mêmes données sans les nouveaux champs.
    LeconSyncDistante ancien({String ajoutee = '2026-11-23'}) {
      final l = LessonModel.fromJson(vue2025(ajoutee: ajoutee));
      return LeconSyncDistante.tryFromFirestoreFields(id, {
        'matiere': 'Français',
        'json': '',
        'jsonDictee': jsonEncode(l.toJson()),
        'modifieLe': '2026-11-24T12:00:00.000Z',
        'supprimee': false,
        'schema': 2,
      })!;
    }

    ResultatFusionLecons fusion(LeconSyncDistante d, {LessonModel? locale}) =>
        fusionnerLecons(
          localesCustom: {
            'Français': [locale ?? lecon],
          },
          distantes: {id: d},
          suppressionsLocales: const {},
          titresBase: const {},
          maintenantIso: '2026-11-25T10:00:00.000Z',
        );

    test('synchro entre appareils à jour', () {
      final envoi = LeconSyncDistante(
        id: id,
        matiere: 'Français',
        lecon: lecon,
        modifieLe: '2026-11-24T10:00:00.000Z',
      ).toFirestoreFields();
      expect(envoi['schema'], 3);
      final relu = LeconSyncDistante.tryFromFirestoreFields(id, envoi)!;
      expect(relu.avantCalendrier, isFalse);
      expect(enc(relu.lecon!), enc(lecon));
      // Reçue par un appareil qui avait l'ancienne version.
      final r = fusion(relu, locale: LessonModel.fromJson(vue2025()));
      expect(enc(r.localesFusionnees['Français']!.single), enc(lecon));
      expect(r.aEnvoyer, isEmpty);
    });

    test('réécrite par une 2.0.25 : champs remis et renvoyés', () {
      expect(ancien().avantCalendrier, isTrue);
      final r = fusion(ancien());
      expect(enc(r.localesFusionnees['Français']!.single), enc(lecon));
      expect(r.aEnvoyer.single.lecon!.dictee!.dateBilan, '2026-11-27');
      expect(r.aEnvoyer.single.modifieLe, '2026-11-25T10:00:00.000Z');
      expect(r.modifieLocalement, isFalse);
    });

    test('autre feuille sous le même titre : l\'ancienne date n\'est pas '
        'reprise', () {
      final r = fusion(ancien(ajoutee: '2026-11-24'));
      final d = r.localesFusionnees['Français']!.single.dictee!;
      expect(d.dateBilan, isEmpty);
      expect(d.ajoutee, '2026-11-24');
    });

    test('rien à reprendre : aucun renvoi', () {
      final r = fusion(ancien(), locale: LessonModel.fromJson(vue2025()));
      expect(r.aEnvoyer, isEmpty);
    });

    test('sauvegarde puis restauration', () async {
      SharedPreferences.setMockInitialValues({
        'custom_lessons': jsonEncode({
          'Français': [lecon.toJson()],
        }),
      });
      final prefs = await SharedPreferences.getInstance();
      final texte = await sauvegardeActuelle(prefs);
      await prefs.clear();
      await appliquerSauvegarde(validerSauvegarde(texte), prefs);
      final relu = jsonDecode(prefs.getString('custom_lessons')!) as Map;
      expect(
        enc(
          LessonModel.fromJson(
            (relu['Français'] as List).single as Map<String, dynamic>,
          ),
        ),
        enc(lecon),
      );
    });
  });
}
