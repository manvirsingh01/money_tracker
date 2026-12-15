import 'package:flutter_test/flutter_test.dart';
import 'package:money_tracker/ai/intent.dart';
import 'package:money_tracker/ai/rule_engine.dart';

const cats = ['Life Infrastructure', 'Future Me', 'Performance & Growth', 'Relationships & Generosity', 'Lifestyle Enjoyment'];
final today = DateTime(2026, 12, 15); // a Tuesday

List<PennyIntent> parse(String s) => const RuleEngine().parse(s, today: today, categories: cats);

AddExpenseIntent expense(String s) {
  final r = parse(s);
  expect(r.first, isA<AddExpenseIntent>(), reason: '"$s" -> $r');
  return r.first as AddExpenseIntent;
}

QueryIntent query(String s) {
  final r = parse(s);
  expect(r.first, isA<QueryIntent>(), reason: '"$s" -> $r');
  return r.first as QueryIntent;
}

void main() {
  group('amounts', () {
    test('plain, rupee words and symbols', () {
      expect(RuleEngine.amountIn('spent 30 rupees on chai'), 30);
      expect(RuleEngine.amountIn('₹1,200 for electricity'), 1200);
      expect(RuleEngine.amountIn('Rs. 450 lunch'), 450);
      expect(RuleEngine.amountIn('rs450 lunch'), 450);
      expect(RuleEngine.amountIn('1.5k uber'), 1500);
      expect(RuleEngine.amountIn('2 lakh bike'), 200000);
      expect(RuleEngine.amountIn('12.50 tea'), 12.5);
      expect(RuleEngine.amountIn('save 5000 this month'), 5000, reason: '"th" of "this" is not an ordinal');
      expect(RuleEngine.amountIn('500 thali'), 500);
    });
    test('ignores dates, times and percentages', () {
      expect(RuleEngine.amountIn('on 12/12 lunch'), isNull);
      expect(RuleEngine.amountIn('at 10:30'), isNull);
      expect(RuleEngine.amountIn('save 20%'), isNull);
      expect(RuleEngine.amountIn('on 3rd'), isNull);
    });
  });

  group('add expense', () {
    test('english', () {
      final e = expense('I have spent 30 rupees on chai');
      expect(e.amount, 30);
      expect(e.description, 'Chai');
      expect(e.date, 'today');
    });
    test('mode and date', () {
      final e = expense('paid 1200 for electricity bill by UPI yesterday');
      expect(e.amount, 1200);
      expect(e.description, 'Electricity bill');
      expect(e.paymentMode, 'UPI');
      expect(e.date, 'yesterday');
    });
    test('short notes', () {
      expect(expense('chai 30').description, 'Chai');
      expect(expense('30 chai').amount, 30);
      final u = expense('1.2k uber yesterday card');
      expect(u.amount, 1200);
      expect(u.description, 'Uber');
      expect(u.paymentMode, 'Credit Card');
      expect(u.date, 'yesterday');
    });
    test('hinglish', () {
      final e = expense('kal 500 ka petrol dala');
      expect(e.amount, 500);
      expect(e.description, 'Petrol');
      expect(e.date, 'yesterday');
      expect(expense('aaj 200 ki sabzi li cash').paymentMode, 'Cash');
    });
    test('weekday and explicit dates', () {
      expect(expense('bought shoes for 2500 on saturday').date, 'saturday');
      expect(RuleEngine.resolveDate('saturday', today), DateTime(2026, 12, 12));
      expect(RuleEngine.resolveDate('tuesday', today), DateTime(2026, 12, 15));
      expect(RuleEngine.resolveDate('2027-01-01', today), DateTime(2026, 12, 15), reason: 'future clamps to today');
      expect(RuleEngine.resolveDate(RuleEngine.dateWord('spent 90 on 3rd dec'), today), DateTime(2026, 12, 3));
      expect(RuleEngine.resolveDate(RuleEngine.dateWord('spent 90 on 20 dec'), today), DateTime(2025, 12, 20));
    });
    test('modes', () {
      expect(RuleEngine.paymentModeWord('paid via gpay'), 'UPI');
      expect(RuleEngine.paymentModeWord('phonepe'), 'UPI');
      expect(RuleEngine.paymentModeWord('debit card'), 'Debit Card');
      expect(RuleEngine.paymentModeWord('neft to landlord'), 'Bank Transfer');
      expect(RuleEngine.paymentModeWord('dinner'), isNull);
    });
  });

  group('questions', () {
    test('monthly total', () {
      final q = query('what is the total of my month expenditure');
      expect(q.metric, QueryMetric.totalSpent);
      expect(q.period, 'this_month');
      expect(query('total kitna hua is mahine').metric, QueryMetric.totalSpent);
    });
    test('category and week', () {
      final q = query('How much did I spend on food this week?');
      expect(q.metric, QueryMetric.categoryTotal);
      expect(q.category, 'Lifestyle Enjoyment');
      expect(q.period, 'this_week');
    });
    test('budget, left, limits', () {
      expect(query('Am I over budget?').metric, QueryMetric.bucketStatus);
      expect(query("what's left this month").metric, QueryMetric.leftToSpend);
      final w = query('how much is left for wants');
      expect(w.metric, QueryMetric.bucketStatus);
      expect(w.bucket, 'want');
      expect(query('weekly limit status').metric, QueryMetric.weeklyLimitStatus);
    });
    test('other metrics', () {
      expect(query('biggest expense last month').metric, QueryMetric.biggestExpense);
      expect(query('biggest expense last month').period, 'last_month');
      expect(query('what are my top categories').metric, QueryMetric.topCategories);
      expect(query('average per day this month').metric, QueryMetric.averageDaily);
      expect(query('compare with last month').metric, QueryMetric.comparePrevious);
      expect(query('how many expenses this week').metric, QueryMetric.count);
      expect(query('how much did I spend in november').period, 'month:2026-11');
      expect(query('how much did I spend in march').period, 'month:2026-3');
    });
  });

  group('advice, plans, edits', () {
    test('advice', () {
      expect(parse('How can I reduce my expenses?').single, isA<AdviceIntent>());
      expect(parse('give me some tips').single, isA<AdviceIntent>());
      expect(parse('kharcha kam karna hai').single, isA<AdviceIntent>());
    });
    test('savings plan', () {
      expect(parse('I want to save more this month').single, isA<SavingsPlanIntent>());
      final p = parse('Help me save ₹5,000 by month-end').single as SavingsPlanIntent;
      expect(p.targetAmount, 5000);
      expect((parse('help me save 5000 this month').single as SavingsPlanIntent).targetAmount, 5000);
      final pct = parse('help me save 15% next month').single as SavingsPlanIntent;
      expect(pct.targetPercent, 15);
      expect(pct.nextMonth, isTrue);
    });
    test('edit and undo', () {
      final e = parse('change that to 40').single as EditLastIntent;
      expect(e.field, 'amount');
      expect(double.parse(e.value), 40);
      expect((parse('actually it was by card').single as EditLastIntent).value, 'Credit Card');
      expect(parse('undo that').single, isA<DeleteLastIntent>());
      expect(parse('delete the last one').single, isA<DeleteLastIntent>());
    });
    test('small talk and unknown', () {
      expect(parse('hi Penny').single, isA<SmallTalkIntent>());
      expect(parse('purple elephants').single, isA<UnknownIntent>());
    });
  });

  group('several intents in one message', () {
    test('log then ask', () {
      final r = parse("Paid 500 for movie, and what's left for wants this month?");
      expect(r, hasLength(2));
      expect((r[0] as AddExpenseIntent).description, 'Movie');
      expect((r[1] as QueryIntent).bucket, 'want');
    });
    test('rent and left', () {
      final r = parse("paid rent 15000 and what's left");
      expect(r[0], isA<AddExpenseIntent>());
      expect((r[0] as AddExpenseIntent).amount, 15000);
      expect((r[1] as QueryIntent).metric, QueryMetric.leftToSpend);
    });
    test('commas in numbers are not clause breaks', () {
      final r = parse('spent 1,250 on groceries');
      expect(r.single, isA<AddExpenseIntent>());
      expect((r.single as AddExpenseIntent).amount, 1250);
    });
  });

  group('model JSON', () {
    test('parses valid intents', () {
      final r = PennyIntent.parseList(
          'Sure! {"intents":[{"type":"add_expense","amount":30,"description":"chai","category":"Lifestyle Enjoyment","payment_mode":null,"date":"today"},'
          '{"type":"query","metric":"left_to_spend","period":"this_month"}]}');
      expect(r, hasLength(2));
      expect((r[0] as AddExpenseIntent).category, 'Lifestyle Enjoyment');
      expect((r[0] as AddExpenseIntent).paymentMode, isNull);
      expect((r[1] as QueryIntent).metric, QueryMetric.leftToSpend);
    });
    test('rejects junk and impossible amounts', () {
      expect(PennyIntent.parseList('no json here'), isEmpty);
      expect(PennyIntent.parseList('{"intents": "x"}'), isEmpty);
      expect(PennyIntent.parseList('{"intents":[{"type":"add_expense","amount":-5,"description":"x"}]}'), isEmpty);
      expect(PennyIntent.parseList('{"intents":[{"type":"add_expense","amount":1e400}]}'), isEmpty);
      expect(PennyIntent.parseList('{"intents":[{"type":"hack"}]}'), isEmpty);
    });
  });
}
