import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/logic/dictee_cahier_logic.dart';
import 'package:myapp/logic/accueil_logic.dart';
import 'package:myapp/logic/dictee_chemin.dart';
import 'package:myapp/logic/memoire.dart';
import 'package:myapp/models/lesson_model.dart';
import 'package:myapp/services/settings_service.dart';
import 'package:myapp/services/voix_base.dart';
import 'package:myapp/theme.dart';
import 'package:myapp/views/dictee_cahier_screen.dart';
import 'package:myapp/views/dictee_hub_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Voix implements Voix {
  final List<String> lus = [];
  @override
  Future<EtatVoix> verifier(String langue) async => EtatVoix.ok;
  @override
  Future<EtatVoix> dire(String t, String l, {bool lent = false}) async {
    lus.add(t);
    return EtatVoix.ok;
  }

  @override
  Future<void> arreter() async {}
}

const _phrases = ['Le chat dort.', 'Le chien joue.', 'Les oiseaux chantent.'];

const _dictee = DicteeModel(
  mots: [
    MotDictee(mot: 'le chat', categorie: 'nom'),
    MotDictee(mot: 'les oiseaux', categorie: 'nom'),
    MotDictee(mot: 'ces', categorie: 'mot', contexte: 'Ces chats dorment.'),
    MotDictee(mot: 'Le Chat', categorie: 'nom'), // doublon, écarté
  ],
  phrases: _phrases,
);

class _Suivi {
  final etoiles = <int>[];
  final rouges = <List<String>>[];
  final reprises = <RepriseDictee?>[];
  final finies = <List<String>>[];
}

Future<void> _ouvrir(
  WidgetTester tester,
  _Suivi suivi,
  _Voix voix, {
  ModeCahier mode = ModeCahier.motsDictes,
  RepriseDictee? reprise,
  bool surRoute = false,
}) async {
  SharedPreferences.setMockInitialValues({
    'reglage_sons': false,
    'reglage_vibrations': false,
  });
  await SettingsService().load();
  tester.view.physicalSize = const Size(900, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final ecran = DicteeCahierScreen(
    key: UniqueKey(),
    dictee: _dictee,
    titre: 'T',
    motsPieges: motsDeLaFeuille(_dictee),
    voix: voix,
    graine: 1,
    mode: mode,
    reprise: reprise,
    onReprise: suivi.reprises.add,
    onEtoile: suivi.etoiles.add,
    onRouges: (r, _) => suivi.rouges.add(r),
    onEtapeFinie: suivi.finies.add,
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(LaboColors.light),
      home: surRoute
          ? Builder(
              builder: (c) => Scaffold(
                body: ElevatedButton(
                  key: const Key('ouvrir'),
                  onPressed: () => Navigator.of(
                    c,
                  ).push(MaterialPageRoute<void>(builder: (_) => ecran)),
                  child: const Text('ouvrir'),
                ),
              ),
            )
          : ecran,
    ),
  );
  await tester.pumpAndSettle();
  if (surRoute) {
    await tester.tap(find.byKey(const Key('ouvrir')));
    await tester.pumpAndSettle();
  }
}

Future<void> _toucher(WidgetTester tester, String cle) async {
  final f = find.byKey(Key(cle));
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  group('le chemin : rien de verrouillé', () {
    test('toutes les étapes s\'ouvrent, sauf le bilan pas encore fabriqué', () {
      for (final e in EtapeChemin.values) {
        expect(peutOuvrir(e, _dictee), e != EtapeChemin.bilan, reason: e.name);
      }
    });

    test('ordre conseillé, mais sauter une étape ne bloque rien', () {
      expect(etapeConseillee({}, _dictee), EtapeChemin.decouvrir);
      expect(
        etapeConseillee({EtapeChemin.decouvrir}, _dictee),
        EtapeChemin.dicteeMots,
      );
      // Il a fait la 3 sans la 2 : la 2 reste conseillée, la 3 reste faite.
      expect(
        etapeConseillee({
          EtapeChemin.decouvrir,
          EtapeChemin.dicteePhrases,
        }, _dictee),
        EtapeChemin.dicteeMots,
      );
      // Sans bilan, après l'étape 3 reste la chasse (facultative), puis rien.
      final trois = {
        EtapeChemin.decouvrir,
        EtapeChemin.dicteeMots,
        EtapeChemin.dicteePhrases,
      };
      expect(etapeConseillee(trois, _dictee), EtapeChemin.chasse);
      expect(etapeConseillee({...trois, EtapeChemin.chasse}, _dictee), isNull);
      expect(EtapeChemin.chasse.facultative, isTrue);
      expect(EtapeChemin.dicteeMots.facultative, isFalse);
    });

    test('progression locale : écriture, lecture, texte abîmé', () {
      final json = ecrireChemin({
        EtapeChemin.dicteePhrases,
        EtapeChemin.decouvrir,
      });
      expect(lireChemin(json), {
        EtapeChemin.decouvrir,
        EtapeChemin.dicteePhrases,
      });
      expect(lireChemin('abîmé'), isEmpty);
      expect(lireChemin('["inconnue","chasse"]'), {EtapeChemin.chasse});
      expect(lireChemin(null), isEmpty);
    });

    test('chaque mode de séance correspond à une étape', () {
      expect(etapeDuMode(ModeCahier.decouverte), EtapeChemin.decouvrir);
      expect(etapeDuMode(ModeCahier.motsDictes), EtapeChemin.dicteeMots);
      expect(etapeDuMode(ModeCahier.complet), EtapeChemin.dicteePhrases);
    });
  });

  group('dictée de mots (logique)', () {
    test('mots de la feuille sans doublon, dans le désordre stable', () {
      final a = motsPourDicteeDeMots(_dictee, 'T');
      expect(a.length, 3);
      expect(
        [for (final m in motsPourDicteeDeMots(_dictee, 'T')) m.mot],
        [for (final m in a) m.mot],
      );
      expect(textesDuMode(_dictee, 'T', ModeCahier.decouverte), [
        'le chat',
        'les oiseaux',
        'ces',
      ]);
    });

    test('la voix dit le mot, puis sa petite phrase ; pas de relecture', () {
      final s = SeanceDicteeMots(motsDeLaFeuille(_dictee));
      expect(s.etape, EtapeCahier.dictee);
      expect(s.groupeDit, 'le chat');
      s.dicterSuivant();
      s.dicterSuivant();
      expect(s.groupeDit, 'ces. Ces chats dorment.');
      s.dicterSuivant();
      expect(s.etape, EtapeCahier.correction);
      expect(s.etoile1, isTrue);
    });

    test('un mot raté se touche d\'un coup et se recopie', () {
      final s = SeanceDicteeMots(motsDeLaFeuille(_dictee));
      s.dicterSuivant();
      s.dicterSuivant();
      s.dicterSuivant();
      s.basculerMot(1); // « chat » : tout « le chat » devient rouge
      expect(s.estRouge(0, 0), isTrue);
      s.phraseCorrectionSuivante();
      s.phraseCorrectionSuivante();
      s.phraseCorrectionSuivante();
      expect(s.etape, EtapeCahier.aReecrire);
      expect(s.aReecrire, ['le chat']);
      s.motReecrit();
      expect(s.correctionFaite, isTrue);
    });
  });

  group('sauvegarde et reprise (logique)', () {
    test('la séance en cours se retrouve exactement, texte compris', () {
      final s = SeanceCahier(motsPieges: const [], phrases: _phrases);
      s.dicterSuivant(); // groupe suivant ou phrase suivante
      while (s.phrase < 1) {
        s.dicterSuivant();
      }
      final json = s.repriseEnCours.ecrire(_phrases);
      final lue = RepriseDictee.lire(json, _phrases)!;
      final t = SeanceCahier(
        motsPieges: const [],
        phrases: _phrases,
        reprise: lue,
      );
      expect(t.etape, EtapeCahier.dictee);
      expect(t.phrase, s.phrase);
      expect(t.groupe, s.groupe);
      expect(t.ouEnEtait, 'à la phrase 2 sur 3');
    });

    test('correction en cours : mots rouges et phrase retrouvés', () {
      final s = SeanceCahier(motsPieges: const [], phrases: _phrases);
      while (s.etape == EtapeCahier.dictee) {
        s.dicterSuivant();
      }
      while (s.etape == EtapeCahier.relecture) {
        s.questionSuivante();
      }
      s.basculerMot(1);
      s.phraseCorrectionSuivante();
      final t = SeanceCahier(
        motsPieges: const [],
        phrases: _phrases,
        reprise: RepriseDictee.lire(
          s.repriseEnCours.ecrire(_phrases),
          _phrases,
        ),
      );
      expect(t.etape, EtapeCahier.correction);
      expect(t.phraseCorrection, 1);
      expect(t.estRouge(0, 1), isTrue);
      expect(t.rougesDuJour, s.rougesDuJour);
      expect(t.ouEnEtait, 'à la correction, à la phrase 2 sur 3');
    });

    test('anciennes reprises (sans séance en cours) toujours lues', () {
      final ancien = const RepriseDictee(phrase: 1).ecrire(_phrases);
      expect(RepriseDictee.lire(ancien, _phrases)!.etat, isNull);
      expect(
        RepriseDictee.lire(
          const RepriseDictee(phrase: 0).ecrire(_phrases),
          _phrases,
        ),
        isNull,
      );
      // Texte changé : oubliée, même avec une séance en cours.
      final s = SeanceCahier(motsPieges: const [], phrases: _phrases);
      expect(
        RepriseDictee.lire(s.repriseEnCours.ecrire(_phrases), ['Autre.']),
        isNull,
      );
    });

    test('clés de reprise distinctes par étape', () {
      expect(cleRepriseDictee('T'), 'dictee_reprise_T');
      expect(
        {
          cleRepriseDictee('T'),
          cleRepriseDictee('T', mode: ModeCahier.decouverte),
          cleRepriseDictee('T', mode: ModeCahier.motsDictes),
        }.length,
        3,
      );
    });
  });

  group('séance à l\'écran', () {
    testWidgets('dictée de mots : la voix dit le mot, correction, étape finie, '
        'aucune étoile ni mot rouge enregistré', (tester) async {
      final suivi = _Suivi();
      final voix = _Voix();
      await _ouvrir(tester, suivi, voix);
      await _toucher(tester, 'cahier_commencer');
      final mots = motsPourDicteeDeMots(_dictee, 'T');
      expect(voix.lus.last.startsWith(mots[0].mot), isTrue);
      for (var i = 1; i < mots.length; i++) {
        await _toucher(tester, 'cahier_suivant');
        expect(voix.lus.last.startsWith(mots[i].mot), isTrue);
      }
      await _toucher(tester, 'cahier_suivant');
      expect(find.byKey(const Key('cahier_relu')), findsNothing);
      expect(find.text('Mot 1 sur 3'), findsOneWidget);
      await _toucher(tester, 'cahier_puce_0'); // il rate le premier
      await _toucher(tester, 'cahier_phrase_suivante');
      await _toucher(tester, 'cahier_phrase_suivante');
      await _toucher(tester, 'cahier_phrase_suivante');
      expect(find.textContaining('2 fois'), findsWidgets);
      await _toucher(tester, 'cahier_reecrit');
      expect(suivi.finies.length, 1);
      expect(suivi.finies.single, [mots[0].mot.trim()]);
      expect(suivi.etoiles, isEmpty);
      expect(suivi.rouges, isEmpty);
      expect(suivi.reprises.last, isNull);
      expect(find.byKey(const Key('cahier_terminer')), findsOneWidget);
    });

    testWidgets('découverte : tous les mots, puis l\'étape est finie', (
      tester,
    ) async {
      final suivi = _Suivi();
      await _ouvrir(tester, suivi, _Voix(), mode: ModeCahier.decouverte);
      await _toucher(tester, 'cahier_commencer');
      var n = 0;
      while (find.byKey(const Key('cahier_vu')).evaluate().isNotEmpty) {
        await _toucher(tester, 'cahier_vu');
        await _toucher(tester, 'cahier_ecrit');
        await _toucher(tester, 'cahier_mot_ok');
        n++;
        if (n == 1) {
          // Sauvegarde à chaque pas : la découverte est retenue.
          expect(suivi.reprises.last!.etat!['indexMot'], 1);
        }
      }
      expect(n, 3);
      expect(suivi.finies.length, 1);
      expect(suivi.reprises.last, isNull);
    });

    testWidgets('sauvegarde à chaque pas, « Tu en étais à… », Je continue', (
      tester,
    ) async {
      final suivi = _Suivi();
      await _ouvrir(tester, suivi, _Voix(), mode: ModeCahier.complet);
      await _toucher(tester, 'cahier_commencer');
      final avant = suivi.reprises.length;
      // Mots difficiles : un pas = une sauvegarde.
      while (find.byKey(const Key('cahier_vu')).evaluate().isNotEmpty) {
        await _toucher(tester, 'cahier_vu');
        await _toucher(tester, 'cahier_ecrit');
        await _toucher(tester, 'cahier_mot_ok');
      }
      expect(suivi.reprises.length, greaterThan(avant));
      await _toucher(tester, 'cahier_suivant');
      final derniere = suivi.reprises.last!;
      expect(derniere.etat!['etape'], 'dictee');
      // Je rouvre avec cette reprise : « Tu en étais à… » et je continue.
      final json = derniere.ecrire(_phrases);
      await _ouvrir(
        tester,
        _Suivi(),
        _Voix(),
        mode: ModeCahier.complet,
        reprise: RepriseDictee.lire(json, _phrases),
      );
      expect(find.textContaining('Tu en étais'), findsOneWidget);
      expect(find.byKey(const Key('cahier_recommencer')), findsOneWidget);
      await _toucher(tester, 'cahier_commencer');
      expect(find.byKey(const Key('cahier_suivant')), findsOneWidget);
    });

    testWidgets('J\'arrête là en milieu de phrase : pause, la séance est '
        'retenue', (tester) async {
      final longue = [
        'Les petits oiseaux du jardin chantent, puis ils s\'envolent vers '
            'la grande forêt.',
        'Le chat dort.',
      ];
      expect(groupesDeMots(longue[0]).length, greaterThan(1));
      final suivi = _Suivi();
      SharedPreferences.setMockInitialValues({
        'reglage_sons': false,
        'reglage_vibrations': false,
      });
      await SettingsService().load();
      tester.view.physicalSize = const Size(900, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(LaboColors.light),
          home: Builder(
            builder: (c) => ElevatedButton(
              key: const Key('ouvrir'),
              onPressed: () => Navigator.of(c).push(
                MaterialPageRoute<void>(
                  builder: (_) => DicteeCahierScreen(
                    dictee: DicteeModel(mots: const [], phrases: longue),
                    titre: 'L',
                    motsPieges: const [],
                    voix: _Voix(),
                    graine: 1,
                    onReprise: suivi.reprises.add,
                    onEtoile: suivi.etoiles.add,
                    onRouges: (r, _) => suivi.rouges.add(r),
                  ),
                ),
              ),
              child: const Text('ouvrir'),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('ouvrir')));
      await tester.pumpAndSettle();
      await _toucher(tester, 'cahier_commencer');
      await _toucher(tester, 'cahier_arreter');
      expect(find.text('Tu arrêtes ?'), findsOneWidget);
      await _toucher(tester, 'cahier_confirmer_non');
      expect(find.text('Phrase 1 sur 2'), findsOneWidget);
      await _toucher(tester, 'cahier_suivant'); // 2e groupe, toujours phrase 1
      await _toucher(tester, 'cahier_arreter');
      expect(find.text('Tu arrêtes ?'), findsOneWidget);
      await _toucher(tester, 'cahier_confirmer_oui');
      expect(find.byKey(const Key('ouvrir')), findsOneWidget);
      final r = suivi.reprises.last!;
      expect(r.etat!['etape'], 'dictee');
      expect(r.etat!['groupe'], 1);
      expect(suivi.etoiles, isEmpty);
    });

    testWidgets('bouton retour : « Tu arrêtes ? » puis retient et quitte', (
      tester,
    ) async {
      final suivi = _Suivi();
      await _ouvrir(
        tester,
        suivi,
        _Voix(),
        mode: ModeCahier.complet,
        surRoute: true,
      );
      // Rien d'avancé avant « C'est parti » : on quitte sans question.
      await _toucher(tester, 'cahier_commencer');
      while (find.byKey(const Key('cahier_vu')).evaluate().isNotEmpty) {
        await _toucher(tester, 'cahier_vu');
        await _toucher(tester, 'cahier_ecrit');
        await _toucher(tester, 'cahier_mot_ok');
      }
      await _toucher(tester, 'cahier_suivant');
      final navigateur = tester.state<NavigatorState>(find.byType(Navigator));
      await navigateur.maybePop();
      await tester.pumpAndSettle();
      expect(find.text('Tu arrêtes ?'), findsOneWidget);
      expect(find.textContaining('Je retiens où tu en es'), findsOneWidget);
      // « Je continue » : on reste.
      await _toucher(tester, 'cahier_confirmer_non');
      expect(find.byKey(const Key('cahier_suivant')), findsOneWidget);
      // « Oui, j'arrête » : on quitte, la reprise est gardée.
      await navigateur.maybePop();
      await tester.pumpAndSettle();
      await _toucher(tester, 'cahier_confirmer_oui');
      expect(find.byKey(const Key('ouvrir')), findsOneWidget);
      expect(suivi.reprises.last!.etat!['etape'], 'dictee');
    });

    testWidgets('quitter pendant une correction partielle garde la reprise', (
      tester,
    ) async {
      final suivi = _Suivi();
      await _ouvrir(
        tester,
        suivi,
        _Voix(),
        mode: ModeCahier.motsDictes,
        surRoute: true,
      );
      await _toucher(tester, 'cahier_commencer');
      await _toucher(tester, 'cahier_arreter'); // fin du mot 1 : on corrige
      await _toucher(tester, 'cahier_confirmer_oui');
      expect(find.text('Mot 1 sur 3'), findsOneWidget);
      final navigateur = tester.state<NavigatorState>(find.byType(Navigator));
      await navigateur.maybePop();
      await tester.pumpAndSettle();
      await _toucher(tester, 'cahier_confirmer_oui');
      final r = suivi.reprises.last!;
      expect(r.etat!['etape'], 'correction');
      expect(r.etat!['fin'], 1);
    });
  });

  group('page de la dictée : le chemin', () {
    testWidgets('toutes les étapes se touchent, le bilan dit bientôt', (
      tester,
    ) async {
      final lancees = <EtapeChemin>[];
      tester.view.physicalSize = const Size(900, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(LaboColors.light),
          home: DicteeHubScreen(
            lecon: const LeconRef(
              'Français',
              LessonModel(
                titre: 'T',
                astuces: [],
                exercices: [],
                quiz: [],
                dictee: _dictee,
              ),
            ),
            etoiles: () => const [false, false, false],
            memoire: Memoire.new,
            vus: () => const {},
            lancer: (_) async {},
            lancerCahier: () async {},
            lancerEtape: (e) async => lancees.add(e),
            cheminFait: () => {EtapeChemin.dicteePhrases},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chemin_titre')), findsOneWidget);
      // La 3 est faite, la 1 est conseillée : mais on ouvre la 2 sans souci.
      await _toucher(tester, 'etape_dicteeMots');
      await _toucher(tester, 'etape_dicteePhrases');
      await _toucher(tester, 'etape_decouvrir');
      await _toucher(tester, 'etape_bilan'); // pas encore : rien ne se passe
      expect(lancees, [
        EtapeChemin.dicteeMots,
        EtapeChemin.dicteePhrases,
        EtapeChemin.decouvrir,
      ]);
      expect(find.textContaining('Bientôt'), findsOneWidget);
    });
  });
}
