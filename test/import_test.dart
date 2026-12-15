import 'package:flutter_test/flutter_test.dart';
import 'package:money_tracker/data/seed.dart';
import 'package:money_tracker/import/categorizer.dart';
import 'package:money_tracker/import/parsing.dart';
import 'package:money_tracker/models/models.dart';

final _now = DateTime(2026, 12, 15, 10, 30);

void main() {
  group('bank SMS', () {
    test('HDFC UPI "Sent Rs ... To ..."', () {
      final t = parseBankSms(
          'Sent Rs.250.00\nFrom HDFC Bank A/C *1234\nTo SWIGGY\nOn 15/12/26\nRef 434512345678\nNot You?\nCall 18002586161/SMS BLOCK UPI to 7308080808',
          _now,
          sender: 'AD-HDFCBK')!;
      expect(t.amount, 250);
      expect(t.isDebit, isTrue);
      expect(t.merchant, 'Swiggy');
      expect(t.ref, '434512345678');
      expect(t.date, DateTime(2026, 12, 15));
    });

    test('SBI "debited by ... trf to"', () {
      final t = parseBankSms(
          'Dear UPI user A/C X1234 debited by 120.0 on date 15Dec26 trf to ZOMATO Refno 434598765432. If not u? call 1800111109. -SBI',
          _now,
          sender: 'VM-SBIUPI')!;
      expect(t.amount, 120);
      expect(t.isDebit, isTrue);
      expect(t.merchant, 'Zomato');
      expect(t.ref, '434598765432');
    });

    test('ICICI "debited ...; X credited"', () {
      final t = parseBankSms(
          'ICICI Bank Acct XX123 debited for Rs 1,499.00 on 15-Dec-26; AMAZON PAY credited. UPI:434511112222. Call 18002662 for dispute.',
          _now,
          sender: 'JD-ICICIT')!;
      expect(t.amount, 1499);
      expect(t.isDebit, isTrue);
      expect(t.merchant, 'Amazon Pay');
      expect(t.ref, '434511112222');
    });

    test('card spend "at MERCHANT"', () {
      final t = parseBankSms(
          'INR 2,340.00 spent on Axis Bank Card no. XX4321 at DMART AVENUE on 15-12-26. Avl Lmt INR 45,000',
          _now,
          sender: 'AX-AXISBK')!;
      expect(t.amount, 2340);
      expect(t.merchant, 'Dmart Avenue');
      expect(t.raw.toLowerCase(), contains('card'));
    });

    test('Kotak to a QR VPA', () {
      final t = parseBankSms(
          'Sent Rs.80.00 from Kotak Bank AC X1234 to paytmqr281005050101@paytm on 15-12-26.UPI Ref 434599998888. Not you, https://kotak.com/KBANKT/Fraud',
          _now,
          sender: 'BZ-KOTAKB')!;
      expect(t.amount, 80);
      expect(t.merchant, 'UPI payment');
      expect(t.ref, '434599998888');
    });

    test('money received is a credit', () {
      final t = parseBankSms(
          'Rs.5000.00 credited to your A/c XX1234 on 15-12-26 by VPA rahul.sharma@okaxis (UPI Ref No 434500001111)',
          _now,
          sender: 'AD-HDFCBK')!;
      expect(t.isDebit, isFalse);
      expect(t.merchant, 'Rahul Sharma');
    });

    test('ignores OTPs, reminders, offers and personal numbers', () {
      expect(parseBankSms('123456 is your OTP for txn of Rs 500 at Amazon', _now, sender: 'AD-HDFCBK'), isNull);
      expect(parseBankSms('Your credit card payment of Rs 5000 is due on 20-12', _now, sender: 'AD-HDFCBK'), isNull);
      expect(parseBankSms('Get cashback offer of Rs 100 on your next order!', _now, sender: 'AD-PAYTM'), isNull);
      expect(parseBankSms('Rs 500 sent to you, please check', _now, sender: '+919876543210'), isNull);
      expect(parseBankSms('Payment of Rs.200 to SWIGGY failed', _now, sender: 'AD-HDFCBK'), isNull);
    });
  });

  group('statements', () {
    test('HDFC CSV with letterhead, withdrawals and deposits', () {
      final rows = parseCsv('''
HDFC BANK Ltd.,,,,,,
Statement of account,,,,,,
Date,Narration,Chq./Ref.No.,Value Dt,Withdrawal Amt.,Deposit Amt.,Closing Balance
15/12/26,UPI-SWIGGY-SWIGGY@YBL-YESB0YBLUPI-434512345678-PAYMENT,0000434512345678,15/12/26,250.00,,"10,000.00"
16/12/26,NEFT CR-ACME CORP-SALARY DEC,N123456789,16/12/26,,"75,000.00","85,000.00"
17/12/26,POS 416021XXXXXX1234 DMART AVENUE,000000000000,17/12/26,"1,250.50",,"83,749.50"
,,,,,,
STATEMENT SUMMARY,,,,,,
''');
      final txns = parseStatementRows(rows);
      expect(txns.length, 3);
      expect(txns[0].merchant, 'Swiggy');
      expect(txns[0].amount, 250);
      expect(txns[0].isDebit, isTrue);
      expect(txns[0].ref, '0000434512345678');
      expect(txns[1].isDebit, isFalse);
      expect(txns[1].amount, 75000);
      expect(txns[2].merchant, 'Dmart Avenue');
      expect(txns[2].amount, 1250.5);
      expect(txns[2].date, DateTime(2026, 12, 17));
    });

    test('Paytm statement (signed amounts, UPI id column)', () {
      final rows = parseCsv('''
Date,Time,Transaction Details,Other Transaction Details (UPI ID or A/c No),Your Account,Amount,UPI Ref No.,Order ID,Remarks,Tags,Comment
15/12/2026,10:30 AM,Paid to Swiggy,swiggy@ybl,Paytm Payments Bank - 1234,- Rs.250,434512345678,,,#Food,
14/12/2026,08:10 PM,Received from Rahul Sharma,rahul@okaxis,Paytm Payments Bank - 1234,+ Rs.500,434512345679,,,,
13/12/2026,09:00 AM,Paid to Zerodha Broking,zerodha@hdfcbank,Paytm Payments Bank - 1234,"-5,000",434512345680,,,,
''');
      final txns = parseStatementRows(rows);
      expect(txns.length, 3);
      expect(txns[0].merchant, 'Swiggy');
      expect(txns[0].isDebit, isTrue);
      expect(txns[0].amount, 250);
      expect(txns[1].isDebit, isFalse);
      expect(txns[2].merchant, 'Zerodha Broking');
      expect(txns[2].amount, 5000);
    });

    test('amount + Dr/Cr column, Excel serial dates', () {
      final rows = [
        ['Txn Date', 'Description', 'Amount', 'Dr/Cr', 'Balance'],
        ['46371', 'UPI/DR/434512345678/BLINKIT/YESB/blinkit@ybl/Payment', '640.00', 'DR', '9360'],
        ['46372', 'IMPS/CR/RAHUL', '100', 'CR', '9460'],
      ];
      final txns = parseStatementRows(rows);
      expect(txns.length, 2);
      expect(txns[0].merchant, 'Blinkit');
      expect(txns[0].isDebit, isTrue);
      expect(txns[0].date, DateTime(2026, 12, 15));
      expect(txns[1].isDebit, isFalse);
    });

    test('files that are not statements give nothing', () {
      expect(parseStatementRows(parseCsv('name,age\nasha,31\n')), isEmpty);
    });
  });

  test('dates and amounts', () {
    expect(parseFlexibleDate('15/12/2026'), DateTime(2026, 12, 15));
    expect(parseFlexibleDate('15-12-26'), DateTime(2026, 12, 15));
    expect(parseFlexibleDate('2026-12-15T10:00:00'), DateTime(2026, 12, 15));
    expect(parseFlexibleDate('15 Dec 2026, 10:30 AM'), DateTime(2026, 12, 15));
    expect(parseFlexibleDate('15-Dec-26'), DateTime(2026, 12, 15));
    expect(parseFlexibleDate('Dec 15, 2026'), DateTime(2026, 12, 15));
    expect(parseFlexibleDate('31/02/2026'), isNull);
    expect(parseFlexibleDate('Opening balance'), isNull);
    expect(parseAmount('Rs. 1,234.50'), 1234.5);
    expect(parseAmount('- Rs.250'), -250);
    expect(parseAmount('1,000 Dr'), -1000);
    expect(parseAmount('(500.00)'), -500);
    expect(parseAmount(''), isNull);
  });

  group('categorizer', () {
    ImportedTxn txn(String merchant, [String raw = 'UPI']) =>
        ImportedTxn(date: DateTime(2026, 12, 15), amount: 100, merchant: merchant, isDebit: true, raw: raw);

    test('keywords pick Need / Want / Saving', () {
      final c = Categorizer(categories: defaultCategories, paymentModes: defaultPaymentModes, history: const []);
      expect(c.categorize(txn('Swiggy')).category.type, SpendType.want);
      expect(c.categorize(txn('Blinkit')).category.type, SpendType.need);
      expect(c.categorize(txn('House Rent')).category.type, SpendType.need);
      expect(c.categorize(txn('Zerodha Broking')).category.type, SpendType.saving);
      expect(c.categorize(txn('Zerodha Broking')).category.name, 'Future Me');
      // whole words only: "cola" is not Ola
      expect(c.categorize(txn('Coca Cola Store')).confident, isFalse);
    });

    test('learns from your history (and your corrections)', () {
      final history = [
        Expense(id: '1', date: DateTime(2026, 12, 1), description: 'Swiggy', categoryId: 'cat-rel', amount: 300, paymentModeId: 'pm-upi', type: SpendType.want),
        Expense(id: '2', date: DateTime(2026, 12, 2), description: 'Sharma Kirana Store', categoryId: 'cat-life', amount: 300, paymentModeId: 'pm-upi', type: SpendType.need),
      ];
      final c = Categorizer(categories: defaultCategories, paymentModes: defaultPaymentModes, history: history);
      expect(c.categorize(txn('Swiggy')).category.id, 'cat-rel'); // history beats keywords
      expect(c.categorize(txn('Sharma Kirana')).category.id, 'cat-life'); // matched by word
    });

    test('unknown payees never fall back to a savings category', () {
      // Lots of savings history (e.g. after an earlier import) must not
      // pull every unknown payee into "Future Me".
      final history = [
        for (var i = 0; i < 20; i++)
          Expense(id: 's$i', date: DateTime(2026, 12, 1), description: 'Payee $i', categoryId: 'cat-future', amount: 10, paymentModeId: 'pm-upi', type: SpendType.saving),
      ];
      final c = Categorizer(categories: defaultCategories, paymentModes: defaultPaymentModes, history: history);
      final r = c.categorize(txn('Someone Unknown'));
      expect(r.confident, isFalse);
      expect(r.category.type, isNot(SpendType.saving));
    });

    test('payment mode from the text', () {
      final c = Categorizer(categories: defaultCategories, paymentModes: defaultPaymentModes, history: const []);
      expect(c.paymentMode(txn('X', 'spent on Credit Card XX12'))!.id, 'pm-cc');
      expect(c.paymentMode(txn('X', 'POS 4160 DMART'))!.id, 'pm-dc');
      expect(c.paymentMode(txn('X', 'NEFT CR-ACME'))!.id, 'pm-bank');
      expect(c.paymentMode(txn('X', 'Sent Rs.80 to abc@ybl'))!.id, 'pm-upi');
    });
  });

  group('pasted SMS', () {
    final today = DateTime(2026, 12, 15);
    test('several messages, each with its own date', () {
      const text = 'Rs.250.00 debited from A/c XX1234 on 12-12-26 to VPA swiggy@icici UPI Ref 634512345678\n\n'
          'Your OTP is 123456\n\n'
          'INR 1,200 spent on HDFC Bank Card XX9876 at DMART on 03Dec26. Avl bal 5000';
      final r = parsePastedSms(text, today: today);
      expect(r.length, 2);
      expect(r[0].amount, 250);
      expect(r[0].date, DateTime(2026, 12, 12));
      expect(r[1].amount, 1200);
      expect(r[1].date, DateTime(2026, 12, 3));
    });
    test('one per line, and no date means today', () {
      const text = 'Rs 99 debited from a/c XX12 to Zomato UPI Ref 112233445566\nRs 40 debited from a/c XX12 to Chai Point UPI Ref 998877665544';
      final r = parsePastedSms(text, today: today);
      expect(r.map((t) => t.amount), [99, 40]);
      expect(r.every((t) => t.date == DateTime(2026, 12, 15)), isTrue);
    });
    test('future dates are ignored', () {
      expect(dateInSms('debited on 20-12-26', today), isNull);
    });
  });
}
