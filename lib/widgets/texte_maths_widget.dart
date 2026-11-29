import 'package:flutter/material.dart';
import 'package:flutter_math_fork/ast.dart'
    show
        AccentNode,
        AccentUnderNode,
        EnclosureNode,
        GreenNode,
        LeftRightNode,
        SqrtNode,
        StretchyOpNode,
        SymbolNode;
import 'package:flutter_math_fork/flutter_math.dart';
// ignore: implementation_imports
import 'package:flutter_math_fork/src/ast/symbols/symbols_unicode.dart'
    show unicodeSymbols;
import 'package:flutter_math_fork/tex.dart' show TexParser, TexParserSettings;

import '../logic/texte_maths.dart';

/// Ces nœuds sont dessinés avec un LayoutBuilder, qui ne sait pas donner sa
/// taille à l'avance : puce cassée ou invisible.
bool _sansLayoutBuilder(GreenNode n) =>
    n is! AccentNode &&
    n is! AccentUnderNode &&
    n is! EnclosureNode &&
    n is! LeftRightNode &&
    n is! SqrtNode &&
    n is! StretchyOpNode &&
    // Une lettre accentuée devient un accent au moment du dessin.
    !(n is SymbolNode &&
        n.symbol.runes.any(
          (r) => (unicodeSymbols[String.fromCharCode(r)]?.length ?? 1) > 1,
        )) &&
    n.children.every((c) => c == null || _sansLayoutBuilder(c));

/// Vrai si la formule peut aller dans un widget à taille intrinsèque.
bool _dessinablePartout(String tex) {
  try {
    return _sansLayoutBuilder(
      TexParser(tex, const TexParserSettings()).parse(),
    );
  } catch (_) {
    return false;
  }
}

/// Virgule décimale sans espace.
String _virgules(String tex) =>
    tex.replaceAllMapped(RegExp(r'(\d),(?=\d)'), (c) => '${c[1]}{,}');

/// Un [Text] qui dessine les formules « $…$ » au milieu de la phrase. Sans
/// formule, c'est un [Text] ordinaire. Une formule mal écrite est montrée en
/// texte simple.
class TexteMaths extends StatelessWidget {
  final String texte;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;

  /// À n'activer que hors des puces, boutons, boîtes de dialogue et autres
  /// widgets à taille intrinsèque : sinon les racines, parenthèses étirées,
  /// accents, encadrés… sont écrits en texte simple.
  final bool dessinerTout;

  const TexteMaths(
    this.texte, {
    super.key,
    this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
    this.dessinerTout = false,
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
            else if (!dessinerTout && !_dessinablePartout(_virgules(m.texte)))
              TextSpan(text: texteDeSecours(m.texte))
            else
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                // Une formule trop large rétrécit au lieu de déborder.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Math.tex(
                    _virgules(m.texte),
                    textStyle: styleFormule,
                    // La taille du texte est déjà appliquée par [Text].
                    textScaleFactor: 1,
                    onErrorFallback: (_) => Text(
                      texteDeSecours(m.texte),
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
