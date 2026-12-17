// M3 etape C : synchro du suivi (`dictees.suivi`) et du marqueur
// `convertieEtoilesLe`, de bout en bout (stockage local -> fusion -> stockage).
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/logic/dictee_medailles_logic.dart';
import 'package:myapp/logic/dictee_suivi.dart';
import 'package:myapp/logic/dictee_sync_logic.dart';
import 'package:myapp/logic/memoire.dart';
import 'package:myapp/logic/sync_logic.dart';
import 'package:myapp/models/lesson_model.dart';
import 'package:myapp/services/dictee_donnees_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _titre = 'Dictée A';

final _lecons = [
  LessonModel(
    titre: _titre,
    astuces: const [],
    exercices: const [],
    quiz: const [],
    dictee: const DicteeModel(
      ajoutee: '2026-12-01',
      mots: [MotDictee(mot: 'le chat', categorie: 'nom')],
    ),
  ),
];

ProgressionSync _prog(DonneesDictees d, {List<bool>? etoiles}) => ProgressionSync(
  diamants: 5,
  diamantsModifieLe: '2026-12-10T10:00:00.000Z',
  etoiles: {_titre: ?etoiles},
  cartesDiamant: const {},
  seanceVus: const {},
  memoireJson: Memoire().toJsonString(),
  dictees: d,
);

ResultatFusionProgression _fusion(ProgressionSync l, ProgressionSync? d) =>
    fusionnerProgression(
      l,
      d,
      lecons: _lecons,
      titresLecons: {_titre},
      horloge: () => DateTime.utc(2026, 12, 20, 8),
    );

/// Ce que renvoie une 2.0.42 : elle lit le document, ignore `suivi` et
/// `convertieEtoilesLe`, garde ses propres anciennes étoiles et réécrit.
ProgressionSync _reecritPar2042(ProgressionSync doc, List<bool> sesEtoiles) {
  final m = jsonDecode(doc.toJsonString()) as Map<String, dynamic>;
  final d = Map<String, dynamic>.from(m['dictees'] as Map)
    ..remove('suivi')
    ..remove('convertieEtoilesLe');
  m['dictees'] = d;
  m['etoiles'] = {_titre: sesEtoiles};
  return ProgressionSync.tryFromJsonString(jsonEncode(m))!;
}

void main() {
  test('stockage -> document : suivi et marqueur partent dans `dictees`', () async {
    SharedPreferences.setMockInitialValues({
      'custom_lessons': jsonEncode({
        'Français': [for (final l in _lecons) l.toJson()],
      }),
      'dictee_conversion_v2': '2026-12-01T00:00:00.000Z',
      'dictee_conversion_en_v1': '2026-12-01T00:00:00.000Z',
      '${_titre}_star_train': true,
    });
    final prefs = await SharedPreferences.getInstance();
    expect(await convertirDicteesSiBesoin(prefs), isTrue);
    // L'appareil 2.0.47 gagne ensuite une chasse et un bilan sans faute.
    ecrireSuivi(
      prefs,
      _titre,
      suiviStocke(prefs, _titre).avecChasse('2026-12-18').avecEtoile(3),
    );
    final d = lireDonneesDictees(prefs);
    final json = jsonDecode(_prog(d).toJsonString()) as Map;
    final dictees = json['dictees'] as Map;
    expect(dictees['convertieEtoilesLe'], isNotEmpty);
    final suivi = (dictees['suivi'] as Map)[_titre] as Map;
    expect(suivi['e'], [0, 0, 1, 1]);
    expect(suivi['chasse'], contains('2026-12-18'));
  });

  test('appareil 2.0.42 qui réécrit sans les nouveaux champs : le local les '
      'renvoie, rien ne se perd, tout est stable', () async {
    final suivi = SuiviDictee(etoiles: const [true, true, true, true])
        .avecChasse('2026-12-18')
        .avecBilanSansFaute('2026-12-19')
        .avecRetour(
          1,
          const RetourMots(hote: 'B', mots: ['a', 'b'], ok: {'a'}, vu: true),
        );
    final local = _prog(
      DonneesDictees(
        convertieLe: '2026-12-01T00:00:00.000Z',
        convertieEnLe: '2026-12-01T00:00:00.000Z',
        convertieEtoilesLe: '2026-12-17T00:00:00.000Z',
        suivi: {_titre: suivi},
        medailles: const {
          _titre: MedaillesDictee({
            MedailleDictee.bronze: '2026-12-10',
            MedailleDictee.argent: '2026-12-18',
          }),
        },
      ),
      etoiles: const [false, false, false],
    );
    // La 2.0.42 renvoie en plus une ancienne étoile « correction faite ».
    final distante = _reecritPar2042(local, const [true, true, false]);
    expect(distante.dictees.suivi, isEmpty);
    expect(distante.dictees.estConvertieEtoiles, isFalse);

    final r = _fusion(local, distante);
    final f = r.fusionnee.dictees;
    // Rien de perdu : toutes les étoiles, jours, mots de retour, médailles.
    expect(f.suivi[_titre]!.etoiles, [true, true, true, true]);
    expect(f.suivi[_titre]!.chasse, containsAll({'2026-12-18'}));
    expect(f.suivi[_titre]!.bilanSansFaute, {'2026-12-19'});
    expect(f.suivi[_titre]!.retour[1]!.ok, {'a'});
    expect(f.suivi[_titre]!.retour[1]!.vu, isTrue);
    expect(f.medailles[_titre]!.a(MedailleDictee.argent), isTrue);
    // Le marqueur le plus ancien (celui du local) l'emporte.
    expect(f.convertieEtoilesLe, '2026-12-17T00:00:00.000Z');
    // Le document est rétabli : le local doit renvoyer.
    expect(r.doitEnvoyer, isTrue);

    // Les anciennes étoiles renvoyées ne ressuscitent pas (déjà converties).
    expect(r.fusionnee.etoiles[_titre] ?? const [false], everyElement(isFalse));

    // Idempotence : refusionner le résultat avec lui-même, ou avec ce que
    // l'appareil 2.0.47 a envoyé, ne change plus rien.
    final doc = r.fusionnee;
    final r2 = _fusion(doc, ProgressionSync.tryFromJsonString(doc.toJsonString()));
    expect(r2.doitEnvoyer, isFalse);
    expect(r2.fusionnee.toJsonString(), doc.toJsonString());
    // Même résultat dans l'autre sens (commutativité de la fusion).
    expect(_fusion(distante, local).fusionnee.toJsonString(), doc.toJsonString());
  });

  test('deux appareils 2.0.47 : étoiles en « ou », retours et jours réunis', () {
    SuiviDictee a(List<bool> e) => SuiviDictee(etoiles: e);
    final x = _prog(
      DonneesDictees(
        convertieEtoilesLe: '2026-12-17T00:00:00.000Z',
        suivi: {_titre: a([true, false, false, false]).avecChasse('2026-12-18')},
      ),
    );
    final y = _prog(
      DonneesDictees(
        convertieEtoilesLe: '2026-12-18T00:00:00.000Z',
        suivi: {_titre: a([false, true, false, true]).avecBilanSansFaute('2026-12-19')},
      ),
    );
    final s = _fusion(x, y).fusionnee.dictees.suivi[_titre]!;
    expect(s.etoiles, [true, true, false, true]);
    expect(s.chasse, {'2026-12-18'});
    expect(s.bilanSansFaute, {'2026-12-19'});
    expect(
      _fusion(x, y).fusionnee.dictees.convertieEtoilesLe,
      '2026-12-17T00:00:00.000Z',
    );
    expect(_fusion(y, x).fusionnee.toJsonString(), _fusion(x, y).fusionnee.toJsonString());
  });

  test('un appareil pas encore converti : conversion unique, sans perte', () {
    // 2.0.42 : étoiles anciennes [écrite, corrigée, chasse] = tout fait.
    final ancienne = _prog(
      const DonneesDictees(
        convertieLe: '2026-12-01T00:00:00.000Z',
        convertieEnLe: '2026-12-01T00:00:00.000Z',
      ),
      etoiles: const [true, true, true],
    );
    final r = _fusion(ancienne, null);
    final s = r.fusionnee.dictees.suivi[_titre]!;
    expect(s.etoiles[2], isTrue); // dictée de phrases
    expect(s.chasseReussie, isTrue);
    expect(s.etoiles[3], isFalse); // jamais de bilan offert
    expect(r.fusionnee.dictees.estConvertieEtoiles, isTrue);
    // Rejouée : plus rien ne change.
    final r2 = _fusion(r.fusionnee, null);
    expect(r2.fusionnee.toJsonString(), r.fusionnee.toJsonString());
    expect(r2.doitEnvoyer, isTrue); // pas de document distant : on envoie
    final r3 = _fusion(r.fusionnee, ProgressionSync.tryFromJsonString(r.fusionnee.toJsonString()));
    expect(r3.doitEnvoyer, isFalse);
  });

  test('document -> stockage : le suivi reçu est écrit et relu', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final recu = DonneesDictees(
      convertieEtoilesLe: '2026-12-17T00:00:00.000Z',
      suivi: {_titre: SuiviDictee(etoiles: const [true, false, true, false])},
    );
    await ecrireDonneesDictees(prefs, recu);
    expect(suiviStocke(prefs, _titre).etoiles, [true, false, true, false]);
    expect(prefs.getString(kCleConversionEtoiles), '2026-12-17T00:00:00.000Z');
    // Le marqueur reçu empêche toute reconversion locale.
    expect(await convertirDicteesSiBesoin(prefs), isTrue); // v2 seulement
    expect(prefs.getString(kCleConversionEtoiles), '2026-12-17T00:00:00.000Z');
  });
}
