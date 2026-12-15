import 'dart:async';
import 'dart:math' show Random;

import 'package:flutter/foundation.dart';

import '../data/seed.dart' show newId;
import '../logic/insights_engine.dart';
import '../logic/savings_planner.dart';
import '../models/models.dart';
import '../split/balances.dart';
import '../split/split_intents.dart';
import '../split/split_math.dart';
import '../split/split_models.dart';
import '../split/split_store.dart';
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

/// A bill Penny worked out from "split 1500 for cab with Rahul and Priya".
/// People not yet in Split have ids `new:<name>` until it is saved.
class SplitBillItem extends ChatItem {
  SplitBillItem(this.bill, this.newNames);
  Bill bill;
  final Map<String, String> newNames; // temp id → name
  CardState state = CardState.pending;
  String? error;
}

/// "I paid Priya 400 by UPI": confirm before recording.
class SettleItem extends ChatItem {
  SettleItem(this.from, this.to, this.paise, this.method, {this.groupId});
  final String from, to;
  final int paise;
  final SettleMethod method;
  final String? groupId;
  CardState state = CardState.pending;
}

/// "Make a group Goa Trip with Rahul, Priya and Aman"
class GroupItem extends ChatItem {
  GroupItem(this.name, this.people);
  final String name;
  final List<String> people;
  CardState state = CardState.pending;
}

/// "Ask Rahul for his share": opens the request composer.
class RequestItem extends ChatItem {
  RequestItem(this.friendId, this.paise);
  final String friendId;
  final int paise;
}

// ------------------------------------------------------------- the store

/// Ask Penny: text in, intents out, then the app's own tools do the work.
/// Chat history lives only in memory (last 40 items) and is never synced.
class AssistantStore extends ChangeNotifier {
  AssistantStore(this.finance, {this.split, LlmEngine? engine, this.rules = const RuleEngine(), DateTime Function()? clock})
      : engine = engine ?? NativeEngine(),
        _clock = clock ?? DateTime.now;

  final FinanceStore finance;
  final SplitStore? split;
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
      final sp = split;
      final si = sp == null
          ? null
          : parseSplit(clipped, isFriend: (n) => sp.findFriend(n) != null, groupNames: [for (final g in sp.groups) g.name]);
      if (sp != null && si != null) {
        _handleSplit(sp, si);
        return;
      }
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

  // --------------------------------------------------------------- split
  String _rs(int paise) => rupees(paise, symbol: finance.settings.currencySymbol);

  void _handleSplit(SplitStore sp, SplitIntent i) {
    switch (i) {
      case SplitBillIntent():
        final group = i.group == null ? null : sp.groups.where((g) => g.name.toLowerCase() == i.group!.toLowerCase()).firstOrNull;
        final newNames = <String, String>{};
        String idFor(String name) {
          final f = sp.findFriend(name);
          if (f != null) return f.id;
          final id = 'new:${name.toLowerCase()}';
          newNames[id] = name.split(' ').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');
          return id;
        }

        final people = group?.members ?? {kMe, for (final n in i.people) idFor(n)}.toList();
        if (people.length < 2) {
          _add(TextItem('Who should I split ${_rs(i.paise)} with? Try "split ${(i.paise / 100).toStringAsFixed(0)} for cab with Rahul and Priya".'));
          return;
        }
        final payer = i.payer == null ? kMe : idFor(i.payer!);
        final catId = _splitCategory(i.title);
        final draft = Bill(
          id: newId(),
          groupId: group?.id,
          title: i.title,
          date: _clock(),
          totalPaise: i.paise,
          categoryId: catId,
          payers: {payer: i.paise},
          participants: {payer, ...people}.toList(),
        );
        try {
          _add(SplitBillItem(settleShares(draft), newNames));
        } on SplitError catch (e) {
          _add(TextItem(e.message));
        }
      case CreateGroupIntent():
        _add(GroupItem(i.name, i.people));
      case SettleIntent():
        final f = sp.findFriend(i.person)!;
        final bal = sp.balances[f.id] ?? 0; // + they owe me
        final fromMe = i.paise == null && bal != 0 ? bal < 0 : i.fromMe;
        final amount = i.paise ?? bal.abs();
        if (amount <= 0) {
          _add(TextItem('You and ${f.name} are already settled up. 🎉'));
          return;
        }
        _add(SettleItem(fromMe ? kMe : f.id, fromMe ? f.id : kMe, amount, i.method));
      case SplitQueryIntent():
        _add(TextItem(_splitAnswer(sp, i)));
      case RouletteIntent():
        final g = i.group == null ? null : sp.groups.where((x) => x.name.toLowerCase() == i.group!.toLowerCase()).firstOrNull;
        final members = g?.members ?? [kMe, ...sp.frequent.take(3).map((f) => f.id)];
        if (members.length < 2) {
          _add(TextItem('Add some friends in Split first, then I\'ll spin the wheel.'));
          return;
        }
        final paid = <String, int>{};
        for (final b in sp.bills.where((b) => g == null || b.groupId == g.id)) {
          b.payers.forEach((k, v) => paid[k] = (paid[k] ?? 0) + v);
        }
        final pick = roulette(members, paid, Random().nextDouble());
        _add(TextItem('🎡 I spun the wheel${g == null ? '' : ' for ${g.name}'}… ${pick == kMe ? 'You pay' : '${sp.nameOf(pick)} pays'} this round! '
            '(People who have paid less lately get a slightly bigger slice.)'));
      case RequestIntent():
        final f = sp.findFriend(i.person);
        if (f == null || f.isMe) {
          _add(TextItem("I don't know ${i.person} yet. Add them in Split first."));
          return;
        }
        final bal = sp.balances[f.id] ?? 0;
        if (bal <= 0) {
          _add(TextItem(bal == 0 ? '${f.name} doesn\'t owe you anything right now.' : 'Actually, you owe ${f.name} ${_rs(-bal)}.'));
          return;
        }
        _add(RequestItem(f.id, bal));
    }
  }

  String _splitCategory(String title) {
    final cats = finance.categories;
    final hit = RuleEngine.categoryIn(title, _catNames);
    final byName = hit == null ? null : cats.where((c) => c.name == hit).firstOrNull;
    return (byName ?? cats.where((c) => c.type == SpendType.want).firstOrNull ?? cats.firstOrNull)?.id ?? '';
  }

  String _splitAnswer(SplitStore sp, SplitQueryIntent q) {
    final bal = sp.balances;
    if (q.person != null) {
      final f = sp.findFriend(q.person!);
      if (f == null || f.isMe) return "I don't know ${q.person} yet. Add them in Split.";
      final b = bal[f.id] ?? 0;
      if (b == 0) return 'You and ${f.name} are settled up. 🎉';
      return b > 0 ? '${f.name} owes you ${_rs(b)}.' : 'You owe ${f.name} ${_rs(-b)}.';
    }
    if (bal.isEmpty) return 'Everyone is settled up. 🎉';
    final get = bal.entries.where((e) => e.value > 0).toList()..sort((a, b) => b.value.compareTo(a.value));
    final pay = bal.entries.where((e) => e.value < 0).toList()..sort((a, b) => a.value.compareTo(b.value));
    if (q.kind == SplitQueryKind.iOwe) {
      if (pay.isEmpty) return "You don't owe anyone. 🙌";
      return 'You owe ${_rs(sp.toPay)} in total: ${pay.take(5).map((e) => '${sp.nameOf(e.key)} ${_rs(-e.value)}').join(', ')}.';
    }
    final parts = [
      if (get.isNotEmpty) "You'll get ${_rs(sp.toGet)} (${get.take(4).map((e) => '${sp.nameOf(e.key)} ${_rs(e.value)}').join(', ')})",
      if (pay.isNotEmpty) 'you owe ${_rs(sp.toPay)} (${pay.take(4).map((e) => '${sp.nameOf(e.key)} ${_rs(-e.value)}').join(', ')})',
    ];
    final s = parts.join(' and ');
    return '${s[0].toUpperCase()}${s.substring(1)}.';
  }

  /// Saves a split card: creates new friends, then the bill.
  Future<void> saveSplit(SplitBillItem item) async {
    final sp = split;
    if (sp == null || item.state != CardState.pending) return;
    try {
      final ids = <String, String>{};
      for (final e in item.newNames.entries) {
        ids[e.key] = (await sp.addFriend(e.value)).id;
      }
      String m(String id) => ids[id] ?? id;
      final b = item.bill;
      final saved = await sp.saveBill(b.copyWith(
        payers: {for (final e in b.payers.entries) m(e.key): e.value},
        participants: [for (final p in b.participants) m(p)],
        values: {for (final e in b.values.entries) m(e.key): e.value},
      ));
      item.bill = saved;
      item.state = CardState.done;
    } on SplitError catch (e) {
      item.error = e.message;
    }
    _notify();
  }

  Future<void> confirmSettle(SettleItem item) async {
    final sp = split;
    if (sp == null || item.state != CardState.pending) return;
    await sp.settle(from: item.from, to: item.to, paise: item.paise, method: item.method, groupId: item.groupId);
    item.state = CardState.done;
    _notify();
  }

  Future<void> createGroup(GroupItem item) async {
    final sp = split;
    if (sp == null || item.state != CardState.pending) return;
    final ids = [for (final n in item.people) (sp.findFriend(n) ?? await sp.addFriend(n)).id];
    await sp.addGroup(item.name, '👥', ids);
    item.state = CardState.done;
    _notify();
  }

  void cancel(ChatItem item) {
    switch (item) {
      case SplitBillItem():
        item.state = CardState.cancelled;
      case SettleItem():
        item.state = CardState.cancelled;
      case GroupItem():
        item.state = CardState.cancelled;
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
