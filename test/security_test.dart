// Regression tests for the fixes in SECURITY_AUDIT.md (Penny 1.3.0).
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_tracker/data/local_cipher.dart';
import 'package:money_tracker/data/local_repository.dart';
import 'package:money_tracker/import/importer.dart';
import 'package:money_tracker/logic/validation.dart';
import 'package:money_tracker/models/models.dart';
import 'package:money_tracker/state/finance_store.dart';
import 'package:money_tracker/ui/design/tokens.dart';
import 'package:money_tracker/ui/format.dart';
import 'package:money_tracker/update/update_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  group('#1 number input', () {
    test('rejects NaN, Infinity, exponents, signs and huge values', () {
      for (final bad in ['NaN', 'nan', 'Infinity', '-1', '1e9', '1e400', '', ' ', 'abc', '1.2.3', '9' * 20, '0x10']) {
        expect(parseNumberInput(bad), isNull, reason: bad);
      }
    });
    test('accepts plain amounts', () {
      expect(parseNumberInput('65000'), 65000);
      expect(parseNumberInput('1,23,456.50'), 123456.5);
      expect(parseNumberInput('0'), 0);
      expect(parseNumberInput('12.', max: 100), 12);
      expect(parseNumberInput('101', max: 100), isNull);
    });
    test('settings with NaN are invalid', () {
      expect(const AppSettings(weeklyLimit: double.nan).isValid, isFalse);
      expect(const AppSettings(weeklyLimit: double.infinity).isValid, isFalse);
      expect(const AppSettings(growthRate: -5).isValid, isFalse);
      expect(const AppSettings().isValid, isTrue);
    });
  });

  group('#2 saveSettings', () {
    test('invalid settings are rejected and never shown', () async {
      SharedPreferences.setMockInitialValues({});
      final store = FinanceStore(LocalRepository(await SharedPreferences.getInstance()));
      await settle();
      final before = store.settings.weeklyLimit;
      await expectLater(store.saveSettings(store.settings.copyWith(weeklyLimit: double.nan)), throwsArgumentError);
      expect(store.settings.weeklyLimit, before);
      await store.saveSettings(store.settings.copyWith(weeklyLimit: 777));
      expect(store.settings.weeklyLimit, 777);
      store.dispose();
    });
  });

  group('#3 fault-tolerant loading', () {
    test('damaged records are skipped, the rest loads', () async {
      SharedPreferences.setMockInitialValues({
        'mt.guest.categories': jsonEncode([
          {'id': 'c1', 'name': 'Food', 'type': 'Need'},
          {'name': 'no id'},
          'not a map',
          {'id': 5},
        ]),
        'mt.guest.paymentModes': jsonEncode([
          {'id': 'm1', 'name': 'UPI'},
        ]),
        'mt.guest.expenses': jsonEncode([
          {'id': 'e1', 'date': '2026-12-01', 'amount': 120, 'categoryId': 'c1'},
          {'id': 'e2', 'date': 'garbage', 'amount': 5},
          {'id': 'e3', 'date': '2026-12-02', 'amount': 'NaN'},
          {'id': null, 'date': '2026-12-02'},
        ]),
        'mt.guest.yearPlans': '{not json',
        // 1e999 parses to Infinity; written as raw text since jsonEncode refuses it.
        'mt.guest.settings': '{"weeklyLimit": "NaN", "growthRate": 1e999, "themeMode": "evil"}',
      });
      final repo = LocalRepository(await SharedPreferences.getInstance());
      final store = FinanceStore(repo);
      await settle();
      expect(store.ready, isTrue);
      expect(store.categories.map((c) => c.id), ['c1']);
      expect(store.expenses.map((e) => e.id).toSet(), {'e1', 'e3'});
      expect(store.expenses.firstWhere((e) => e.id == 'e3').amount, 0);
      expect(store.yearPlans, isEmpty);
      expect(store.settings.weeklyLimit, 10000);
      expect(store.settings.themeMode, 'system');
      expect(store.settings.growthRate, 10);
      expect(store.skippedRecords, greaterThan(0));
      store.dispose();
    });

    test('a failing stream still lets the app open', () async {
      SharedPreferences.setMockInitialValues({});
      final store = FinanceStore(_BrokenRepo(await SharedPreferences.getInstance()));
      await settle();
      expect(store.ready, isTrue);
      expect(store.error, isNotNull);
      store.dispose();
    });
  });

  group('#6 encryption at rest', () {
    final key = Uint8List.fromList(List.generate(32, (i) => i));
    test('round trip, random nonce, tamper detection', () {
      final c = LocalCipher(key);
      final a = c.encrypt('{"amount":120}');
      final b = c.encrypt('{"amount":120}');
      expect(a, startsWith(LocalCipher.prefix));
      expect(a, isNot(b)); // fresh nonce every time
      expect(a.contains('amount'), isFalse);
      expect(c.decrypt(a), '{"amount":120}');
      final raw = base64Decode(a.substring(LocalCipher.prefix.length));
      raw[raw.length - 1] ^= 1;
      expect(() => c.decrypt('${LocalCipher.prefix}${base64Encode(raw)}'), throwsA(anything));
      final other = LocalCipher(Uint8List.fromList(List.generate(32, (i) => 255 - i)));
      expect(() => other.decrypt(a), throwsA(anything));
    });

    test('repository stores ciphertext and migrates old plain data', () async {
      SharedPreferences.setMockInitialValues({
        'mt.guest.expenses': jsonEncode([
          {'id': 'old', 'date': '2026-11-03', 'amount': 99},
        ]),
      });
      final prefs = await SharedPreferences.getInstance();
      final repo = LocalRepository(prefs, cipher: LocalCipher(key));
      final first = await repo.watchExpenses().first;
      expect(first.single.id, 'old');
      expect(prefs.getString('mt.guest.expenses'), startsWith(LocalCipher.prefix));
      await repo.addExpenses([Expense(id: 'new', date: DateTime(2026, 12, 1), description: 'Tea', categoryId: '', amount: 20, paymentModeId: '', type: SpendType.want)]);
      final stored = prefs.getString('mt.guest.expenses')!;
      expect(stored, startsWith(LocalCipher.prefix));
      expect(stored.contains('Tea'), isFalse);
      final again = await LocalRepository(prefs, cipher: LocalCipher(key)).watchExpenses().first;
      expect(again.map((e) => e.id).toSet(), {'old', 'new'});
      repo.dispose();
    });
  });

  group('#8 update links', () {
    test('only this repo release APKs are trusted', () {
      expect(UpdateService.trustedDownload('https://github.com/manvirsingh01/money_tracker/releases/download/v1.3.0/penny-1.3.0-arm64-v8a.apk'),
          isNotNull);
      for (final bad in [
        'http://github.com/manvirsingh01/money_tracker/releases/download/v1/p.apk',
        'https://evil.com/manvirsingh01/money_tracker/releases/download/v1/p.apk',
        'https://github.com.evil.com/manvirsingh01/money_tracker/releases/download/v1/p.apk',
        'https://github.com/someone/else/releases/download/v1/p.apk',
        'https://github.com/manvirsingh01/money_tracker/releases/download/../../x/p.apk',
        'https://user@github.com/manvirsingh01/money_tracker/releases/download/v1/p.apk',
        'https://github.com/manvirsingh01/money_tracker/releases/download/v1/p.exe',
        null,
        42,
      ]) {
        expect(UpdateService.trustedDownload(bad), isNull, reason: '$bad');
      }
      expect(UpdateService.trustedPage('https://evil.com/x'), 'https://github.com/manvirsingh01/money_tracker/releases/latest');
    });
  });

  group('#9 guest wipe', () {
    test('removes only guest data', () async {
      SharedPreferences.setMockInitialValues({
        'mt.guest.expenses': '[]',
        'mt.guest.settings': '{}',
        'mt.guestMode': true,
        'update.lastSeenVersion': '1.3.0',
      });
      final prefs = await SharedPreferences.getInstance();
      await LocalRepository.wipe(prefs);
      expect(prefs.getKeys(), {'mt.guestMode', 'update.lastSeenVersion'});
    });
  });

  group('#11 formatting and import limits', () {
    test('formatters survive NaN and Infinity', () {
      final f = Fmt('₹');
      expect(f.money(double.nan), isNotEmpty);
      expect(f.compact(double.infinity), isNotEmpty);
      expect(shortMoney('₹', double.nan), '₹0');
    });
    test('xlsx zip bomb is refused', () {
      final zip = Archive()..addFile(ArchiveFile('xl/big.xml', 90 * 1024 * 1024, Uint8List(90 * 1024 * 1024)));
      final bytes = ZipEncoder().encode(zip)!;
      expect(bytes.length, lessThan(StatementImport.maxFileBytes));
      expect(() => StatementImport.parseFile('bomb.xlsx', bytes), throwsFormatException);
    });
    test('garbage .xlsx gives a readable error', () {
      expect(() => StatementImport.parseFile('x.xlsx', utf8.encode('hello')), throwsFormatException);
    });
  });
}

/// A repository whose expense stream fails, like a Firestore permission error.
class _BrokenRepo extends LocalRepository {
  _BrokenRepo(super.prefs);
  @override
  Stream<List<Expense>> watchExpenses() => Stream.error(StateError('permission-denied'));
}
