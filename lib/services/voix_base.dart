/// Voix qui lit les mots de la dictée. Une implémentation par plateforme, sans
/// aucun plugin (aucune DLL ajoutée sous Windows) :
///  - web / iPad : synthèse vocale du navigateur (`voix_web.dart`) ;
///  - Android : voix du système par un canal natif de `MainActivity` ;
///  - Windows : voix du système (System.Speech) pilotée par PowerShell.
library;

import '../logic/choix_voix.dart';

enum EtatVoix {
  /// La voix de la langue demandée est disponible.
  ok,

  /// Le navigateur ne donne pas la liste de ses voix : on essaie quand même,
  /// en le signalant.
  incertaine,

  /// La voix du système marche, mais pas dans cette langue : on ne lit rien
  /// (jamais du français avec une voix anglaise).
  pasDeVoix,

  /// Pas de synthèse vocale sur cet appareil.
  indisponible;

  bool get peutLire => this == ok || this == incertaine;
}

abstract class Voix {
  /// État de la voix pour [langue] ('fr' ou 'en').
  Future<EtatVoix> verifier(String langue);

  /// Lit [texte] en coupant la lecture en cours. Sur le web, doit être appelé
  /// directement depuis un appui (Safari iOS l'exige la première fois).
  Future<EtatVoix> dire(String texte, String langue, {bool lent = false});

  Future<void> arreter();
}

/// Voix qui sait lister celles de l'appareil (navigateur, Windows).
abstract class VoixAvecListe implements Voix {
  Future<List<InfoVoix>> lister();
}

/// Message clair quand la voix pose problème, ou null si tout va bien.
String? messageVoix(EtatVoix etat, String langue) {
  final nom = langue == 'en' ? 'anglaise' : 'française';
  return switch (etat) {
    EtatVoix.ok => null,
    EtatVoix.incertaine =>
      'Impossible de vérifier la voix de cet appareil : écoute bien que '
          'c\'est une voix $nom.',
    EtatVoix.pasDeVoix =>
      'Pas de voix $nom sur cet appareil. Demande à un parent de l\'ajouter '
          'dans les réglages (synthèse vocale), ou fais la dictée sur un '
          'autre appareil.',
    EtatVoix.indisponible =>
      'La voix ne marche pas sur cet appareil. Fais la dictée sur le '
          'téléphone ou la tablette.',
  };
}
