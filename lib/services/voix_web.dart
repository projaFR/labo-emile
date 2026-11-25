import 'dart:js_interop';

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
  external String get lang;
  external bool get localService;
}

Voix creerVoix() => VoixNavigateur();

class VoixNavigateur implements Voix {
  /// Gardé en vie : certains navigateurs coupent un énoncé libéré trop tôt.
  // ignore: unused_field
  _Enonce? _enCours;

  List<_VoixNavigateur> _voix(_Synthese s) => s.getVoices().toDart;

  (EtatVoix, _VoixNavigateur?) _choisir(_Synthese s, String langue) {
    final toutes = _voix(s);
    if (toutes.isEmpty) return (EtatVoix.incertaine, null);
    final prefere = langue == 'en' ? 'en-gb' : 'fr-fr';
    _VoixNavigateur? choisie;
    var note = -1;
    for (final v in toutes) {
      final l = v.lang.toLowerCase().replaceAll('_', '-');
      if (l.split('-').first != langue) continue;
      final n = (l == prefere ? 2 : 0) + (v.localService ? 1 : 0);
      if (n > note) {
        note = n;
        choisie = v;
      }
    }
    return choisie == null
        ? (EtatVoix.pasDeVoix, null)
        : (EtatVoix.ok, choisie);
  }

  @override
  Future<EtatVoix> verifier(String langue) async {
    try {
      final s = _synthese;
      if (s == null) return EtatVoix.indisponible;
      // La liste des voix arrive parfois un peu après le chargement.
      for (var i = 0; i < 10 && _voix(s).isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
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
        ..rate = lent ? 0.6 : 0.85;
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
