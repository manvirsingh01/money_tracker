import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/seed.dart' show newId;
import '../logic/insights_engine.dart';
import '../logic/savings_planner.dart';
import '../models/models.dart';
import '../state/finance_store.dart';
import '../ui/format.dart';
import 'ai_engine.dart';
import 'intent.dart';
import 'prompts.dart';
import 'rule_engine.dart';
import 'tools/expense_tool.dart';
import 'tools/query_tool.dart';

// ------------------------------------------------------------ chat items

sealed class ChatItem {
  ChatItem() : id = newId();
  final String id;
}

class UserItem extends ChatItem {
  UserItem(this.text);
  final String text;
}

class TextItem extends ChatItem {
  TextItem(this.text, {this.byModel = false});
  final String text;

  /// Worded by the on-device model (shown with the AI note).
  final bool byModel;
}

class AnswerItem extends ChatItem {
  AnswerItem(this.result, this.text, {this.byModel = false});
  final QueryResult result;
  final String text;
  final bool byModel;
}

enum CardState { pending, done, cancelled }

class DraftItem extends ChatItem {
  DraftItem(this.draft);
  final ExpenseDraft draft;
  CardState state = CardState.pending;
  String? savedText;
}

class AdviceItem extends ChatItem {
  AdviceItem(this.findings, this.text, {this.byModel = false});
  final List<Finding> findings;
  final String text;
  final bool byModel;
}

class PlanItem extends ChatItem {
  PlanItem(this.plan, this.text);
  SavingsPlan plan;
  final String text;
  CardState state = CardState.pending;
  bool logReserve = false;
}

class DeleteItem extends ChatItem {
  DeleteItem(this.expense);
  final Expense expense;
  CardState state = CardState.pending;
}

// ------------------------------------------------------------- the store

/// Ask Penny: text in, intents out, then the app's own tools do the work.
/// Chat history lives only in memory (last 40 items) and is never synced.
class AssistantStore extends ChangeNotifier {
  AssistantStore(this.finance, {LlmEngine? engine, this.rules = const RuleEngine(), DateTime Function()? clock})
      : engine = engine ?? NativeEngine(),
        _clock = clock ?? DateTime.now;

  final FinanceStore finance;
  final LlmEngine engine;
  final RuleEngine rules;
  final DateTime Function() _clock;

  final List<ChatItem> items = [];
  bool busy = false;
  EngineStatus status = EngineStatus.none;
  bool _checked = false;
  QueryIntent? _lastQuery;
  bool _disposed = false;

  static const maxItems = 40;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  bool get _useModel => finance.settings.aiModel && status.ready;
  Fmt get _fmt => Fmt(finance.settings.currencySymbol);
  String _money(num v) => _fmt.money(v.roundToDouble());

  /// Checks once (per screen open) whether the phone has an AI model.
  Future<void> checkEngine({bool force = false}) async {
    if (_checked && !force) return;
    _checked = true;
    status = await engine.status();
    if (finance.settings.aiModel && (status.state == EngineState.downloadable || status.ready)) {
      unawaited(engine.prepare());
    }
    _notify();
  }

  void clear() {
    items.clear();
    _lastQuery = null;
    _notify();
  }

  void _add(ChatItem i) {
    items.add(i);
    if (items.length > maxItems) items.removeRange(0, items.length - maxItems);
    _notify();
  }

  Future<void> send(String raw) async {
    final text = raw.trim();
    if (text.isEmpty || busy) return;
    final clipped = text.length > 500 ? text.substring(0, 500) : text;
    _add(UserItem(clipped));
    busy = true;
    _notify();
    try {
      final intents = await _understand(clipped);
      for (final i in intents) {
        await _handle(i, clipped);
      }
    } catch (e) {
      _add(TextItem("Sorry, I couldn't work that out. Try saying it another way."));
    } finally {
      busy = false;
      _notify();
    }
  }

  List<String> get _catNames => [for (final c in finance.categories) c.name];

  Future<List<PennyIntent>> _understand(String text) async {
    final today = _clock();
    // "and last month?" after a question: same question, new period.
    final period = RuleEngine.periodIn(text, today);
    final last = _lastQuery;
    if (last != null && period != null && RegExp(r'^\W*(and|what about|how about|aur|or)?\s*[\w\s]{0,24}\??$', caseSensitive: false).hasMatch(text)) {
      final parsed = rules.parse(text, today: today, categories: _catNames);
      final onlyPeriod = parsed.length == 1 && parsed.first is QueryIntent && (parsed.first as QueryIntent).metric == QueryMetric.totalSpent &&
          (parsed.first as QueryIntent).category == null && (parsed.first as QueryIntent).bucket == null;
      if (onlyPeriod || parsed.first is UnknownIntent) return [last.withPeriod(period)];
    }
    if (_useModel) {
      try {
        final raw = await engine
            .generate(
              Prompts.understand(text: text, categories: finance.categories, modes: finance.paymentModes, today: today),
              system: Prompts.understandSystem,
              temperature: .1,
              maxTokens: 256,
            )
            .timeout(const Duration(seconds: 8));
        final parsed = PennyIntent.parseList(raw);
        if (parsed.isNotEmpty) return parsed;
      } catch (_) {/* fall back to rules */}
    }
    return rules.parse(text, today: today, categories: _catNames);
  }

  /// Words a reply with the model when it can, keeping only replies whose
  /// numbers all come from [facts]; otherwise the app's [template].
  Future<(String, bool)> _phrase(String userText, Map<String, String> facts, String template, {bool list = false}) async {
    if (!_useModel) return (template, false);
    try {
      final out = (await engine
              .generate(Prompts.reply(userText: userText, facts: facts, list: list),
                  system: Prompts.replySystem, temperature: .3, maxTokens: list ? 320 : 160)
              .timeout(const Duration(seconds: 8)))
          .trim();
      if (out.isNotEmpty && out.length < 900 && numbersAreGrounded(out, facts.values, extra: userText)) return (out, true);
    } catch (_) {}
    return (template, false);
  }

  ExpenseTool get _expenseTool =>
      ExpenseTool(expenses: finance.expenses, categories: finance.categories, modes: finance.paymentModes, today: _clock());

  QueryTool get _queryTool => QueryTool(
        expenses: finance.expenses,
        categories: finance.categories,
        plans: finance.yearPlans,
        settings: finance.settings,
        today: _clock(),
        money: _money,
      );

  Future<void> _handle(PennyIntent i, String text) async {
    switch (i) {
      case AddExpenseIntent():
        final d = _expenseTool.draft(i, userText: text);
        if (d == null) {
          _add(TextItem('Add a category and a payment mode in Setup first, then I can log expenses for you.'));
        } else {
          _add(DraftItem(d));
        }
      case QueryIntent():
        _lastQuery = i;
        final r = _queryTool.run(i);
        final (reply, byModel) = await _phrase(text, r.facts, r.text);
        _add(AnswerItem(r, reply, byModel: byModel));
      case AdviceIntent():
        final f = spendingFindings(
          expenses: finance.expenses,
          categories: finance.categories,
          paymentModes: finance.paymentModes,
          plans: finance.yearPlans,
          settings: finance.settings,
          today: _clock(),
          money: _money,
          focus: i.focus,
        );
        if (f.isEmpty) {
          _add(TextItem(finance.expenses.length < 10
              ? 'I need a few more weeks of expenses to spot patterns. Keep logging and ask me again.'
              : 'Nothing stands out: your spending is close to your usual pace and within budget. Nice work!'));
          return;
        }
        final template = "Here's what I found:\n${[
          for (var n = 0; n < f.length; n++) '${n + 1}. ${f[n].action}${f[n].saving >= 50 ? ' (saves about ${_money(f[n].saving)}/month)' : ''}.'
        ].join('\n')}";
        final facts = {for (var n = 0; n < f.length; n++) 'finding_${n + 1}': '${f[n].fact}. Suggested: ${f[n].action}'};
        final (reply, byModel) = await _phrase(text, facts, template, list: true);
        _add(AdviceItem(f, reply, byModel: byModel));
      case SavingsPlanIntent():
        _plan(i);
      case EditLastIntent():
        final last = _expenseTool.lastAdded();
        final d = last == null ? null : _expenseTool.editDraft(last, i);
        _add(d == null ? TextItem("There's no expense to change yet.") : DraftItem(d));
      case DeleteLastIntent():
        final last = _expenseTool.lastAdded();
        _add(last == null ? TextItem("There's nothing to undo.") : DeleteItem(last));
      case SmallTalkIntent():
        _add(TextItem(_hello()));
      case UnknownIntent():
        _add(TextItem("I didn't catch that. You can log a spend (\"spent 30 on chai\"), ask a question "
            '("how much is left this month?"), ask for tips or say "help me save more".'));
    }
  }

  String _hello() {
    final s = finance.summary(DateTime(_clock().year, _clock().month));
    return s.budget.salary > 0
        ? "Hi! You have ${_money(s.amountLeft)} left this month. Tell me what you spent or ask me anything about your money."
        : 'Hi! Tell me what you spent, or ask me about your money.';
  }

  void _plan(SavingsPlanIntent i, {double? target}) {
    final today = _clock();
    if (finance.summary(DateTime(today.year, today.month)).budget.salary <= 0) {
      _add(TextItem('Set your monthly salary in Plan first, then I can build a savings plan.'));
      return;
    }
    final p = buildSavingsPlan(
      expenses: finance.expenses,
      categories: finance.categories,
      plans: finance.yearPlans,
      settings: finance.settings,
      today: today,
      money: _money,
      id: newId(),
      targetAmount: target ?? i.targetAmount,
      targetPercent: target == null ? i.targetPercent : null,
      nextMonth: i.nextMonth,
    );
    _add(PlanItem(p, _planText(p)));
  }

  String _planText(SavingsPlan p) => p.achievable <= 0
      ? "I couldn't find room to save more this month without cutting fixed bills. Try a smaller target."
      : p.shortOfTarget
          ? 'Reaching ${_money(p.target)} would mean cutting fixed bills, so I aimed for ${_money(p.achievable)} instead.'
          : 'Here is a plan to put aside ${_money(p.achievable)}.';

  /// Recomputes a plan card for a new target (the Adjust slider).
  void adjustPlan(PlanItem item, double target) {
    final p = buildSavingsPlan(
      expenses: finance.expenses,
      categories: finance.categories,
      plans: finance.yearPlans,
      settings: finance.settings,
      today: _clock(),
      money: _money,
      id: item.plan.id,
      targetAmount: target,
      nextMonth: item.plan.start.isAfter(_clock()),
    );
    item.plan = p;
    _notify();
  }

  void planFromAdvice() => _plan(const SavingsPlanIntent());

  // ---------------------------------------------------- user confirmations

  Future<void> saveDraft(DraftItem item) async {
    if (item.state != CardState.pending) return;
    final e = item.draft.toExpense(newId());
    await finance.saveExpense(e);
    item.state = CardState.done;
    item.savedText = _afterSave(e, item.draft.existing != null);
    _notify();
  }

  String _afterSave(Expense e, bool edited) {
    final cat = finance.category(e.categoryId);
    final month = DateTime(e.date.year, e.date.month);
    final s = finance.summary(month);
    final line = s.byType.firstWhere((l) => l.type == (cat?.type ?? e.type));
    final base = edited
        ? 'Updated: ${_money(e.amount)} for ${e.description}.'
        : 'Saved ${_money(e.amount)} for ${e.description} under ${cat?.name ?? 'your category'}.';
    if (line.budget <= 0 || line.type == SpendType.saving) return base;
    final left = line.difference;
    return left >= 0
        ? '$base ${_money(left)} left for ${line.type.label.toLowerCase()}s in ${PeriodRange.month(month).label}.'
        : '$base ${line.type.label}s are ${_money(-left)} over budget for ${PeriodRange.month(month).label}.';
  }

  void cancel(ChatItem item) {
    switch (item) {
      case DraftItem():
        item.state = CardState.cancelled;
      case PlanItem():
        item.state = CardState.cancelled;
      case DeleteItem():
        item.state = CardState.cancelled;
      default:
    }
    _notify();
  }

  /// A card's draft was changed in place (category, mode or date picked).
  void refresh() => _notify();

  void markDone(DraftItem item, String text) {
    item.state = CardState.done;
    item.savedText = text;
    _notify();
  }

  Future<void> confirmDelete(DeleteItem item) async {
    if (item.state != CardState.pending) return;
    await finance.deleteExpense(item.expense);
    item.state = CardState.done;
    _notify();
  }

  Future<void> undoDelete(DeleteItem item) async {
    await finance.restoreExpense(item.expense);
    item.state = CardState.cancelled;
    _notify();
  }

  /// Applies a plan: stores it with the settings, sets the new weekly limit
  /// and, if ticked, logs the reserve as a saving.
  Future<void> applyPlan(PlanItem item) async {
    if (item.state != CardState.pending) return;
    final s = finance.settings;
    final plan = item.plan.copyWith(previousWeeklyLimit: s.plan?.previousWeeklyLimit ?? s.weeklyLimit);
    await finance.saveSettings(s.copyWith(plan: plan, weeklyLimit: plan.newWeeklyLimit > 0 ? plan.newWeeklyLimit : s.weeklyLimit));
    if (item.logReserve && plan.reserveNow > 0) {
      final saving = finance.categories.where((c) => c.type == SpendType.saving).firstOrNull;
      final mode = finance.paymentModes.where((m) => m.name.toLowerCase().contains('transfer')).firstOrNull ?? finance.paymentModes.firstOrNull;
      if (saving != null && mode != null) {
        final today = _clock();
        await finance.saveExpense(Expense(
          id: newId(),
          date: plan.start.isAfter(today) ? plan.start : dateOnly(today),
          description: 'Savings plan reserve',
          categoryId: saving.id,
          amount: plan.reserveNow,
          paymentModeId: mode.id,
          type: SpendType.saving,
          createdAt: DateTime.now(),
        ));
      }
    }
    item.state = CardState.done;
    _notify();
  }
}

/// Ends the applied plan and restores the old weekly limit.
Future<void> endSavingsPlan(FinanceStore finance) async {
  final s = finance.settings;
  final p = s.plan;
  if (p == null) return;
  await finance.saveSettings(s.copyWith(clearPlan: true, weeklyLimit: p.previousWeeklyLimit));
}
