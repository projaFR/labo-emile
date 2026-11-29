import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../logic/choix_voix.dart';
import '../services/voix.dart';
import '../theme.dart';

const Map<String, String> _phrases = {
  'fr': 'Les enfants admirent le grand château.',
  'en': 'The children are playing in the garden.',
};

const List<String> _vitesses = [
  'Très lente',
  'Lente',
  'Normale',
  'Rapide',
  'Très rapide',
];

/// Réglage « Voix » de l'Espace Parent.
class DialogueVoix extends StatefulWidget {
  final Voix? voix;
  const DialogueVoix({super.key, this.voix});

  @override
  State<DialogueVoix> createState() => _DialogueVoixState();
}

class _DialogueVoixState extends State<DialogueVoix> {
  late final Voix _voix = widget.voix ?? creerVoix();

  /// null tant que l'appareil n'a pas répondu.
  List<InfoVoix>? _liste;
  String? _message;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger() async {
    final v = _voix;
    final liste = v is VoixAvecListe ? await v.lister() : const <InfoVoix>[];
    if (mounted) setState(() => _liste = liste);
  }

  @override
  void dispose() {
    _voix.arreter();
    super.dispose();
  }

  /// Appelé directement depuis l'appui (exigé par Safari sur iPad).
  void _ecouter(String langue) {
    _voix.dire(_phrases[langue]!, langue).then((e) {
      if (mounted) setState(() => _message = messageVoix(e, langue));
    });
  }

  Widget _langue(String langue, String titre) {
    final voix = voixClassees(_liste ?? const [], langue);
    final choisie = ReglagesVoix.choisie(langue);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(titre, style: const TextStyle(fontWeight: FontWeight.bold)),
        if (voix.isNotEmpty)
          DropdownButton<String>(
            key: Key('voix_$langue'),
            isExpanded: true,
            // Voix disparue : Automatique.
            value: voix.any((v) => v.id == choisie) ? choisie! : '',
            items: [
              const DropdownMenuItem(value: '', child: Text('Automatique')),
              for (final v in {for (final v in voix) v.id: v}.values)
                DropdownMenuItem(
                  value: v.id,
                  child: Text(
                    '${v.nom} (${v.langue})',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (id) async {
              final enregistrement = ReglagesVoix.choisir(
                langue,
                id == null || id.isEmpty ? null : id,
              );
              setState(() {});
              await enregistrement;
            },
          )
        else if (_liste != null)
          const Text('Aucune liste de voix : choix automatique.'),
        TextButton.icon(
          key: Key('ecouter_$langue'),
          onPressed: () => _ecouter(langue),
          icon: const Icon(Icons.volume_up),
          label: const Text('Écouter'),
        ),
      ],
    );
  }

  String get _aide => switch (defaultTargetPlatform) {
    TargetPlatform.iOS || TargetPlatform.macOS =>
      'Sur iPad, tu peux télécharger une voix « améliorée » ou « premium » '
          'dans Réglages, Accessibilité, partie du contenu énoncé, Voix, '
          'Français. Safari ne la propose pas toujours aux sites : elle peut '
          'ne pas apparaître ici.',
    TargetPlatform.android =>
      'Sur Android, la voix se choisit dans les réglages du téléphone '
          '(synthèse vocale).',
    _ =>
      'D\'autres voix s\'ajoutent dans les réglages de l\'appareil (synthèse '
          'vocale).',
  };

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('🔈 Voix'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_liste == null) const LinearProgressIndicator(),
              _langue('fr', 'Français'),
              _langue('en', 'Anglais'),
              const SizedBox(height: 8),
              Text('Vitesse : ${_vitesses[ReglagesVoix.vitesse + 2]}'),
              Slider(
                key: const Key('vitesse_voix'),
                min: ReglagesVoix.vitesseMin.toDouble(),
                max: ReglagesVoix.vitesseMax.toDouble(),
                divisions: ReglagesVoix.vitesseMax - ReglagesVoix.vitesseMin,
                value: ReglagesVoix.vitesse.toDouble(),
                onChanged: (v) async {
                  final enregistrement = ReglagesVoix.reglerVitesse(v.round());
                  setState(() {});
                  await enregistrement;
                },
              ),
              if (_message != null)
                Text(
                  _message!,
                  style: const TextStyle(color: LaboPalette.rouge),
                ),
              Text(
                _aide,
                style: const TextStyle(fontSize: 12, color: LaboPalette.muted),
              ),
              const SizedBox(height: 4),
              const Text(
                'Ce réglage reste sur cet appareil.',
                style: TextStyle(fontSize: 12, color: LaboPalette.muted),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('FERMER'),
        ),
      ],
    );
  }
}
