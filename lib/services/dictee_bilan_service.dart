import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../logic/dictee_bilan.dart';
import '../models/lesson_model.dart';
import 'gemini_key_store.dart';
import 'gemini_lecon_service.dart';
import 'gemini_quota_store.dart';

/// Résultat d'une fabrication : le bilan « à relire », ou un message simple.
typedef ResultatBilan = ({BilanDictee? bilan, String? message});

/// Fabrique le texte bilan de [dictee] avec Gemini (sans l'enregistrer). Ne lève
/// jamais d'exception : sans clé ou en cas de panne, un message simple.
Future<ResultatBilan> fabriquerBilan(
  DicteeModel dictee, {
  http.Client Function()? nouveauClient,
}) async {
  http.Client? client;
  try {
    final cle = await lireCleGemini();
    if (cle == null) {
      return (
        bilan: null,
        message:
            'Pas de clé Gemini : écris le texte toi-même, ou ajoute la clé '
            'dans l\'Espace Parent.',
      );
    }
    client = (nouveauClient ?? http.Client.new)();
    var appels = 0;
    var jetons = 0;
    final res = await fabriquerTexteBilan(
      apiKey: cle,
      dictee: dictee,
      modelePrefere: await lireModeleGeminiPrefere(),
      modelesEnQuota: await lireModelesGeminiEnQuota(),
      client: client,
      surUtilisation: (n) {
        appels++;
        jetons += n;
      },
    );
    try {
      await GeminiQuotaStore.enregistrerCompletion(
        appelsRecus: appels,
        jetons: jetons,
        echec: res.texte == null ? res.erreur?.message : null,
      );
    } catch (_) {}
    final t = res.texte;
    if (t == null) {
      return (
        bilan: null,
        message:
            res.erreur?.message ??
            'Gemini n\'a pas pu écrire le texte. Réessaie plus tard.',
      );
    }
    return (
      bilan: BilanDictee(texte: t, empreinte: empreinteListe(dictee)),
      message: null,
    );
  } catch (_) {
    return (
      bilan: null,
      message: 'Gemini n\'a pas pu écrire le texte. Réessaie plus tard.',
    );
  } finally {
    client?.close();
  }
}

/// À l'import d'une dictée de français : fabrique le bilan UNE fois, en
/// arrière-plan, et le garde « à relire ». Ne fait rien s'il y en a déjà un
/// pour cette feuille. Ne lève jamais d'exception et ne bloque jamais l'import.
Future<void> fabriquerBilanALImport(
  String titre,
  DicteeModel dictee, {
  http.Client Function()? nouveauClient,
}) async {
  try {
    if (dictee.langue == 'en' || dictee.mots.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    if (bilanActuel(prefs.getString(cleBilanDictee(titre)), dictee) != null) {
      return;
    }
    final r = await fabriquerBilan(dictee, nouveauClient: nouveauClient);
    final b = r.bilan;
    if (b != null) {
      await prefs.setString(cleBilanDictee(titre), b.ecrire());
    }
  } catch (_) {}
}
