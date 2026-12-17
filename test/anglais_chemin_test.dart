import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/logic/anglais_cahier_logic.dart';
import 'package:myapp/logic/anglais_fautes_logic.dart';
import 'package:myapp/logic/dictee_cahier_logic.dart';
import 'package:myapp/logic/dictee_chemin.dart';
import 'package:myapp/models/lesson_model.dart';
import 'package:myapp/services/settings_service.dart';
import 'package:myapp/services/voix_base.dart';
import 'package:myapp/theme.dart';
import 'package:myapp/views/dictee_cahier_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _VoixAbsente implements Voix {
  @override
  Future<EtatVoix> verifier(String langue) async => EtatVoix.pasDeVoix;

  @override
  Future<EtatVoix> dire(
    String texte,
    String langue, {
    bool lent = false,
  }) async => EtatVoix.pasDeVoix;

  @override
  Future<void> arreter() async {}
}

const _mots = [
  MotDictee(mot: 'a bus', categorie: 'nom', traduction: 'un bus', emoji: '🚌'),
  MotDictee(
    mot: 'a train',
    categorie: 'nom',
    traduction: 'un train',
    emoji: '🚆',
  ),
  MotDictee(mot: 'a boat', categorie: 'nom', traduction: 'un bateau'),
  MotDictee(mot: 'a taxi', categorie: 'nom', traduction: 'un taxi'),
];
const _dictee = DicteeModel(regle: 'Les transports', langue: 'en', mots: _mots);

void main() {
  group('English : apprendre', () {
    test('les mots à apprendre : ceux de la liste, sans doublon', () {
      final d = DicteeModel(
        langue: 'en',
        mots: [..._mots, const MotDictee(mot: 'A bus', categorie: 'nom')],
      );
      expect(motsAApprendre(d).map((m) => m.mot), [
        'a bus',
        'a train',
        'a boat',
        'a taxi',
      ]);
      final s = seanceApprendre(_dictee);
      expect(s.etape, EtapeCahier.mots);
      expect(s.motsPieges, hasLength(4));
      for (var i = 0; i < 4; i++) {
        s.repondreMot(juste: true);
      }
      expect(s.etape, EtapeCahier.fin);
    });

    test('la reprise de l\'étape apprendre retrouve le mot', () {
      final s = seanceApprendre(_dictee)
        ..repondreMot(juste: true)
        ..repondreMot(juste: false);
      final textes = textesAnglais(_dictee, 1, apprendre: true);
      final json = s.repriseEnCours.ecrire(textes);
      final r = RepriseDictee.lire(json, textes)!;
      final suite = seanceApprendre(_dictee, reprise: r);
      expect(suite.etape, EtapeCahier.mots);
      expect(suite.indexMot, 2);
      expect(suite.motsRates, ['a train']);
      // La liste change : la reprise est oubliée.
      expect(
        RepriseDictee.lire(json, ['a bus', 'a car']),
        isNull,
      );
    });
  });

  group('English : écrire, langue de l\'erreur, reprise', () {
    test('un mot raté garde la langue dans laquelle il a été écrit', () {
      final q = composerAnglais(_dictee, Random(3));
      final s = SeanceAnglais(q);
      for (var i = 0; i < q.length; i++) {
        s.motEcrit();
      }
      for (var i = 0; i < q.length; i++) {
        s.basculerEntree(i);
      }
      for (var i = 0; i < q.length; i++) {
        final attendu = q[i].versAnglais ? q[i].mot.mot : q[i].mot.traduction;
        expect(s.rouges, contains(attendu), reason: 'mot $i');
      }
      expect(q.any((x) => !x.versAnglais), isTrue);
      expect(q.any((x) => x.versAnglais), isTrue);
    });

    test('la séance reprend exactement là (mot, rouges, correction)', () {
      final q = composerAnglais(_dictee, Random(5));
      final textes = textesAnglais(_dictee, 5, apprendre: false);
      expect(textes, [for (final x in q) x.ecrit]);
      final s = SeanceAnglais(q)
        ..motEcrit()
        ..motEcrit();
      var r = RepriseDictee.lire(s.repriseEnCours.ecrire(textes), textes)!;
      var t = SeanceAnglais(q, reprise: r);
      expect(t.etape, EtapeCahier.dictee);
      expect(t.phrase, 2);
      expect(t.ouEnEtait, 'au mot 3 sur 4');

      t.motEcrit();
      t.motEcrit();
      expect(t.etape, EtapeCahier.correction);
      t.basculerEntree(1);
      r = RepriseDictee.lire(t.repriseEnCours.ecrire(textes), textes)!;
      t = SeanceAnglais(q, reprise: r);
      expect(t.etape, EtapeCahier.correction);
      expect(t.entreeRouge(1), isTrue);
      expect(t.entreeRouge(0), isFalse);
      t.correctionTerminee();
      expect(t.etape, EtapeCahier.aReecrire);
      r = RepriseDictee.lire(t.repriseEnCours.ecrire(textes), textes)!;
      t = SeanceAnglais(q, reprise: r);
      expect(t.etape, EtapeCahier.aReecrire);
      expect(t.motAReecrire.toLowerCase(), q[1].ecrit.toLowerCase());
    });

    test('J\'arrête là met en pause : jamais de fin de phrase', () {
      final s = SeanceAnglais(composerAnglais(_dictee, Random(1)));
      expect(s.peutArreter, isFalse);
      expect(s.peutPauser, isTrue);
    });

    test('l\'ordre des mots est le même à chaque séance (même titre)', () {
      final a = textesAnglais(_dictee, graineStable('Les transports'),
          apprendre: false);
      final b = textesAnglais(_dictee, graineStable('Les transports'),
          apprendre: false);
      expect(a, b);
    });

    test('textesDuMode d\'une dictée anglaise (apprendre / écrire)', () {
      expect(
        textesDuMode(_dictee, 'T', ModeCahier.decouverte),
        ['a bus', 'a train', 'a boat', 'a taxi'],
      );
      expect(
        textesDuMode(_dictee, 'T', ModeCahier.complet),
        textesAnglais(_dictee, graineStable('T'), apprendre: false),
      );
    });
  });

  group('English : mots ratés révisés dans leur langue', () {
    test('mot anglais raté : orthographe anglaise', () {
      final t = miniChasseRougeAnglais(_mots, 'a bus', seed: 2)!;
      expect(t.fautes.single.correct, 'a bus');
      expect(t.fautes.single.type, tAnglais);
    });

    test('mot français raté : orthographe française, jamais anglaise', () {
      const mots = [
        MotDictee(mot: 'horses', categorie: 'nom', traduction: 'des chevaux'),
        MotDictee(mot: 'a bus', categorie: 'nom', traduction: 'un bus'),
      ];
      final t = miniChasseRougeAnglais(mots, 'des chevaux', seed: 2);
      expect(t, isNotNull, reason: 'une faute française sûre existe');
      final f = t!.fautes.single;
      expect(f.type, isNot(tAnglais));
      expect(f.correct, 'chevaux');
      expect(f.fautif, 'chevaus');
      // Un mot français sans faute sûre est laissé de côté (jamais d'anglais).
      expect(miniChasseRougeAnglais(mots, 'un bus', seed: 2), isNull);
    });

    test('mot retiré de la liste : rien', () {
      expect(miniChasseRougeAnglais(_mots, 'a plane'), isNull);
      expect(miniChasseRougeAnglais(_mots, 'un avion'), isNull);
    });
  });

  group('English : le chemin', () {
    test('conseillé : apprendre, écrire, puis la chasse facultative', () {
      expect(etapeConseilleeAnglais({}), EtapeChemin.apprendre);
      expect(
        etapeConseilleeAnglais({EtapeChemin.apprendre}),
        EtapeChemin.ecrire,
      );
      expect(
        etapeConseilleeAnglais({EtapeChemin.ecrire}),
        EtapeChemin.apprendre,
        reason: 'rien n\'est verrouillé : on conseille ce qui manque',
      );
      expect(
        etapeConseilleeAnglais({EtapeChemin.apprendre, EtapeChemin.ecrire}),
        EtapeChemin.chasse,
      );
      expect(
        etapeConseilleeAnglais({
          EtapeChemin.apprendre,
          EtapeChemin.ecrire,
          EtapeChemin.chasse,
        }),
        isNull,
      );
      expect(EtapeChemin.chasse.facultative, isTrue);
      for (final e in kCheminAnglais) {
        expect(peutOuvrir(e, null), isTrue);
      }
    });

    test('la progression s\'enregistre et se relit', () {
      final json = ecrireChemin({EtapeChemin.apprendre, EtapeChemin.ecrire});
      expect(lireChemin(json), {EtapeChemin.apprendre, EtapeChemin.ecrire});
    });
  });

  group('English : écrans', () {
    Future<void> monter(
      WidgetTester tester, {
      required ModeCahier mode,
      RepriseDictee? reprise,
      void Function(RepriseDictee?)? onReprise,
      List<String>? finies,
    }) async {
      SharedPreferences.setMockInitialValues({
        'reglage_sons': false,
        'reglage_vibrations': false,
      });
      await SettingsService().load();
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(LaboColors.light),
          home: Builder(
            builder: (c) => Scaffold(
              body: ElevatedButton(
                key: const Key('ouvrir'),
                onPressed: () => Navigator.of(c).push(
                  MaterialPageRoute(
                    builder: (_) => DicteeCahierScreen(
                      dictee: _dictee,
                      titre: 'Les transports',
                      mode: mode,
                      motsPieges: const [],
                      voix: _VoixAbsente(),
                      onEtoile: (_) {},
                      onRouges: (_, _) {},
                      reprise: reprise,
                      onReprise: onReprise,
                      onEtapeFinie: (_) => finies?.add(mode.name),
                    ),
                  ),
                ),
                child: const Text('ouvrir'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('ouvrir')));
      await tester.pumpAndSettle();
    }

    Future<void> appui(WidgetTester tester, String cle) async {
      await tester.tap(find.byKey(Key(cle)));
      await tester.pumpAndSettle();
    }

    testWidgets('apprendre : regarder, cacher, écrire, vérifier', (tester) async {
      final finies = <String>[];
      await monter(tester, mode: ModeCahier.decouverte, finies: finies);
      await appui(tester, 'cahier_commencer');
      for (var i = 0; i < 4; i++) {
        expect(find.textContaining('Mot ${i + 1} sur 4'), findsOneWidget);
        // Je regarde : le mot anglais, son emoji ou sa traduction.
        expect(find.byKey(const Key('cahier_mot_affiche')), findsOneWidget);
        expect(find.byKey(const Key('cahier_traduction')), findsOneWidget);
        await appui(tester, 'cahier_vu');
        // Je cache : le mot n'est plus affiché.
        expect(find.byKey(const Key('cahier_mot_cache')), findsOneWidget);
        expect(find.byKey(const Key('cahier_mot_affiche')), findsNothing);
        await appui(tester, 'cahier_ecrit');
        // Je vérifie.
        expect(find.byKey(const Key('cahier_mot_affiche')), findsOneWidget);
        await appui(tester, i == 1 ? 'cahier_mot_ko' : 'cahier_mot_ok');
      }
      expect(find.textContaining('appris tous les mots'), findsOneWidget);
      expect(find.byKey(const Key('cahier_etoile_1')), findsNothing);
      expect(finies, ['decouverte']);
    });

    testWidgets('écrire : sauvegarde à chaque pas, reprise, retour demandé', (
      tester,
    ) async {
      final sauvees = <RepriseDictee?>[];
      await monter(tester, mode: ModeCahier.complet, onReprise: sauvees.add);
      await appui(tester, 'cahier_commencer');
      expect(sauvees, isEmpty, reason: 'rien tant qu\'il n\'a pas avancé');
      await appui(tester, 'cahier_suivant');
      expect(sauvees.last?.etat?['phrase'], 1);

      // Retour : la fenêtre « Tu arrêtes ? » retient où il en est.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Tu arrêtes ?'), findsOneWidget);
      await appui(tester, 'cahier_confirmer_non');
      expect(find.byKey(const Key('cahier_suivant')), findsOneWidget);

      await appui(tester, 'cahier_arreter');
      expect(find.text('Tu arrêtes ?'), findsOneWidget);
      await appui(tester, 'cahier_confirmer_oui');
      expect(find.byKey(const Key('ouvrir')), findsOneWidget);
      final reprise = sauvees.last!;
      expect(reprise.etat?['phrase'], 1);

      // Plus tard : « Tu en étais à… » puis « Je continue ».
      final textes = textesAnglais(
        _dictee,
        graineStable('Les transports'),
        apprendre: false,
      );
      final relue = RepriseDictee.lire(reprise.ecrire(textes), textes)!;
      await monter(tester, mode: ModeCahier.complet, reprise: relue);
      expect(find.textContaining('Tu en étais au mot 2 sur 4'), findsOneWidget);
      expect(find.byKey(const Key('cahier_recommencer')), findsOneWidget);
      await appui(tester, 'cahier_commencer');
      expect(find.textContaining('Mot 2 sur 4'), findsOneWidget);
    });

    testWidgets('tout recommencer : au premier mot', (tester) async {
      final sauvees = <RepriseDictee?>[];
      final textes = textesAnglais(
        _dictee,
        graineStable('Les transports'),
        apprendre: false,
      );
      final s = SeanceAnglais(
        composerAnglais(_dictee, Random(graineStable('Les transports'))),
      )..motEcrit();
      final relue = RepriseDictee.lire(
        s.repriseEnCours.ecrire(textes),
        textes,
      )!;
      await monter(
        tester,
        mode: ModeCahier.complet,
        reprise: relue,
        onReprise: sauvees.add,
      );
      await appui(tester, 'cahier_recommencer');
      await appui(tester, 'cahier_confirmer_oui');
      expect(sauvees.last, isNull);
      await appui(tester, 'cahier_commencer');
      expect(find.textContaining('Mot 1 sur 4'), findsOneWidget);
    });
  });
}
