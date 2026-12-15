import '../ai/rule_engine.dart';
import 'split_models.dart';

/// Split requests understood by Ask Penny (rules, fully on the phone).
/// Penny always shows a card to confirm before anything is saved.
sealed class SplitIntent {
  const SplitIntent();
}

/// "Split 1500 for cab with Rahul and Priya, I paid"
class SplitBillIntent extends SplitIntent {
  const SplitBillIntent({required this.paise, required this.title, required this.people, this.payer, this.group});
  final int paise;
  final String title;
  final List<String> people; // names as typed (not including me)
  final String? payer; // null = me
  final String? group; // a group named in the text
}

/// "Make a group Goa Trip with Rahul, Priya and Aman"
class CreateGroupIntent extends SplitIntent {
  const CreateGroupIntent(this.name, this.people);
  final String name;
  final List<String> people;
}

/// "I paid Priya 400 by UPI" / "Rahul paid me back 300"
class SettleIntent extends SplitIntent {
  const SettleIntent({required this.person, required this.fromMe, this.paise, this.method = SettleMethod.cash});
  final String person;
  final bool fromMe;
  final int? paise; // null = everything outstanding
  final SettleMethod method;
}

enum SplitQueryKind { owesMe, iOwe, overview }

/// "How much does Rahul owe me?" / "What do I owe?" / "Who owes me?"
class SplitQueryIntent extends SplitIntent {
  const SplitQueryIntent(this.kind, {this.person});
  final SplitQueryKind kind;
  final String? person;
}

/// "Who pays today?" (bill roulette)
class RouletteIntent extends SplitIntent {
  const RouletteIntent({this.group});
  final String? group;
}

/// "Ask Rahul for his share"
class RequestIntent extends SplitIntent {
  const RequestIntent(this.person);
  final String person;
}

final _me = RegExp(r'^(me|i|myself|mine|us)$', caseSensitive: false);

/// Splits "Rahul, Priya and Aman" into names.
List<String> namesIn(String s) => [
      for (final n in s.split(RegExp(r'\s*(?:,|&|\band\b|\bplus\b|\+)\s*', caseSensitive: false)))
        if (n.trim().isNotEmpty && !_me.hasMatch(n.trim()) && n.trim().length <= 40)
          n.trim().replaceAll(RegExp(r'^(the|my)\s+', caseSensitive: false), '').trim(),
    ].where((n) => n.isNotEmpty && RegExp(r'[A-Za-z]').hasMatch(n)).toList();

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// [isFriend] says whether a name is a known friend (used so "I paid 500
/// for lunch" stays an expense while "I paid Priya 400" is a settle-up).
SplitIntent? parseSplit(String raw, {required bool Function(String) isFriend, List<String> groupNames = const []}) {
  final text = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
  final t = text.toLowerCase();

  // Create a group.
  final g = RegExp(r'\b(?:make|create|new|start|add)\s+(?:a\s+)?(?:new\s+)?group\s+(?:called\s+|named\s+)?(.+?)\s+(?:with|for)\s+(.+)$', caseSensitive: false)
      .firstMatch(text);
  if (g != null) {
    final names = namesIn(g.group(2)!);
    if (names.isNotEmpty) return CreateGroupIntent(_cap(g.group(1)!.replaceAll(RegExp(r'''["']'''), '').trim()), names);
  }

  // Questions about balances.
  final owes = RegExp(r'how much (?:does|do|did) (\w+(?: \w+)?) owe(?: me)?|does (\w+) owe me|what (?:does|do) (\w+) owe(?: me)?', caseSensitive: false).firstMatch(text);
  if (owes != null) {
    final who = (owes.group(1) ?? owes.group(2) ?? owes.group(3))!;
    if (!_me.hasMatch(who)) return SplitQueryIntent(SplitQueryKind.owesMe, person: who);
  }
  final iOwe = RegExp(r'(?:how much|what) do i owe(?: to)?(?: (\w+))?|do i owe (\w+)', caseSensitive: false).firstMatch(text);
  if (iOwe != null) return SplitQueryIntent(SplitQueryKind.iOwe, person: iOwe.group(1) ?? iOwe.group(2));
  if (RegExp(r'who owes me|who all owe|split balance|my balances?\b|(?:settle|split) (?:up )?summary|who do i owe', caseSensitive: false).hasMatch(text)) {
    return const SplitQueryIntent(SplitQueryKind.overview);
  }

  // Bill roulette.
  if (RegExp(r'who (?:pays|should pay|is paying|will pay|treats)|bill roulette|spin the wheel', caseSensitive: false).hasMatch(text)) {
    String? group;
    for (final n in groupNames) {
      if (t.contains(n.toLowerCase())) group = n;
    }
    return RouletteIntent(group: group);
  }

  // Payment request.
  final req = RegExp(r'\b(?:ask|remind|request|nudge)\s+(\w+(?: \w+)?)\s+(?:for|to pay|about)\b', caseSensitive: false).firstMatch(text);
  if (req != null && !_me.hasMatch(req.group(1)!)) return RequestIntent(req.group(1)!);

  final amount = RuleEngine.amountIn(text);
  final paise = amount == null ? null : (amount * 100).round();

  // Split a bill.
  if (RegExp(r'\bsplit\b|\bgo dutch\b|\bshare (?:it|the bill)\b|\bdivide\b', caseSensitive: false).hasMatch(text)) {
    if (paise == null || paise <= 0 || paise > kMaxBillPaise) return null;
    final withM = RegExp(r"\b(?:with|between|among|amongst|b/w)\s+(.+?)(?=(?:,?\s*(?:i paid|paid by|\w+ paid|and i paid|i'll pay|on |for |by upi|by cash))|[.!?]|$)", caseSensitive: false)
        .firstMatch(text);
    String? group;
    var people = <String>[];
    if (withM != null) {
      final who = withM.group(1)!.trim();
      for (final n in groupNames) {
        if (who.toLowerCase().contains(n.toLowerCase())) group = n;
      }
      if (group == null) people = namesIn(who);
    }
    final payerM = RegExp(r'\bpaid by (\w+)|\b(\w+) paid\b', caseSensitive: false).firstMatch(text);
    var payer = payerM == null ? null : (payerM.group(1) ?? payerM.group(2));
    if (payer != null && (_me.hasMatch(payer) || const {'already', 'just', 'was', 'who'}.contains(payer.toLowerCase()))) payer = null;
    final forM = RegExp(r'\b(?:for|on)\s+(?:the\s+|a\s+|our\s+)?([a-z][a-z ]{1,30}?)(?=\s+(?:with|between|among|and|,|i paid|paid|by|yesterday|today|last)\b|[,.!?]|$)', caseSensitive: false)
        .firstMatch(text);
    final title = forM != null && !RegExp(r'^\d').hasMatch(forM.group(1)!) ? _cap(forM.group(1)!.trim()) : 'Shared bill';
    if (people.isEmpty && group == null) return SplitBillIntent(paise: paise, title: title, people: const [], payer: payer);
    return SplitBillIntent(paise: paise, title: title, people: people, payer: payer, group: group);
  }

  // Settle up: only with a known friend, so "I paid 500 for lunch" stays an expense.
  final method = RegExp(r'\b(upi|gpay|google pay|phonepe|paytm|bhim)\b', caseSensitive: false).hasMatch(text)
      ? SettleMethod.upi
      : (RegExp(r'\bcash\b', caseSensitive: false).hasMatch(text) ? SettleMethod.cash : SettleMethod.other);
  final mine = RegExp(r'\bi (?:paid|sent|gave|returned|transferred|settled(?: up)?(?: with)?|cleared(?: with)?)\s+(?:back\s+)?(?:to\s+)?(\w+)', caseSensitive: false).firstMatch(text);
  if (mine != null && isFriend(mine.group(1)!)) {
    return SettleIntent(person: mine.group(1)!, fromMe: true, paise: paise, method: method);
  }
  final theirs = RegExp(r'\b(\w+) (?:paid|sent|gave|returned|transferred)\s+(?:me|back|it back)', caseSensitive: false).firstMatch(text);
  if (theirs != null && !_me.hasMatch(theirs.group(1)!) && isFriend(theirs.group(1)!)) {
    return SettleIntent(person: theirs.group(1)!, fromMe: false, paise: paise, method: method);
  }
  final settled = RegExp(r'\bsettled? (?:up )?with (\w+)', caseSensitive: false).firstMatch(text);
  if (settled != null && isFriend(settled.group(1)!)) return SettleIntent(person: settled.group(1)!, fromMe: true, paise: paise, method: method);
  return null;
}
