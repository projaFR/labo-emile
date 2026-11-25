// Choix de la voix selon la plateforme (import conditionnel) : voir
// voix_base.dart.
export 'voix_base.dart';
export 'voix_web.dart' if (dart.library.io) 'voix_io.dart';
