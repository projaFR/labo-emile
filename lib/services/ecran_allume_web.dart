import 'dart:js_interop';

/// Screen Wake Lock du navigateur (absent des anciens : rien ne se passe).
@JS('navigator.wakeLock')
external _WakeLock? get _wakeLock;

extension type _WakeLock(JSObject _) implements JSObject {
  external JSPromise<_Verrou> request(String type);
}

extension type _Verrou(JSObject _) implements JSObject {
  external bool get released;
  external JSPromise<JSAny?> release();
}

@JS('document')
external _Document get _document;

extension type _Document(JSObject _) implements JSObject {
  external String get visibilityState;
  external void addEventListener(String type, JSFunction ecouteur);
}

bool _voulu = false;
bool _enDemande = false;
bool _enEcoute = false;
_Verrou? _verrou;

Future<void> appliquerEcranAllume(bool allume) async {
  _voulu = allume;
  if (allume) {
    _ecouter();
    await _demander();
  } else {
    final verrou = _verrou;
    _verrou = null;
    try {
      await verrou?.release().toDart;
    } catch (_) {}
  }
}

/// Le navigateur relâche le verrou dès que la page est cachée : il est
/// redemandé au retour. Au toucher aussi, si une demande a été refusée.
void _ecouter() {
  if (_enEcoute) return;
  _enEcoute = true;
  final redemander = ((JSAny? _) {
    _demander();
  }).toJS;
  _document.addEventListener('visibilitychange', redemander);
  _document.addEventListener('pointerup', redemander);
}

Future<void> _demander() async {
  if (!_voulu || _enDemande) return;
  final actuel = _verrou;
  if (actuel != null && !actuel.released) return;
  _enDemande = true;
  try {
    final wakeLock = _wakeLock;
    if (wakeLock != null && _document.visibilityState == 'visible') {
      final nouveau = await wakeLock.request('screen').toDart;
      if (_voulu) {
        _verrou = nouveau;
      } else {
        await nouveau.release().toDart;
      }
    }
  } catch (_) {
    // Refusé (batterie faible, par exemple) : l'écran suit ses réglages.
  } finally {
    _enDemande = false;
  }
}
