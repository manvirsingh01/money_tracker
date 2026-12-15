import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';

import 'importer.dart';
import 'parsing.dart';

/// Something another app shared to Penny through Android's share sheet:
/// bank SMS text and/or statement files.
class SharedPayload {
  const SharedPayload({this.text, this.files = const [], this.error});
  final String? text;
  final List<({String name, Uint8List bytes})> files;
  final String? error;

  bool get isEmpty => (text == null || text!.trim().isEmpty) && files.isEmpty;

  static SharedPayload? decode(Object? raw) {
    if (raw is! Map) return null;
    final files = <({String name, Uint8List bytes})>[];
    for (final f in (raw['files'] as List?) ?? const []) {
      if (f is Map && f['bytes'] is Uint8List) {
        files.add((name: (f['name'] as String?) ?? 'shared', bytes: f['bytes'] as Uint8List));
      }
    }
    return SharedPayload(text: raw['text'] as String?, files: files, error: raw['error'] as String?);
  }
}

/// "Share to Penny" and "Paste SMS": the permission-free way to bring in
/// payments. Penny never reads your inbox; it only reads what you share.
class ShareInbox {
  static const _ch = MethodChannel('money_tracker/share');

  /// Starts listening for shares and returns one that arrived before the app
  /// was ready (e.g. the share that launched it).
  static Future<void> listen(void Function(SharedPayload) onShare) async {
    if (!Platform.isAndroid) return;
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'shared') {
        final p = SharedPayload.decode(call.arguments);
        if (p != null) onShare(p);
      }
    });
    try {
      final p = SharedPayload.decode(await _ch.invokeMethod<Object?>('takePending'));
      if (p != null) onShare(p);
    } on MissingPluginException {
      // Not running on the Android host (tests).
    }
  }

  static void stop() {
    if (Platform.isAndroid) _ch.setMethodCallHandler(null);
  }

  /// Turns a share into transactions. Files are parsed on a background
  /// isolate with the same limits as "Choose file". Throws [FormatException]
  /// with a readable message when nothing usable is found.
  static Future<List<ImportedTxn>> parse(SharedPayload p) async {
    if (p.isEmpty) throw FormatException(p.error ?? 'Nothing to import was shared.');
    final out = <ImportedTxn>[];
    String? fileError;
    for (final f in p.files) {
      if (f.bytes.length > StatementImport.maxFileBytes) {
        fileError = 'That file is too big to be a statement (limit 10 MB).';
        continue;
      }
      final name = f.name, bytes = f.bytes;
      try {
        out.addAll(await Isolate.run(() => StatementImport.parseFile(name, bytes), debugName: 'shared-statement'));
      } on FormatException catch (e) {
        fileError = e.message;
      }
    }
    final text = p.text;
    if (text != null && text.trim().isNotEmpty) out.addAll(parsePastedSms(text));
    if (out.isEmpty) {
      throw FormatException(fileError ??
          p.error ??
          "No payments found in what was shared. Share a bank or UPI payment SMS, or a statement file (.csv or .xlsx).");
    }
    return out;
  }
}
