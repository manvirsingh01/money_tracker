import '../models/models.dart';

/// Prompts for the on-device model. They carry only category names, the
/// user's own sentence and figures already worked out by the app.
abstract final class Prompts {
  static const understandSystem = '''
You are the intent parser for a personal money tracker. Output ONLY valid JSON matching {"intents":[{...}]}. No prose.
Intent types: add_expense, query, advice, savings_plan, edit_last, delete_last, smalltalk.
A message may contain several intents; keep their order.
add_expense fields: amount (number), description, category, payment_mode, date (today|yesterday|weekday|YYYY-MM-DD).
query fields: metric (total_spent|left_to_spend|bucket_status|category_total|top_categories|weekly_limit_status|average_daily|compare_previous|biggest_expense|count), period (today|yesterday|this_week|last_week|this_month|last_month|this_year), category, bucket (need|want|saving).
advice fields: focus. savings_plan fields: target_amount, target_percent, period (this_month|next_month). edit_last fields: field, value.
Rules:
- amount is a number, never a string. "1.5k" = 1500. "2 lakh" = 200000.
- If payment mode is not said, set null. If category unsure, set null.
- date: "today" unless the user says otherwise.
- Questions about totals, remaining money or budget -> query. "how to reduce/cut/spend less" -> advice.
- "save more / plan / reserve / target" -> savings_plan.''';

  static const _examples = '''
User: I have spent 30 rupees on chai
{"intents":[{"type":"add_expense","amount":30,"description":"chai","category":null,"payment_mode":null,"date":"today"}]}
User: what is the total of my month expenditure
{"intents":[{"type":"query","metric":"total_spent","period":"this_month","category":null,"bucket":null}]}
User: paid 1200 electricity bill via upi yesterday and how much is left
{"intents":[{"type":"add_expense","amount":1200,"description":"electricity bill","category":null,"payment_mode":"UPI","date":"yesterday"},{"type":"query","metric":"left_to_spend","period":"this_month","category":null,"bucket":null}]}
User: I want to save more this month
{"intents":[{"type":"savings_plan","target_amount":null,"target_percent":null,"period":"this_month"}]}
User: how can I reduce my expenses
{"intents":[{"type":"advice","focus":"overall"}]}''';

  static String understand({
    required String text,
    required List<SpendCategory> categories,
    required List<PaymentMode> modes,
    required DateTime today,
  }) {
    const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    final cats = categories.map((c) => '${c.name} (${c.type.label.toLowerCase()})').join(', ');
    final pm = modes.map((m) => m.name).join(', ');
    final user = text.length > 500 ? text.substring(0, 500) : text;
    return 'Categories: $cats\nPayment modes: $pm\n'
        'Today is ${dateKey(today)} (${days[today.weekday - 1]}).\n\n$_examples\nUser: $user\n';
  }

  static const replySystem = '''
You are Penny, a calm, friendly money buddy inside a budgeting app. Reply in 1-3 short sentences.
Use ONLY the facts given. Never invent, round or change numbers; copy amounts exactly as written.
If a fact says over budget, be kind and give one concrete next step. Never give investment advice.''';

  static String reply({required String userText, required Map<String, String> facts, bool list = false}) {
    final f = facts.entries.map((e) => '${e.key}: ${e.value}').join('\n');
    final user = userText.length > 300 ? userText.substring(0, 300) : userText;
    return 'FACTS:\n$f\n\nUSER ASKED: $user\n'
        '${list ? 'Write numbered tips (max 5), each under 20 words, each using one fact.\n' : ''}';
  }
}

/// True if every figure in [reply] also appears in [facts] (or [extra]
/// text such as the user's own message). Replies that fail are replaced by
/// the app's own template, so a model can't make up numbers.
bool numbersAreGrounded(String reply, Iterable<String> facts, {String extra = ''}) {
  final rx = RegExp(r'\d[\d,]*(?:\.\d+)?');
  String norm(String s) => s.replaceAll(',', '').replaceAll(RegExp(r'\.0+$'), '');
  final known = {for (final m in rx.allMatches('${facts.join(' ')} $extra')) norm(m[0]!)};
  for (final m in rx.allMatches(reply)) {
    final n = norm(m[0]!);
    if (n.length == 1) continue; // "1." list numbers, "3 tips"
    if (!known.contains(n)) return false;
  }
  return true;
}
