import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoSliverNavigationBar, CupertinoDatePicker, CupertinoDatePickerMode, CupertinoButton;
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../state/finance_store.dart';
import '../format.dart';
import '../theme.dart';

extension StoreX on BuildContext {
  FinanceStore get store => read<FinanceStore>();
  Fmt get fmt => Fmt(watch<FinanceStore>().settings.currencySymbol);
}

/// Large collapsing title: SliverAppBar.large on Android,
/// CupertinoSliverNavigationBar on iOS.
class AdaptivePage extends StatelessWidget {
  const AdaptivePage({super.key, required this.title, required this.slivers, this.actions = const [], this.onRefresh});

  final String title;
  final List<Widget> slivers;
  final List<Widget> actions;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final ios = isCupertino(context);
    final cs = Theme.of(context).colorScheme;
    Widget scroll = CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
      slivers: [
        if (ios)
          CupertinoSliverNavigationBar(
            largeTitle: Text(title),
            backgroundColor: Theme.of(context).scaffoldBackgroundColor.withValues(alpha: .85),
            border: null,
            trailing: Row(mainAxisSize: MainAxisSize.min, children: actions),
          )
        else
          SliverAppBar.large(
            title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
            backgroundColor: cs.surface,
            actions: [...actions, const SizedBox(width: 8)],
          ),
        ...slivers,
        const SliverToBoxAdapter(child: SizedBox(height: 120)),
      ],
    );
    if (onRefresh != null) scroll = RefreshIndicator.adaptive(onRefresh: onRefresh!, child: scroll);
    return scroll;
  }
}

/// A card with a title row; the building block of most screens.
class SectionCard extends StatelessWidget {
  const SectionCard({super.key, this.title, this.trailing, required this.child, this.padding, this.color});

  final String? title;
  final Widget? trailing;
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Card(
      color: color,
      child: Padding(
        padding: padding ?? const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null) ...[
              Row(children: [
                Expanded(child: Text(title!, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
                ?trailing,
              ]),
              const SizedBox(height: 14),
            ],
            child,
          ],
        ),
      ),
    );
  }
}

/// Counts up/down to [value] whenever it changes.
class AnimatedAmount extends StatelessWidget {
  const AnimatedAmount(this.value, {super.key, this.style, this.compact = false});
  final double value;
  final TextStyle? style;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final fmt = context.fmt;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: value),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutExpo,
      builder: (_, v, _) => Text(compact ? fmt.compact(v) : fmt.money(v.roundToDouble()), style: style),
    );
  }
}

/// Springy press feedback (M3 Expressive motion): shrinks a little on press
/// and bounces back with a spring.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, this.onTap, this.onLongPress, this.scale = .96});
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(vsync: this, value: 1);
  static const _spring = SpringDescription(mass: 1, stiffness: 600, damping: 18);

  void _to(double target) => _c.animateWith(SpringSimulation(_spring, _c.value, target, 0));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _to(widget.scale),
      onTapUp: (_) => _to(1),
      onTapCancel: () => _to(1),
      onTap: widget.onTap == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              widget.onTap!();
            },
      onLongPress: widget.onLongPress,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, child) => Transform.scale(scale: _c.value, child: child),
        child: widget.child,
      ),
    );
  }
}

/// "‹  December 2026  ›" pill.
class MonthSwitcher extends StatelessWidget {
  const MonthSwitcher({super.key, required this.month, required this.onChanged, this.yearOnly = false});
  final DateTime month;
  final ValueChanged<DateTime> onChanged;
  final bool yearOnly;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    DateTime shift(int d) => yearOnly ? DateTime(month.year + d) : DateTime(month.year, month.month + d);
    return Container(
      decoration: BoxDecoration(color: cs.secondaryContainer, borderRadius: BorderRadius.circular(40)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          icon: const Icon(Icons.chevron_left_rounded),
          color: cs.onSecondaryContainer,
          onPressed: () => onChanged(shift(-1)),
        ),
        Pressable(
          onTap: yearOnly ? null : () async {
            final m = await pickMonth(context, month);
            if (m != null) onChanged(m);
          },
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            transitionBuilder: (c, a) => FadeTransition(
              opacity: a,
              child: SlideTransition(position: Tween(begin: const Offset(0, .3), end: Offset.zero).animate(a), child: c),
            ),
            child: Text(
              yearOnly ? '${month.year}' : Fmt.month.format(month),
              key: ValueKey(month),
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: cs.onSecondaryContainer,
                  ),
            ),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.chevron_right_rounded),
          color: cs.onSecondaryContainer,
          onPressed: () => onChanged(shift(1)),
        ),
      ]),
    );
  }
}

/// Month + year grid picker in a bottom sheet.
Future<DateTime?> pickMonth(BuildContext context, DateTime initial) {
  return showModalBottomSheet<DateTime>(
    context: context,
    builder: (ctx) {
      var year = initial.year;
      return StatefulBuilder(builder: (ctx, set) {
        final cs = Theme.of(ctx).colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                IconButton(onPressed: () => set(() => year--), icon: const Icon(Icons.chevron_left_rounded)),
                Text('$year', style: Theme.of(ctx).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                IconButton(onPressed: () => set(() => year++), icon: const Icon(Icons.chevron_right_rounded)),
              ]),
              const SizedBox(height: 8),
              GridView.count(
                crossAxisCount: 4,
                shrinkWrap: true,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 1.8,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  for (var m = 1; m <= 12; m++)
                    Builder(builder: (_) {
                      final sel = year == initial.year && m == initial.month;
                      return Pressable(
                        onTap: () => Navigator.pop(ctx, DateTime(year, m)),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: sel ? cs.primary : cs.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(sel ? 28 : 14),
                          ),
                          child: Text(
                            Fmt.monthShort.format(DateTime(year, m)),
                            style: TextStyle(fontWeight: FontWeight.w700, color: sel ? cs.onPrimary : cs.onSurface),
                          ),
                        ),
                      );
                    }),
                ],
              ),
            ]),
          ),
        );
      });
    },
  );
}

/// Date picker: Material dialog on Android, wheel picker on iOS.
Future<DateTime?> pickDate(BuildContext context, DateTime initial) async {
  if (!isCupertino(context)) {
    return showDatePicker(context: context, initialDate: initial, firstDate: DateTime(2000), lastDate: DateTime(2100));
  }
  var picked = initial;
  final ok = await showModalBottomSheet<bool>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          height: 220,
          child: CupertinoDatePicker(
            mode: CupertinoDatePickerMode.date,
            initialDateTime: initial,
            onDateTimeChanged: (d) => picked = d,
          ),
        ),
        CupertinoButton(child: const Text('Done'), onPressed: () => Navigator.pop(ctx, true)),
      ]),
    ),
  );
  return ok == true ? picked : null;
}

Future<bool> confirm(BuildContext context, {required String title, required String message, String action = 'Delete', bool destructive = true}) async {
  final r = await showAdaptiveDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog.adaptive(
      title: Text(title),
      content: Text(message),
      actions: [
        adaptiveAction(ctx, label: 'Cancel', onPressed: () => Navigator.pop(ctx, false)),
        adaptiveAction(ctx, label: action, destructive: destructive, onPressed: () => Navigator.pop(ctx, true)),
      ],
    ),
  );
  return r ?? false;
}

Widget adaptiveAction(BuildContext context, {required String label, required VoidCallback onPressed, bool destructive = false}) {
  final cs = Theme.of(context).colorScheme;
  if (isCupertino(context)) {
    return CupertinoButton(
      onPressed: onPressed,
      child: Text(label, style: TextStyle(color: destructive ? cs.error : cs.primary)),
    );
  }
  return TextButton(
    onPressed: onPressed,
    style: destructive ? TextButton.styleFrom(foregroundColor: cs.error) : null,
    child: Text(label),
  );
}

void toast(BuildContext context, String msg, {String? actionLabel, VoidCallback? onAction}) {
  final m = ScaffoldMessenger.of(context);
  m.hideCurrentSnackBar();
  m.showSnackBar(SnackBar(
    content: Text(msg),
    action: actionLabel == null ? null : SnackBarAction(label: actionLabel, onPressed: onAction ?? () {}),
  ));
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.message, this.action});
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 900),
          curve: Curves.elasticOut,
          builder: (_, v, c) => Transform.scale(scale: v, child: c),
          child: Container(
            width: 96,
            height: 96,
            decoration: ShapeDecoration(color: cs.primaryContainer, shape: const StarBorder(points: 8, innerRadiusRatio: .82, pointRounding: .9)),
            child: Icon(icon, size: 44, color: cs.onPrimaryContainer),
          ),
        ),
        const SizedBox(height: 20),
        Text(title, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800), textAlign: TextAlign.center),
        const SizedBox(height: 8),
        Text(message, style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant), textAlign: TextAlign.center),
        if (action != null) ...[const SizedBox(height: 20), action!],
      ]),
    );
  }
}

/// Coloured round icon used for categories / payment modes.
class IconBadge extends StatelessWidget {
  const IconBadge({super.key, required this.icon, required this.color, this.size = 44});
  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: dark ? .28 : .16),
        borderRadius: BorderRadius.circular(size * .34),
      ),
      child: Icon(icon, size: size * .52, color: dark ? Color.lerp(color, Colors.white, .35) : color),
    );
  }
}

/// Thick rounded progress bar that animates to its value.
class BudgetBar extends StatelessWidget {
  const BudgetBar({super.key, required this.progress, required this.color, this.height = 14});
  final double progress;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final over = progress > 1;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: progress.clamp(0, 1).toDouble()),
      duration: const Duration(milliseconds: 1100),
      curve: Curves.easeOutBack,
      builder: (_, v, _) => Container(
        height: height,
        decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(height)),
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: v.clamp(0, 1),
          child: Container(
            decoration: BoxDecoration(
              color: over ? cs.error : color,
              borderRadius: BorderRadius.circular(height),
            ),
          ),
        ),
      ),
    );
  }
}

/// Entrance animation for list items: fades + slides in, staggered by index.
class Appear extends StatelessWidget {
  const Appear({super.key, required this.child, this.index = 0});
  final Widget child;
  final int index;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 450 + (index.clamp(0, 8) * 60)),
      curve: Curves.easeOutCubic,
      builder: (_, v, c) => Opacity(
        opacity: v,
        child: Transform.translate(offset: Offset(0, (1 - v) * 24), child: c),
      ),
      child: child,
    );
  }
}

/// Input filter for money / percentage fields: digits and one decimal point,
/// at most 13 characters. Blocks pasted text such as `NaN` or `1e400`
/// (security audit #1).
final kAmountFormatters = <TextInputFormatter>[
  FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
  LengthLimitingTextInputFormatter(13),
];

/// Saves settings and tells the user if that failed (invalid value or a
/// storage error), instead of failing silently (security audit #2).
Future<bool> saveSettingsOrToast(BuildContext context, AppSettings s) async {
  try {
    await context.read<FinanceStore>().saveSettings(s);
    return true;
  } catch (e) {
    if (context.mounted) {
      toast(context, e is ArgumentError ? 'That value isn\'t valid, nothing was changed.' : 'Could not save. Please try again.');
    }
    return false;
  }
}
