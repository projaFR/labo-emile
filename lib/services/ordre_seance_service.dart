import 'dart:math';
import 'package:shared_preferences/shared_preferences.dart';
import '../logic/seance_logic.dart';

/// Ordre de passage d'une nouvelle séance. Retient le dernier ordre sur cet
/// appareil seulement (ni synchro, ni sauvegarde, ni mémoire d'Émile).
class OrdreSeance {
  static const String _prefixe = 'ordre_dernier_';
  static final Map<String, List<String>> _derniers = {};
  static SharedPreferences? _prefs;

  /// À appeler au lancement pour retrouver l'ordre de la séance d'avant.
  static Future<void> charger() async {
    _prefs = await SharedPreferences.getInstance();
  }

  /// Copie mélangée de [elements] pour la liste [liste] (voir [melangerSeance]).
  static List<T> melanger<T>(
    String liste,
    List<T> elements, {
    required String Function(T) id,
    int Function(T)? palier,
    Random? rng,
  }) {
    final cle = '$_prefixe$liste';
    final res = melangerSeance(
      elements,
      id: id,
      palier: palier,
      precedent: _derniers[cle] ?? _prefs?.getStringList(cle) ?? const [],
      rng: rng,
    );
    final ordre = [for (final e in res) id(e)];
    _derniers[cle] = ordre;
    _prefs?.setStringList(cle, ordre);
    return res;
  }
}
