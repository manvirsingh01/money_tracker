import 'dart:convert';
import 'dart:io';

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';

import '../ai/ai_engine.dart';
import 'receipt_parser.dart';

/// Receipt photo → text → items, fully on the phone (ML Kit text
/// recognition runs offline). The photo itself is not kept.
abstract final class ReceiptScanner {
  static Future<({ParsedReceipt receipt, String text})?> scan({required bool camera, LlmEngine? engine}) async {
    final shot = await ImagePicker().pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 2000,
      imageQuality: 90,
      requestFullMetadata: false,
    );
    if (shot == null) return null;
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final result = await recognizer.processImage(InputImage.fromFilePath(shot.path));
      final text = rowsFrom(result);
      var parsed = parseReceipt(text);
      // On phones with Gemini Nano, let it tidy item names and amounts, but
      // only accept numbers that really appear on the receipt.
      if (engine != null) {
        final ai = await _structure(engine, text);
        if (ai != null && receiptGrounded(ai, text) && ai.items.isNotEmpty && (ai.matches || !parsed.matches)) parsed = ai;
      }
      return (receipt: parsed, text: text);
    } finally {
      await recognizer.close();
      try {
        await File(shot.path).delete(); // don't keep the photo
      } catch (_) {}
    }
  }

  /// ML Kit reads receipts column by column; rebuild printed rows from the
  /// line positions so "Paneer Tikka ..... 360.00" stays on one line.
  static String rowsFrom(RecognizedText r) {
    final lines = [for (final b in r.blocks) ...b.lines]..sort((a, b) => a.boundingBox.center.dy.compareTo(b.boundingBox.center.dy));
    final rows = <List<TextLine>>[];
    for (final l in lines) {
      final h = l.boundingBox.height;
      final row = rows.where((row) => (row.first.boundingBox.center.dy - l.boundingBox.center.dy).abs() < h * .55).firstOrNull;
      if (row == null) {
        rows.add([l]);
      } else {
        row.add(l);
      }
    }
    return rows.map((row) => (row..sort((a, b) => a.boundingBox.left.compareTo(b.boundingBox.left))).map((l) => l.text).join('  ')).join('\n');
  }

  static Future<ParsedReceipt?> _structure(LlmEngine engine, String text) async {
    try {
      final st = await engine.status();
      if (!st.ready) return null;
      final out = await engine.generate(
        text.length > 3000 ? text.substring(0, 3000) : text,
        system: 'You convert restaurant or shop receipt OCR text into JSON. Output ONLY: '
            '{"merchant":str|null,"items":[{"name":str,"qty":int,"line_total":number}],"tax":number,"service":number,"tip":number,"discount":number,"total":number|null} '
            'Rules: CGST+SGST/GST/VAT -> tax (sum them). Service charge or packing -> service. Ignore phone numbers, GSTIN, table no., cashier. '
            'If qty is missing, qty=1.',
        maxTokens: 512,
      ).timeout(const Duration(seconds: 15));
      final s = out.indexOf('{'), e = out.lastIndexOf('}');
      if (s < 0 || e <= s) return null;
      final j = jsonDecode(out.substring(s, e + 1));
      if (j is! Map) return null;
      int p(Object? v) => v is num && v.isFinite && v >= 0 && v < 1e7 ? (v * 100).round() : 0;
      return ParsedReceipt(
        merchant: j['merchant'] is String ? j['merchant'] as String : null,
        items: [
          if (j['items'] is List)
            for (final i in (j['items'] as List).take(60))
              if (i is Map && i['name'] is String && p(i['line_total']) > 0)
                ReceiptLine((i['name'] as String).trim(), i['qty'] is int ? (i['qty'] as int).clamp(1, 99) : 1, p(i['line_total'])),
        ],
        taxPaise: p(j['tax']),
        servicePaise: p(j['service']),
        tipPaise: p(j['tip']),
        discountPaise: p(j['discount']),
        totalPaise: j['total'] is num ? p(j['total']) : null,
      );
    } catch (_) {
      return null;
    }
  }
}
