import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';

import '../logic/texte_maths.dart';

/// Un [Text] qui dessine les formules « $…$ » au milieu de la phrase. Sans
/// formule, c'est un [Text] ordinaire. Une formule mal écrite est montrée en
/// texte simple.
class TexteMaths extends StatelessWidget {
  final String texte;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;

  const TexteMaths(
    this.texte, {
    super.key,
    this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
  });

  @override
  Widget build(BuildContext context) {
    final morceaux = decouperFormules(texte);
    if (!morceaux.any((m) => m.formule)) {
      return Text(
        texteAffiche(texte),
        style: style,
        textAlign: textAlign,
        maxLines: maxLines,
        overflow: overflow,
      );
    }
    final base = DefaultTextStyle.of(context).style.merge(style);
    final styleFormule = base.copyWith(
      fontSize: base.fontSize ?? 14,
      color: base.color ?? Colors.black,
    );
    return Text.rich(
      TextSpan(
        children: [
          for (final m in morceaux)
            if (!m.formule)
              TextSpan(text: texteHorsFormule(m.texte))
            else
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                // Une formule trop large rétrécit au lieu de déborder.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Math.tex(
                    // Virgule décimale sans espace.
                    m.texte.replaceAllMapped(
                      RegExp(r'(\d),(?=\d)'),
                      (c) => '${c[1]}{,}',
                    ),
                    textStyle: styleFormule,
                    // La taille du texte est déjà appliquée par [Text].
                    textScaleFactor: 1,
                    onErrorFallback: (_) => Text(
                      texteAffiche('\$${m.texte}\$'),
                      style: styleFormule,
                      textScaler: TextScaler.noScaling,
                    ),
                  ),
                ),
              ),
        ],
      ),
      style: style,
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: overflow,
    );
  }
}
