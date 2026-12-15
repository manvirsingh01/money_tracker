import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'motion.dart';

/// Penny's moods (§8.2).
enum PennyMood { happy, cheer, worried, sleepy }

/// Penny the coin sprout, painted from the 120 × 120 art in the design spec
/// (§8.1) with all of its idle loops: bob, shadow, leaf sway, blink, arm wave,
/// and the per-mood extras (cheering arms, sweat drop, floating "z").
/// With reduced motion on, Penny is drawn still.
class Penny extends StatefulWidget {
  const Penny({super.key, required this.mood, this.size = 104});
  final PennyMood mood;
  final double size;

  /// Turn off the idle loops (widget tests use this so `pumpAndSettle` settles).
  static bool animate = true;

  @override
  State<Penny> createState() => _PennyState();
}

class _PennyState extends State<Penny> with SingleTickerProviderStateMixin {
  final _time = ValueNotifier<double>(0);
  late final Ticker _ticker = createTicker((d) => _time.value = d.inMicroseconds / 1e6);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = !Penny.animate || reducedMotion(context) || !TickerMode.valuesOf(context).enabled;
    if (still && _ticker.isActive) {
      _ticker.stop();
      _time.value = 0;
    } else if (!still && !_ticker.isActive) {
      _ticker.start();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      image: true,
      label: 'Penny the coin sprout, feeling ${widget.mood.name}',
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.square(widget.size),
          painter: _PennyPainter(widget.mood, _time),
        ),
      ),
    );
  }
}

class _PennyPainter extends CustomPainter {
  _PennyPainter(this.mood, this.time) : super(repaint: time);
  final PennyMood mood;
  final ValueNotifier<double> time;

  static const _coin = Color(0xFFFFC94A);
  static const _rim = Color(0xFFF0A92E);
  static const _stem = Color(0xFF2F8F5B);
  static const _leafBig = Color(0xFF3DBE7A);
  static const _leafSmall = Color(0xFF5ED492);
  static const _arm = Color(0xFFE09A1F);
  static const _ink = Color(0xFF15161D);
  static const _cheek = Color(0xFFFF7A8A);
  static const _sweat = Color(0xFF5AB8FF);

  /// Linear interpolation through keyframes (like SMIL `values` + `keyTimes`).
  static double _keys(double p, List<double> times, List<double> values) {
    for (var i = 0; i < times.length - 1; i++) {
      if (p <= times[i + 1]) {
        final span = times[i + 1] - times[i];
        final f = span == 0 ? 0 : (p - times[i]) / span;
        return values[i] + (values[i + 1] - values[i]) * f;
      }
    }
    return values.last;
  }

  static double _phase(double t, double period) => (t % period) / period;

  /// 0 → 1 → 0 smoothly over [period] (sine bob).
  static double _wave(double t, double period) => (1 - math.cos(2 * math.pi * t / period)) / 2;

  Paint _stroke(Color c, double w) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round;

  Paint _fill(Color c) => Paint()..color = c;

  void _rotated(Canvas canvas, double deg, Offset pivot, void Function() draw) {
    canvas.save();
    canvas.translate(pivot.dx, pivot.dy);
    canvas.rotate(deg * math.pi / 180);
    canvas.translate(-pivot.dx, -pivot.dy);
    draw();
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = time.value;
    canvas.save();
    canvas.scale(size.width / 120, size.height / 120);

    final bobPeriod = switch (mood) {
      PennyMood.cheer => .9,
      PennyMood.sleepy => 4.0,
      _ => 2.6,
    };
    final bob = _wave(t, bobPeriod);

    // Shadow: rx 26 -> 21 in sync with the bob.
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(60, 110), width: 2 * (26 - 5 * bob), height: 8),
      _fill(const Color(0x1F000000)),
    );

    canvas.save();
    canvas.translate(0, -6 * bob);

    // Sprout, swaying ±8° around (60, 22) over 3 s.
    _rotated(canvas, -8 * math.cos(2 * math.pi * t / 3), const Offset(60, 22), () {
      canvas.drawPath(Path()..moveTo(60, 24)..cubicTo(60, 18, 60, 14, 60, 10), _stroke(_stem, 3));
      canvas.drawPath(
        Path()
          ..moveTo(60, 12)
          ..cubicTo(66, 4, 76, 4, 80, 8)
          ..cubicTo(74, 14, 66, 15, 60, 12)
          ..close(),
        _fill(_leafBig),
      );
      canvas.drawPath(
        Path()
          ..moveTo(60, 14)
          ..cubicTo(55, 8, 47, 8, 44, 11)
          ..cubicTo(49, 16, 55, 17, 60, 14)
          ..close(),
        _fill(_leafSmall),
      );
    });

    // Coin body + dashed rim (dash 4, gap 5 on r = 32).
    canvas.drawCircle(const Offset(60, 62), 40, _fill(_coin));
    final rim = _stroke(_rim, 3)..strokeCap = StrokeCap.butt;
    const r = 32.0;
    for (double s = 0; s < 2 * math.pi * r; s += 9) {
      canvas.drawArc(Rect.fromCircle(center: const Offset(60, 62), radius: r), s / r, 4 / r, false, rim);
    }

    // Arms.
    final arm = _stroke(_arm, 5);
    if (mood == PennyMood.cheer) {
      final swing = _keys(_phase(t, .6), const [0, .5, 1], const [0, 1, 0]);
      _rotated(canvas, -25 * swing, const Offset(22, 64), () {
        canvas.drawPath(Path()..moveTo(22, 64)..cubicTo(14, 58, 12, 48, 14, 42), arm);
      });
      _rotated(canvas, 25 * swing, const Offset(98, 64), () {
        canvas.drawPath(Path()..moveTo(98, 64)..cubicTo(106, 58, 108, 48, 106, 42), arm);
      });
    } else {
      canvas.drawPath(Path()..moveTo(21, 66)..cubicTo(14, 70, 12, 76, 14, 80), arm);
      final wave = _keys(_phase(t, 3.2), const [0, .15, .3, 1], const [0, -18, 0, 0]);
      _rotated(canvas, wave, const Offset(99, 66), () {
        canvas.drawPath(Path()..moveTo(99, 66)..cubicTo(106, 62, 109, 56, 108, 50), arm);
      });
    }

    // Eyes.
    if (mood == PennyMood.sleepy) {
      final lid = _stroke(_ink, 3);
      canvas.drawPath(Path()..moveTo(42, 56)..quadraticBezierTo(47, 60, 52, 56), lid);
      canvas.drawPath(Path()..moveTo(68, 56)..quadraticBezierTo(73, 60, 78, 56), lid);
    } else {
      final ry = _keys(_phase(t, 4), const [0, .9, .94, .98, 1], const [6, 6, .8, 6, 6]);
      for (final x in const [47.0, 73.0]) {
        canvas.drawOval(Rect.fromCenter(center: Offset(x, 56), width: 9, height: 2 * ry), _fill(_ink));
      }
      if (ry > 3) {
        canvas.drawCircle(const Offset(48.5, 53.5), 1.6, _fill(Colors.white));
        canvas.drawCircle(const Offset(74.5, 53.5), 1.6, _fill(Colors.white));
      }
    }

    // Cheeks.
    final cheek = _fill(_cheek.withValues(alpha: .45));
    canvas.drawCircle(const Offset(38, 68), 5, cheek);
    canvas.drawCircle(const Offset(82, 68), 5, cheek);

    // Mouth + extras.
    switch (mood) {
      case PennyMood.happy:
        canvas.drawPath(Path()..moveTo(51, 69)..quadraticBezierTo(60, 78, 69, 69), _stroke(_ink, 3));
      case PennyMood.cheer:
        canvas.drawPath(Path()..moveTo(49, 67)..quadraticBezierTo(60, 84, 71, 67)..close(), _fill(_ink));
        canvas.drawPath(
          Path()
            ..moveTo(54, 74)
            ..quadraticBezierTo(60, 80, 66, 74)
            ..quadraticBezierTo(60, 72, 54, 74)
            ..close(),
          _fill(_cheek),
        );
      case PennyMood.worried:
        canvas.drawPath(
          Path()
            ..moveTo(50, 74)
            ..quadraticBezierTo(55, 69, 60, 74)
            ..quadraticBezierTo(65, 79, 70, 74),
          _stroke(_ink, 3),
        );
        final o = _keys(_phase(t, 2.4), const [0, 1 / 3, 2 / 3, 1], const [0, 1, 1, 0]);
        canvas.drawPath(
          Path()
            ..moveTo(88, 40)
            ..cubicTo(84, 46, 84, 50, 88, 50)
            ..cubicTo(92, 50, 92, 46, 88, 40)
            ..close(),
          _fill(_sweat.withValues(alpha: o)),
        );
      case PennyMood.sleepy:
        canvas.drawCircle(const Offset(60, 72), 3.5, _fill(_ink));
        final p = _phase(t, 2);
        final o = _keys(p, const [0, .5, 1], const [0, 1, 0]);
        final tp = TextPainter(
          text: TextSpan(
            text: 'z',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _arm.withValues(alpha: o)),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(86 + 3 * p, 34 - tp.height * .8 - 6 * p));
    }

    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PennyPainter old) => old.mood != mood || old.time != time;
}
