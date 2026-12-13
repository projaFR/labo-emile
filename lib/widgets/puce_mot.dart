import 'package:flutter/material.dart';

/// Un mot touchable dans un texte : il prend juste la place de son mot, pour
/// que le texte se lise en lignes (avec retour à la ligne automatique).
class PuceMot extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final Color? fond;
  final Color? bord;

  /// Premier et dernier mot de son groupe : les coins intérieurs d'un groupe
  /// restent droits, pour que ses mots se touchent.
  final bool debut;
  final bool fin;

  const PuceMot({
    super.key,
    required this.child,
    this.onTap,
    this.fond,
    this.bord,
    this.debut = true,
    this.fin = true,
  });

  @override
  Widget build(BuildContext context) {
    const rond = Radius.circular(12);
    final coins = BorderRadius.horizontal(
      left: debut ? rond : Radius.zero,
      right: fin ? rond : Radius.zero,
    );
    return InkWell(
      borderRadius: coins,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 46, minWidth: 28),
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
        decoration: BoxDecoration(
          color: fond,
          borderRadius: coins,
          border: bord == null ? null : Border.all(color: bord!, width: 2),
        ),
        child: Center(widthFactor: 1, heightFactor: 1, child: child),
      ),
    );
  }
}
