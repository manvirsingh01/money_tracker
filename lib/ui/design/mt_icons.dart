import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// The line icons from the design (§6.1, §5.2, §5.3), drawn in a 24 × 24
/// box with round caps and joins.
enum MtGlyph { home, insights, plan, split, ask, plus, close, moon, sun }

class MtIcon extends StatelessWidget {
  const MtIcon(this.glyph, {super.key, this.size = 24, this.color, this.stroke = 2});
  final MtGlyph glyph;
  final double size;
  final Color? color;
  final double stroke;

  @override
  Widget build(BuildContext context) {
    final c = color ?? IconTheme.of(context).color ?? DefaultTextStyle.of(context).style.color ?? Colors.black;
    return ExcludeSemantics(
      child: CustomPaint(size: Size.square(size), painter: _GlyphPainter(glyph, c, stroke)),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter(this.glyph, this.color, this.stroke);
  final MtGlyph glyph;
  final Color color;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path();
    switch (glyph) {
      case MtGlyph.home:
        // M3 10.5L12 3l9 7.5V20a1 1 0 0 1-1 1h-5v-6h-6v6H4a1 1 0 0 1-1-1z
        path
          ..moveTo(3, 10.5)
          ..lineTo(12, 3)
          ..lineTo(21, 10.5)
          ..lineTo(21, 20)
          ..arcToPoint(const Offset(20, 21), radius: const Radius.circular(1))
          ..lineTo(15, 21)
          ..lineTo(15, 15)
          ..lineTo(9, 15)
          ..lineTo(9, 21)
          ..lineTo(4, 21)
          ..arcToPoint(const Offset(3, 20), radius: const Radius.circular(1))
          ..close();
      case MtGlyph.insights:
        // M4 20V10M10 20V4M16 20v-7M22 20H2
        path
          ..moveTo(4, 20)
          ..lineTo(4, 10)
          ..moveTo(10, 20)
          ..lineTo(10, 4)
          ..moveTo(16, 20)
          ..lineTo(16, 13)
          ..moveTo(22, 20)
          ..lineTo(2, 20);
      case MtGlyph.plan:
        // M12 2a10 10 0 1 0 10 10H12z  M14 2.2A10 10 0 0 1 21.8 10H14z
        path
          ..moveTo(12, 2)
          ..arcToPoint(const Offset(22, 12), radius: const Radius.circular(10), largeArc: true, clockwise: false)
          ..lineTo(12, 12)
          ..close()
          ..moveTo(14, 2.2)
          ..arcToPoint(const Offset(21.8, 10), radius: const Radius.circular(10))
          ..lineTo(14, 10)
          ..close();
      case MtGlyph.ask:
        // A speech bubble with typing dots: "Ask Penny".
        path
          ..moveTo(5, 4)
          ..lineTo(19, 4)
          ..arcToPoint(const Offset(21, 6), radius: const Radius.circular(2))
          ..lineTo(21, 15)
          ..arcToPoint(const Offset(19, 17), radius: const Radius.circular(2))
          ..lineTo(10, 17)
          ..lineTo(6, 20.5)
          ..lineTo(6, 17)
          ..lineTo(5, 17)
          ..arcToPoint(const Offset(3, 15), radius: const Radius.circular(2))
          ..lineTo(3, 6)
          ..arcToPoint(const Offset(5, 4), radius: const Radius.circular(2))
          ..close()
          // typing dots
          ..addOval(Rect.fromCircle(center: const Offset(8.2, 10.5), radius: .35))
          ..addOval(Rect.fromCircle(center: const Offset(12, 10.5), radius: .35))
          ..addOval(Rect.fromCircle(center: const Offset(15.8, 10.5), radius: .35));
      case MtGlyph.split:
        // A path that forks in two, with arrow heads: "split".
        path
          ..moveTo(12, 21)
          ..lineTo(12, 13)
          ..lineTo(5.5, 5.5)
          ..moveTo(12, 13)
          ..lineTo(18.5, 5.5)
          ..moveTo(5, 10)
          ..lineTo(5, 5)
          ..lineTo(10, 5)
          ..moveTo(19, 10)
          ..lineTo(19, 5)
          ..lineTo(14, 5);
      case MtGlyph.plus:
        path
          ..moveTo(12, 5)
          ..lineTo(12, 19)
          ..moveTo(5, 12)
          ..lineTo(19, 12);
      case MtGlyph.close:
        path
          ..moveTo(6, 6)
          ..lineTo(18, 18)
          ..moveTo(18, 6)
          ..lineTo(6, 18);
      case MtGlyph.moon:
        // M20 14.5A8 8 0 0 1 9.5 4a8 8 0 1 0 10.5 10.5z
        path
          ..moveTo(20, 14.5)
          ..arcToPoint(const Offset(9.5, 4), radius: const Radius.circular(8))
          ..arcToPoint(const Offset(20, 14.5), radius: const Radius.circular(8), largeArc: true, clockwise: false)
          ..close();
      case MtGlyph.sun:
        canvas.drawCircle(const Offset(12, 12), 4, p);
        for (var i = 0; i < 8; i++) {
          final a = i * math.pi / 4;
          final d = Offset(math.cos(a), math.sin(a));
          path
            ..moveTo(12 + d.dx * 8, 12 + d.dy * 8)
            ..lineTo(12 + d.dx * 10, 12 + d.dy * 10);
        }
    }
    canvas.drawPath(path, p);
  }

  @override
  bool shouldRepaint(_GlyphPainter o) => o.glyph != glyph || o.color != color || o.stroke != stroke;
}
