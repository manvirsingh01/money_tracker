import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../ai/ai_engine.dart';
import '../../ai/assistant.dart';
import '../../state/finance_store.dart';
import '../design/motion.dart';
import '../design/penny.dart';
import '../design/tokens.dart';
import '../widgets/assistant_cards.dart';
import '../widgets/common.dart';

/// Opens Ask Penny full screen.
/// [ask] is sent at once; [prefill] is only typed into the box.
Future<void> openAssistant(BuildContext context, {String? ask, String? prefill}) {
  HapticFeedback.selectionClick();
  return Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AssistantScreen(initial: ask, prefill: prefill)));
}

/// The text shown wherever Penny's AI answers appear.
const kAiNote = "Penny's answers are AI-generated and can be wrong. Check the numbers before you act, "
    'and treat tips as general budgeting ideas, not financial advice.';

class AssistantScreen extends StatefulWidget {
  const AssistantScreen({super.key, this.initial, this.prefill});
  final String? initial;
  final String? prefill;

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _focus = FocusNode();

  static const suggestions = [
    'Log ₹30 chai',
    'Total this month?',
    "What's left for wants?",
    'How can I spend less?',
    'Help me save more',
    'Top categories this month',
    'Split 1200 for dinner with Rahul and Priya',
    'Who owes me?',
  ];

  @override
  void initState() {
    super.initState();
    final a = context.read<AssistantStore>();
    a.checkEngine();
    final ask = widget.initial;
    if (ask != null && ask.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _send(ask));
    final pre = widget.prefill;
    if (pre != null) {
      _input.text = pre;
      _input.selection = TextSelection.collapsed(offset: pre.length);
    }
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _send([String? text]) async {
    final a = context.read<AssistantStore>();
    final msg = (text ?? _input.text).trim();
    if (msg.isEmpty || a.busy) return;
    _input.clear();
    HapticFeedback.lightImpact();
    await a.send(msg == 'Log ₹30 chai' ? 'spent 30 on chai' : msg);
  }

  void _menu() {
    final a = context.read<AssistantStore>();
    final store = context.read<FinanceStore>();
    final t = context.mt;
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: t.sheet,
      builder: (ctx) => ListenableBuilder(
        listenable: Listenable.merge([a, store]),
        builder: (ctx, _) => Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SwitchListTile(
              value: store.settings.aiModel,
              title: Text('Use the phone\'s AI model', style: MtText.rowTitle(t.ink)),
              subtitle: Text(
                a.status.engine == 'none'
                    ? "This phone doesn't have an on-device AI model, so Penny uses basic mode. It works offline and instantly."
                    : 'Status: ${a.status.badge}. Turn off to use basic mode only.',
                style: MtText.subtitle(t.muted),
              ),
              onChanged: a.status.engine == 'none'
                  ? null
                  : (v) async {
                      await saveSettingsOrToast(context, store.settings.copyWith(aiModel: v));
                      await a.checkEngine(force: true);
                    },
            ),
            ListTile(
              leading: Icon(Icons.lock_outline_rounded, color: t.muted),
              title: Text('Private by design', style: MtText.rowTitle(t.ink)),
              subtitle: Text(
                  'Your chat is read on this phone only. It is not uploaded or synced, and it is cleared when you close the app.',
                  style: MtText.subtitle(t.muted)),
            ),
            ListTile(
              leading: Icon(Icons.delete_sweep_outlined, color: t.coral),
              title: Text('Clear chat', style: MtText.rowTitle(t.coral)),
              onTap: () {
                a.clear();
                Navigator.pop(ctx);
              },
            ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final a = context.watch<AssistantStore>();
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 700;
    final items = a.items;

    return Scaffold(
      backgroundColor: t.bg,
      appBar: AppBar(
        backgroundColor: t.bg,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 0,
        title: Row(children: [
          ExcludeSemantics(child: Penny(mood: a.busy ? PennyMood.sleepy : PennyMood.happy, size: 36)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Ask Penny', style: MtText.section(t.ink)),
              Row(children: [
                Icon(Icons.lock_rounded, size: 12, color: t.save),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(a.status.badge, style: MtText.subtitle(t.muted), overflow: TextOverflow.ellipsis),
                ),
              ]),
            ]),
          ),
        ]),
        actions: [
          IconButton(tooltip: 'Ask Penny settings', onPressed: _menu, icon: Icon(Icons.more_vert_rounded, color: t.ink)),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: wide ? 760 : double.infinity),
            child: Column(children: [
              _AiNoteBanner(),
              Expanded(
                child: items.isEmpty
                    ? _Welcome(onPick: _send, suggestions: suggestions)
                    : ListView.builder(
                        controller: _scroll,
                        reverse: true,
                        padding: EdgeInsets.fromLTRB(wide ? 24 : 16, 12, wide ? 24 : 16, 12),
                        itemCount: items.length + (a.busy ? 1 : 0),
                        itemBuilder: (context, i) {
                          if (a.busy && i == 0) return const _Thinking();
                          final item = items[items.length - 1 - (i - (a.busy ? 1 : 0))];
                          return Padding(
                            key: ValueKey(item.id),
                            padding: const EdgeInsets.only(bottom: 12),
                            child: ChatItemView(item: item),
                          );
                        },
                      ),
              ),
              if (items.isNotEmpty && !a.busy)
                SizedBox(
                  height: 46,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.symmetric(horizontal: wide ? 24 : 16),
                    children: [
                      for (final s in suggestions.skip(1))
                        Padding(
                          padding: const EdgeInsets.only(right: 8, bottom: 6),
                          child: _Chip(label: s, onTap: () => _send(s)),
                        ),
                    ],
                  ),
                ),
              _InputBar(controller: _input, focus: _focus, busy: a.busy, onSend: _send, wide: wide),
            ]),
          ),
        ),
      ),
    );
  }
}

class _AiNoteBanner extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    return Semantics(
      container: true,
      label: kAiNote,
      child: ExcludeSemantics(
        child: Container(
          margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(color: t.tint(t.want), borderRadius: BorderRadius.circular(14)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.info_outline_rounded, size: 18, color: t.want),
            const SizedBox(width: 8),
            Expanded(child: Text(kAiNote, style: MtText.subtitle(t.ink))),
          ]),
        ),
      ),
    );
  }
}

class _Welcome extends StatelessWidget {
  const _Welcome({required this.onPick, required this.suggestions});
  final ValueChanged<String> onPick;
  final List<String> suggestions;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    return LayoutBuilder(builder: (context, c) {
      final short = c.maxHeight < 420;
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
        child: Column(children: [
          if (!short) ...[
            const Pop(child: Penny(mood: PennyMood.cheer, size: 96)),
            const SizedBox(height: 12),
          ],
          Text('Hi! I\'m Penny.', style: MtText.title(t.ink), textAlign: TextAlign.center),
          const SizedBox(height: 8),
          Text(
            'Tell me what you spent, ask about your money, or ask for help saving. '
            'Everything I do needs your tap before it is saved.',
            style: MtText.bodyLarge(t.muted),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [for (final s in suggestions) _Chip(label: s, onTap: () => onPick(s))],
          ),
        ]),
      );
    });
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    return MtPress(
      semanticLabel: label,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: t.track),
        ),
        child: Text(label, style: MtText.chip(t.accentInk.withValues(alpha: 1))),
      ),
    );
  }
}

class _InputBar extends StatelessWidget {
  const _InputBar({required this.controller, required this.focus, required this.busy, required this.onSend, required this.wide});
  final TextEditingController controller;
  final FocusNode focus;
  final bool busy;
  final ValueChanged<String?> onSend;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    return Padding(
      padding: EdgeInsets.fromLTRB(wide ? 24 : 12, 4, wide ? 24 : 12, 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(
          child: Container(
            decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(26), border: Border.all(color: t.track)),
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: TextField(
              controller: controller,
              focusNode: focus,
              minLines: 1,
              maxLines: 4,
              maxLength: 500,
              textInputAction: TextInputAction.send,
              keyboardType: TextInputType.text,
              textCapitalization: TextCapitalization.sentences,
              onSubmitted: (_) => onSend(null),
              style: MtText.bodyLarge(t.ink),
              decoration: InputDecoration(
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                counterText: '',
                hintText: 'e.g. "spent 250 on lunch by UPI"',
                hintStyle: MtText.bodyLarge(t.muted),
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            final enabled = !busy && controller.text.trim().isNotEmpty;
            return MtPress(
              semanticLabel: 'Send',
              haptic: true,
              onTap: enabled ? () => onSend(null) : null,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 52,
                height: 52,
                decoration: BoxDecoration(color: enabled ? t.accent : t.disabled, shape: BoxShape.circle),
                alignment: Alignment.center,
                child: const Icon(Icons.arrow_upward_rounded, color: Colors.white, size: 26),
              ),
            );
          },
        ),
      ]),
    );
  }
}

/// Three dots while Penny works it out.
class _Thinking extends StatefulWidget {
  const _Thinking();

  @override
  State<_Thinking> createState() => _ThinkingState();
}

class _ThinkingState extends State<_Thinking> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final still = reducedMotion(context);
    return Semantics(
      label: 'Penny is thinking',
      liveRegion: true,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12, left: 40),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(18)),
            child: AnimatedBuilder(
              animation: _c,
              builder: (_, _) => Row(mainAxisSize: MainAxisSize.min, children: [
                for (var i = 0; i < 3; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Transform.translate(
                      offset: Offset(0, still ? 0 : -4 * math.max(0, math.sin((_c.value * 2 * math.pi) - i * .9))),
                      child: Container(width: 8, height: 8, decoration: BoxDecoration(color: t.muted, shape: BoxShape.circle)),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shown on the engine badge while the OS prepares the model.
String engineHint(EngineStatus s) => switch (s.state) {
      EngineState.downloading => "Preparing Penny's AI model (one-time, on-device). Basic mode works meanwhile.",
      _ => '',
    };
