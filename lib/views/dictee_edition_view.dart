import 'package:flutter/material.dart';

import '../logic/edition_logic.dart';
import '../logic/lecon_json_logic.dart';
import '../logic/memoire.dart';
import '../models/lesson_model.dart';
import '../theme.dart';

/// Demande confirmation avant d'écraser une leçon de même titre.
Future<bool> confirmerRemplacement(BuildContext context, String titre) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Remplacer la leçon existante ?'),
      content: Text(
        '« $titre » existe déjà. La remplacer par celle-ci ? Les étoiles et '
        'la mémoire des mots sont gardées.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('ANNULER'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('REMPLACER'),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// Vrai si [titre] est déjà pris, majuscules ignorées (la synchro ne les
/// distingue pas).
bool titreDejaPris(String titre, Iterable<String> pris) {
  final t = titre.trim().toLowerCase();
  return pris.any((p) => p.trim().toLowerCase() == t);
}

/// Brouillon modifiable d'un mot.
class _Brouillon {
  final TextEditingController mot;
  final TextEditingController contexte;
  final List<TextEditingController> formes;
  final List<TextEditingController> phrases;
  String categorie;
  final MotDictee? origine;

  _Brouillon(MotDictee? m)
    : origine = m,
      mot = TextEditingController(text: m?.mot),
      contexte = TextEditingController(text: m?.contexte),
      categorie = m?.categorie ?? 'nom',
      formes = [
        for (var i = 0; i < kNbPersonnes; i++)
          TextEditingController(text: _element(m?.formes, i)),
      ],
      phrases = [
        for (var i = 0; i < kNbPersonnes; i++)
          TextEditingController(text: _element(m?.phrasesFormes, i)),
      ];

  static String _element(List<String>? l, int i) =>
      l != null && i < l.length ? l[i] : '';

  void dispose() {
    for (final c in [mot, contexte, ...formes, ...phrases]) {
      c.dispose();
    }
  }
}

/// Liste vérifiable et corrigeable par le parent avant d'enregistrer une
/// dictée. Se ferme en renvoyant un [LeconImportee] (un [ResultatEdition] avec
/// [complet]), ou rien si on abandonne.
class DicteeEditionView extends StatefulWidget {
  final LeconImportee initiale;

  /// Titres déjà pris : enregistrer sous l'un d'eux demande confirmation.
  final Set<String> titresExistants;

  /// Titres refusés (correction : celui d'une autre leçon).
  final Set<String> titresInterdits;

  /// Modification d'une dictée enregistrée : matière, niveau et badge en plus,
  /// confirmation seulement s'il y a des changements.
  final bool complet;

  const DicteeEditionView({
    super.key,
    required this.initiale,
    this.titresExistants = const {},
    this.titresInterdits = const {},
    this.complet = false,
  });

  @override
  State<DicteeEditionView> createState() => _DicteeEditionViewState();
}

class _DicteeEditionViewState extends State<DicteeEditionView> {
  late final DicteeModel _depart = widget.initiale.lecon.dictee!;
  late final _titre = TextEditingController(text: widget.initiale.lecon.titre);
  late final _code = TextEditingController(text: widget.initiale.lecon.code);
  late final _regle = TextEditingController(text: _depart.regle);
  late String _langue = _depart.langue;
  late final List<_Brouillon> _mots = [
    for (final m in _depart.mots) _Brouillon(m),
  ];
  late final List<TextEditingController> _phrases = [
    for (final p in _depart.phrases) TextEditingController(text: p),
  ];
  late final _matiere = TextEditingController(text: widget.initiale.matiere);
  late final _niveau = TextEditingController(
    text: widget.initiale.lecon.niveau,
  );
  late final _succes = TextEditingController(
    text: widget.initiale.lecon.succes,
  );
  final List<Object> _aLiberer = [];
  String? _erreur;
  late final String _signatureDepart;

  String _signature() => [
    for (final c in [_titre, _code, _regle, _matiere, _niveau, _succes])
      c.text,
    _langue,
    for (final b in _mots) ...[
      b.categorie,
      for (final c in [b.mot, b.contexte, ...b.formes, ...b.phrases]) c.text,
    ],
    '|',
    for (final c in _phrases) c.text,
  ].join('\u0001');

  @override
  void initState() {
    super.initState();
    _signatureDepart = _signature();
  }

  @override
  void dispose() {
    for (final c in [
      _titre,
      _code,
      _regle,
      _matiere,
      _niveau,
      _succes,
      ..._phrases,
    ]) {
      c.dispose();
    }
    for (final b in _mots) {
      b.dispose();
    }
    for (final o in _aLiberer) {
      if (o is _Brouillon) o.dispose();
      if (o is TextEditingController) o.dispose();
    }
    super.dispose();
  }

  Future<void> _enregistrer() async {
    final titre = _titre.text.trim();
    String? erreur;
    final mots = <MotDictee>[];
    for (final b in _mots) {
      final mot = b.mot.text.trim();
      if (mot.isEmpty) continue;
      final verbe = b.categorie == 'verbe';
      final formes = [for (final c in b.formes) c.text.trim()];
      final phrases = [for (final c in b.phrases) c.text.trim()];
      // Hors verbe, des formes déjà présentes sont gardées telles quelles.
      final garde = !verbe && b.origine?.categorie == b.categorie
          ? b.origine
          : null;
      final remplies = formes.where((f) => f.isNotEmpty).length;
      if (verbe && remplies > 0 && remplies < kNbPersonnes) {
        erreur = 'Verbe « $mot » : remplis les 6 formes (ou aucune).';
      }
      mots.add(
        MotDictee(
          mot: mot,
          categorie: b.categorie,
          contexte: b.contexte.text.trim(),
          formes: verbe && remplies > 0 ? formes : garde?.formes ?? const [],
          phrasesFormes: verbe && phrases.any((p) => p.isNotEmpty)
              ? phrases
              : garde?.phrasesFormes ?? const [],
        ),
      );
    }
    if (titre.isEmpty) erreur = 'Donne un titre à la dictée.';
    if (mots.isEmpty) erreur = 'Ajoute au moins un mot.';
    if (titreDejaPris(titre, widget.titresInterdits)) {
      erreur = 'Une autre leçon porte déjà ce titre.';
    }
    if (erreur != null) {
      setState(() => _erreur = erreur);
      return;
    }
    if (widget.titresExistants.contains(titre)) {
      if (!await confirmerRemplacement(context, titre)) return;
      if (!mounted) return;
    }
    var matiere = widget.initiale.matiere;
    final saisie = _matiere.text.trim();
    if (widget.complet && saisie.isNotEmpty && saisie != matiere) {
      matiere = saisie;
    } else if (!widget.complet || _langue != _depart.langue) {
      if (_langue == 'en') {
        matiere = 'Anglais';
      } else if (matiere == 'Anglais') {
        matiere = 'Français';
      }
    }
    var lecon = widget.initiale.lecon.copyWith(
      titre: titre,
      code: _code.text,
      dictee: DicteeModel(
        regle: _regle.text.trim(),
        langue: _langue,
        mots: mots,
        phrases: [
          for (final c in _phrases)
            if (c.text.trim().isNotEmpty) c.text.trim(),
        ],
        ajoutee: _depart.ajoutee.isNotEmpty
            ? _depart.ajoutee
            : jourLocal(DateTime.now()),
      ),
    );
    if (!widget.complet) {
      Navigator.pop(context, LeconImportee(matiere, lecon));
      return;
    }
    final niveau = _niveau.text.trim();
    lecon = LessonModel(
      titre: lecon.titre,
      niveau: niveau.isEmpty ? 'CE2' : niveau,
      succes: _succes.text.trim().isEmpty ? null : _succes.text.trim(),
      code: lecon.code,
      dictee: lecon.dictee,
      astuces: lecon.astuces,
      exercices: lecon.exercices,
      quiz: lecon.quiz,
    );
    Navigator.pop(context, ResultatEdition(LeconImportee(matiere, lecon)));
  }

  Future<void> _abandonner() async {
    if (widget.complet && _signature() == _signatureDepart) {
      Navigator.pop(context);
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Quitter sans enregistrer ?'),
        content: const Text('Les corrections seront perdues.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('RESTER'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('QUITTER'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) Navigator.pop(context);
  }

  Widget _champ(
    TextEditingController c,
    String libelle, {
    int lignes = 1,
    Key? key,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: TextField(
      key: key,
      controller: c,
      minLines: 1,
      maxLines: lignes,
      decoration: InputDecoration(
        labelText: libelle,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
    ),
  );

  Widget _carteMot(int i) {
    final b = _mots[i];
    const personnes = ['je', 'tu', 'il', 'nous', 'vous', 'ils'];
    return Card(
      key: ObjectKey(b),
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _champ(
                    b.mot,
                    'Mot ${i + 1}, avec son déterminant',
                    key: Key('mot_$i'),
                  ),
                ),
                IconButton(
                  key: Key('supprimer_mot_$i'),
                  tooltip: 'Supprimer ce mot',
                  icon: const Icon(Icons.delete, color: LaboPalette.rouge),
                  onPressed: () => setState(() {
                    _aLiberer.add(_mots.removeAt(i));
                  }),
                ),
              ],
            ),
            DropdownButton<String>(
              value: b.categorie,
              items: [
                for (final c in kCategoriesDictee)
                  DropdownMenuItem(value: c, child: Text(c)),
              ],
              onChanged: (v) => setState(() => b.categorie = v ?? b.categorie),
            ),
            const SizedBox(height: 4),
            _champ(b.contexte, 'Phrase dite avec le mot', lignes: 2),
            if (b.categorie == 'verbe')
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                maintainState: true,
                title: Text(
                  b.formes.every((c) => c.text.trim().isNotEmpty)
                      ? 'Présent : 6 formes et leurs phrases (à vérifier)'
                      : '⚠️ Formes du présent manquantes',
                  style: const TextStyle(fontSize: 14),
                ),
                children: [
                  const SizedBox(height: 6),
                  for (var p = 0; p < kNbPersonnes; p++) ...[
                    _champ(
                      b.formes[p],
                      'Forme « ${personnes[p]} » (avec le pronom)',
                    ),
                    _champ(b.phrases[p], 'Phrase avec cette forme', lignes: 2),
                    const SizedBox(height: 6),
                  ],
                ],
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (sorti, _) {
        if (!sorti) _abandonner();
      },
      child: Scaffold(
        backgroundColor: LaboPalette.paper,
        appBar: AppBar(
          title: Text(
            widget.complet ? 'Modifier la dictée' : 'Vérifier la dictée',
          ),
          actions: [
            if (widget.complet)
              TextButton(onPressed: _abandonner, child: const Text('Annuler')),
          ],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Compare avec la feuille et corrige avant d\'enregistrer : '
                    'une faute ici serait apprise par Émile.',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  _champ(_titre, 'Titre', key: const Key('titre_dictee')),
                  _champ(_code, 'Code de la fiche (ex : G6, Num4)'),
                  if (widget.complet) ...[
                    _champ(_matiere, 'Matière'),
                    _champ(_niveau, 'Niveau (ex : CE2, CM1)'),
                    _champ(_succes, 'Badge : emoji puis nom'),
                  ],
                  DropdownButton<String>(
                    value: _langue,
                    items: const [
                      DropdownMenuItem(
                        value: 'fr',
                        child: Text('Dictée en français'),
                      ),
                      DropdownMenuItem(
                        value: 'en',
                        child: Text('Dictée en anglais'),
                      ),
                    ],
                    onChanged: (v) => setState(() => _langue = v ?? _langue),
                  ),
                  const SizedBox(height: 8),
                  _champ(_regle, 'Règle de la semaine', lignes: 4),
                  const SizedBox(height: 8),
                  Text(
                    '${_mots.length} mots',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (var i = 0; i < _mots.length; i++) _carteMot(i),
                  OutlinedButton.icon(
                    onPressed: () =>
                        setState(() => _mots.add(_Brouillon(null))),
                    icon: const Icon(Icons.add),
                    label: const Text('Ajouter un mot'),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Phrases de la dictée bilan blanche (3 à 5)',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 8),
                  for (var i = 0; i < _phrases.length; i++)
                    Row(
                      key: ObjectKey(_phrases[i]),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _champ(
                            _phrases[i],
                            'Phrase ${i + 1}',
                            lignes: 3,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Supprimer cette phrase',
                          icon: const Icon(
                            Icons.delete,
                            color: LaboPalette.rouge,
                          ),
                          onPressed: () => setState(() {
                            _aLiberer.add(_phrases.removeAt(i));
                          }),
                        ),
                      ],
                    ),
                  if (_phrases.length < 5)
                    OutlinedButton.icon(
                      onPressed: () =>
                          setState(() => _phrases.add(TextEditingController())),
                      icon: const Icon(Icons.add),
                      label: const Text('Ajouter une phrase'),
                    ),
                  const SizedBox(height: 16),
                  if (_erreur != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        _erreur!,
                        style: const TextStyle(
                          color: LaboPalette.rouge,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ElevatedButton.icon(
                    key: const Key('enregistrer_dictee'),
                    onPressed: _enregistrer,
                    icon: const Icon(Icons.check_circle),
                    label: const Text('Enregistrer la dictée'),
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                      backgroundColor: Colors.green.shade700,
                      foregroundColor: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
