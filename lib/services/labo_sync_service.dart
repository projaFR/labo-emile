import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/database.dart';
import '../logic/ce_soir_logic.dart';
import '../logic/edition_logic.dart';
import '../logic/renommage_logic.dart';
import '../logic/sync_logic.dart';
import '../logic/tables_logic.dart';
import '../models/lesson_model.dart';
import 'google_connexion.dart';
import 'labo_firebase_auth.dart';
import 'labo_firestore_client.dart';
import 'labo_sync_plateforme.dart';
import 'dictee_donnees_service.dart';
import 'memoire_service.dart';
import 'questions_masquees_service.dart';

enum EtatSyncLabo { nonConfigure, synchronisation, aJour, horsLigne, erreur }

/// Service singleton qui synchronise les leçons et la progression d'Émile
/// avec Firestore (`labo_lecons` et `labo_progression/emile`) sans aucune DLL.
class LaboSyncService extends ChangeNotifier {
  static final LaboSyncService _instance = LaboSyncService._internal();
  factory LaboSyncService() => _instance;
  LaboSyncService._internal();

  /// Clés privées : absentes de `sauvegarde.dart` (jamais exportées).
  static const String kCleSessionFirebase = 'labo_firebase_session';
  static const String kCleMetaSync = 'labo_sync_meta';
  static const String kCleOAuthFirebase = 'labo_firebase_oauth';

  final http.Client _httpClient = http.Client();
  late final LaboFirebaseAuth _auth = LaboFirebaseAuth(
    lireStockage: () async {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(kCleSessionFirebase);
    },
    ecrireStockage: (val) async {
      final prefs = await SharedPreferences.getInstance();
      if (val == null) {
        await prefs.remove(kCleSessionFirebase);
      } else {
        await prefs.setString(kCleSessionFirebase, val);
      }
    },
    client: _httpClient,
  );

  @visibleForTesting
  ReglagesGoogle reglagesGoogle = ReglagesGoogle.injectes;
  @visibleForTesting
  SourceJetonGoogle google = SourceJetonGoogleAndroid();

  EtatSyncLabo _etat = EtatSyncLabo.nonConfigure;
  bool _connexionEnCours = false;
  String? _erreur;
  String? _derniereSyncLe;
  int _revisionLocale = 0;

  bool _initialise = false;
  bool _enCours = false;
  bool _relancer = false;
  Timer? _debounce;
  Future<void> _metaQueue = Future.value();

  /// Compte les modifications de leçons : une synchro commencée avant ne doit
  /// pas réécrire ce qu'elle avait lu.
  int _generation = 0;

  /// Non nul tant que quelqu'un lit et réécrit les données locales.
  Completer<void>? _occupe;

  /// Un seul à la fois : la synchro (hors attentes du réseau) ou une
  /// modification de leçon.
  Future<void> _exclusif(Future<void> Function() action) async {
    while (_occupe != null) {
      await _occupe!.future;
    }
    final fin = _occupe = Completer<void>();
    try {
      await action();
    } finally {
      _occupe = null;
      fin.complete();
    }
  }

  /// Enregistre une modification de leçon à l'abri de la synchro : jamais
  /// pendant qu'elle écrit, et une synchro déjà en route recommence.
  Future<void> modifierLecons(Future<void> Function() action) =>
      _exclusif(() {
        _generation++;
        return action();
      });

  /// Les données locales viennent d'être réécrites : l'écran les relit tout de
  /// suite, avant que quoi que ce soit d'autre puisse les enregistrer.
  void _signalerEcritureLocale() {
    _revisionLocale++;
    notifyListeners();
  }

  /// Synchro avec un client donné (tests : faux Firestore).
  @visibleForTesting
  Future<void> synchroniserAvec(LaboFirestoreClient client) async {
    do {
      _relancer = false;
      await _executerSynchro(client);
    } while (_relancer);
  }

  /// Les tests changent de zone d'un cas à l'autre.
  @visibleForTesting
  void viderFilesPourTest() {
    _metaQueue = Future.value();
    _occupe = null;
  }

  EtatSyncLabo get etat => _etat;
  String? get erreur => _erreur;
  String? get derniereSyncLe => _derniereSyncLe;
  int get revisionLocale => _revisionLocale;
  bool get estConfigure => _auth.estConnecte;
  bool get connexionEnCours => _connexionEnCours;
  String? get emailCompte => _auth.config?.email;

  bool get _surWindows =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
  bool get _surAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> initialiser() async {
    if (_initialise) return;
    _initialise = true;
    MemoireService().onModification = () => signalerChangementLocal();
    var cfg = await _auth.charger();
    // Les identifiants du PC n'ont rien à faire sur un téléphone ou un iPad
    // (d'anciennes versions les y envoyaient).
    if (kIsWeb || _surAndroid) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(kCleOAuthFirebase);
      if (cfg != null &&
          (cfg.desktopClientId != null || cfg.desktopClientSecret != null)) {
        cfg = cfg.sansSecretsBureau();
        await _auth.importerSession(cfg);
      }
    }

    final meta = await _lireMeta();
    _derniereSyncLe = meta.derniereSyncLe;
    _etat = cfg == null ? EtatSyncLabo.nonConfigure : EtatSyncLabo.aJour;
    notifyListeners();
  }

  /// Identifiants OAuth du PC portés par une session, s'ils sont complets.
  ConfigOAuthGoogleLabo? _oauthDe(ConfigFirebaseLabo? cfg) {
    final id = cfg?.desktopClientId;
    final secret = cfg?.desktopClientSecret;
    if (cfg == null || id == null || secret == null) return null;
    return ConfigOAuthGoogleLabo(
      projectId: cfg.projectId,
      webApiKey: cfg.webApiKey,
      desktopClientId: id,
      desktopClientSecret: secret,
    );
  }

  Future<void> _memoriserOAuth(ConfigOAuthGoogleLabo oauth) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kCleOAuthFirebase, jsonEncode(oauth.toJson()));
  }

  /// PC seulement : session, puis réglage mémorisé, puis fichier de Réviser.
  Future<ConfigOAuthGoogleLabo?> detecterConfigOAuth() async {
    final session = _oauthDe(_auth.config);
    if (session != null) return session;
    final prefs = await SharedPreferences.getInstance();
    final saved = ConfigOAuthGoogleLabo.tryParse(
      prefs.getString(kCleOAuthFirebase),
    );
    if (saved != null) return saved;
    return chargerConfigOAuthDepuisReviser();
  }

  /// Vrai si le bouton Google peut marcher sur cet appareil.
  Future<bool> googleDisponible() async {
    await initialiser();
    return boutonGoogleVisible(
      web: kIsWeb,
      plateforme: defaultTargetPlatform,
      reglagesAndroid: reglagesGoogle.complets,
      configWindows: _surWindows && await detecterConfigOAuth() != null,
    );
  }

  /// Déroulement commun d'une connexion. [action] rend faux si l'utilisateur
  /// a renoncé. Les échecs sont rapportés par [erreur].
  Future<void> _connecter(Future<bool> Function() action) async {
    await initialiser();
    if (_connexionEnCours) return;
    _connexionEnCours = true;
    _debounce?.cancel();
    _erreur = null;
    _etat = EtatSyncLabo.synchronisation;
    notifyListeners();

    var connecte = false;
    try {
      connecte = await action();
    } on ErreurSyncLabo catch (e) {
      if (!e.annulee) _erreur = e.message;
    } catch (_) {
      _erreur = 'Connexion impossible.';
    }
    _connexionEnCours = false;
    if (!connecte) {
      _etat = estConfigure ? EtatSyncLabo.aJour : EtatSyncLabo.nonConfigure;
      notifyListeners();
      return;
    }
    notifyListeners();
    await synchroniserMaintenant();
  }

  Future<void> connecterAvecGoogle() => _connecter(() async {
    if (_surWindows) {
      final oauth = await detecterConfigOAuth();
      if (oauth == null) {
        throw const ErreurSyncLabo('Connexion Google indisponible.');
      }
      await _memoriserOAuth(oauth);
      final idToken = await obtenirIdTokenGoogleLoopback(
        oauthConfig: oauth,
        ouvrirNavigateur: ouvrirNavigateurOAuth,
        client: _httpClient,
      );
      await _auth.connecterAvecGoogleIdToken(
        projectId: oauth.projectId,
        webApiKey: oauth.webApiKey,
        googleIdToken: idToken,
        desktopClientId: oauth.desktopClientId,
        desktopClientSecret: oauth.desktopClientSecret,
      );
      return true;
    }

    final reglages = reglagesGoogle;
    if (!_surAndroid || !reglages.complets) {
      throw const ErreurSyncLabo('Connexion Google indisponible.');
    }
    final idToken = await google.idToken(reglages.clientWeb);
    if (idToken == null) return false;
    try {
      await _auth.connecterAvecGoogleIdToken(
        projectId: reglages.projet,
        webApiKey: reglages.cleApi,
        googleIdToken: idToken,
      );
    } catch (_) {
      await _deconnecterGoogle();
      rethrow;
    }
    return true;
  });

  /// Code à copier pour connecter un autre appareil au même compte.
  String? exporterCodeConnexion() {
    final cfg = _auth.config;
    return cfg == null ? null : encoderCodeConnexion(cfg);
  }

  Future<void> connecterAvecCode(String saisie) => _connecter(() async {
    final session = lireCodeConnexion(saisie);
    if (session == null) throw const ErreurSyncLabo('Code invalide.');

    // Un code sans identifiants du PC laisse le réglage mémorisé en place.
    final oauth = _surWindows ? _oauthDe(session) : null;
    if (oauth != null) await _memoriserOAuth(oauth);
    await _auth.importerSession(
      _surWindows ? session : session.sansSecretsBureau(),
    );
    try {
      await _auth.obtenirJetonValide();
    } on ErreurSyncLabo catch (e) {
      // Hors ligne : le code sera vérifié au retour du réseau.
      if (!e.horsLigne) {
        await _auth.deconnecter();
        rethrow;
      }
    }
    return true;
  });

  /// Oublie la session. Les leçons et la progression locales restent.
  Future<void> _fermerSession() async {
    final oauth = _surWindows ? _oauthDe(_auth.config) : null;
    if (oauth != null) await _memoriserOAuth(oauth);
    await _auth.deconnecter();
    await _deconnecterGoogle();
  }

  /// Pour pouvoir choisir un autre compte la fois suivante.
  Future<void> _deconnecterGoogle() async {
    if (_surAndroid && reglagesGoogle.complets) {
      await google.deconnecter(reglagesGoogle.clientWeb);
    }
  }

  Future<void> deconnecterCompte() async {
    _debounce?.cancel();
    await _fermerSession();
    _erreur = null;
    _etat = EtatSyncLabo.nonConfigure;
    notifyListeners();
  }

  void signalerChangementLocal({
    bool remiseAZero = false,
    String? matiereAjoutee,
    String? titreAjoute,
  }) {
    unawaited(
      _enregistrerModifLocale(
        remiseAZero: remiseAZero,
        matiereAjoutee: matiereAjoutee,
        titreAjoute: titreAjoute,
      ),
    );
  }

  void signalerSuppressionLecon(String matiere, String titre) {
    unawaited(_enregistrerSuppression(matiere, titre));
  }

  Future<void> _enregistrerModifLocale({
    required bool remiseAZero,
    String? matiereAjoutee,
    String? titreAjoute,
  }) {
    _metaQueue = _metaQueue.then((_) async {
      final now = DateTime.now().toUtc().toIso8601String();
      final meta = await _lireMeta();
      meta.diamantsModifieLe = now;
      if (remiseAZero) {
        meta.resetLe = now;
      }
      if (matiereAjoutee != null && titreAjoute != null) {
        final id = identifiantLeconSync(matiereAjoutee, titreAjoute);
        meta.suppressionsLocales.remove(id);
        meta.modifsLocales[id] = now;
      }
      await _ecrireMeta(meta);
      _programmerSynchro();
    });
    return _metaQueue;
  }

  Future<void> _enregistrerSuppression(String matiere, String titre) {
    _metaQueue = _metaQueue.then((_) async {
      final now = DateTime.now().toUtc().toIso8601String();
      final meta = await _lireMeta();
      final id = identifiantLeconSync(matiere, titre);
      meta.suppressionsLocales[id] = now;
      meta.modifsLocales.remove(id);
      await _ecrireMeta(meta);
      _programmerSynchro();
    });
    return _metaQueue;
  }

  void _programmerSynchro() {
    if (!estConfigure) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 2), () {
      unawaited(synchroniserMaintenant());
    });
  }

  Future<bool> synchroniserMaintenant() async {
    await initialiser();
    await _metaQueue;
    final cfg = _auth.config;
    if (cfg == null) return false;
    if (_enCours) {
      _relancer = true;
      return true;
    }
    _enCours = true;
    _etat = EtatSyncLabo.synchronisation;
    _erreur = null;
    notifyListeners();

    var succes = false;
    try {
      final client = LaboFirestoreClient(
        projectId: cfg.projectId,
        jetonValide: _auth.obtenirJetonValide,
        client: _httpClient,
      );
      await _executerSynchro(client);
      final now = DateTime.now().toUtc().toIso8601String();
      await _majMeta((m) => m.derniereSyncLe = now);
      _derniereSyncLe = now;
      _etat = EtatSyncLabo.aJour;
      _erreur = null;
      succes = true;
    } on ErreurSyncLabo catch (e) {
      if (e.accesRefuse && _auth.config?.uid == cfg.uid) {
        await _fermerSession();
        _erreur = e.message;
        _etat = EtatSyncLabo.nonConfigure;
      } else if (_auth.config == null) {
        _etat = EtatSyncLabo.nonConfigure;
      } else {
        _erreur = e.message;
        _etat = e.horsLigne ? EtatSyncLabo.horsLigne : EtatSyncLabo.erreur;
      }
    } catch (_) {
      _erreur = 'La synchronisation a échoué.';
      _etat = EtatSyncLabo.erreur;
    } finally {
      _enCours = false;
      notifyListeners();
    }

    if (_relancer) {
      _relancer = false;
      return synchroniserMaintenant();
    }
    return succes;
  }

  /// Les attentes du réseau se font hors de [_exclusif] ; tout ce qui lit puis
  /// réécrit les données locales se fait dedans.
  Future<void> _executerSynchro(LaboFirestoreClient client) async {
    final prefs = await SharedPreferences.getInstance();

    // 1. Synchronisation des leçons (`labo_lecons`).
    final docsLecons = await client.listerCollection('labo_lecons');
    final distantes = <String, LeconSyncDistante>{};
    for (final e in docsLecons.entries) {
      final parsed = LeconSyncDistante.tryFromFirestoreFields(e.key, e.value);
      if (parsed != null) distantes[e.key] = parsed;
    }

    final titresBase = {
      for (final liste in InitialDatabase.data.values)
        for (final l in liste) l.titre,
    };
    var generation = 0;
    String? leconsLues;
    late ResultatFusionLecons resLecons;
    await _exclusif(() async {
      await _metaQueue;
      generation = _generation;
      leconsLues = prefs.getString('custom_lessons');
      final meta = await _lireMeta(prefs);
      // Une leçon de base remplacée (donc notée supprimée) se synchronise
      // comme les autres.
      final baseSupprimees =
          (prefs.getStringList('deleted_initial_lessons') ?? const []).toSet();
      resLecons = fusionnerLecons(
        localesCustom: _lireCustomLessons(prefs),
        distantes: distantes,
        suppressionsLocales: meta.suppressionsLocales,
        titresBase: titresBase.difference(baseSupprimees),
        modifsLocales: meta.modifsLocales,
      );
    });

    // Vrai si les leçons ont changé ici depuis leur lecture : on n'écrit alors
    // plus rien d'après cette lecture, et la synchro recommence.
    bool perimee() {
      final p =
          generation != _generation ||
          prefs.getString('custom_lessons') != leconsLues;
      if (p) _relancer = true;
      return p;
    }

    for (final item in resLecons.aEnvoyer) {
      if (perimee()) return;
      await client.ecrireDocument(
        'labo_lecons/${item.id}',
        item.toFirestoreFields(),
      );
    }

    var abandon = false;
    await _exclusif(() async {
      await _metaQueue;
      if (perimee()) {
        abandon = true;
        return;
      }
      await _majMeta((m) {
        for (final item in resLecons.aEnvoyer) {
          m.modifsLocales.remove(item.id);
        }
        m.suppressionsLocales = resLecons.suppressionsRestantes;
      });
      if (resLecons.modifieLocalement) {
        await _ecrireCustomLessons(prefs, resLecons.localesFusionnees);
        leconsLues = prefs.getString('custom_lessons');
        _signalerEcritureLocale();
      }
    });
    if (abandon) return;

    // 2. Synchronisation de la progression (`labo_progression/emile`).
    final docProg = await client.lireDocument('labo_progression/emile');
    ResultatFusionProgression? resProg;
    await _exclusif(() async {
      await MemoireService().charger();
      await _metaQueue;
      if (perimee()) return;
      // Les anciennes étoiles de dictée de cet appareil sont converties AVANT
      // de lire la progression locale : elles ne partent jamais vers Firestore.
      final convertie = await convertirDicteesSiBesoin(prefs);
      if (convertie) _signalerEcritureLocale();
      final meta = await _lireMeta(prefs);
      final lecons = [
        for (final liste in resLecons.localesFusionnees.values) ...liste,
      ];
      final res = resProg = fusionnerProgression(
        _construireProgressionLocale(prefs, meta),
        ProgressionSync.tryFromJsonString(docProg?['json'] as String?),
        titresLecons: {for (final l in lecons) l.titre},
        titresBase: titresBase,
        lecons: lecons,
        leconsBase: [for (final liste in InitialDatabase.data.values) ...liste],
      );
      if (res.modifieLocalement) {
        await _appliquerProgressionLocale(prefs, res.fusionnee, meta);
        await _majMeta((m) {
          m.diamantsModifieLe = meta.diamantsModifieLe;
          m.resetLe = meta.resetLe;
        });
        _signalerEcritureLocale();
      }
    });
    final res = resProg;
    if (res == null || !res.doitEnvoyer || perimee()) return;
    await client.ecrireDocument('labo_progression/emile', {
      'json': res.fusionnee.toJsonString(),
      'modifieLe': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Map<String, List<LessonModel>> _lireCustomLessons(SharedPreferences prefs) {
    final raw = prefs.getString('custom_lessons');
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final res = <String, List<LessonModel>>{};
      for (final e in decoded.entries) {
        if (e.value is! List) continue;
        res[e.key] = [
          for (final l in (e.value as List))
            LessonModel.fromJson(l as Map<String, dynamic>),
        ];
      }
      return res;
    } catch (_) {
      return {};
    }
  }

  Future<void> _ecrireCustomLessons(
    SharedPreferences prefs,
    Map<String, List<LessonModel>> base,
  ) async {
    final map = <String, List<Map<String, dynamic>>>{};
    for (final e in base.entries) {
      if (e.value.isNotEmpty) {
        map[e.key] = [for (final l in e.value) l.toJson()];
      }
    }
    await prefs.setString('custom_lessons', jsonEncode(map));
  }

  ProgressionSync _construireProgressionLocale(
    SharedPreferences prefs,
    _MetaSync meta,
  ) {
    final etoiles = <String, List<bool>>{};
    final cartesDiamant = <String, String>{};
    final seanceVus = <String, List<String>>{};

    for (final cle in prefs.getKeys()) {
      if (cle.endsWith('_star_astuces')) {
        final titre = cle.substring(0, cle.length - '_star_astuces'.length);
        final arr = etoiles.putIfAbsent(titre, () => [false, false, false]);
        arr[0] = prefs.getBool(cle) ?? false;
      } else if (cle.endsWith('_star_train')) {
        final titre = cle.substring(0, cle.length - '_star_train'.length);
        final arr = etoiles.putIfAbsent(titre, () => [false, false, false]);
        arr[1] = prefs.getBool(cle) ?? false;
      } else if (cle.endsWith('_star_quiz')) {
        final titre = cle.substring(0, cle.length - '_star_quiz'.length);
        final arr = etoiles.putIfAbsent(titre, () => [false, false, false]);
        arr[2] = prefs.getBool(cle) ?? false;
      } else if (cle.startsWith('cartes_diamant_')) {
        final titre = cle.substring('cartes_diamant_'.length);
        final v = prefs.getString(cle);
        if (v != null) cartesDiamant[titre] = v;
      } else if (cle.startsWith('seance_vus_')) {
        final titre = cle.substring('seance_vus_'.length);
        final v = prefs.getStringList(cle);
        if (v != null) seanceVus[titre] = v;
      }
    }

    final cfgTables = ConfigTables.lire(prefs.getString(kCleConfigTables));
    return ProgressionSync(
      diamants: prefs.getInt('emile_diamonds') ?? 0,
      diamantsModifieLe: meta.diamantsModifieLe,
      resetLe: meta.resetLe,
      derniereLeconImportee: prefs.getString('derniere_lecon_importee'),
      revisionDiamantsJour: prefs.getString('revision_diamants_jour'),
      etoiles: etoiles,
      cartesDiamant: cartesDiamant,
      seanceVus: seanceVus,
      memoireJson: MemoireService().memoire.toJsonString(),
      leconsBaseSupprimees:
          prefs.getStringList('deleted_initial_lessons') ?? const [],
      questionsMasquees:
          prefs.getStringList(QuestionsMasqueesService.kCle) ?? const [],
      renommages: lireRenommages(prefs.getString(kCleRenommages)),
      corrections: lireCorrections(prefs.getString(kCleCorrections)),
      evaluations: lireEvaluations(prefs.getString(kCleEvaluations)),
      tablesConfig: cfgTables.aSynchroniser ? cfgTables : null,
      dictees: lireDonneesDictees(prefs),
    );
  }

  Future<void> _appliquerProgressionLocale(
    SharedPreferences prefs,
    ProgressionSync p,
    _MetaSync meta,
  ) async {
    await prefs.setInt('emile_diamonds', p.diamants);
    if (p.derniereLeconImportee != null) {
      await prefs.setString(
        'derniere_lecon_importee',
        p.derniereLeconImportee!,
      );
    }
    if (p.revisionDiamantsJour != null) {
      await prefs.setString('revision_diamants_jour', p.revisionDiamantsJour!);
    }

    for (final cle in prefs.getKeys().toList()) {
      if (cle.endsWith('_star_astuces') ||
          cle.endsWith('_star_train') ||
          cle.endsWith('_star_quiz') ||
          cle.startsWith('cartes_diamant_') ||
          cle.startsWith('seance_vus_')) {
        await prefs.remove(cle);
      }
    }

    for (final e in p.etoiles.entries) {
      await prefs.setBool('${e.key}_star_astuces', e.value[0]);
      await prefs.setBool('${e.key}_star_train', e.value[1]);
      await prefs.setBool('${e.key}_star_quiz', e.value[2]);
    }
    for (final e in p.cartesDiamant.entries) {
      await prefs.setString('cartes_diamant_${e.key}', e.value);
    }
    for (final e in p.seanceVus.entries) {
      await prefs.setStringList('seance_vus_${e.key}', e.value);
    }

    if (p.renommages.isNotEmpty) {
      await prefs.setString(kCleRenommages, ecrireRenommages(p.renommages));
    }

    if (p.corrections.isNotEmpty) {
      await prefs.setString(kCleCorrections, ecrireCorrections(p.corrections));
    }
    if (p.evaluations.isEmpty) {
      await prefs.remove(kCleEvaluations);
    } else {
      await prefs.setString(kCleEvaluations, ecrireEvaluations(p.evaluations));
    }
    if (p.tablesConfig == null || !p.tablesConfig!.aSynchroniser) {
      await prefs.remove(kCleConfigTables);
    } else {
      await prefs.setString(kCleConfigTables, p.tablesConfig!.toJsonString());
    }

    await ecrireDonneesDictees(prefs, p.dictees);

    await prefs.setString(MemoireService.kCle, p.memoireJson);
    await MemoireService().charger(forcer: true);

    if (p.leconsBaseSupprimees.isEmpty) {
      await prefs.remove('deleted_initial_lessons');
    } else {
      await prefs.setStringList(
        'deleted_initial_lessons',
        p.leconsBaseSupprimees,
      );
    }
    if (p.questionsMasquees.isEmpty) {
      await prefs.remove(QuestionsMasqueesService.kCle);
    } else {
      await prefs.setStringList(
        QuestionsMasqueesService.kCle,
        p.questionsMasquees,
      );
    }
    await QuestionsMasqueesService().charger(forcer: true);

    if (p.diamantsModifieLe.isNotEmpty) {
      meta.diamantsModifieLe = p.diamantsModifieLe;
    }
    if (p.resetLe != null) {
      meta.resetLe = p.resetLe;
    }
  }

  /// Modifie les métadonnées à leur tour dans la file.
  Future<void> _majMeta(void Function(_MetaSync) changer) =>
      _metaQueue = _metaQueue.then((_) async {
        final meta = await _lireMeta();
        changer(meta);
        await _ecrireMeta(meta);
      });

  Future<_MetaSync> _lireMeta([SharedPreferences? p]) async {
    final prefs = p ?? await SharedPreferences.getInstance();
    return _MetaSync.lire(prefs.getString(kCleMetaSync));
  }

  Future<void> _ecrireMeta(_MetaSync meta, [SharedPreferences? p]) async {
    final prefs = p ?? await SharedPreferences.getInstance();
    await prefs.setString(kCleMetaSync, meta.toJsonString());
  }
}

class _MetaSync {
  String diamantsModifieLe;
  String? resetLe;
  String? derniereSyncLe;
  Map<String, String> suppressionsLocales;
  Map<String, String> modifsLocales;

  _MetaSync({
    this.diamantsModifieLe = '',
    this.resetLe,
    this.derniereSyncLe,
    Map<String, String>? suppressionsLocales,
    Map<String, String>? modifsLocales,
  }) : suppressionsLocales = suppressionsLocales ?? {},
       modifsLocales = modifsLocales ?? {};

  String toJsonString() => jsonEncode({
    'diamantsModifieLe': diamantsModifieLe,
    'resetLe': resetLe,
    'derniereSyncLe': derniereSyncLe,
    'suppressionsLocales': suppressionsLocales,
    'modifsLocales': modifsLocales,
  });

  static _MetaSync lire(String? raw) {
    if (raw == null || raw.isEmpty) return _MetaSync();
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final sups = <String, String>{};
      final rawSups = m['suppressionsLocales'];
      if (rawSups is Map) {
        for (final e in rawSups.entries) {
          if (e.key is String && e.value is String) {
            sups[e.key as String] = e.value as String;
          }
        }
      }
      final mods = <String, String>{};
      final rawMods = m['modifsLocales'];
      if (rawMods is Map) {
        for (final e in rawMods.entries) {
          if (e.key is String && e.value is String) {
            mods[e.key as String] = e.value as String;
          }
        }
      }
      return _MetaSync(
        diamantsModifieLe: (m['diamantsModifieLe'] as String?) ?? '',
        resetLe: m['resetLe'] as String?,
        derniereSyncLe: m['derniereSyncLe'] as String?,
        suppressionsLocales: sups,
        modifsLocales: mods,
      );
    } catch (_) {
      return _MetaSync();
    }
  }
}
