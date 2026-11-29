import 'dart:js_interop';

import '../logic/choix_voix.dart';
import 'voix_base.dart';

/// Synthèse vocale du navigateur (Web Speech API), sans dépendance.
@JS('speechSynthesis')
external _Synthese? get _synthese;

extension type _Synthese(JSObject _) implements JSObject {
  external void speak(_Enonce enonce);
  external void cancel();
  external JSArray<_VoixNavigateur> getVoices();
}

@JS('SpeechSynthesisUtterance')
extension type _Enonce._(JSObject _) implements JSObject {
  external factory _Enonce(String texte);
  external set lang(String valeur);
  external set rate(num valeur);
  external set voice(_VoixNavigateur valeur);
}

extension type _VoixNavigateur(JSObject _) implements JSObject {
  external String get name;
  external String get voiceURI;
  external String get lang;
  external bool get localService;
}

Voix creerVoix() => VoixNavigateur();

class VoixNavigateur implements VoixAvecListe {
  VoixNavigateur() {
    // Le premier appel déclenche le chargement de la liste.
    try {
      _synthese?.getVoices();
    } catch (_) {}
  }

  /// Gardé en vie : certains navigateurs coupent un énoncé libéré trop tôt.
  // ignore: unused_field
  _Enonce? _enCours;

  List<_VoixNavigateur> _voix(_Synthese s) => s.getVoices().toDart;

  InfoVoix _info(_VoixNavigateur v) =>
      InfoVoix(v.voiceURI, v.name, v.lang, locale: v.localService);

  /// La liste est relue à chaque fois : elle arrive parfois en retard
  /// (événement « voiceschanged »).
  (EtatVoix, _VoixNavigateur?) _choisir(_Synthese s, String langue) {
    final toutes = _voix(s);
    if (toutes.isEmpty) return (EtatVoix.incertaine, null);
    final infos = [for (final v in toutes) _info(v)];
    final choisie = choisirVoix(
      infos,
      langue,
      choisie: ReglagesVoix.choisie(langue),
    );
    return choisie == null
        ? (EtatVoix.pasDeVoix, null)
        : (EtatVoix.ok, toutes[infos.indexOf(choisie)]);
  }

  /// Attend que le navigateur ait rempli sa liste.
  Future<void> _attendre(_Synthese s, int dixiemes) async {
    for (var i = 0; i < dixiemes && _voix(s).isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  @override
  Future<List<InfoVoix>> lister() async {
    try {
      final s = _synthese;
      if (s == null) return const [];
      await _attendre(s, 30);
      // La liste peut se compléter après les premières voix.
      var nombre = -1;
      for (var i = 0; i < 5 && nombre != _voix(s).length; i++) {
        nombre = _voix(s).length;
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      return [for (final v in _voix(s)) _info(v)];
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<EtatVoix> verifier(String langue) async {
    try {
      final s = _synthese;
      if (s == null) return EtatVoix.indisponible;
      await _attendre(s, 10);
      return _choisir(s, langue).$1;
    } catch (_) {
      return EtatVoix.indisponible;
    }
  }

  /// Aucun `await` avant `speak` : l'appel reste dans le geste de l'enfant.
  @override
  Future<EtatVoix> dire(
    String texte,
    String langue, {
    bool lent = false,
  }) async {
    try {
      final s = _synthese;
      if (s == null) return EtatVoix.indisponible;
      final (etat, voix) = _choisir(s, langue);
      if (!etat.peutLire) return etat;
      final e = _Enonce(texte)
        ..lang = langue == 'en' ? 'en-GB' : 'fr-FR'
        ..rate = (lent ? 0.6 : 0.85) * ReglagesVoix.facteur;
      if (voix != null) e.voice = voix;
      s.cancel();
      _enCours = e;
      s.speak(e);
      return etat;
    } catch (_) {
      return EtatVoix.indisponible;
    }
  }

  @override
  Future<void> arreter() async {
    try {
      _synthese?.cancel();
    } catch (_) {}
  }
}
