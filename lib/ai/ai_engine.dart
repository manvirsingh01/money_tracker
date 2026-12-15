import 'dart:async';

import 'package:flutter/services.dart';

/// Where Ask Penny's language model stands on this phone.
enum EngineState { available, downloadable, downloading, unavailable }

class EngineStatus {
  const EngineStatus(this.engine, this.state, [this.reason]);

  /// `gemini-nano`, `apple-fm` or `none`.
  final String engine;
  final EngineState state;
  final String? reason;

  static const none = EngineStatus('none', EngineState.unavailable);

  bool get ready => state == EngineState.available;

  /// Shown in the Ask Penny header.
  String get badge => switch ((engine, state)) {
        ('gemini-nano', EngineState.available) => 'Gemini Nano · on-device',
        ('apple-fm', EngineState.available) => 'Apple Intelligence · on-device',
        ('gemini-nano', EngineState.downloading) => 'Preparing AI model…',
        _ => 'Basic mode · on-device',
      };
}

/// An on-device language model. Every implementation runs on the phone:
/// nothing typed into Ask Penny is sent to a server.
abstract class LlmEngine {
  Future<EngineStatus> status();
  Future<void> prepare();
  Future<String> generate(String prompt, {String system = '', double temperature = .2, int maxTokens = 256});
}

/// Gemini Nano through Android's AICore (ML Kit Prompt API), or Apple's
/// Foundation Models on iOS, via `money_tracker/ondevice_ai`. Phones without
/// either report [EngineStatus.none] and Ask Penny uses its rule engine.
class NativeEngine implements LlmEngine {
  static const _ch = MethodChannel('money_tracker/ondevice_ai');

  @override
  Future<EngineStatus> status() async {
    try {
      final m = await _ch.invokeMapMethod<String, Object?>('status').timeout(const Duration(seconds: 5));
      if (m == null) return EngineStatus.none;
      final state = switch (m['state']) {
        'available' => EngineState.available,
        'downloadable' => EngineState.downloadable,
        'downloading' => EngineState.downloading,
        _ => EngineState.unavailable,
      };
      return EngineStatus(m['engine'] is String ? m['engine'] as String : 'none', state, m['reason'] as String?);
    } on MissingPluginException {
      return EngineStatus.none;
    } catch (_) {
      return EngineStatus.none;
    }
  }

  /// Starts the one-time model download (handled by the OS) and warms it up.
  @override
  Future<void> prepare() async {
    try {
      await _ch.invokeMethod<void>('prepare').timeout(const Duration(seconds: 10));
    } catch (_) {/* stays in basic mode */}
  }

  @override
  Future<String> generate(String prompt, {String system = '', double temperature = .2, int maxTokens = 256}) async {
    final r = await _ch.invokeMethod<String>('generate', {
      'system': system,
      'prompt': prompt,
      'temperature': temperature,
      'maxTokens': maxTokens,
    });
    return r ?? '';
  }
}
