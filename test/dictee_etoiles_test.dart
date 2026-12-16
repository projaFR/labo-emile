import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/logic/dictee_chemin.dart';
import 'package:myapp/logic/dictee_medailles_logic.dart';
import 'package:myapp/logic/dictee_suivi.dart';
import 'package:myapp/logic/dictee_sync_logic.dart';
import 'package:myapp/logic/memoire.dart';
import 'package:myapp/logic/sync_logic.dart';
import 'package:myapp/models/lesson_model.dart';
import 'package:myapp/services/dictee_donnees_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dictee_exemple.dart';

SuiviDictee _suivi({
  List<bool> e = const [false, false, false, false],
  bool chasse = false,
  bool zero = false,
  bool retour = false,
}) {
  var s = SuiviDictee(etoiles: e);
  if (chasse) s = s.avecChasse('2026-12-10');
  if (zero) s = s.avecBilanSansFaute('2026-12-12');
  if (retour) {
    s = s
        .avecRetour(1, const RetourMots(hote: 'B', mots: ['a', 'b'], ok: {'a', 'b'}))
        .avecRetour(2, const RetourMots(hote: 'C', mots: ['c'], ok: {'c'}));
  }
  return s;
}

Set<MedailleDictee> _m(SuiviDictee s, [MedaillesDictee? acq]) =>
    medaillesMeriteesFr(s, acquises: acq ?? const MedaillesDictee());

const _t = [true, true, true, false];
const _tout = [true, true, true, true];

DicteeModel _dictee(List<String> mots, String ajoutee) => DicteeModel(
  ajoutee: ajoutee,
  mots: [for (final m in mots) MotDictee(mot: m, categorie: 'nom')],
);

String _lecons(Map<String, DicteeModel> ds) => jsonEncode({
  'Français': [
    for (final e in ds.entries)
      LessonModel(
        titre: e.key,
        astuces: const [],
        exercices: const [],
        quiz: const [],
        dictee: e.value,
      ).toJson(),
  ],
});

ProgressionSync _prog({
  Map<String, List<bool>> etoiles = const {},
  DonneesDictees dictees = const DonneesDictees(),
}) => ProgressionSync(
  diamants: 5,
  diamantsModifieLe: '2026-12-10T10:00:00.000Z',
  etoiles: etoiles,
  cartesDiamant: const {},
  seanceVus: const {},
  memoireJson: Memoire().toJsonString(),
  dictees: dictees,
);

void main() {
  group('médailles en échelle (français)', () {
    test('rien sans étoiles ; Bronze = 3 premières étapes', () {
      expect(_m(_suivi()), isEmpty);
      expect(_m(_suivi(e: [true, true, false, false])), isEmpty);
      expect(_m(_suivi(e: _t)), {MedailleDictee.bronze});
    });
    test('la chasse seule ne donne rien ; le bilan seul non plus', () {
      expect(_m(_suivi(chasse: true)), isEmpty);
      expect(_m(_suivi(e: _t, chasse: true)), {MedailleDictee.bronze});
    });
    test('Argent = Bronze + chasse + bilan', () {
      expect(_m(_suivi(e: _tout)), {MedailleDictee.bronze});
      expect(_m(_suivi(e: _tout, chasse: true)), {
        MedailleDictee.bronze,
        MedailleDictee.argent,
      });
    });
    test('Or demande l\'Argent ; un bilan sans faute sans chasse attend', () {
      expect(_m(_suivi(e: _tout, zero: true)), {MedailleDictee.bronze});
      final s = _suivi(e: _tout, chasse: true, zero: true);
      expect(_m(s), {
        MedailleDictee.bronze,
        MedailleDictee.argent,
        MedailleDictee.or,
      });
    });
    test('Diamant = Or + mots de retour ; sans l\'Or il est « prêt »', () {
      final sansOr = _suivi(e: _tout, chasse: true, retour: true);
      expect(_m(sansOr).contains(MedailleDictee.diamant), isFalse);
      expect(diamantPret(sansOr, const MedaillesDictee()), isTrue);
      final avecOr = _suivi(e: _tout, chasse: true, zero: true, retour: true);
      expect(_m(avecOr).contains(MedailleDictee.diamant), isTrue);
      // Une fois l'Or gagné plus tard, le diamant « prêt » se débloque.
      final acq = const MedaillesDictee().avec(_m(sansOr), '2026-12-10');
      expect(acq.a(MedailleDictee.diamant), isFalse);
      final suite = _suivi(e: _tout, chasse: true, zero: true, retour: true);
      expect(_m(suite, acq).contains(MedailleDictee.diamant), isTrue);
    });
    test('une médaille déjà gagnée n\'est jamais retirée ni bloquée', () {
      const acq = MedaillesDictee({
        MedailleDictee.bronze: kDejaFaite,
        MedailleDictee.argent: '2026-12-01',
      });
      // Étoiles toutes à zéro (anciennes étoiles converties) : tout reste.
      expect(_m(_suivi(), acq), {MedailleDictee.bronze, MedailleDictee.argent});
      final avant = acq;
      final apres = acq.avec(_m(_suivi()), '2026-12-16');
      expect(apres.obtenues, avant.obtenues);
      // Bronze « déjà faite » permet de continuer l'échelle.
      expect(
        _m(_suivi(e: [false, false, false, true], chasse: true, zero: true),
            const MedaillesDictee({MedailleDictee.bronze: kDejaFaite})),
        containsAll([MedailleDictee.argent, MedailleDictee.or]),
      );
    });
  });

  group('mots de retour', () {
    final mots = [for (var i = 0; i < 12; i++) 'le mot$i'];
    test('choix stable, 5 puis 3 mots, rouges d\'abord, sans doublon', () {
      List<String> choix(int n, {Set<String> ex = const {}}) =>
          choisirMotsRetour(
            titreSource: 'A',
            mots: mots,
            rouges: {'mot3', 'le mot7 énorme'},
            combien: n,
            exclus: ex,
          );
      final a = choix(5);
      expect(a, choix(5));
      expect(a.length, 5);
      expect(a.take(2).toSet(), {'le mot3', 'le mot7'});
      final b = choix(3, ex: {for (final m in a) RetourMots.cle(m)});
      expect(b.length, 3);
      expect(b.toSet().intersection(a.toSet()), isEmpty);
    });
    test('dictée sans mot rouge : on prend sa liste', () {
      final a = choisirMotsRetour(
        titreSource: 'A',
        mots: mots,
        rouges: const {},
        combien: 5,
      );
      expect(a.length, 5);
    });
    final ordre = ordreDictees([
      ('C', '2026-12-14'),
      ('A', '2026-12-01'),
      ('B', '2026-12-07'),
    ]);
    test('ordre par date d\'ajout', () => expect(ordre, ['A', 'B', 'C']));

    List<RappelPrevu> plan(
      String hote,
      List<String> o,
      Map<String, SuiviDictee> suivis,
    ) => planRetour(
      hote: hote,
      ordre: o,
      suiviDe: (t) => suivis[t] ?? SuiviDictee(),
      motsDe: (t) => mots,
      rougesDe: (t) => const {},
    );

    test('première dictée : rien à rappeler', () {
      expect(plan('A', ordre, {}), isEmpty);
    });
    test('la suivante : 5 mots ; deux plus tard : 3 mots en plus', () {
      final p = plan('B', ordre, {});
      expect(p.length, 1);
      expect(p.single.source, 'A');
      expect(p.single.retour.mots.length, 5);
      final p2 = plan('C', ordre, {});
      expect(p2.map((x) => x.rang), [1, 2]);
      expect(p2[0].source, 'B');
      expect(p2[1].source, 'A');
      expect(p2[1].retour.mots.length, 3);
    });
    test('un choix mémorisé est repris tel quel, jamais redonné à une autre', () {
      final p = plan('B', ordre, {});
      final memo = {'A': SuiviDictee().avecRetour(1, p.single.retour)};
      final encore = plan('B', ordre, memo);
      expect(encore.single.retour.mots, p.single.retour.mots);
      expect(encore.single.nouveau, isFalse);
      // Une autre dictée n'hérite pas du rappel de rang 1 déjà donné à B.
      expect(plan('C', ['A', 'C'], memo).where((x) => x.source == 'A'), isEmpty);
    });
    test('dictée précédente supprimée : la voisine existante prend la place', () {
      final p = plan('C', ['A', 'C'], {});
      expect(p.single.source, 'A');
      expect(p.single.rang, 1);
    });
    test('mots rappelés insérés dans la feuille de l\'hôte, sans doublon', () {
      final hote = _dictee(['les ruines', 'le mot1'], '2026-12-07');
      final src = _dictee(['le mot1', 'le mot2', 'le mot3'], '2026-12-01');
      final plan1 = [
        const RappelPrevu(
          'A',
          1,
          RetourMots(hote: 'B', mots: ['le mot1', 'le mot2', 'le mot3']),
        ),
      ];
      final ms = motsDeRappel(plan1, (t) => src, hote);
      expect(ms.map((m) => m.mot), ['le mot2', 'le mot3']);
    });
  });

  group('fusion et conversion (synchro)', () {
    test('appareil 2.0.42 qui réécrit le document : rien de perdu pour le local', () {
      final nouveau = DonneesDictees(
        convertieLe: '2026-12-01T00:00:00.000Z',
        convertieEtoilesLe: '2026-12-16T00:00:00.000Z',
        suivi: {'A': _suivi(e: _t, chasse: true, retour: true)},
        medailles: const {
          'A': MedaillesDictee({MedailleDictee.bronze: '2026-12-10'}),
        },
      );
      // Ce que relit puis réécrit une 2.0.42 : mêmes lectures, mais elle ne
      // connaît ni `suivi` ni le marqueur v3.
      final json = Map<String, dynamic>.from(nouveau.toJson())
        ..remove('suivi')
        ..remove('convertieEtoilesLe');
      final reecrit = DonneesDictees.tryFromJson(json);
      expect(reecrit.suivi, isEmpty);
      expect(reecrit.medailles['A']!.a(MedailleDictee.bronze), isTrue);
      // L'appareil neuf (stockage local) refusionne : tout revient.
      final refus = DonneesDictees.fusionner(nouveau, reecrit);
      expect(refus.suivi['A'], nouveau.suivi['A']);
      expect(refus.convertieEtoilesLe, nouveau.convertieEtoilesLe);
      // Commutative et idempotente.
      expect(
        jsonEncode(DonneesDictees.fusionner(reecrit, nouveau).toJson()),
        jsonEncode(refus.toJson()),
      );
      expect(
        jsonEncode(DonneesDictees.fusionner(refus, refus).toJson()),
        jsonEncode(refus.toJson()),
      );
    });
    test('2.0.42 lit le document 2.0.47 : champs inconnus ignorés, 3 emplacements', () {
      final doc = _prog(
        etoiles: {'A': [false, false, false]},
        dictees: DonneesDictees(suivi: {'A': _suivi(e: _tout)}),
      ).toJsonString();
      final m = jsonDecode(doc) as Map;
      expect((m['etoiles'] as Map)['A'], hasLength(3));
      expect(((m['dictees'] as Map)['suivi'] as Map)['A'], isNotNull);
      // Relu comme le fait le code de 2.0.42 (même classe, mêmes champs lus).
      final relu = ProgressionSync.tryFromJsonString(doc)!;
      expect(relu.etoiles['A'], [false, false, false]);
    });
    test('fusion : étoiles en « ou », jours en union, retours réunis', () {
      final a = _suivi(e: [true, false, false, false], chasse: true);
      final b = _suivi(e: [false, true, true, false], zero: true);
      final f = a.fusion(b);
      expect(f.etoiles, [true, true, true, false]);
      expect(f.chasseReussie, isTrue);
      expect(f.bilanSansFaute, isNotEmpty);
      final r1 = SuiviDictee().avecRetour(
        1,
        const RetourMots(hote: 'B', mots: ['x', 'y'], ok: {'x'}),
      );
      final r2 = SuiviDictee().avecRetour(
        1,
        const RetourMots(hote: 'B', mots: ['x', 'y'], ok: {'y'}),
      );
      expect(r1.fusion(r2).retour[1]!.complet, isTrue);
      expect(r1.fusion(r2), r2.fusion(r1));
    });
    test('conversion en mémoire : une seule fois, idempotente, sans retirer', () {
      final ancien = _prog(
        etoiles: {
          'A': [true, true, true],
          'B': [true, false, false],
        },
        dictees: DonneesDictees(
          convertieLe: '2026-12-01T00:00:00.000Z',
          medailles: const {
            'A': MedaillesDictee({MedailleDictee.bronze: '2026-12-10'}),
            'C': MedaillesDictee({MedailleDictee.bronze: kDejaFaite}),
          },
        ),
      );
      final c1 = convertirProgressionEtoiles(
        ancien,
        {'A', 'B', 'C'},
        '2026-12-16T00:00:00.000Z',
      );
      expect(c1.etoiles['A'], [false, false, false]);
      final a = c1.dictees.suivi['A']!;
      expect(a.etoiles, [false, false, true, false]);
      expect(a.chasseReussie, isTrue);
      // B : seule « dictée écrite », non terminée : pas d'étoile.
      expect(c1.dictees.suivi['B'], isNull);
      // C : Bronze « déjà faite » conservé, rien d'inventé.
      expect(c1.dictees.suivi['C'], isNull);
      expect(c1.dictees.medailles['C']!.bronzeDejaFaite, isTrue);
      final c2 = convertirProgressionEtoiles(c1, {'A', 'B', 'C'}, 'plus tard');
      expect(identical(c2, c1), isTrue);
      expect(c2.dictees.convertieEtoilesLe, '2026-12-16T00:00:00.000Z');
    });
    test('fusionnerProgression : vieilles étoiles d\'une 2.0.42 reconverties sans perte', () {
      final locale = _prog(
        dictees: DonneesDictees(
          convertieLe: '2026-12-01T00:00:00.000Z',
          convertieEtoilesLe: '2026-12-15T00:00:00.000Z',
          suivi: {'A': _suivi(e: [true, true, false, false])},
        ),
      );
      // La 2.0.42 renvoie une étoile « correction faite » gagnée de son côté,
      // sans `suivi` ni marqueur v3.
      final distante = _prog(
        etoiles: {'A': [true, true, false]},
        dictees: DonneesDictees(convertieLe: '2026-12-01T00:00:00.000Z'),
      );
      final lecon = LessonModel(
        titre: 'A',
        astuces: const [],
        exercices: const [],
        quiz: const [],
        dictee: _dictee(['x'], '2026-12-01'),
      );
      final r = fusionnerProgression(
        locale,
        distante,
        titresLecons: {'A'},
        lecons: [lecon],
      );
      final s = r.fusionnee.dictees.suivi['A']!;
      expect(s.etoiles, [true, true, true, false]);
      expect(r.fusionnee.etoiles['A'], [false, false, false]);
      expect(r.fusionnee.dictees.convertieEtoilesLe, '2026-12-15T00:00:00.000Z');
      // Refaite avec le résultat : plus rien ne change.
      final r2 = fusionnerProgression(
        r.fusionnee,
        r.fusionnee,
        titresLecons: {'A'},
        lecons: [lecon],
      );
      expect(r2.fusionnee.toJsonString(), r.fusionnee.toJsonString());
    });
  });

  group('conversion locale (stockage)', () {
    test('une seule fois, avec le chemin ; Argent/Or/Diamant gardés', () async {
      final titre = kTitreSintra;
      SharedPreferences.setMockInitialValues({
        'custom_lessons': _lecons({titre: _dictee(['a', 'b'], '2026-12-01')}),
        'dictee_conversion_v2': '2026-12-01T00:00:00.000Z',
        'dictee_conversion_en_v1': '2026-12-01T00:00:00.000Z',
        '${titre}_star_train': true,
        '${titre}_star_quiz': true,
        cleCheminDictee(titre): ecrireChemin({
          EtapeChemin.decouvrir,
          EtapeChemin.dicteeMots,
        }),
        cleMedaillesDictee(titre): const MedaillesDictee({
          MedailleDictee.bronze: '2026-12-05',
          MedailleDictee.argent: '2026-12-06',
          MedailleDictee.or: '2026-12-07',
          MedailleDictee.diamant: '2026-12-08',
        }).ecrire(),
      });
      final prefs = await SharedPreferences.getInstance();
      expect(await convertirDicteesSiBesoin(prefs), isTrue);
      final s = suiviStocke(prefs, titre);
      expect(s.etoiles, [true, true, true, false]);
      expect(s.chasseReussie, isTrue);
      expect(prefs.getBool('${titre}_star_train') ?? false, isFalse);
      expect(prefs.getString(kCleConversionEtoiles), isNotEmpty);
      expect(medaillesStockees(prefs, titre).a(MedailleDictee.diamant), isTrue);
      final marque = prefs.getString(kCleConversionEtoiles);
      // Une étoile ancienne qui reviendrait n'est pas reconvertie ici.
      await prefs.setBool('${titre}_star_quiz', true);
      expect(await convertirDicteesSiBesoin(prefs), isFalse);
      expect(prefs.getString(kCleConversionEtoiles), marque);
      // Lecture / écriture du suivi dans `dictees`.
      final d = lireDonneesDictees(prefs);
      expect(d.suivi[titre], s);
      expect(d.convertieEtoilesLe, marque);
      await ecrireDonneesDictees(prefs, d);
      expect(suiviStocke(prefs, titre), s);
    });
  });
}
