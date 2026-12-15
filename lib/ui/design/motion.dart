import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// True when the user asked the OS to reduce motion (§7 "Reduced motion").
bool reducedMotion(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// Runs one entry animation after [delay]. The delay is part of the
/// controller (an [Interval]), so there are no timers to clean up.
abstract class _Entry extends StatefulWidget {
  const _Entry({super.key, required this.child, required this.delay, required this.duration, required this.curve});
  final Widget child;
  final Duration delay;
  final Duration duration;
  final Curve curve;
}

abstract class _EntryState<T extends _Entry> extends State<T> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: widget.delay + widget.duration);
  late final Animation<double> t = CurvedAnimation(
    parent: c,
    curve: Interval(widget.delay.inMicroseconds / (widget.delay + widget.duration).inMicroseconds, 1, curve: widget.curve),
  );
  late final Animation<double> fade = CurvedAnimation(
    parent: c,
    curve: Interval(widget.delay.inMicroseconds / (widget.delay + widget.duration).inMicroseconds, 1, curve: Curves.easeOut),
  );

  @override
  void initState() {
    super.initState();
    c.forward();
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }
}

/// **rise**: opacity 0→1, translateY 18→0 (550 ms).
class Rise extends _Entry {
  const Rise({super.key, required super.child, super.delay = Duration.zero})
      : super(duration: const Duration(milliseconds: 550), curve: MtMotion.rise);

  @override
  State<Rise> createState() => _RiseState();
}

class _RiseState extends _EntryState<Rise> {
  @override
  Widget build(BuildContext context) {
    final reduce = reducedMotion(context);
    return AnimatedBuilder(
      animation: c,
      child: widget.child,
      builder: (_, child) => Opacity(
        opacity: fade.value.clamp(0, 1),
        child: reduce ? child : Transform.translate(offset: Offset(0, 18 * (1 - t.value)), child: child),
      ),
    );
  }
}

/// **pop**: scale .6 → 1.06 → 1 with a fade (500 ms).
class Pop extends _Entry {
  const Pop({super.key, required super.child, super.delay = Duration.zero, this.alignment = Alignment.center})
      : super(duration: const Duration(milliseconds: 500), curve: MtMotion.pop);
  final Alignment alignment;

  @override
  State<Pop> createState() => _PopState();
}

class _PopState extends _EntryState<Pop> {
  @override
  Widget build(BuildContext context) {
    final reduce = reducedMotion(context);
    return AnimatedBuilder(
      animation: c,
      child: widget.child,
      builder: (_, child) => Opacity(
        opacity: fade.value.clamp(0, 1),
        child: reduce ? child : Transform.scale(scale: .6 + .4 * t.value, alignment: widget.alignment, child: child),
      ),
    );
  }
}

/// **growX** / **growY**: scale an axis 0→1 from the left / bottom.
class Grow extends _Entry {
  const Grow.x({super.key, required super.child, super.delay = Duration.zero, super.duration = const Duration(milliseconds: 1000)})
      : vertical = false,
        super(curve: MtMotion.growX);
  const Grow.y({super.key, required super.child, super.delay = Duration.zero})
      : vertical = true,
        super(duration: const Duration(milliseconds: 800), curve: MtMotion.growY);
  final bool vertical;

  @override
  State<Grow> createState() => _GrowState();
}

class _GrowState extends _EntryState<Grow> {
  @override
  Widget build(BuildContext context) {
    if (reducedMotion(context)) {
      return FadeTransition(opacity: fade, child: widget.child);
    }
    return AnimatedBuilder(
      animation: c,
      child: widget.child,
      builder: (_, child) => Transform(
        alignment: widget.vertical ? Alignment.bottomCenter : Alignment.centerLeft,
        transform: widget.vertical
            ? Matrix4.diagonal3Values(1, t.value.clamp(0, 2), 1)
            : Matrix4.diagonal3Values(t.value.clamp(0, 2), 1, 1),
        child: child,
      ),
    );
  }
}

/// Press feedback (§6.2): scales to .92 while pressed and springs back.
class MtPress extends StatefulWidget {
  const MtPress({
    super.key,
    required this.child,
    this.onTap,
    this.semanticLabel,
    this.haptic = false,
    this.button = true,
  });

  final Widget child;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final bool haptic;
  final bool button;

  @override
  State<MtPress> createState() => _MtPressState();
}

class _MtPressState extends State<MtPress> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v && mounted) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return Semantics(
      button: widget.button,
      enabled: enabled,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => _set(true) : null,
        onTapUp: enabled ? (_) => _set(false) : null,
        onTapCancel: enabled ? () => _set(false) : null,
        onTap: enabled
            ? () {
                if (widget.haptic) HapticFeedback.selectionClick();
                widget.onTap!();
              }
            : null,
        child: AnimatedScale(
          scale: _down ? .92 : 1,
          duration: const Duration(milliseconds: 250),
          curve: MtMotion.press,
          child: widget.child,
        ),
      ),
    );
  }
}
