import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:excel/excel.dart' as xl;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import '../data/seed.dart' show newId;
import '../models/models.dart';
import '../state/finance_store.dart';
import 'categorizer.dart';
import 'parsing.dart';

/// One payment in the review screen.
class ImportRow {
  ImportRow({required this.txn, required this.category, required this.paymentMode, required this.confident});
  final ImportedTxn txn;
  SpendCategory category;
  PaymentMode? paymentMode;
  bool confident;
  bool include = true;

  Expense toExpense() => Expense(
        id: newId(),
        date: txn.date,
        description: txn.merchant,
        categoryId: category.id,
        amount: txn.amount,
        paymentModeId: paymentMode?.id ?? '',
        type: category.type,
        notes: txn.source == 'sms' ? 'Imported from bank SMS' : 'Imported from statement',
        createdAt: DateTime.now(),
        sourceRef: txn.key,
      );
}

/// What an import found: new payments to add, plus what was left out.
class ImportPlan {
  const ImportPlan({required this.rows, required this.duplicates, required this.credits});
  final List<ImportRow> rows; // new debits, newest first
  final int duplicates; // already in your expenses
  final int credits; // money received (not expenses)
}

/// Builds the plan: keeps debits, drops ones already imported, categorizes the rest.
ImportPlan planImport(List<ImportedTxn> found, FinanceStore store) {
  final cat = Categorizer(categories: store.categories, paymentModes: store.paymentModes, history: store.expenses);
  final seen = <String>{for (final e in store.expenses) if (e.sourceRef != null) e.sourceRef!};
  // Same day + amount + payee already typed in by hand also counts as a duplicate.
  final manual = <String>{
    for (final e in store.expenses)
      '${dateKey(e.date)}|${e.amount.toStringAsFixed(2)}|${Categorizer.merchantKey(e.description)}',
  };

  var dups = 0, credits = 0;
  final rows = <ImportRow>[];
  for (final t in found) {
    if (!t.isDebit) {
      credits++;
      continue;
    }
    final fuzzy = '${dateKey(t.date)}|${t.amount.toStringAsFixed(2)}|${Categorizer.merchantKey(t.merchant)}';
    if (seen.contains(t.key) || manual.contains(fuzzy)) {
      dups++;
      continue;
    }
    seen.add(t.key);
    manual.add(fuzzy);
    final guess = cat.categorize(t);
    rows.add(ImportRow(txn: t, category: guess.category, paymentMode: cat.paymentMode(t), confident: guess.confident));
  }
  rows.sort((a, b) => b.txn.date.compareTo(a.txn.date));
  return ImportPlan(rows: rows, duplicates: dups, credits: credits);
}

// ------------------------------------------------------------- statements

class StatementImport {
  /// Lets you pick a CSV / Excel statement and reads it. Returns null when
  /// the picker is cancelled; throws [FormatException] with a readable
  /// message when the file can't be understood.
  static Future<List<ImportedTxn>?> pick() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Choose a bank or Paytm statement',
      type: FileType.custom,
      allowedExtensions: const ['csv', 'xlsx', 'xls', 'txt'],
    );
    final f = files.firstOrNull;
    if (f == null) return null;
    final size = await f.length();
    if (size != null && size > maxFileBytes) throw const FormatException(_tooBig);
    final bytes = await f.xFile.readAsBytes();
    if (bytes.length > maxFileBytes) throw const FormatException(_tooBig);
    final name = f.name;
    // Parse on a background isolate: decoding a large .xlsx on the UI thread
    // froze the app long enough for Android to report "Penny isn't
    // responding" (the import crash), and keeps a hostile file from hanging
    // the UI (security audit #11).
    return Isolate.run(() => parseFile(name, bytes), debugName: 'statement-import');
  }

  /// Statements are a few hundred KB; anything bigger is refused.
  static const maxFileBytes = 10 * 1024 * 1024;

  /// Unzipped size limit for .xlsx, so a tiny "zip bomb" can't exhaust memory.
  static const maxUnzippedBytes = 80 * 1024 * 1024;
  static const _tooBig = 'This file is too big to be a statement (limit 10 MB). Export a shorter date range and try again.';

  static List<ImportedTxn> parseFile(String name, List<int> bytes) {
    final ext = name.toLowerCase().split('.').last;
    final List<List<String>> rows;
    if (ext == 'xlsx') {
      rows = excelRows(bytes);
    } else if (ext == 'xls') {
      // Old binary Excel. Some banks name HTML/CSV files .xls, so try text first.
      final text = latin1.decode(bytes, allowInvalid: true);
      if (text.contains('<table') || text.contains('<TABLE')) {
        rows = _htmlTableRows(text);
      } else if (!text.contains('\u0000')) {
        rows = parseCsv(text.replaceAll('\t', ','));
      } else {
        throw const FormatException('Old .xls files are not supported. Open it and save as .xlsx or .csv, then import again.');
      }
    } else {
      final text = utf8.decode(bytes, allowMalformed: true);
      rows = parseCsv(text.contains('\t') && !text.contains(',') ? text.replaceAll('\t', ',') : text);
    }
    final txns = parseStatementRows(rows);
    if (txns.isEmpty) {
      throw const FormatException(
          "No transactions found. The file needs a header row with a Date, a description and an amount (or debit/credit) column.");
    }
    return txns;
  }

  static List<List<String>> excelRows(List<int> bytes) {
    _checkZip(bytes);
    final xl.Excel book;
    try {
      book = xl.Excel.decodeBytes(bytes);
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException("This Excel file couldn't be read. Open it, save it again as .xlsx or .csv, and import that.");
    }
    final out = <List<String>>[];
    for (final sheet in book.tables.values) {
      for (final r in sheet.rows) {
        out.add([for (final c in r) _cell(c?.value)]);
      }
      if (parseStatementRows(out).isNotEmpty) break; // first sheet with transactions
      out.clear();
    }
    return out;
  }

  static String _cell(xl.CellValue? v) => switch (v) {
        null => '',
        xl.DateCellValue() => dateKey(v.asDateTimeLocal()),
        xl.DateTimeCellValue() => dateKey(v.asDateTimeLocal()),
        _ => v.toString(),
      };

  static List<List<String>> _htmlTableRows(String html) {
    final rows = <List<String>>[];
    for (final tr in RegExp(r'<tr[^>]*>(.*?)</tr>', caseSensitive: false, dotAll: true).allMatches(html)) {
      rows.add([
        for (final td in RegExp(r'<t[dh][^>]*>(.*?)</t[dh]>', caseSensitive: false, dotAll: true).allMatches(tr[1]!))
          td[1]!.replaceAll(RegExp(r'<[^>]+>'), '').replaceAll('&nbsp;', ' ').replaceAll('&amp;', '&').trim(),
      ]);
    }
    return rows;
  }
}

// -------------------------------------------------------------------- SMS

/// Bank-SMS auto-sync (Android only). Messages are read on the phone; only
/// the parsed payments are saved.
class SmsSync {
  static const _ch = MethodChannel('money_tracker/sms');
  static const _enabledKey = 'sms.enabled';
  static const _lastKey = 'sms.lastSync';

  static bool get supported => kSmsImportEnabled && Platform.isAndroid;

  static Future<bool> isEnabled() async =>
      supported && ((await SharedPreferences.getInstance()).getBool(_enabledKey) ?? false);

  static Future<DateTime?> lastSync() async {
    final ms = (await SharedPreferences.getInstance()).getInt(_lastKey);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  static Future<bool> hasPermission() async => supported && (await _ch.invokeMethod<bool>('hasPermission') ?? false);

  static Future<bool> requestPermission() async =>
      supported && (await _ch.invokeMethod<bool>('requestPermission') ?? false);

  static Future<void> setEnabled(bool on, {DateTime? syncedUntil}) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_enabledKey, on);
    if (syncedUntil != null) await p.setInt(_lastKey, syncedUntil.millisecondsSinceEpoch);
  }

  /// Payments in bank SMS received after [since].
  static Future<List<ImportedTxn>> read(DateTime since) async {
    final list = await _ch.invokeListMethod<Map<Object?, Object?>>('inbox', {'since': since.millisecondsSinceEpoch, 'limit': 5000}) ?? const [];
    return [
      for (final m in list)
        ?parseBankSms(m['body'] as String? ?? '', DateTime.fromMillisecondsSinceEpoch((m['date'] as num).toInt()),
            sender: m['address'] as String? ?? ''),
    ];
  }

  /// Auto-sync: adds payments from SMS that arrived since the last sync.
  /// Returns how many expenses were added (0 when off or nothing new).
  static Future<int> syncNew(FinanceStore store) async {
    if (!await isEnabled() || !await hasPermission()) return 0;
    final now = DateTime.now();
    final since = await lastSync() ?? now;
    final plan = planImport(await read(since), store);
    final items = [for (final r in plan.rows) r.toExpense()];
    if (items.isNotEmpty) await store.addExpenses(items);
    await (await SharedPreferences.getInstance()).setInt(_lastKey, now.millisecondsSinceEpoch);
    return items.length;
  }
}

/// Reads the zip directory (no decompression) and refuses archives that
/// would expand to more than [StatementImport.maxUnzippedBytes].
void _checkZip(List<int> bytes) {
  final Archive zip;
  try {
    zip = ZipDecoder().decodeBytes(bytes, verify: false);
  } catch (_) {
    throw const FormatException("This isn't a valid .xlsx file. Save it again as .xlsx or .csv and import that.");
  }
  var total = 0;
  for (final f in zip.files) {
    total += f.size;
    if (total > StatementImport.maxUnzippedBytes) {
      throw const FormatException('This spreadsheet is too large to import. Export a shorter date range and try again.');
    }
  }
}
