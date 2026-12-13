import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../logic/dictee_groupes.dart' show precisionAuto;
import '../logic/dictee_logic.dart';
import '../logic/edition_logic.dart';
import '../logic/lecon_json_logic.dart';
import '../logic/memoire.dart';
import '../models/lesson_model.dart';
import '../services/gemini_key_store.dart';
import '../services/gemini_lecon_service.dart';
import '../services/gemini_quota_store.dart';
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
  final TextEditingController traduction;
  final TextEditingController emoji;
  final TextEditingController contexte;
  final List<TextEditingController> formes;
  final List<TextEditingController> phrases;

  /// Phrases à sujet nom : singulier (il, elle), puis pluriel (ils, elles).
  final List<TextEditingController> noms;
  String categorie;
  final MotDictee? origine;

  _Brouillon(MotDictee? m)
    : origine = m,
      mot = TextEditingController(text: m?.mot),
      traduction = TextEditingController(text: m?.traduction),
      emoji = TextEditingController(text: m?.emoji),
      contexte = TextEditingController(text: m?.contexte),
      noms = [
        for (final p in _nomsParNombre(m)) TextEditingController(text: p),
      ],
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

  /// Range les phrases à sujet nom enregistrées : [singulier, pluriel].
  static List<String> _nomsParNombre(MotDictee? m) {
    final res = ['', ''];
    final reste = <String>[];
    for (final p in m?.phrasesNoms ?? const <PhraseNom>[]) {
      var i = -1;
      for (final (j, personne) in const [2, 5].indexed) {
        final forme = _element(m!.formes, personne).trim();
        if (res[j].isEmpty &&
            forme.isNotEmpty &&
            sujetNom(p.phrase, decomposerForme(forme).verbe) != null) {
          i = j;
          break;
        }
      }
      if (i < 0) {
        reste.add(p.phrase);
      } else {
        res[i] = p.phrase;
      }
    }
    // Une phrase non reconnue reste visible, pour que le parent la corrige.
    for (final phrase in reste) {
      final i = res.indexOf('');
      if (i >= 0) res[i] = phrase;
    }
    return res;
  }

  List<TextEditingController> get tous => [
    mot,
    traduction,
    emoji,
    contexte,
    ...formes,
    ...phrases,
    ...noms,
  ];

  /// Le mot tel que saisi (null s'il est vide).
  MotDictee? saisi() {
    final texte = mot.text.trim();
    if (texte.isEmpty) return null;
    final verbe = categorie == 'verbe';
    final f = [for (final c in formes) c.text.trim()];
    final p = [for (final c in phrases) c.text.trim()];
    final n = [
      for (final c in noms)
        if (c.text.trim().isNotEmpty) c.text.trim(),
    ];
    // Hors verbe, des formes déjà présentes sont gardées telles quelles.
    final garde = !verbe && origine?.categorie == categorie ? origine : null;
    return MotDictee(
      mot: texte,
      categorie: categorie,
      contexte: contexte.text.trim(),
      traduction: traduction.text.trim(),
      emoji: emoji.text.trim(),
      formes: verbe && f.any((x) => x.isNotEmpty)
          ? f
          : garde?.formes ?? const [],
      phrasesFormes: verbe && p.any((x) => x.isNotEmpty)
          ? p
          : garde?.phrasesFormes ?? const [],
      phrasesNoms: verbe
          ? [
              for (final phrase in n)
                // Phrase inchangée : son pronom est gardé.
                origine?.phrasesNoms
                        .where((x) => x.phrase == phrase)
                        .firstOrNull ??
                    PhraseNom(phrase),
            ]
          : garde?.phrasesNoms ?? const [],
    );
  }

  void dispose() {
    for (final c in tous) {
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

  /// Fabrique du client réseau pour Gemini (faux client dans les tests).
  final http.Client Function()? nouveauClient;

  const DicteeEditionView({
    super.key,
    required this.initiale,
    this.titresExistants = const {},
    this.titresInterdits = const {},
    this.complet = false,
    this.nouveauClient,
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

  /// La précision de chaque phrase (créée à la première demande).
  final Map<TextEditingController, TextEditingController> _precisions = {};

  TextEditingController _precision(TextEditingController phrase) =>
      _precisions.putIfAbsent(
        phrase,
        () => TextEditingController(
          text: _depart.precisions[phrase.text.trim()] ?? '',
        ),
      );
  late final _matiere = TextEditingController(text: widget.initiale.matiere);
  late final _niveau = TextEditingController(
    text: widget.initiale.lecon.niveau,
  );
  late final _succes = TextEditingController(
    text: widget.initiale.lecon.succes,
  );
  final List<Object> _aLiberer = [];

  late final List<ExerciseModel> _classements = [
    for (final e in widget.initiale.lecon.exercices)
      if (e.type == ExerciseType.classement) e,
  ];

  /// Exercice « classer » sur la règle : présent, et boîtes choisies par le
  /// parent (« » : mot non classé). Sans choix, la règle sur c, ç et qu classe.
  late bool _classer = _classements.isNotEmpty;
  final Map<_Brouillon, String> _choix = {};
  late final String _classementDepart;

  String? _boiteAuto(_Brouillon b) =>
      categorieSelonRegle(_regle.text, _langue, b.mot.text);

  String _boite(_Brouillon b) => _choix[b] ?? _boiteAuto(b) ?? '';

  List<(String, String)> _rangement() => [
    for (final b in _mots)
      if (b.mot.text.trim().isNotEmpty) (b.mot.text.trim(), _boite(b)),
  ];

  String _signatureClassement() => _classer
      ? [for (final (m, boite) in _rangement()) '$m\u0002$boite'].join('\u0001')
      : '';

  /// Les exercices à enregistrer : inchangés si le parent n'a rien touché au
  /// classement.
  List<ExerciseModel> _exercices() {
    final avant = widget.initiale.lecon.exercices;
    if (_signatureClassement() == _classementDepart) return avant;
    return [
      for (final e in avant)
        if (e.type != ExerciseType.classement) e,
      if (_classer)
        ...exercicesRegle(_rangement(), modele: _classements.firstOrNull),
    ];
  }

  String? _erreur;

  /// Clé Gemini de l'appareil (`null` : pas de bouton de complément).
  String? _cle;
  ControleGemini? _completion;
  String? _erreurCompletion;
  late final String _signatureDepart;

  /// Jour d'ajout de la feuille (aujourd'hui pour une nouvelle).
  late final String _ajoutee = _depart.ajoutee.isNotEmpty
      ? _depart.ajoutee
      : jourLocal(DateTime.now());

  /// Jour du bilan choisi par le parent, ou déjà enregistré.
  late String _dateBilan = _depart.dateBilan;

  /// Le jour affiché : choisi, sinon le lundi (ou vendredi en anglais) qui
  /// suit l'ajout.
  DateTime get _bilan => dateDuBilan(
    DicteeModel(
      langue: _langue,
      mots: const [],
      ajoutee: _ajoutee,
      dateBilan: _dateBilan,
    ),
  )!;

  /// La dictée telle qu'elle est saisie.
  DicteeModel _saisie() => DicteeModel(
    regle: _regle.text.trim(),
    langue: _langue,
    mots: [for (final b in _mots) ?b.saisi()],
    phrases: [
      for (final c in _phrases)
        if (c.text.trim().isNotEmpty) c.text.trim(),
    ],
    precisions: {
      for (final c in _phrases)
        if (c.text.trim().isNotEmpty && _precision(c).text.trim().isNotEmpty)
          c.text.trim(): _precision(c).text.trim(),
    },
    ajoutee: _ajoutee,
    // Modification sans rien choisir : le champ reste absent.
    dateBilan: _dateBilan.isEmpty && !widget.complet
        ? jourLocal(_bilan)
        : _dateBilan,
  );

  String _signature() => [
    for (final c in [_titre, _code, _regle, _matiere, _niveau, _succes]) c.text,
    _langue,
    _dateBilan,
    for (final b in _mots) ...[b.categorie, for (final c in b.tous) c.text],
    _signatureClassement(),
    '|',
    for (final c in _phrases) c.text,
    for (final c in _phrases) _precision(c).text,
  ].join('\u0001');

  @override
  void initState() {
    super.initState();
    if (_classer) {
      final lus = classementDe(_classements);
      for (final b in _mots) {
        final boite = lus[noyauMot(b.mot.text)] ?? '';
        if (boite != (_boiteAuto(b) ?? '')) _choix[b] = boite;
      }
    }
    _classementDepart = _signatureClassement();
    _signatureDepart = _signature();
    lireCleGemini().then((cle) {
      if (mounted) setState(() => _cle = cle);
    });
  }

  /// Demande à Gemini des phrases pour les mots absents ; la saisie reste.
  Future<void> _completer() async {
    final cle = _cle;
    if (cle == null || _completion != null) return;
    final controle = ControleGemini();
    setState(() {
      _completion = controle;
      _erreurCompletion = null;
    });
    final client = (widget.nouveauClient ?? http.Client.new)();
    try {
      var appels = 0;
      var jetons = 0;
      final suite = await completerPhrasesDictee(
        apiKey: cle,
        dictee: _saisie(),
        modelePrefere: await lireModeleGeminiPrefere(),
        modelesEnQuota: await lireModelesGeminiEnQuota(),
        client: client,
        controle: controle,
        surUtilisation: (n) {
          appels++;
          jetons += n;
        },
      );
      await GeminiQuotaStore.enregistrerCompletion(
        appelsRecus: appels,
        jetons: jetons,
        echec: suite.appelEchoue ? suite.erreur!.message : null,
      );
      if (!mounted) return;
      setState(() {
        // La saisie a pu changer pendant l'attente : on trie de nouveau.
        for (final p in phrasesUtiles(_saisie(), suite.ajoutees)) {
          _phrases.add(TextEditingController(text: p));
        }
        _erreurCompletion =
            suite.erreur?.message.split('\n').first ??
            (motsNonCouverts(_saisie()).isEmpty
                ? null
                : 'Il reste des mots à placer.');
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _erreurCompletion = 'Impossible de compléter les phrases.',
        );
      }
    } finally {
      client.close();
      if (mounted) setState(() => _completion = null);
    }
  }

  Future<bool> _confirmerMotsManquants(int nombre) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Enregistrer quand même ?'),
        content: Text('Mots absents des phrases : $nombre.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('RETOUR'),
          ),
          TextButton(
            key: const Key('enregistrer_incomplet'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ENREGISTRER'),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  @override
  void dispose() {
    _completion?.annuler();
    for (final c in [
      _titre,
      _code,
      _regle,
      _matiere,
      _niveau,
      _succes,
      ..._phrases,
      ..._precisions.values,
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
    final dictee = _saisie();
    final mots = dictee.mots;
    for (final m in mots) {
      final remplies = m.formes.where((f) => f.isNotEmpty).length;
      if (m.estVerbe && remplies > 0 && remplies < kNbPersonnes) {
        erreur = 'Verbe « ${m.mot} » : remplis les 6 formes (ou aucune).';
      }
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
    final manquants = motsNonCouverts(dictee).length;
    final ignorePhrases = _langue == 'en' && dictee.phrases.isEmpty;
    if (!ignorePhrases && manquants > 0) {
      if (!await _confirmerMotsManquants(manquants)) return;
      if (!mounted) return;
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
      dictee: dictee,
      exercices: _exercices(),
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

  /// « Précision » dite par la voix après la phrase, quand rien ne permet de
  /// la deviner. Vide : l'appli met d'elle-même « ils, au pluriel » dans les
  /// cas sûrs (montré sous le champ).
  List<Widget> _champPrecision(int i) {
    final auto = precisionAuto(
      _phrases[i].text,
      precedente: i > 0 ? _phrases[i - 1].text : '',
    );
    return [
      _champ(
        _precision(_phrases[i]),
        'Précision dite par la voix (facultatif, ex : « ils, au pluriel »)',
        key: Key('precision_$i'),
      ),
      if (auto.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            'La voix ajoute d\'elle-même : « $auto » (écris « - » pour ne '
            'rien dire).',
            style: const TextStyle(fontSize: 12, color: LaboPalette.muted),
          ),
        ),
    ];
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
            if (_langue == 'en') ...[
              const SizedBox(height: 4),
              _champ(
                b.traduction,
                'Traduction en français (indice)',
                key: Key('traduction_$i'),
              ),
              _champ(
                b.emoji,
                'Emoji (facultatif, ex : 🚌)',
                key: Key('emoji_$i'),
              ),
            ],
            const SizedBox(height: 4),
            _champ(b.contexte, 'Phrase dite avec le mot', lignes: 2),
            if (b.categorie == 'verbe')
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                maintainState: true,
                title: Text(
                  b.formes.every((c) => c.text.trim().isNotEmpty)
                      ? 'Présent : 6 formes et leurs phrases (à vérifier)'
                      : formeFigee(b.mot.text, _langue)
                      ? 'Forme figée : apprise telle quelle, sans tableau'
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
                  _champ(
                    b.noms[0],
                    'Avec un nom au singulier (ex : La fée peut…)',
                    lignes: 2,
                    key: Key('nom_singulier_$i'),
                  ),
                  _champ(
                    b.noms[1],
                    'Avec un nom au pluriel (ex : Les gens peuvent…)',
                    lignes: 2,
                    key: Key('nom_pluriel_$i'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _choixDate() {
    final choisie = _bilan;
    final aujourdhui = lireJour(jourLocal(DateTime.now()))!;
    final jours = {
      for (var i = 0; i <= 28; i++)
        jourLocal(
          DateTime(aujourdhui.year, aujourdhui.month, aujourdhui.day + i),
        ),
      jourLocal(choisie),
    }.toList()..sort();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _langue == 'en'
              ? '📅 English test à l\'école'
              : '📅 Dictée bilan à l\'école',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        DropdownButton<String>(
          key: const Key('date_bilan'),
          value: jourLocal(choisie),
          items: [
            for (final j in jours)
              DropdownMenuItem(
                value: j,
                child: Text(libelleJour(lireJour(j)!)),
              ),
          ],
          onChanged: (v) => setState(() => _dateBilan = v ?? _dateBilan),
        ),
        Text(
          ecartJours(aujourdhui, choisie) <= 0
              ? 'Ce jour est arrivé ou passé : l\'appli proposera la dictée '
                    'de mots.'
              : 'La veille, l\'appli propose la dictée bilan blanche.',
          style: const TextStyle(color: LaboPalette.muted, fontSize: 13),
        ),
      ],
    );
  }

  /// Mots absents des phrases du bilan, mis à jour pendant la saisie.
  Widget _couverture() => ListenableBuilder(
    listenable: Listenable.merge([
      ..._phrases,
      for (final b in _mots) ...b.tous,
    ]),
    builder: (_, _) {
      final dictee = _saisie();
      if (_langue == 'en' && dictee.phrases.isEmpty) {
        return const Padding(
          key: Key('couverture'),
          padding: EdgeInsets.only(bottom: 8),
          child: Text(
            '🇬🇧 Liste d\'anglais : les phrases sont facultatives.',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: LaboPalette.good,
            ),
          ),
        );
      }
      final manquants = motsNonCouverts(dictee);
      final inutiles = [
        for (final m in dictee.mots)
          if (m.estVerbe)
            for (final p in m.phrasesNoms)
              if (![2, 5].any(
                (i) =>
                    i < m.formes.length &&
                    m.formes[i].isNotEmpty &&
                    sujetNom(p.phrase, decomposerForme(m.formes[i]).verbe) !=
                        null,
              ))
                p.phrase,
      ];
      return Padding(
        key: const Key('couverture'),
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              [
                manquants.isEmpty
                    ? '✅ Tous les mots sont employés dans les phrases.'
                    : '⚠️ Mots absents des phrases (${manquants.length}) : '
                          '${manquants.map((m) => m.mot).join(', ')}. Ajoute '
                          'ou corrige une phrase.',
                for (final p in inutiles)
                  '⚠️ Phrase avec un nom non utilisée (elle doit commencer '
                      'par le nom, suivi du verbe) : « $p »',
              ].join('\n'),
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: manquants.isEmpty && inutiles.isEmpty
                    ? Colors.green.shade800
                    : Colors.orange.shade900,
              ),
            ),
            if (manquants.isNotEmpty && _cle != null) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('completer_phrases'),
                onPressed: _completion != null ? null : _completer,
                icon: _completion != null
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.auto_awesome),
                label: const Text('Compléter les phrases'),
              ),
              if (_erreurCompletion != null)
                Text(
                  _erreurCompletion!,
                  style: const TextStyle(color: LaboPalette.rouge),
                ),
            ],
          ],
        ),
      );
    },
  );

  /// L'exercice « classer » sur la règle, que le parent voit et corrige.
  Widget _blocClassement() => ListenableBuilder(
    listenable: Listenable.merge([_regle, for (final b in _mots) b.mot]),
    builder: (_, _) {
      final sons = sonsDeLaRegle(_regle.text, _langue);
      if (!_classer) {
        if (sons == null || exercicesRegle(_rangement()).isEmpty) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: OutlinedButton.icon(
            key: const Key('creer_classement'),
            onPressed: () => setState(() => _classer = true),
            icon: const Icon(Icons.category),
            label: const Text('Ajouter l\'exercice « classer » sur la règle'),
          ),
        );
      }
      final boites = <String>{
        ...?sons,
        ...classementDe(_classements).values,
        ..._choix.values,
      }..remove('');
      final series = exercicesRegle(_rangement()).length;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 20),
          const Text(
            'Exercice sur la règle : classer les mots',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
          ),
          Text(
            series == 0
                ? '⚠️ Il faut des mots dans au moins 2 boîtes : pas '
                      'd\'exercice.'
                : '$series série${series > 1 ? 's' : ''}. Un mot « pas classé » '
                      'n\'est pas demandé.',
          ),
          for (final (i, b) in _mots.indexed)
            if (b.mot.text.trim().isNotEmpty)
              Row(
                children: [
                  Expanded(child: Text(b.mot.text.trim())),
                  const SizedBox(width: 8),
                  DropdownButton<String>(
                    key: Key('boite_$i'),
                    value: boites.contains(_boite(b)) ? _boite(b) : '',
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('pas classé'),
                      ),
                      for (final x in boites)
                        DropdownMenuItem(value: x, child: Text(x)),
                    ],
                    onChanged: (v) => setState(() => _choix[b] = v ?? ''),
                  ),
                ],
              ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const Key('retirer_classement'),
              onPressed: () => setState(() => _classer = false),
              child: const Text('Retirer cet exercice'),
            ),
          ),
        ],
      );
    },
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
          title: Text(
            widget.complet ? 'Modifier la dictée' : 'Vérifier la dictée',
          ),
          actions: [
            if (widget.complet)
              TextButton(onPressed: _abandonner, child: const Text('Annuler')),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Center(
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
                    _champ(_regle, 'Règle de la semaine', lignes: 20),
                    _choixDate(),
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
                    _blocClassement(),
                    const SizedBox(height: 20),
                    const Text(
                      'Phrases de la dictée bilan blanche (tous les mots)',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 8),
                    _couverture(),
                    for (var i = 0; i < _phrases.length; i++)
                      Row(
                        key: ObjectKey(_phrases[i]),
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _champ(
                                  _phrases[i],
                                  'Phrase ${i + 1}',
                                  lignes: 3,
                                ),
                                if (_langue != 'en') ..._champPrecision(i),
                              ],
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
      ),
    );
  }
}
