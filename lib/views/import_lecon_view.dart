import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../logic/dictee_logic.dart';
import '../logic/lecon_json_logic.dart';
import '../logic/texte_maths.dart';
import '../logic/trophees_logic.dart';
import '../models/lesson_model.dart';
import '../services/choisir_photo.dart';
import '../services/dictee_bilan_service.dart';
import '../services/gemini_key_store.dart';
import '../services/gemini_lecon_service.dart';
import '../services/gemini_quota_store.dart';
import '../services/ouvrir_lien.dart';
import '../services/settings_service.dart';
import '../theme.dart';
import '../widgets/attente_gemini.dart';
import '../widgets/badge_rond.dart';
import '../widgets/dialogue_cle_gemini.dart';
import '../widgets/dialogue_modeles_gemini.dart';
import 'comparer_modeles_view.dart';
import 'dictee_edition_view.dart';
import '../services/ecran_allume.dart';

/// Import d'une leçon : création directe depuis une photo (Gemini sur Android
/// et Windows) ou collage manuel d'un code JSON.
class ImportLeconView extends StatefulWidget {
  final void Function(String matiere, LessonModel lecon) onLessonImported;
  final String? titreForce;
  final String? niveauForce;

  /// Titres déjà pris, et parmi eux ceux des dictées : on n'écrase jamais une
  /// dictée (ni rien avec une dictée) sans confirmation.
  final Set<String> titresExistants;
  final Set<String> titresDictees;

  /// Fabrique du client réseau pour Gemini (faux client dans les tests).
  final http.Client Function()? nouveauClient;

  const ImportLeconView({
    super.key,
    required this.onLessonImported,
    this.titreForce,
    this.niveauForce,
    this.titresExistants = const {},
    this.titresDictees = const {},
    this.nouveauClient,
  });

  @override
  State<ImportLeconView> createState() => _ImportLeconViewState();
}

class _ImportLeconViewState extends State<ImportLeconView> {
  final _jsonController = TextEditingController();
  final _precisionController = TextEditingController();
  final _codeController = TextEditingController();
  bool _feuilleDictee = false;
  bool _listeAnglais = false;

  final List<PhotoLecon> _photos = [];
  String? _cleGemini;
  String? _modelePrefere;
  String? _nomModelePrefere;
  bool _chargementModeles = false;
  bool _cleChargee = false;
  UtilisationGeminiJour? _utilisationGemini;
  bool _enCours = false;
  ControleGemini? _controle;

  /// Les phrases d'une dictée collée sont en cours de complément.
  bool _completionCollee = false;
  String? _erreurPhoto;
  ErreurGeminiLecon? _erreurGemini;
  String? _errorMessage;
  LeconImportee? _apercu;

  @override
  void initState() {
    super.initState();
    EcranAllume.garder();
    _chargerCle();
  }

  Future<void> _chargerCle() async {
    final cle = await lireCleGemini();
    final modele = await lireModeleGeminiPrefere();
    final nomModele = await lireNomModeleGeminiPrefere();
    final util = await GeminiQuotaStore.charger();
    if (!mounted) return;
    setState(() {
      _cleGemini = cle;
      _modelePrefere = modele;
      _nomModelePrefere = nomModele;
      _utilisationGemini = util;
      _cleChargee = true;
    });
  }

  Future<void> _choisirModeleGemini() async {
    final cle = _cleGemini;
    if (cle == null || _chargementModeles) return;
    setState(() {
      _chargementModeles = true;
      _erreurPhoto = null;
    });
    final nouveauClient = widget.nouveauClient ?? http.Client.new;
    final client = nouveauClient();
    try {
      final modeles = await listerModelesGeminiCompatibles(
        client: client,
        apiKey: cle,
        timeout: const Duration(seconds: 15),
      );
      final tests = await lireTestsModelesGemini();
      if (!mounted) return;
      // Liste reçue : plus de roue qui tourne derrière le menu.
      setState(() => _chargementModeles = false);
      final choix = await showDialog<ModeleGemini>(
        context: context,
        builder: (_) => DialogueModelesGemini(
          apiKey: cle,
          modeles: trierModelesPourMenu(modeles),
          tests: tests,
          modelePrefere: _modelePrefere,
          nouveauClient: nouveauClient,
        ),
      );
      if (choix != null) {
        final auto = choix.id.isEmpty;
        await enregistrerModeleGeminiPrefere(
          auto ? null : choix.id,
          nom: auto ? null : choix.nom,
        );
      }
      // Préférence et jauge (un test compte une demande).
      await _chargerCle();
    } on ErreurGeminiLecon catch (e) {
      if (!mounted) return;
      setState(() => _erreurPhoto = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _erreurPhoto = 'Impossible de charger la liste des modèles.',
      );
    } finally {
      client.close();
      if (mounted) setState(() => _chargementModeles = false);
    }
  }

  Future<void> _comparerModeles() async {
    final cle = _cleGemini;
    if (cle == null || _photos.isEmpty || _enCours) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ComparerModelesView(
          apiKey: cle,
          photos: List.of(_photos),
          commentaireParent: _precisionController.text,
          feuilleDictee: _feuilleDictee || _listeAnglais,
          nouveauClient: widget.nouveauClient ?? http.Client.new,
        ),
      ),
    );
    await _chargerCle();
  }

  @override
  void dispose() {
    // Écran fermé pendant l'attente : la demande est abandonnée.
    _controle?.annuler();
    _jsonController.dispose();
    _precisionController.dispose();
    _codeController.dispose();
    EcranAllume.relacher();
    super.dispose();
  }

  Future<void> _saisirCleSurPlace() async {
    final res = await demanderEtEnregistrerCleGemini(
      context,
      cleActuelle: _cleGemini,
    );
    if (!res.modifie || !mounted) return;
    setState(() {
      _cleGemini = res.cle;
      _erreurPhoto = null;
    });
  }

  /// Les sélecteurs de photo sont natifs : les tests ajoutent ici.
  @visibleForTesting
  void ajouterPhotoPourTest(PhotoLecon photo) =>
      setState(() => _photos.add(photo));

  Future<void> _prendrePhoto() async {
    if (_photos.length >= 3 || _enCours) return;
    setState(() => _erreurPhoto = null);
    try {
      final photo = await prendrePhotoAppareil();
      if (!mounted || photo == null) return;
      setState(() {
        if (_photos.length < 3) _photos.add(photo);
        _apercu = null;
      });
    } on ErreurGeminiLecon catch (e) {
      if (!mounted) return;
      setState(() => _erreurPhoto = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _erreurPhoto = "Impossible d'ajouter la photo.");
    }
  }

  Future<void> _choisirImages() async {
    if (_photos.length >= 3 || _enCours) return;
    setState(() => _erreurPhoto = null);
    try {
      final choisies = await choisirImagesAppareil();
      if (!mounted || choisies.isEmpty) return;
      setState(() {
        for (final p in choisies) {
          if (_photos.length >= 3) break;
          _photos.add(p);
        }
        _apercu = null;
      });
    } on ErreurGeminiLecon catch (e) {
      if (!mounted) return;
      setState(() => _erreurPhoto = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _erreurPhoto = "Impossible de lire l'image choisie.");
    }
  }

  Future<void> _fabriquerAvecGemini() async {
    final cle = _cleGemini;
    if (cle == null || _photos.isEmpty || _enCours) return;
    final controle = ControleGemini();
    controle.surChangement = () {
      if (mounted) setState(() {});
    };
    setState(() {
      _enCours = true;
      _controle = controle;
      _erreurPhoto = null;
      _erreurGemini = null;
      _apercu = null;
    });
    var jetonsRecus = 0;
    var appelsRecus = 0;
    String? echecCompletion;
    final client = (widget.nouveauClient ?? http.Client.new)();
    try {
      final lecon = await genererLeconDepuisPhotos(
        apiKey: cle,
        photos: List.of(_photos),
        commentaireParent: _precisionController.text,
        feuilleDictee: _feuilleDictee,
        listeAnglais: _listeAnglais,
        modelePrefere: _modelePrefere,
        modelesEnQuota: await lireModelesGeminiEnQuota(),
        client: client,
        controle: controle,
        surUtilisation: (jetons) {
          appelsRecus++;
          jetonsRecus += jetons;
        },
        surEchecCompletion: (e) => echecCompletion = e.message,
      );
      final util = await GeminiQuotaStore.enregistrer(
        appelsAjoutes:
            (appelsRecus > 0 ? appelsRecus : 1) +
            (echecCompletion != null ? 1 : 0),
        leconsAjoutees: 1,
        jetonsAjoutes: jetonsRecus,
        limiteAtteinte: echecCompletion?.contains('Limite gratuite') ?? false,
      );
      if (!mounted) return;
      setState(() {
        _apercu = lecon;
        _codeController.text = lecon.lecon.code ?? '';
        _utilisationGemini = util;
      });
    } on GenerationAnnulee catch (e) {
      // La demande envoyée compte dans la jauge, aucune leçon n'est gardée.
      final util = await GeminiQuotaStore.enregistrer(
        appelsAjoutes: appelsRecus > 0 ? appelsRecus : 1,
        jetonsAjoutes: jetonsRecus,
      );
      if (!mounted) return;
      setState(() {
        _erreurPhoto = e.message;
        _utilisationGemini = util;
      });
    } on ErreurGeminiLecon catch (e) {
      final estLimite =
          e.message.contains('Limite gratuite') || e.message.contains('429');
      final util = await GeminiQuotaStore.enregistrer(
        appelsAjoutes: appelsRecus > 0 ? appelsRecus : 1,
        jetonsAjoutes: jetonsRecus,
        limiteAtteinte: estLimite,
      );
      if (!mounted) return;
      setState(() {
        _erreurPhoto = e.message;
        _erreurGemini = e;
        _utilisationGemini = util;
      });
    } catch (e) {
      if (!mounted) return;
      final inattendue = erreurInattendueGemini(e, apiKey: cle);
      setState(() {
        _erreurPhoto = inattendue.message;
        _erreurGemini = inattendue;
      });
    } finally {
      client.close();
      if (mounted) {
        setState(() {
          _enCours = false;
          _controle = null;
        });
      }
    }
  }

  Future<void> _validerApercu() async {
    final apercu = _apercu;
    if (apercu == null) return;
    await _finaliser(
      LeconImportee(
        apercu.matiere,
        apercu.lecon.estDictee
            ? apercu.lecon
            : apercu.lecon.copyWith(code: _codeController.text),
      ),
      avecNiveau: true,
    );
  }

  /// Dernière étape commune : vérification de la liste pour une dictée,
  /// confirmation avant d'écraser, puis enregistrement.
  Future<void> _finaliser(
    LeconImportee importee, {
    bool avecNiveau = false,
  }) async {
    var matiere = importee.matiere;
    var lecon = importee.lecon;
    // Un remplacement garde toujours le titre et le niveau de la leçon, quel
    // que soit le chemin (photo ou code collé). Un code collé hors remplacement
    // garde son propre niveau.
    var niv = widget.niveauForce;
    if (avecNiveau) {
      niv ??= SettingsService().niveauActif == 'Tous'
          ? 'CE2'
          : SettingsService().niveauActif;
    }
    lecon = lecon.copyWith(titre: widget.titreForce, niveau: niv);
    if (lecon.estDictee) {
      lecon = preparerDicteeImportee(lecon);
      final res = await Navigator.of(context).push<LeconImportee>(
        MaterialPageRoute(
          builder: (_) => DicteeEditionView(
            initiale: LeconImportee(matiere, lecon),
            titresExistants: widget.titresExistants,
            nouveauClient: widget.nouveauClient,
          ),
        ),
      );
      if (res == null) return;
      matiere = res.matiere;
      lecon = res.lecon;
    } else if (widget.titresDictees.contains(lecon.titre)) {
      if (!await confirmerRemplacement(context, lecon.titre)) return;
    }
    if (!mounted) return;
    widget.onLessonImported(matiere, lecon);
    // Dictée de français : le texte bilan est fabriqué UNE fois, en
    // arrière-plan (jamais bloquant). Il reste « à relire » jusqu'à la
    // validation de Papa.
    final d = lecon.dictee;
    if (d != null) {
      unawaited(
        fabriquerBilanALImport(
          lecon.titre,
          d,
          nouveauClient: widget.nouveauClient,
        ),
      );
    }
    Navigator.pop(context);
  }

  Future<void> _openClaude() async {
    await ouvrirLien(
      'https://claude.ai/new?q=Le%C3%A7on%20pour%20le%20Labo%20d%27%C3%89mile',
    );
  }

  Future<void> _pasteAndImport() async {
    ClipboardData? data;
    try {
      data = await Clipboard.getData(Clipboard.kTextPlain);
    } catch (_) {
      setState(() {
        _errorMessage =
            "⚠️ Le navigateur a bloqué l'accès au presse-papiers. "
            'Colle le texte manuellement dans le champ ci-dessous.';
      });
      return;
    }
    final text = data?.text ?? '';
    if (text.isEmpty) {
      setState(() {
        _errorMessage =
            "⚠️ Le presse-papiers est vide. Copie d'abord le JSON "
            'depuis Claude, puis réessaie.';
      });
      return;
    }
    _jsonController.text = text;
    _importJsonLesson();
  }

  Future<void> _importJsonLesson() async {
    if (_enCours) return;
    setState(() => _errorMessage = null);
    final rawText = _jsonController.text.trim();
    if (rawText.isEmpty) return;

    final LeconImportee res;
    try {
      res = analyserJsonLecon(reparerEchappementsLatex(rawText));
    } on FormatException catch (e) {
      setState(() => _errorMessage = e.message);
      return;
    } catch (_) {
      setState(() {
        _errorMessage =
            '❌ Code JSON mal copié ou invalide. Vérifie la syntaxe.';
      });
      return;
    }
    final completee = await _completerDicteeCollee(res);
    if (mounted) await _finaliser(completee);
  }

  /// Dictée collée à laquelle il manque des mots : Gemini complète les phrases
  /// si une clé est enregistrée. En cas d'échec, elle est gardée telle quelle.
  Future<LeconImportee> _completerDicteeCollee(LeconImportee res) async {
    final d = res.lecon.dictee;
    if (d == null ||
        (d.langue == 'en' && d.phrases.isEmpty) ||
        motsNonCouverts(d).isEmpty) {
      return res;
    }
    setState(() => _enCours = true);
    http.Client? client;
    try {
      final cle = await lireCleGemini();
      if (cle == null || !mounted) return res;
      final controle = ControleGemini();
      controle.surChangement = () {
        if (mounted) setState(() {});
      };
      setState(() {
        _controle = controle;
        _completionCollee = true;
      });
      client = (widget.nouveauClient ?? http.Client.new)();
      var appels = 0;
      var jetons = 0;
      final suite = await completerPhrasesDictee(
        apiKey: cle,
        dictee: d,
        modelePrefere: await lireModeleGeminiPrefere(),
        modelesEnQuota: await lireModelesGeminiEnQuota(),
        client: client,
        controle: controle,
        surUtilisation: (n) {
          appels++;
          jetons += n;
        },
      );
      final util = await GeminiQuotaStore.enregistrerCompletion(
        appelsRecus: appels,
        jetons: jetons,
        echec: suite.appelEchoue ? suite.erreur!.message : null,
      );
      if (mounted) setState(() => _utilisationGemini = util);
      return LeconImportee(
        res.matiere,
        res.lecon.copyWith(
          dictee: d.copyWith(phrases: [...d.phrases, ...suite.ajoutees]),
        ),
      );
    } catch (_) {
      return res;
    } finally {
      client?.close();
      if (mounted) {
        setState(() {
          _enCours = false;
          _controle = null;
          _completionCollee = false;
        });
      }
    }
  }

  Widget _blocPhotoGemini() {
    final limiteAtteinte = _photos.length >= 3;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          '📸 Créer une leçon depuis une photo',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: LaboPalette.ink,
          ),
        ),
        const SizedBox(height: 8),
        if (_cleChargee && _cleGemini == null) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.amber.shade50,
              borderRadius: LaboShape.card,
              border: Border.all(color: LaboPalette.or),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Enregistre une seule fois ta clé Gemini gratuite pour '
                  'transformer une photo en leçon :',
                  style: TextStyle(fontSize: 13, color: LaboPalette.ink),
                ),
                const SizedBox(height: 8),
                ElevatedButton.icon(
                  onPressed: _enCours ? null : _saisirCleSurPlace,
                  icon: const Icon(Icons.key),
                  label: const Text(
                    'Enregistrer ma clé Gemini gratuite',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: LaboPalette.nuit,
                    foregroundColor: Colors.white,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (peutPrendrePhoto)
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: (limiteAtteinte || _enCours)
                      ? null
                      : _prendrePhoto,
                  icon: const Icon(Icons.camera_alt),
                  label: const Text('Prendre en photo'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: (limiteAtteinte || _enCours)
                      ? null
                      : _choisirImages,
                  icon: const Icon(Icons.photo_library),
                  label: const Text('Galerie'),
                ),
              ),
            ],
          )
        else
          OutlinedButton.icon(
            onPressed: (limiteAtteinte || _enCours) ? null : _choisirImages,
            icon: const Icon(Icons.folder_open),
            label: const Text('Choisir une photo de la leçon'),
          ),
        if (_photos.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (var i = 0; i < _photos.length; i++)
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.memory(
                        _photos[i].octets,
                        width: 78,
                        height: 78,
                        fit: BoxFit.cover,
                      ),
                    ),
                    if (!_enCours)
                      Positioned(
                        top: -6,
                        right: -6,
                        child: GestureDetector(
                          onTap: () => setState(() {
                            _photos.removeAt(i);
                            _apercu = null;
                          }),
                          child: Container(
                            width: 24,
                            height: 24,
                            decoration: const BoxDecoration(
                              color: LaboPalette.rouge,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.close,
                              size: 16,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ],
        const SizedBox(height: 10),
        TextField(
          controller: _precisionController,
          enabled: !_enCours,
          decoration: const InputDecoration(
            hintText: "Précision pour l'IA (facultatif, ex : CE2, table de 7…)",
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        const SizedBox(height: 10),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          value: _feuilleDictee,
          onChanged: _enCours
              ? null
              : (v) => setState(() {
                  _feuilleDictee = v;
                  if (v) _listeAnglais = false;
                }),
          title: const Text('📝 C\'est la feuille de dictée de la semaine'),
        ),
        SwitchListTile(
          key: const Key('switch_anglais'),
          contentPadding: EdgeInsets.zero,
          dense: true,
          value: _listeAnglais,
          onChanged: _enCours
              ? null
              : (v) => setState(() {
                  _listeAnglais = v;
                  if (v) _feuilleDictee = false;
                }),
          title: const Text('🇬🇧 C\'est une liste d\'anglais (English test)'),
        ),
        if (_feuilleDictee)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text(
              'Photographie la liste ET la fiche (3 photos au maximum).',
              key: Key('rappel_photos_dictee'),
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: LaboPalette.encre,
              ),
            ),
          ),
        SizedBox(
          height: 50,
          child: ElevatedButton.icon(
            onPressed: (_photos.isEmpty || _enCours || _cleGemini == null)
                ? null
                : _fabriquerAvecGemini,
            icon: const Icon(Icons.auto_awesome),
            label: const Text(
              'Fabriquer la leçon avec Gemini',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: LaboPalette.encre,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: LaboShape.card),
            ),
          ),
        ),
        if (_utilisationGemini != null) ...[
          const SizedBox(height: 10),
          _buildJaugeGemini(_utilisationGemini!),
        ],
        if (_cleGemini != null) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Modèle : ${_modelePrefere == null ? '⚡ Automatique' : _nomModelePrefere ?? _modelePrefere!}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: LaboPalette.muted,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: (_enCours || _chargementModeles)
                    ? null
                    : _choisirModeleGemini,
                icon: _chargementModeles
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.tune, size: 16),
                label: const Text('Choisir', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: (_photos.isEmpty || _enCours)
                  ? null
                  : _comparerModeles,
              icon: const Icon(Icons.compare_arrows, size: 16),
              label: Text(
                _photos.isEmpty
                    ? 'Comparer deux modèles (ajoute une photo)'
                    : 'Comparer deux modèles',
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ),
        ],
        if (_controle != null && !_completionCollee) ...[
          const SizedBox(height: 12),
          AttenteGemini(
            controle: _controle!,
            dictee: _feuilleDictee || _listeAnglais,
          ),
        ],
        if (_erreurPhoto != null) ...[
          const SizedBox(height: 10),
          Text(
            _erreurPhoto!,
            style: const TextStyle(
              color: LaboPalette.rouge,
              fontWeight: FontWeight.bold,
              fontSize: 13,
            ),
          ),
          if (_erreurGemini?.message == _erreurPhoto &&
              _erreurGemini?.details != null) ...[
            const SizedBox(height: 4),
            Text(
              'Essais :\n${_erreurGemini!.details}',
              style: const TextStyle(color: LaboPalette.muted, fontSize: 11),
            ),
          ],
        ],
        if (_apercu != null) ...[
          const SizedBox(height: 12),
          _CarteApercuLecon(
            apercu: _apercu!,
            code: _codeController,
            onValider: _validerApercu,
          ),
        ],
      ],
    );
  }

  Widget _buildJaugeGemini(UtilisationGeminiJour util) {
    final ratio = util.ratioRestant;
    final couleur = util.limiteAtteinte || ratio <= 0.15
        ? LaboPalette.rouge
        : (ratio <= 0.4 ? LaboPalette.warn : LaboPalette.good);
    final jetonsK = util.jetons >= 1000
        ? ' · ~${(util.jetons / 1000).toStringAsFixed(1)} k jetons'
        : '';
    final texte = util.limiteAtteinte
        ? 'Quota gratuit Gemini atteint aujourd’hui (réessaie demain)'
        : 'Quota du jour (estimation) : '
              '~${util.restantIndicatif} / ${UtilisationGeminiJour.kQuotaIndicatifJour} '
              'restants (${util.lecons} leçon${util.lecons > 1 ? 's' : ''}$jetonsK)';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: couleur.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: couleur.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.speed, size: 15, color: couleur),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  texte,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: couleur,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 6,
              backgroundColor: LaboPalette.paper,
              valueColor: AlwaysStoppedAnimation<Color>(couleur),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final avecPhoto = peutChoisirImage;
    return Padding(
      padding: EdgeInsets.only(
        top: 20,
        left: 20,
        right: 20,
        // Au-dessus du clavier ou de la barre de navigation du téléphone.
        bottom:
            MediaQuery.viewInsetsOf(context).bottom +
            MediaQuery.paddingOf(context).bottom +
            20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Text('📸', style: TextStyle(fontSize: 24)),
                SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Ajouter une leçon',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: LaboPalette.ink,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (avecPhoto) ...[_blocPhotoGemini(), const SizedBox(height: 12)],
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              initiallyExpanded: !avecPhoto,
              title: const Text(
                '📋 Ou coller un code JSON manuellement',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: LaboPalette.muted,
                ),
              ),
              children: [
                const SizedBox(height: 6),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _openClaude,
                    icon: const Icon(
                      Icons.auto_awesome,
                      color: Colors.deepPurple,
                    ),
                    label: const Text(
                      'Créer une leçon avec Claude ✨',
                      style: TextStyle(
                        color: Colors.deepPurple,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Colors.deepPurple),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _jsonController,
                  maxLines: 5,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                  decoration: InputDecoration(
                    hintText: 'Colle le code JSON de Claude ici...',
                    border: const OutlineInputBorder(),
                    fillColor: Colors.grey.shade50,
                    filled: true,
                  ),
                ),
                if (_errorMessage != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _errorMessage!,
                    style: TextStyle(
                      color: _errorMessage!.startsWith('⚠️')
                          ? Colors.orange.shade800
                          : LaboPalette.rouge,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                ],
                if (_completionCollee && _controle != null) ...[
                  const SizedBox(height: 10),
                  AttenteGemini(controle: _controle!, dictee: true),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 48,
                        child: ElevatedButton.icon(
                          onPressed: _enCours ? null : _pasteAndImport,
                          icon: const Icon(Icons.content_paste),
                          label: const Text(
                            'Coller et importer',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.teal,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: LaboShape.card,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SizedBox(
                        height: 48,
                        child: ElevatedButton.icon(
                          onPressed: _enCours ? null : _importJsonLesson,
                          icon: const Icon(Icons.download_done),
                          label: const Text(
                            'Analyser 🚀',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: LaboPalette.encre,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: LaboShape.card,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CarteApercuLecon extends StatelessWidget {
  final LeconImportee apercu;
  final TextEditingController code;
  final VoidCallback onValider;

  const _CarteApercuLecon({
    required this.apercu,
    required this.code,
    required this.onValider,
  });

  @override
  Widget build(BuildContext context) {
    final l = apercu.lecon;
    final badge = separerBadgeSucces(l.succes, l.titre);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.green.shade50,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: LaboPalette.good, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            apercu.matiere,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: LaboPalette.muted,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            l.titre,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: LaboPalette.ink,
            ),
          ),
          if (l.succes != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFFFF8E1), Color(0xFFFFECB3)],
                ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: LaboPalette.or, width: 1.5),
              ),
              child: Row(
                children: [
                  BadgeRond(
                    diametre: 42,
                    cleIcone: choisirCleIconeBadge(
                      badge.nom,
                      l.titre,
                      apercu.matiere,
                    ),
                    niveau: NiveauBadge.or,
                    emoji: badge.emoji == '🏅' ? null : badge.emoji,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      badge.nom,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: LaboPalette.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            l.dictee != null
                ? 'Dictée : ${l.dictee!.mots.length} mots · '
                      '${l.dictee!.phrases.length} phrases'
                : '${l.astuces.length} astuces · '
                      '${l.exercices.length} exercices · '
                      '${l.quiz.length} quiz',
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: LaboPalette.ink,
            ),
          ),
          if (l.dictee == null) ...[
            const SizedBox(height: 8),
            TextField(
              controller: code,
              decoration: const InputDecoration(
                labelText: 'Code de la fiche (facultatif, ex : G6)',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
          const SizedBox(height: 12),
          SizedBox(
            height: 48,
            child: ElevatedButton.icon(
              onPressed: onValider,
              icon: const Icon(Icons.check_circle),
              label: Text(
                l.dictee != null
                    ? 'Vérifier la liste des mots'
                    : '✅ Ajouter cette leçon au Labo',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: LaboPalette.good,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: LaboShape.card),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
