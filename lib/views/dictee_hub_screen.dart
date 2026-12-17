import 'package:flutter/material.dart';

import '../widgets/texte_maths_widget.dart';
import '../logic/accueil_logic.dart';
import '../logic/dictee_bilan.dart';
import '../logic/dictee_chemin.dart';
import '../logic/dictee_logic.dart';
import '../logic/dictee_medailles_logic.dart';
import '../logic/dictee_suivi.dart';
import '../logic/memoire.dart';
import '../models/lesson_model.dart';
import '../theme.dart';
import '../widgets/medailles_dictee.dart';

/// Page d'une dictée : la règle, l'avancée et toutes les activités, ouvertes
/// n'importe quel jour. Celle du jour est mise en avant.
class DicteeHubScreen extends StatefulWidget {
  final LeconRef lecon;
  final List<bool> Function() etoiles;
  final Memoire Function() memoire;

  /// Clés des mots déjà découverts.
  final Set<String> Function() vus;
  final Future<void> Function(ActiviteDictee activite) lancer;

  /// La séance sur cahier, sans clavier (dictée et English test).
  final Future<void> Function()? lancerCahier;

  /// Chasse aux fautes seule (niveau 1 ou 2) sur le texte de la dictée.
  final Future<void> Function(int niveau)? lancerChasse;

  /// Le niveau 2 de la chasse est débloqué (une réussite au niveau 1).
  final bool Function()? niveau2Debloque;

  /// Les médailles de la dictée : Bronze, Argent, Or, Diamant.
  final MedaillesDictee Function()? medailles;

  /// Vrai si la dictée n'a jamais eu de mot rouge (autre règle d'Argent et de
  /// Diamant, voir `dictee_medailles_logic.dart`).
  final bool Function()? sansMotRouge;

  /// Français (2.0.47) : le diamant est « prêt » (mots de retour justes, Or à
  /// gagner), et le suivi (chasse réussie) pour le conseil.
  final bool Function()? diamantPret;
  final SuiviDictee Function()? suivi;
  final Horloge horloge;

  /// « Modifier la leçon » (protégé par le code parent).
  final VoidCallback? onModifier;

  /// Lance l'exercice à classer sur la règle (montré seulement s'il existe).
  final Future<void> Function()? classer;

  /// Le chemin (français) : lance une étape. Sans lui, l'ancienne carte
  /// « Dictée sur cahier » est montrée (English test).
  final Future<void> Function(EtapeChemin etape)? lancerEtape;

  /// Étapes du chemin déjà faites (état local de l'appareil).
  final Set<EtapeChemin> Function()? cheminFait;

  /// Le texte bilan de cette feuille (null : aucun). Émile ne voit l'étape 5
  /// que s'il est VALIDÉ.
  final BilanDictee? Function()? bilan;

  /// Ouvre la relecture du bilan (le code parent est demandé avant).
  final Future<void> Function()? relireBilan;

  const DicteeHubScreen({
    super.key,
    required this.lecon,
    required this.etoiles,
    required this.memoire,
    required this.vus,
    required this.lancer,
    this.lancerCahier,
    this.lancerChasse,
    this.niveau2Debloque,
    this.medailles,
    this.sansMotRouge,
    this.diamantPret,
    this.suivi,
    this.horloge = DateTime.now,
    this.onModifier,
    this.classer,
    this.lancerEtape,
    this.cheminFait,
    this.bilan,
    this.relireBilan,
  });

  @override
  State<DicteeHubScreen> createState() => _DicteeHubScreenState();
}

class _DicteeHubScreenState extends State<DicteeHubScreen> {
  Future<void> _lancer(ActiviteDictee a) async {
    await widget.lancer(a);
    if (mounted) setState(() {});
  }

  String _detail(ActiviteDictee a, DicteeModel d, Set<String> vus) {
    switch (a) {
      case ActiviteDictee.decouvrir:
        final reste = motsNonDecouverts(d, vus).length;
        return reste == 0
            ? 'Tout est découvert : revoir tous les mots'
            : '$reste mot${reste > 1 ? 's' : ''} à découvrir';
      case ActiviteDictee.mots:
        return 'Tous les mots de la feuille, dans le désordre';
      case ActiviteDictee.bilan:
        final n = phrasesBilan(d).length;
        return '$n phrase${n > 1 ? 's' : ''}, comme à l\'école';
    }
  }

  /// La carte d'une étape du chemin : jamais verrouillée par l'ordre.
  Widget _carteEtape(
    EtapeChemin e,
    int numero,
    DicteeModel d,
    Set<EtapeChemin> faites,
    EtapeChemin? conseillee,
  ) {
    final bilan = widget.bilan?.call();
    final ouvrable = peutOuvrir(e, bilan);
    final fait = faites.contains(e);
    final sousTitre = switch (e) {
      EtapeChemin.decouvrir => 'Je regarde, je cache, j\'écris, je vérifie',
      EtapeChemin.dicteeMots => 'Je dis le mot, tu l\'écris sur ton cahier',
      EtapeChemin.dicteePhrases => 'Phrases dictées par petits groupes',
      EtapeChemin.apprendre =>
        'Je regarde, je cache, j\'écris, je vérifie',
      EtapeChemin.ecrire =>
        'J\'écris en anglais et en français, puis je me corrige',
      EtapeChemin.chasse => 'Facultatif : trouve les fautes cachées',
      EtapeChemin.bilan =>
        bilanDisponible(bilan)
            ? 'Un texte jamais vu, comme à l\'école, dicté par petits groupes'
            : bilan != null
            ? 'Papa doit le relire d\'abord'
            : 'Bientôt : un texte jamais vu, comme à l\'école',
    };
    return Card(
      key: Key('etape_${e.name}'),
      color: e == conseillee ? const Color(0xFFFFF8E1) : null,
      child: ListTile(
        minVerticalPadding: 14,
        enabled: ouvrable,
        leading: Text(e.icone, style: const TextStyle(fontSize: 28)),
        title: Text(
          '$numero. ${e.nom}${e.facultative ? ' (facultatif)' : ''}',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text(
          [if (e == conseillee) 'Conseillé maintenant', sousTitre].join('\n'),
        ),
        trailing: fait
            ? const Text('✅', style: TextStyle(fontSize: 22))
            : ouvrable
            ? const Icon(Icons.chevron_right)
            : const Text('⏳', style: TextStyle(fontSize: 22)),
        onTap: !ouvrable
            ? null
            : () async {
                await widget.lancerEtape!(e);
                if (mounted) setState(() {});
              },
      ),
    );
  }

  /// Pour Papa (code parent) : fabriquer, relire et valider le texte bilan.
  Widget _cartePapaBilan(BilanDictee? b) {
    final sousTitre = b == null
        ? 'Pas encore de texte : fabriquer avec Gemini ou l\'écrire'
        : b.valide
        ? '✅ Validé : Émile voit la dictée bilan'
        : '⚠️ À relire et à valider (Émile ne la voit pas)';
    return Card(
      key: const Key('carte_bilan_papa'),
      color: b != null && !b.valide ? Colors.orange.shade50 : null,
      child: ListTile(
        leading: const Text('🔒', style: TextStyle(fontSize: 24)),
        title: const Text(
          'Papa : dictée bilan',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text(sousTitre),
        trailing: const Icon(Icons.chevron_right),
        onTap: () async {
          await widget.relireBilan!();
          if (mounted) setState(() {});
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.lecon.lecon.dictee!;
    final memoire = widget.memoire();
    final vus = widget.vus();
    final etoiles = [
      for (var i = 0; i < 4; i++)
        i < widget.etoiles().length && widget.etoiles()[i],
    ];
    final anglais = d.langue == 'en';
    final surCahier = widget.lancerCahier != null;
    final chemin = surCahier && !anglais && widget.lancerEtape != null;
    final cheminEn = surCahier && anglais && widget.lancerEtape != null;
    final faites = widget.cheminFait?.call() ?? const <EtapeChemin>{};
    final niveau2 = widget.niveau2Debloque?.call() ?? false;
    final duJour = proposerActivite(widget.horloge(), d, vus);
    final bilan = dateDuBilan(d);
    final total = clesDictee(d).length;
    final pct = (maitriseLecon(memoire, widget.lecon.lecon) * 100).round();
    final code = widget.lecon.lecon.code;
    final aClasser =
        widget.classer != null &&
        widget.lecon.lecon.exercices.any(
          (e) => e.type == ExerciseType.classement,
        );
    return Scaffold(
      backgroundColor: LaboPalette.paper,
      appBar: AppBar(
        title: Text(
          d.langue == 'en' ? '🇬🇧 English test' : 'Dictée',
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        backgroundColor: Theme.of(context).colorScheme.primary,
        iconTheme: const IconThemeData(color: Colors.white),
        centerTitle: true,
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  widget.lecon.lecon.titre,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    color: LaboPalette.ink,
                  ),
                ),
                Text(
                  [widget.lecon.matiere, ?code].join(' · '),
                  style: const TextStyle(color: LaboPalette.muted),
                ),
                const SizedBox(height: 8),
                Text(
                  surCahier && !anglais
                      ? '${etoiles[0] ? '⭐' : '☆'} mots   '
                            '${etoiles[1] ? '⭐' : '☆'} dictée de mots   '
                            '${etoiles[2] ? '⭐' : '☆'} phrases   '
                            '${etoiles[3] ? '⭐' : '☆'} bilan'
                      : surCahier
                      ? '${etoiles[0] ? '⭐' : '☆'} '
                            '${anglais ? 'mots écrits' : 'dictée écrite'}   '
                            '${etoiles[1] ? '⭐' : '☆'} correction faite   '
                            '${etoiles[2] ? '⭐' : '☆'} chasse aux fautes'
                      : '⭐ ${nombreEtapesFaites(etoiles)}/3   🧠 $pct % bien '
                            'sûrs ($total mots et formes)',
                  key: const Key('etoiles_dictee'),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                if (surCahier && widget.medailles != null) ...[
                  const SizedBox(height: 10),
                  Card(
                    key: const Key('carte_medailles'),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        children: [
                          MedaillesDicteeRangee(
                            medailles: widget.medailles!(),
                            diamantPret: widget.diamantPret?.call() ?? false,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            !anglais && widget.suivi != null
                                ? conseilMedailleFr(
                                    widget.medailles!(),
                                    widget.suivi!(),
                                    bilanPret: bilanDisponible(
                                      widget.bilan?.call(),
                                    ),
                                  )
                                : conseilMedailleDictee(
                                    widget.medailles!(),
                                    sansMotRouge:
                                        widget.sansMotRouge?.call() ?? false,
                                    anglais: anglais,
                                  ),
                            key: const Key('conseil_medaille'),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 13,
                              color: LaboPalette.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                if (bilan != null)
                  Text(
                    ecartJours(widget.horloge(), bilan) < 0
                        ? (d.langue == 'en'
                              ? '📅 English test passé (${libelleJour(bilan)})'
                              : '📅 Dictée bilan passée (${libelleJour(bilan)})')
                        : (d.langue == 'en'
                              ? '📅 English test : ${libelleJour(bilan)}'
                              : '📅 Dictée bilan : ${libelleJour(bilan)}'),
                  ),
                if (d.regle.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: TexteMaths(
                        '📏 ${d.regle}',
                        dessinerTout: true,
                        style: const TextStyle(fontSize: 15),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                if (chemin) ...[
                  const Padding(
                    padding: EdgeInsets.only(bottom: 6),
                    child: Text(
                      'Mon chemin : l\'ordre est conseillé, mais tu peux '
                      'ouvrir ce que tu veux.',
                      key: Key('chemin_titre'),
                      style: TextStyle(color: LaboPalette.muted),
                    ),
                  ),
                  _carteEtape(
                    EtapeChemin.decouvrir,
                    1,
                    d,
                    faites,
                    etapeConseillee(faites, widget.bilan?.call()),
                  ),
                  _carteEtape(
                    EtapeChemin.dicteeMots,
                    2,
                    d,
                    faites,
                    etapeConseillee(faites, widget.bilan?.call()),
                  ),
                  _carteEtape(
                    EtapeChemin.dicteePhrases,
                    3,
                    d,
                    faites,
                    etapeConseillee(faites, widget.bilan?.call()),
                  ),
                ],
                if (cheminEn) ...[
                  const Padding(
                    padding: EdgeInsets.only(bottom: 6),
                    child: Text(
                      'Mon chemin : l\'ordre est conseillé, mais tu peux '
                      'ouvrir ce que tu veux.',
                      key: Key('chemin_titre'),
                      style: TextStyle(color: LaboPalette.muted),
                    ),
                  ),
                  _carteEtape(
                    EtapeChemin.apprendre,
                    1,
                    d,
                    faites,
                    etapeConseilleeAnglais(faites),
                  ),
                  _carteEtape(
                    EtapeChemin.ecrire,
                    2,
                    d,
                    faites,
                    etapeConseilleeAnglais(faites),
                  ),
                ],
                if (surCahier && !chemin && !cheminEn)
                  Card(
                    color: const Color(0xFFFFF8E1),
                    child: ListTile(
                      key: const Key('activite_cahier'),
                      minVerticalPadding: 14,
                      leading: const Text('📓', style: TextStyle(fontSize: 28)),
                      title: Text(
                        anglais ? 'English sur cahier' : 'Dictée sur cahier',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text(
                        anglais
                            ? 'J\'écris les mots, je me corrige, chasse aux fautes'
                            : 'Mots difficiles, dictée, je me relis, je me corrige, chasse aux fautes',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () async {
                        await widget.lancerCahier!();
                        if (mounted) setState(() {});
                      },
                    ),
                  ),
                if (surCahier && widget.lancerChasse != null)
                  Card(
                    key: const Key('carte_chasse'),
                    child: Column(
                      children: [
                        ListTile(
                          leading: const Text(
                            '🔍',
                            style: TextStyle(fontSize: 28),
                          ),
                          title: Text(
                            chemin
                                ? '4. Chasse aux fautes (facultatif)'
                                : cheminEn
                                ? '3. Chasse aux mots anglais (facultatif)'
                                : 'Chasse aux fautes',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          trailing: faites.contains(EtapeChemin.chasse)
                              ? const Text('✅', style: TextStyle(fontSize: 22))
                              : null,
                          subtitle: Text(
                            anglais
                                ? 'Trouve les mots anglais mal écrits'
                                : 'Trouve les fautes cachées dans le texte',
                          ),
                        ),
                        ListTile(
                          key: const Key('activite_chasse_1'),
                          title: const Text('Niveau 1 : je sais combien'),
                          subtitle: const Text(
                            '« Il y a N fautes, trouve-les »',
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () async {
                            await widget.lancerChasse!(1);
                            if (mounted) setState(() {});
                          },
                        ),
                        ListTile(
                          key: const Key('activite_chasse_2'),
                          enabled: niveau2,
                          title: Text(
                            niveau2
                                ? 'Niveau 2 : je ne sais pas combien'
                                : '🔒 Niveau 2',
                          ),
                          subtitle: Text(
                            niveau2
                                ? 'Sans savoir combien il y a de fautes'
                                : 'Réussis d\'abord le niveau 1',
                          ),
                          trailing: niveau2
                              ? const Icon(Icons.chevron_right)
                              : null,
                          onTap: niveau2
                              ? () async {
                                  await widget.lancerChasse!(2);
                                  if (mounted) setState(() {});
                                }
                              : null,
                        ),
                      ],
                    ),
                  ),
                if (chemin)
                  _carteEtape(
                    EtapeChemin.bilan,
                    5,
                    d,
                    faites,
                    etapeConseillee(faites, widget.bilan?.call()),
                  ),
                if (chemin && widget.relireBilan != null)
                  _cartePapaBilan(widget.bilan?.call()),
                if (!surCahier)
                  for (final a in activitesDisponibles(d))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Card(
                        color: a == duJour ? const Color(0xFFFFF8E1) : null,
                        child: ListTile(
                          key: Key('activite_${a.name}'),
                          minVerticalPadding: 14,
                          leading: Text(
                            a.icone,
                            style: const TextStyle(fontSize: 28),
                          ),
                          title: Text(
                            a.nom,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle: Text(
                            [
                              if (a == duJour) 'Conseillé aujourd\'hui',
                              _detail(a, d, vus),
                            ].join('\n'),
                          ),
                          trailing:
                              a.etoile < etoiles.length && etoiles[a.etoile]
                              ? const Text('⭐', style: TextStyle(fontSize: 22))
                              : const Icon(Icons.chevron_right),
                          onTap: () => _lancer(a),
                        ),
                      ),
                    ),
                if (aClasser)
                  Card(
                    child: ListTile(
                      key: const Key('activite_classement'),
                      minVerticalPadding: 14,
                      leading: const Text(
                        '🗂️',
                        style: TextStyle(fontSize: 28),
                      ),
                      title: const Text(
                        'Classer avec la règle',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: const Text(
                        'Range les mots dans les bonnes boîtes',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () async {
                        await widget.classer!();
                        if (mounted) setState(() {});
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
