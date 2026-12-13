// Sans Flutter : dart --enable-asserts --packages=.dart_tool/package_config.json tool/verif_chasse_fautes.dart
// Chasse aux fautes : fiabilité des fautes fabriquées sur de vrais textes de
// dictée, étoile 3, niveau 2 et mots rouges retrouvés.
import 'dart:io';

import 'package:myapp/logic/chasse_fautes_logic.dart';
import 'package:myapp/logic/chasse_jeu_logic.dart';
import 'package:myapp/logic/dictee_cahier_logic.dart';

/// Vrais textes de dictée (le premier est « La ville de Sintra »).
const Map<String, List<String>> _textes = {
  'Sintra': [
    'Les gens admirent les ruines.',
    'Tous les jardins ont des couleurs éclatantes.',
    'Les fées visitent leurs grottes depuis le château.',
  ],
  'Pluriel': [
    'Les enfants jouent dans la cour de récréation.',
    'Ils ont des ballons rouges et des billes brillantes.',
    'Émile et Léa mangent des pommes après la classe.',
    'Le soir, les voisins parlent à Paul sous les étoiles.',
  ],
  'Ç': [
    'Le garçon commence à lire une leçon difficile.',
    'Ma cousine a reçu un français à cinq heures.',
    'Elle pense à la ville de Lyon et on part demain matin.',
    'Il va visiter un château, puis il se lave les mains.',
  ],
  'Verbes': [
    'Ce matin, les enfants arrivent à l’école et ils racontent leur week-end.',
    'Le chat dort dans son panier, et les chiens aboient dans le jardin.',
    'Nous allons manger des légumes que Paul a cuisinés pour son anniversaire.',
    'On a vu un grand oiseau blanc qui se pose sur la rivière.',
  ],
  'Animaux': [
    'Dans la forêt, le petit renard attend ses amis.',
    'Les oiseaux chantent et les abeilles volent autour des fleurs.',
    'Mon grand frère aime les histoires de pirates.',
    'Elles ont peur des araignées mais elles regardent le film.',
  ],
};

final _noms = {'Émile', 'Léa', 'Paul', 'Paris', 'Lyon', 'Sintra'};

void main() {
  var nbTextes = 0;
  var nbFautes = 0;
  final parType = <String, int>{};
  final exemples = <String>[];

  for (final e in _textes.entries) {
    final phrases = e.value;
    final n = nbFautesPourTexte(phrases);
    assert(n >= kFautesMin && n <= kFautesMax);
    for (var seed = 0; seed < 60; seed++) {
      final t = fabriquerFautes(phrases, seed: seed);
      final t2 = fabriquerFautes(phrases, seed: seed);
      nbTextes++;
      // Reproductible avec la même graine.
      assert(
        t.affiches.toString() == t2.affiches.toString(),
        'graine ${e.key} $seed',
      );
      // Nombre demandé ou moins.
      assert(t.fautes.length <= n);
      assert(t.fautes.isNotEmpty, '${e.key}: aucune faute sûre');
      final places = <(int, int)>{};
      for (final f in t.fautes) {
        nbFautes++;
        parType[f.type] = (parType[f.type] ?? 0) + 1;
        final orig = t.originaux[f.phrase][f.mot];
        // « l’école » : la faute porte sur le mot, l'élision reste devant.
        final coeur = nettoyerMot(orig).replaceFirst(
          RegExp(r"^(?:qu|[ldjnsmtc])['’]", caseSensitive: false),
          '',
        );
        // La bonne orthographe est le mot d'origine.
        assert(f.correct == coeur, '${f.correct} != $coeur');
        assert(f.fautif.toLowerCase() != f.correct.toLowerCase());
        // Le texte affiché ne change que sur la faute, ponctuation conservée.
        assert(
          t.affiches[f.phrase][f.mot] == orig.replaceFirst(coeur, f.fautif),
        );
        // 2 ou 3 choix distincts, avec la bonne et le mot fautif.
        assert(f.choix.length >= 2 && f.choix.length <= 3, '${f.choix}');
        assert(
          f.choix.map((c) => c.toLowerCase()).toSet().length == f.choix.length,
        );
        assert(f.choix.contains(f.correct) && f.choix.contains(f.fautif));
        // Pas de nom propre, pas de mot d'une lettre sans homophone.
        assert(!_noms.contains(f.correct), 'nom propre ${f.correct}');
        assert(f.correct.length >= 2 || f.type == tHomophone);
        // Jamais deux fautes sur le même mot ni sur deux mots voisins.
        assert(places.add((f.phrase, f.mot)));
        assert(!places.contains((f.phrase, f.mot - 1)));
        assert(!places.contains((f.phrase, f.mot + 1)));
        // Majuscule du mot gardée.
        assert(
          (f.correct[0] == f.correct[0].toUpperCase()) ==
              (f.fautif[0] == f.fautif[0].toUpperCase()),
        );
      }
      // Les mots non touchés sont identiques.
      for (var p = 0; p < phrases.length; p++) {
        for (var m = 0; m < t.originaux[p].length; m++) {
          if (t.fauteA(p, m) == null) {
            assert(t.affiches[p][m] == t.originaux[p][m]);
          }
        }
      }
      if (seed == 1) {
        exemples.add(
          '${e.key} (${t.fautes.length} fautes) : '
          '${[for (var p = 0; p < phrases.length; p++) t.phraseAffichee(p)].join(' ')}\n'
          '   -> ${[for (final f in t.fautes) '${f.fautif} => ${f.correct} ${f.choix} [${f.type}]'].join(' ; ')}',
        );
      }
    }
  }

  // Priorité : un mot rouge ou difficile est choisi avant les autres.
  {
    final p = _textes['Sintra']!;
    for (var seed = 0; seed < 20; seed++) {
      final t = fabriquerFautes(p, n: 2, seed: seed, rouges: ['jardins']);
      assert(t.fautes.any((f) => f.correct == 'jardins'), 'rouge oublié');
      final d = fabriquerFautes(
        p,
        n: 1,
        seed: seed,
        difficiles: ['les ruines', 'le château'],
      );
      assert(
        d.fautes.single.correct == 'ruines' ||
            d.fautes.single.correct == 'château',
        'difficile oublié ${d.fautes.single.correct}',
      );
      // Moins de fautes plutôt qu'une faute douteuse.
      final court = fabriquerFautes(['Paul dort.'], n: 5, seed: seed);
      assert(court.fautes.isEmpty, 'faute douteuse sur « Paul dort. »');
    }
  }

  // Petite chasse d'un mot rouge : une phrase, une faute, sur ce mot.
  {
    final mc = miniChasse(_textes['Sintra']!, 'jardins', seed: 3)!;
    assert(mc.phrases.length == 1 && mc.fautes.length == 1);
    assert(mc.fautes.single.correct == 'jardins');
    assert(miniChasse(_textes['Sintra']!, 'absent', seed: 3) == null);
  }

  // Étoile 3 et mauvais choix.
  {
    final t = fabriquerFautes(_textes['Sintra']!, seed: 4);
    final c = ChasseFautes(t);
    assert(!c.terminee && !c.reussie && c.nbFautes > 0);
    // Mot juste touché : retour doux, pas de pénalité.
    final juste = [
      for (var m = 0; m < t.originaux[0].length; m++)
        if (t.fauteA(0, m) == null) m,
    ].first;
    assert(c.toucher(0, juste) == Touche.motJuste);
    for (final f in t.fautes) {
      assert(c.toucher(f.phrase, f.mot) == Touche.faute);
      final mauvais = f.choix.firstWhere((x) => x != f.correct);
      if (f == t.fautes.first) {
        assert(!c.choisir(f, mauvais)); // 1 mauvais choix toléré
      }
      assert(c.choisir(f, f.correct));
    }
    assert(c.toutesTrouvees && c.reussie, 'étoile 3 attendue');
    assert(c.mauvaisChoix == 1);
    // Plus de 2 mauvais choix : pas d'étoile.
    final c2 = ChasseFautes(t);
    final f0 = t.fautes.first;
    final mauvais = f0.choix.firstWhere((x) => x != f0.correct);
    for (var i = 0; i < 3; i++) {
      c2.choisir(f0, mauvais);
    }
    for (final f in t.fautes) {
      c2.choisir(f, f.correct);
    }
    assert(c2.toutesTrouvees && !c2.reussie);
    // Abandon : pas d'étoile, les fautes restantes sont montrées.
    final c3 = ChasseFautes(t)..abandonner();
    assert(
      c3.terminee && !c3.reussie && c3.restantes.length == t.fautes.length,
    );
    assert(c3.toucher(0, 0) == Touche.fini);
    // Niveau 2 : « J'ai fini » avec des fautes oubliées : pas d'étoile.
    final c4 = ChasseFautes(t, niveau: 2);
    c4.choisir(t.fautes.first, t.fautes.first.correct);
    c4.jaiFini();
    assert(
      c4.terminee && !c4.reussie && c4.restantes.length == t.fautes.length - 1,
    );
    // Niveau 2 réussi, mais trop de mots justes touchés : pas d'étoile.
    final c5 = ChasseFautes(t, niveau: 2);
    var touches = 0;
    for (var p = 0; p < t.originaux.length; p++) {
      for (var m = 0; m < t.originaux[p].length && touches < 5; m++) {
        if (t.fauteA(p, m) == null && c5.toucher(p, m) == Touche.motJuste) {
          touches++;
        }
      }
    }
    for (final f in t.fautes) {
      c5.choisir(f, f.correct);
    }
    assert(c5.toutesTrouvees && !c5.reussie);
    // Niveau 1 : toucher beaucoup de mots justes est toléré.
    final c6 = ChasseFautes(t);
    for (var p = 0; p < t.originaux.length; p++) {
      for (var m = 0; m < t.originaux[p].length; m++) {
        c6.toucher(p, m);
      }
    }
    for (final f in t.fautes) {
      c6.choisir(f, f.correct);
    }
    assert(c6.reussie);
    // Niveau 2 débloqué par une réussite au niveau 1 seulement.
    assert(debloqueNiveau2(c6));
    assert(!debloqueNiveau2(c3));
    assert(!debloqueNiveau2(c5));
    final n2 = ChasseFautes(t, niveau: 2);
    for (final f in t.fautes) {
      n2.choisir(f, f.correct);
    }
    n2.jaiFini();
    assert(n2.reussie && !debloqueNiveau2(n2));
    assert(!debloqueNiveau2(ChasseFautes(t)));
  }

  // Étape 5 de la séance : après la correction, puis étoile 3.
  {
    final s = SeanceCahier(
      motsPieges: const [],
      phrases: _textes['Sintra']!,
    );
    s.passerALaChasse();
    assert(s.etape == EtapeCahier.dictee, 'pas de chasse avant la correction');
    while (s.etape == EtapeCahier.dictee) {
      s.dicterSuivant();
    }
    for (var i = 0; i < kQuestionsRelecture.length; i++) {
      s.questionSuivante();
    }
    while (s.etape == EtapeCahier.correction) {
      s.phraseCorrectionSuivante();
    }
    assert(s.etape == EtapeCahier.fin && s.etoile2 && !s.etoile3);
    s.passerALaChasse();
    assert(s.etape == EtapeCahier.chasse);
    s.chasseTerminee(reussie: false);
    assert(s.etape == EtapeCahier.fin && !s.etoile3);
    s.passerALaChasse();
    assert(s.etape == EtapeCahier.chasse, 'on peut refaire la chasse');
    s.chasseTerminee(reussie: true);
    assert(s.etoile3);
  }

  // Mots rouges retrouvés : enregistrement local et retour dans la Révision.
  {
    var json = ajouterEssaiMotRouge(
      null,
      'Jardins',
      '2026-12-10',
      reussi: true,
    );
    json = ajouterEssaiMotRouge(json, 'jardins', '2026-12-11', reussi: false);
    json = ajouterEssaiMotRouge(json, 'jardins', '2026-12-12', reussi: true);
    final table = lireReussitesRouges(json);
    assert(nbReussites(table['jardins']) == 2);
    assert(nbJoursReussis(table['jardins']) == 2);
    assert(lireReussitesRouges('abîmé').isEmpty);
    var gros = json;
    for (var i = 0; i < 40; i++) {
      gros = ajouterEssaiMotRouge(gros, 'jardins', '2026-12-13', reussi: false);
    }
    assert(lireReussitesRouges(gros)['jardins']!.length == kEssaisGardesParMot);

    final hist = {
      'Sintra': [
        const SeanceRouges(jour: '2026-10-01', rouges: ['trop', 'vieux']),
        const SeanceRouges(jour: '2026-12-05', rouges: ['jardins', 'ruines']),
        const SeanceRouges(jour: '2026-12-12', rouges: ['fées', 'jardins']),
      ],
    };
    var dus = motsRougesDus(
      historiques: hist,
      reussites: {'Sintra': table},
      aujourdhui: '2026-12-13',
      seuil: '2026-11-13',
    );
    // Les mots de plus de 30 jours ne reviennent pas ; les moins réussis
    // d'abord.
    assert(dus.every((d) => d.mot != 'trop'));
    assert(
      dus.map((d) => d.mot).toSet().containsAll(['fées', 'ruines', 'jardins']),
    );
    assert(dus.last.mot == 'jardins');
    // Un mot réussi 3 fois, ou déjà essayé aujourd'hui, ne revient pas.
    var t3 = ajouterEssaiMotRouge(json, 'jardins', '2026-12-12', reussi: true);
    t3 = ajouterEssaiMotRouge(t3, 'fées', '2026-12-13', reussi: false);
    dus = motsRougesDus(
      historiques: hist,
      reussites: {'Sintra': lireReussitesRouges(t3)},
      aujourdhui: '2026-12-13',
      seuil: '2026-11-13',
    );
    assert(dus.map((d) => d.mot).toList().toString() == '[ruines]');
  }

  stdout.writeln('OK : $nbTextes textes, $nbFautes fautes, par type $parType');
  for (final x in exemples) {
    stdout.writeln(x);
  }
}
