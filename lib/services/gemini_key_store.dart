import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'gemini_lecon_service.dart';

export 'gemini_lecon_service.dart' show masquerCleGemini;

/// Clé de stockage local pour la clé API Gemini gratuite.
/// Volontairement absente de `sauvegarde.dart` : ne sort jamais dans les
/// sauvegardes partagées et n'est jamais envoyée sur GitHub.
const String kCleGeminiPrefs = 'gemini_api_key';
const String kModeleGeminiPrefs = 'gemini_modele_prefere';

/// Nom affiché du modèle préféré et résultats des tests : locaux eux aussi,
/// ni synchronisés ni sauvegardés.
const String kNomModeleGeminiPrefs = 'gemini_modele_prefere_nom';
const String kTestsModelesGeminiPrefs = 'gemini_tests_modeles';

/// Lit la clé Gemini enregistrée localement (`null` si absente ou vide).
Future<String?> lireCleGemini([SharedPreferences? p]) async {
  final prefs = p ?? await SharedPreferences.getInstance();
  final val = prefs.getString(kCleGeminiPrefs)?.trim();
  if (val == null || val.isEmpty) return null;
  return val;
}

/// Enregistre ou efface (si vide) la clé Gemini localement.
Future<void> enregistrerCleGemini(String cle, [SharedPreferences? p]) async {
  final prefs = p ?? await SharedPreferences.getInstance();
  final propre = cle.trim();
  if (propre.isEmpty) {
    await prefs.remove(kCleGeminiPrefs);
  } else {
    await prefs.setString(kCleGeminiPrefs, propre);
  }
}

/// Lit le modèle Gemini choisi par le parent (`null` = mode automatique).
Future<String?> lireModeleGeminiPrefere([SharedPreferences? p]) async {
  final prefs = p ?? await SharedPreferences.getInstance();
  final val = prefs.getString(kModeleGeminiPrefs)?.trim();
  if (val == null || val.isEmpty) return null;
  return val;
}

/// Nom affiché du modèle préféré (son identifiant à défaut).
Future<String?> lireNomModeleGeminiPrefere([SharedPreferences? p]) async {
  final prefs = p ?? await SharedPreferences.getInstance();
  final modele = await lireModeleGeminiPrefere(prefs);
  if (modele == null) return null;
  return prefs.getString(kNomModeleGeminiPrefs) ?? modele;
}

/// Enregistre ou efface (`null` = automatique) le modèle Gemini préféré.
Future<void> enregistrerModeleGeminiPrefere(
  String? modele, {
  String? nom,
  SharedPreferences? prefs,
}) async {
  final p = prefs ?? await SharedPreferences.getInstance();
  final propre = modele?.trim() ?? '';
  if (propre.isEmpty) {
    await p.remove(kModeleGeminiPrefs);
  } else {
    await p.setString(kModeleGeminiPrefs, propre);
  }
  if (propre.isEmpty || nom == null) {
    await p.remove(kNomModeleGeminiPrefs);
  } else {
    await p.setString(kNomModeleGeminiPrefs, nom);
  }
}

/// Derniers résultats du bouton « Tester », par identifiant de modèle.
Future<Map<String, TestModeleGemini>> lireTestsModelesGemini([
  SharedPreferences? p,
]) async {
  final prefs = p ?? await SharedPreferences.getInstance();
  final resultats = <String, TestModeleGemini>{};
  try {
    final json = jsonDecode(prefs.getString(kTestsModelesGeminiPrefs) ?? '{}');
    for (final e in (json as Map<String, dynamic>).entries) {
      final test = TestModeleGemini.tryFromJson(e.value);
      if (test != null) resultats[e.key] = test;
    }
  } catch (_) {
    // Contenu abîmé : on repart sans résultat.
  }
  return resultats;
}

Future<void> enregistrerTestModeleGemini(
  String modele,
  TestModeleGemini test, [
  SharedPreferences? p,
]) async {
  final prefs = p ?? await SharedPreferences.getInstance();
  final tous = await lireTestsModelesGemini(prefs);
  tous[modele] = test;
  await prefs.setString(
    kTestsModelesGeminiPrefs,
    jsonEncode({for (final e in tous.entries) e.key: e.value.toJson()}),
  );
}

/// Modèles dont le dernier test a répondu « quota épuisé ou payant ».
Future<Set<String>> lireModelesGeminiEnQuota([SharedPreferences? p]) async {
  final tests = await lireTestsModelesGemini(p);
  return {
    for (final e in tests.entries)
      if (e.value.etat == EtatModeleGemini.quota) e.key,
  };
}
