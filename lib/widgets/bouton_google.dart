import 'package:flutter/material.dart';

/// Bouton « Se connecter avec Google » à l'aspect habituel : fond blanc,
/// bordure grise et logo « G » dessiné (sans image ni dépendance).
class BoutonGoogle extends StatelessWidget {
  const BoutonGoogle({super.key, required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: onPressed,
    style: OutlinedButton.styleFrom(
      backgroundColor: Colors.white,
      foregroundColor: const Color(0xFF1F1F1F),
      disabledBackgroundColor: Colors.white,
      side: const BorderSide(color: Color(0xFF747775)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 12),
    ),
    child: Opacity(
      opacity: onPressed == null ? 0.4 : 1,
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CustomPaint(size: Size.square(18), painter: _LogoGoogle()),
          SizedBox(width: 10),
          Flexible(
            child: Text(
              'Se connecter avec Google',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Les quatre parties du « G », dessinées dans un carré de 48.
class _LogoGoogle extends CustomPainter {
  const _LogoGoogle();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 48, size.height / 48);

    final rouge = Path()
      ..moveTo(24, 9.5)
      ..relativeCubicTo(3.54, 0, 6.71, 1.22, 9.21, 3.6)
      ..relativeLineTo(6.85, -6.85)
      ..cubicTo(35.9, 2.38, 30.47, 0, 24, 0)
      ..cubicTo(14.62, 0, 6.51, 5.38, 2.56, 13.22)
      ..relativeLineTo(7.98, 6.19)
      ..cubicTo(12.43, 13.72, 17.74, 9.5, 24, 9.5)
      ..close();
    final bleu = Path()
      ..moveTo(46.98, 24.55)
      ..relativeCubicTo(0, -1.57, -0.15, -3.09, -0.38, -4.55)
      ..lineTo(24, 20)
      ..relativeLineTo(0, 9.02)
      ..relativeLineTo(12.94, 0)
      ..relativeCubicTo(-0.58, 2.96, -2.26, 5.48, -4.78, 7.18)
      ..relativeLineTo(7.73, 6)
      ..relativeCubicTo(4.51, -4.18, 7.09, -10.36, 7.09, -17.65)
      ..close();
    final jaune = Path()
      ..moveTo(10.53, 28.59)
      ..relativeCubicTo(-0.48, -1.45, -0.76, -2.99, -0.76, -4.59)
      ..relativeCubicTo(0, -1.6, 0.27, -3.14, 0.76, -4.59)
      ..relativeLineTo(-7.98, -6.19)
      ..cubicTo(0.92, 16.46, 0, 20.12, 0, 24)
      ..relativeCubicTo(0, 3.88, 0.92, 7.54, 2.56, 10.78)
      ..relativeLineTo(7.97, -6.19)
      ..close();
    final vert = Path()
      ..moveTo(24, 48)
      ..relativeCubicTo(6.48, 0, 11.93, -2.13, 15.89, -5.81)
      ..relativeLineTo(-7.73, -6)
      ..relativeCubicTo(-2.15, 1.45, -4.92, 2.3, -8.16, 2.3)
      ..relativeCubicTo(-6.26, 0, -11.57, -4.22, -13.47, -9.91)
      ..relativeLineTo(-7.98, 6.19)
      ..cubicTo(6.51, 42.62, 14.62, 48, 24, 48)
      ..close();

    for (final (chemin, couleur) in [
      (rouge, const Color(0xFFEA4335)),
      (bleu, const Color(0xFF4285F4)),
      (jaune, const Color(0xFFFBBC05)),
      (vert, const Color(0xFF34A853)),
    ]) {
      canvas.drawPath(chemin, Paint()..color = couleur);
    }
  }

  @override
  bool shouldRepaint(_LogoGoogle oldDelegate) => false;
}
