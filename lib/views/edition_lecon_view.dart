import 'dart:convert';

import 'package:flutter/material.dart';

import '../widgets/texte_maths_widget.dart';
import '../logic/texte_maths.dart';
import '../logic/edition_logic.dart';
import '../logic/lecon_json_logic.dart';
import '../logic/memoire.dart';
import '../models/lesson_model.dart';
import '../theme.dart';
import 'dictee_edition_view.dart' show titreDejaPris;

const Map<String, String> _nomsTypes = {
  '': 'Automatique',
  'numericBlanks': 'Nombres à trous',
  'textQcm': 'QCM',
  'vraiFaux': 'Vrai ou faux',
  'singleInput': 'Réponse à écrire',
  'saisieMot': 'Mot à écrire',
  'ordre': 'Remettre dans l\'ordre',
  'association': 'Relier des paires',
  'classement': 'Classer',
};

const Map<String, String> _libelles = {
  'question': 'Question',
  'reponse': 'Verso',
  'consigne': 'Consigne',
  'reponseAttendue': 'Réponse attendue',
  'astuceErreur': 'Indice (après une erreur)',
  'explication': 'Explication',
  'reponsesMultiples': 'Réponses multiples (une par trou, dans l\'ordre)',
  'options': 'Options',
  'reponsesAcceptees': 'Autres réponses acceptées',
};

/// Brouillon d'une astuce, d'un exercice ou d'une question de quiz. Part du
/// JSON complet : un champ que l'écran ne montre pas est gardé tel quel.
class _Brouillon {
  /// Rang dans la leçon d'origine (null = ajoutée).
  final int? origine;
  final Map<String, dynamic> base;
  final Map<String, TextEditingController> textes = {};
  final Map<String, List<TextEditingController>> listes = {};
  String type;

  /// Bonne réponse du quiz (-1 = à choisir).
  int correct;

  _Brouillon(
    this.origine,
    this.base, {
    required List<String> champs,
    List<String> champsListes = const [],
  }) : type = base['type'] as String? ?? '',
       correct = base['indexCorrect'] as int? ?? -1 {
    for (final c in champs) {
      textes[c] = TextEditingController(text: base[c] as String? ?? '');
    }
    for (final c in champsListes) {
      listes[c] = [
        for (final v in (base[c] as List? ?? const []))
          TextEditingController(text: '$v'),
      ];
    }
  }

  Map<String, dynamic> toJson() {
    final j = Map<String, dynamic>.from(base);
    for (final e in textes.entries) {
      j[e.key] = e.value.text;
    }
    for (final e in listes.entries) {
      j[e.key] = [for (final c in e.value) c.text];
    }
    if (listes.containsKey('reponsesMultiples')) {
      // Exercice : les champs facultatifs vides ne sont pas écrits.
      if (type.isEmpty) {
        j.remove('type');
      } else {
        j['type'] = type;
      }
    } else if (listes.containsKey('options')) {
      j['indexCorrect'] = correct;
    }
    return j;
  }

  Iterable<TextEditingController> get controleurs => [
    ...textes.values,
    for (final l in listes.values) ...l,
  ];
}

_Brouillon _astuce(int? i, Map<String, dynamic> j) =>
    _Brouillon(i, j, champs: const ['question', 'reponse']);

_Brouillon _exercice(int? i, Map<String, dynamic> j) => _Brouillon(
  i,
  j,
  champs: const [
    'question',
    'consigne',
    'reponseAttendue',
    'astuceErreur',
    'explication',
  ],
  champsListes: const ['reponsesMultiples', 'options', 'reponsesAcceptees'],
);

_Brouillon _quiz(int? i, Map<String, dynamic> j) => _Brouillon(
  i,
  j,
  champs: const ['question'],
  champsListes: const ['options'],
);

/// Voir et modifier tout le contenu d'une leçon enregistrée. Se ferme avec un
/// [ResultatEdition], ou rien si on annule.
class EditionLeconView extends StatefulWidget {
  final LeconImportee initiale;

  /// Titres des autres leçons : refusés.
  final Set<String> titresInterdits;

  /// Clés des questions où Émile a une progression (ou masquées) : un gros
  /// changement de leur texte demande quoi faire.
  final Set<String> suivies;

  const EditionLeconView({
    super.key,
    required this.initiale,
    this.titresInterdits = const {},
    this.suivies = const {},
  });

  @override
  State<EditionLeconView> createState() => _EditionLeconViewState();
}

class _EditionLeconViewState extends State<EditionLeconView> {
  late final LessonModel _depart = widget.initiale.lecon;
  late final _titre = TextEditingController(text: _depart.titre);
  late final _code = TextEditingController(text: _depart.code);
  late final _matiere = TextEditingController(text: widget.initiale.matiere);
  late final _niveau = TextEditingController(text: _depart.niveau);
  late final _succes = TextEditingController(text: _depart.succes);

  late final Map<TypeQuestion, List<_Brouillon>> _questions = {
    TypeQuestion.astuce: [
      for (var i = 0; i < _depart.astuces.length; i++)
        _astuce(i, _depart.astuces[i].toJson()),
    ],
    TypeQuestion.exercice: [
      for (var i = 0; i < _depart.exercices.length; i++)
        _exercice(i, _depart.exercices[i].toJson()),
    ],
    TypeQuestion.quiz: [
      for (var i = 0; i < _depart.quiz.length; i++)
        _quiz(i, _depart.quiz[i].toJson()),
    ],
  };
  final List<TextEditingController> _aLiberer = [];
  late final String _signatureDepart;
  String? _erreur;

  @override
  void initState() {
    super.initState();
    _signatureDepart = jsonEncode(_json());
  }

  @override
  void dispose() {
    for (final c in [
      _titre,
      _code,
      _matiere,
      _niveau,
      _succes,
      for (final l in _questions.values)
        for (final b in l) ...b.controleurs,
      ..._aLiberer,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  List<Map<String, dynamic>> _liste(TypeQuestion t) => [
    for (final b in _questions[t]!) b.toJson(),
  ];

  /// La leçon au format d'import.
  Map<String, dynamic> _json() => {
    'matiere': _matiere.text,
    'titre': _titre.text,
    'niveau': _niveau.text,
    'succes': _succes.text,
    'code': _code.text,
    'astuces': _liste(TypeQuestion.astuce),
    'exercices': _liste(TypeQuestion.exercice),
    'quiz': _liste(TypeQuestion.quiz),
    if (_depart.dictee != null) 'dictee': _depart.dictee!.toJson(),
  };

  Future<void> _enregistrer() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final origines = {
      for (final e in _questions.entries)
        e.key: [for (final b in e.value) b.origine],
    };
    final LeconImportee res;
    try {
      if (_matiere.text.trim().isEmpty) {
        throw const FormatException('❌ Le champ « Matière » est vide.');
      }
      res = validerModification(_json(), _depart, origines);
      if (titreDejaPris(res.lecon.titre, widget.titresInterdits)) {
        throw const FormatException(
          '❌ Titre : une autre leçon porte déjà ce titre.',
        );
      }
    } on FormatException catch (e) {
      setState(() => _erreur = e.message);
      return;
    }
    setState(() => _erreur = null);

    // Questions dont le texte change beaucoup et où Émile a déjà travaillé.
    final importantes = <(String, String)>[];
    final anciennes = {
      for (final q in questionsDeLecon(_depart)) (q.type, q.index): q.cle,
    };
    for (final t in TypeQuestion.values) {
      final avant = textesDe(_depart, t);
      final apres = textesDe(res.lecon, t);
      for (var i = 0; i < apres.length; i++) {
        final o = origines[t]![i];
        if (o == null) continue;
        final cle = anciennes[(t, o)]!;
        if (widget.suivies.contains(cle) &&
            changementImportant(avant[o], apres[i])) {
          importantes.add((
            cle,
            '${nomQuestion(t, i)}\nAvant : ${texteAffiche(avant[o])}\n'
                'Après : ${texteAffiche(apres[i])}',
          ));
        }
      }
    }
    var aZero = <String>{};
    if (importantes.isNotEmpty) {
      final choix = await _demanderProgression(importantes);
      if (choix == null || !mounted) return;
      aZero = choix;
    }
    Navigator.pop(
      context,
      ResultatEdition(res, origines: origines, aZero: aZero),
    );
  }

  /// Renvoie les clés à repartir de zéro, ou null pour revenir à la leçon.
  Future<Set<String>?> _demanderProgression(List<(String, String)> questions) {
    final aZero = <String>{};
    return showDialog<Set<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, maj) => AlertDialog(
          title: const Text('Ces questions ont beaucoup changé'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'La progression d\'Émile est gardée, sauf pour les '
                    'questions cochées.',
                  ),
                  for (final (cle, texte) in questions)
                    CheckboxListTile(
                      key: Key('zero_$cle'),
                      contentPadding: EdgeInsets.zero,
                      value: aZero.contains(cle),
                      title: Text(texte, style: const TextStyle(fontSize: 13)),
                      subtitle: const Text('Repartir à zéro'),
                      onChanged: (v) => maj(
                        () => v == true ? aZero.add(cle) : aZero.remove(cle),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('REVENIR'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, aZero),
              child: const Text('CONTINUER'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _abandonner() async {
    if (jsonEncode(_json()) == _signatureDepart) {
      Navigator.pop(context);
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Quitter sans enregistrer ?'),
        content: const Text('Les modifications seront perdues.'),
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

  // ── Écran ────────────────────────────────────────────────────────────────
  Widget _champ(TextEditingController c, String libelle, {Key? key}) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: key,
          controller: c,
          minLines: 1,
          maxLines: null,
          decoration: InputDecoration(
            labelText: libelle,
            border: const OutlineInputBorder(),
            isDense: true,
          ),
        ),
        // Aperçu d'une formule tel qu'Émile la verra.
        ListenableBuilder(
          listenable: c,
          builder: (_, _) => contientFormule(c.text)
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                  child: TexteMaths(
                    c.text,
                    dessinerTout: true,
                    style: const TextStyle(fontSize: 16),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    ),
  );

  Widget _poubelle(String info, VoidCallback action, {Key? key}) => IconButton(
    key: key,
    tooltip: info,
    visualDensity: VisualDensity.compact,
    icon: const Icon(Icons.delete, color: LaboPalette.rouge),
    onPressed: () => setState(action),
  );

  /// Liste de textes (options, réponses). [quiz] : case de la bonne réponse.
  List<Widget> _listeTextes(
    _Brouillon b,
    String champ,
    String cle, {
    bool quiz = false,
  }) {
    final l = b.listes[champ]!;
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(
          quiz ? 'Options (coche la bonne réponse)' : _libelles[champ]!,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
        ),
      ),
      for (var i = 0; i < l.length; i++)
        Row(
          key: ObjectKey(l[i]),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (quiz)
              IconButton(
                key: Key('${cle}_correct_$i'),
                tooltip: 'Bonne réponse',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  b.correct == i
                      ? Icons.check_circle
                      : Icons.radio_button_unchecked,
                  color: b.correct == i ? LaboPalette.good : LaboPalette.muted,
                ),
                onPressed: () => setState(() => b.correct = i),
              ),
            Expanded(
              child: _champ(
                l[i],
                '${i + 1}',
                key: Key('${cle}_${champ}_$i'),
              ),
            ),
            _poubelle('Supprimer cette case', () {
              _aLiberer.add(l.removeAt(i));
              if (b.correct == i) {
                b.correct = -1;
              } else if (b.correct > i) {
                b.correct--;
              }
            }, key: Key('${cle}_supprimer_${champ}_$i')),
          ],
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: Key('${cle}_ajouter_$champ'),
          onPressed: () => setState(() => l.add(TextEditingController())),
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Ajouter une case'),
        ),
      ),
    ];
  }

  List<Widget> _corps(TypeQuestion t, _Brouillon b, String cle) {
    Widget texte(String champ, [String? libelle]) => _champ(
      b.textes[champ]!,
      libelle ?? _libelles[champ]!,
      key: Key('${cle}_$champ'),
    );
    switch (t) {
      case TypeQuestion.astuce:
        return [texte('question', 'Recto'), texte('reponse')];
      case TypeQuestion.quiz:
        return [
          texte('question'),
          ..._listeTextes(b, 'options', cle, quiz: true),
        ];
      case TypeQuestion.exercice:
        return [
          DropdownButtonFormField<String>(
            key: Key('${cle}_type'),
            initialValue: b.type,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Type',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: [
              for (final e in _nomsTypes.entries)
                DropdownMenuItem(value: e.key, child: Text(e.value)),
              if (!_nomsTypes.containsKey(b.type))
                DropdownMenuItem(value: b.type, child: Text(b.type)),
            ],
            onChanged: (v) => setState(() => b.type = v ?? b.type),
          ),
          const SizedBox(height: 8),
          texte('consigne'),
          texte('question', 'Question ([?] = un trou)'),
          texte('reponseAttendue'),
          ..._listeTextes(b, 'reponsesMultiples', cle),
          ..._listeTextes(b, 'options', cle),
          ..._listeTextes(b, 'reponsesAcceptees', cle),
          texte('astuceErreur'),
          texte('explication'),
        ];
    }
  }

  Widget _carte(TypeQuestion t, int i) {
    final l = _questions[t]!;
    final b = l[i];
    final cle = '${t.name}_$i';
    void deplacer(int vers) => setState(() => l.insert(vers, l.removeAt(i)));
    return Card(
      key: ObjectKey(b),
      margin: const EdgeInsets.only(bottom: 8),
      child: ExpansionTile(
        initiallyExpanded: b.origine == null,
        title: Text(
          nomQuestion(t, i),
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
        ),
        subtitle: ListenableBuilder(
          listenable: b.textes['question']!,
          builder: (_, _) => TexteMaths(
            b.textes['question']!.text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        childrenPadding: const EdgeInsets.all(10),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ..._corps(t, b, cle),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              IconButton(
                key: Key('monter_$cle'),
                tooltip: 'Monter',
                icon: const Icon(Icons.arrow_upward),
                onPressed: i == 0 ? null : () => deplacer(i - 1),
              ),
              IconButton(
                key: Key('descendre_$cle'),
                tooltip: 'Descendre',
                icon: const Icon(Icons.arrow_downward),
                onPressed: i == l.length - 1 ? null : () => deplacer(i + 1),
              ),
              _poubelle('Supprimer', () {
                final retire = l.removeAt(i);
                _aLiberer.addAll(retire.controleurs);
              }, key: Key('supprimer_$cle')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _section(TypeQuestion t, String titre, String ajouter) => Card(
    color: Colors.transparent,
    elevation: 0,
    margin: const EdgeInsets.only(bottom: 8),
    child: ExpansionTile(
      key: Key('section_${t.name}'),
      tilePadding: EdgeInsets.zero,
      maintainState: true,
      title: Text(
        '$titre (${_questions[t]!.length})',
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
      ),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < _questions[t]!.length; i++) _carte(t, i),
        OutlinedButton.icon(
          key: Key('ajouter_${t.name}'),
          onPressed: () => setState(
            () => _questions[t]!.add(switch (t) {
              TypeQuestion.astuce => _astuce(null, {
                'question': '',
                'reponse': '',
              }),
              TypeQuestion.exercice => _exercice(
                null,
                const ExerciseModel(
                  question: '',
                  consigne: '',
                  astuceErreur: '',
                ).toJson(),
              ),
              TypeQuestion.quiz => _quiz(null, {
                'question': '',
                'options': ['', ''],
              }),
            }),
          ),
          icon: const Icon(Icons.add),
          label: Text(ajouter),
        ),
      ],
    ),
  );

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
          title: const Text('Modifier la leçon'),
          actions: [
            TextButton(onPressed: _abandonner, child: const Text('Annuler')),
          ],
        ),
        // Le message d'erreur et le bouton restent toujours visibles.
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              8 + MediaQuery.of(context).viewInsets.bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_erreur != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      _erreur!,
                      key: const Key('erreur_edition'),
                      style: const TextStyle(
                        color: LaboPalette.rouge,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ElevatedButton.icon(
                  key: const Key('enregistrer_lecon'),
                  onPressed: _enregistrer,
                  icon: const Icon(Icons.check_circle),
                  label: const Text('Enregistrer'),
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    backgroundColor: Colors.green.shade700,
                    foregroundColor: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _champ(_titre, 'Titre', key: const Key('titre_lecon')),
                  _champ(
                    _code,
                    'Code de la fiche (ex : G6, Num4)',
                    key: const Key('code_lecon'),
                  ),
                  _champ(_matiere, 'Matière', key: const Key('matiere_lecon')),
                  _champ(
                    _niveau,
                    'Niveau (ex : CE2, CM1)',
                    key: const Key('niveau_lecon'),
                  ),
                  _champ(
                    _succes,
                    'Badge : emoji puis nom',
                    key: const Key('succes_lecon'),
                  ),
                  _section(
                    TypeQuestion.astuce,
                    'Astuces',
                    'Ajouter une astuce',
                  ),
                  _section(
                    TypeQuestion.exercice,
                    'Exercices',
                    'Ajouter un exercice',
                  ),
                  _section(
                    TypeQuestion.quiz,
                    'Quiz',
                    'Ajouter une question de quiz',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
