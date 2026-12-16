import 'package:flutter/material.dart';

import '../logic/dictee_bilan.dart';
import '../models/lesson_model.dart';
import '../services/dictee_bilan_service.dart';
import '../theme.dart';

/// Relecture de la dictée bilan par Papa (ouverte derrière le code parent).
/// Le texte fabriqué par Gemini (ou écrit à la main) reste « à relire » : Émile
/// ne le voit qu'une fois « validé ». Corriger le texte ou changer un mot
/// remet l'état à « à relire ».
class DicteeBilanView extends StatefulWidget {
  final String titre;
  final DicteeModel dictee;

  /// Le bilan actuel de cette feuille (null : aucun).
  final BilanDictee? depart;

  /// Enregistre (ou efface avec null) sur l'appareil.
  final Future<void> Function(BilanDictee? bilan) enregistrer;

  /// Fabrication par Gemini (par défaut : le service, avec la clé enregistrée).
  final Future<ResultatBilan> Function()? fabriquer;

  const DicteeBilanView({
    super.key,
    required this.titre,
    required this.dictee,
    required this.depart,
    required this.enregistrer,
    this.fabriquer,
  });

  @override
  State<DicteeBilanView> createState() => _DicteeBilanViewState();
}

class _DicteeBilanViewState extends State<DicteeBilanView> {
  late final TextEditingController _texte = TextEditingController(
    text: widget.depart?.texte ?? '',
  );
  late bool _valide = widget.depart?.valide ?? false;
  late String _enregistre = widget.depart?.texte ?? '';
  bool _enCours = false;
  String? _message;

  @override
  void dispose() {
    _texte.dispose();
    super.dispose();
  }

  ControleBilan get _controle => controlerBilan(widget.dictee, _texte.text);

  /// Texte modifié depuis le dernier enregistrement.
  bool get _modifie => _texte.text.trim() != _enregistre.trim();

  BilanDictee _bilan({required bool valide}) => BilanDictee(
    texte: _texte.text.replaceAll(RegExp(r'\s+'), ' ').trim(),
    valide: valide,
    empreinte: empreinteListe(widget.dictee),
  );

  Future<void> _sauver({required bool valide}) async {
    if (_texte.text.trim().isEmpty) {
      await widget.enregistrer(null);
      setState(() {
        _valide = false;
        _enregistre = '';
        _message = 'Texte effacé : Émile n\'aura pas de dictée bilan.';
      });
      return;
    }
    final b = _bilan(valide: valide);
    await widget.enregistrer(b);
    if (!mounted) return;
    setState(() {
      _valide = valide;
      _enregistre = b.texte;
      _texte.text = b.texte;
      _message = valide
          ? 'Validé : Émile verra la dictée bilan.'
          : 'Enregistré, à relire (Émile ne la voit pas encore).';
    });
  }

  Future<void> _valider() async {
    if (_texte.text.trim().isEmpty) return;
    final c = _controle;
    if (!c.ok) {
      final oui = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Valider quand même ?'),
          content: Text('Le contrôle a vu :\n- ${c.problemes.join('\n- ')}'),
          actions: [
            TextButton(
              key: const Key('bilan_corriger'),
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Je corrige'),
            ),
            FilledButton(
              key: const Key('bilan_valider_quand_meme'),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Valider quand même'),
            ),
          ],
        ),
      );
      if (oui != true || !mounted) return;
    }
    await _sauver(valide: true);
  }

  Future<void> _fabriquer() async {
    if (_enCours) return;
    if (_texte.text.trim().isNotEmpty) {
      final oui = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Remplacer le texte ?'),
          content: const Text('Gemini va écrire un autre texte à relire.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Non'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Oui'),
            ),
          ],
        ),
      );
      if (oui != true || !mounted) return;
    }
    setState(() {
      _enCours = true;
      _message = null;
    });
    ResultatBilan r;
    try {
      r = await (widget.fabriquer ?? () => fabriquerBilan(widget.dictee))();
    } catch (_) {
      r = (bilan: null, message: 'Gemini n\'a pas pu écrire le texte.');
    }
    if (!mounted) return;
    final b = r.bilan;
    if (b == null) {
      setState(() {
        _enCours = false;
        _message = r.message ?? 'Gemini n\'a pas pu écrire le texte.';
      });
      return;
    }
    await widget.enregistrer(b);
    if (!mounted) return;
    setState(() {
      _enCours = false;
      _texte.text = b.texte;
      _enregistre = b.texte;
      _valide = false;
      _message = 'Texte fabriqué : relis-le, corrige-le, puis valide.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final vide = _texte.text.trim().isEmpty;
    final c = _controle;
    final etat = vide
        ? 'Pas de texte : le chemin d\'Émile s\'arrête à l\'étape 3.'
        : (_valide && !_modifie)
        ? '✅ Validé : Émile voit la dictée bilan.'
        : '⚠️ À relire : Émile ne la voit pas encore.';
    return Scaffold(
      backgroundColor: LaboPalette.paper,
      appBar: AppBar(
        title: const Text(
          'Dictée bilan',
          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
        ),
        backgroundColor: Theme.of(context).colorScheme.primary,
        iconTheme: const IconThemeData(color: Colors.white),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  widget.titre,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: LaboPalette.ink,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  etat,
                  key: const Key('bilan_etat'),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Un texte jamais vu, de 4 longues phrases (environ 60 mots) '
                  'avec les mots de la liste. Émile ne le verra qu\'une fois '
                  'validé.',
                  style: TextStyle(color: LaboPalette.muted),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('bilan_texte'),
                  controller: _texte,
                  minLines: 6,
                  maxLines: 12,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    hintText: 'Le texte de la dictée bilan',
                  ),
                ),
                const SizedBox(height: 8),
                if (!vide)
                  Card(
                    key: const Key('bilan_controle'),
                    color: c.ok ? Colors.green.shade50 : Colors.orange.shade50,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        c.ok
                            ? '✅ Contrôle : ${c.phrases} phrases, ${c.mots} '
                                  'mots, tous les mots de la liste y sont.'
                            : '⚠️ Contrôle : ${c.phrases} phrase'
                                  '${c.phrases > 1 ? 's' : ''}, ${c.mots} mots.\n'
                                  '${c.problemes.join('\n')}',
                      ),
                    ),
                  ),
                if (_message != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _message!,
                    key: const Key('bilan_message'),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ],
                const SizedBox(height: 12),
                if (_enCours)
                  const Center(child: CircularProgressIndicator())
                else ...[
                  OutlinedButton.icon(
                    key: const Key('bilan_fabriquer'),
                    onPressed: _fabriquer,
                    icon: const Icon(Icons.auto_awesome),
                    label: Text(
                      vide
                          ? 'Fabriquer le bilan avec Gemini'
                          : 'Refaire un autre texte avec Gemini',
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    key: const Key('bilan_enregistrer'),
                    onPressed: _modifie ? () => _sauver(valide: false) : null,
                    child: const Text('Enregistrer (à relire)'),
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    key: const Key('bilan_valider'),
                    onPressed: vide || (_valide && !_modifie) ? null : _valider,
                    child: const Text('Valider pour Émile'),
                  ),
                  if (_valide && !_modifie) ...[
                    const SizedBox(height: 8),
                    TextButton(
                      key: const Key('bilan_retirer'),
                      onPressed: () => _sauver(valide: false),
                      child: const Text('Retirer la validation'),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
