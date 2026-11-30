// Mise à jour de l'appli : Android seulement. Le web et l'iPad reçoivent un
// repli vide, sans `dart:io`.
export 'maj_plateforme_web.dart' if (dart.library.io) 'maj_plateforme_io.dart';
