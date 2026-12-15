import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:pointycastle/export.dart';

/// Encrypts guest-mode data before it is written to SharedPreferences
/// (security audit #6).
///
/// * AES-256-GCM, a fresh random 96-bit nonce per write, 128-bit tag, so
///   tampering is detected instead of silently loaded.
/// * The 256-bit key is generated on first run and kept in
///   flutter_secure_storage (Android Keystore / iOS Keychain); it never
///   leaves the device and is excluded from backups.
///
/// Stored form: `enc1:` + base64(nonce ‖ ciphertext ‖ tag).
class LocalCipher {
  LocalCipher(this._key) : assert(_key.length == 32);

  final Uint8List _key;
  static const prefix = 'enc1:';
  static const _storageKey = 'penny.localDataKey.v1';
  static final _rng = Random.secure();

  /// Loads (or creates) the device key. Returns null when secure storage is
  /// unavailable (unit tests, unsupported platforms): data is then stored
  /// as before, unencrypted.
  static Future<LocalCipher?> load({FlutterSecureStorage? storage}) async {
    final s = storage ?? const FlutterSecureStorage();
    try {
      var b64 = await s.read(key: _storageKey);
      if (b64 == null) {
        b64 = base64Encode(_random(32));
        await s.write(key: _storageKey, value: b64);
        // Read back: never encrypt with a key that wasn't really saved.
        if (await s.read(key: _storageKey) != b64) return null;
      }
      final key = base64Decode(b64);
      return key.length == 32 ? LocalCipher(key) : null;
    } catch (e) {
      debugPrint('Secure storage unavailable, local data stays unencrypted: $e');
      return null;
    }
  }

  static Uint8List _random(int n) => Uint8List.fromList(List.generate(n, (_) => _rng.nextInt(256)));

  GCMBlockCipher _gcm(bool encrypt, Uint8List nonce) =>
      GCMBlockCipher(AESEngine())..init(encrypt, AEADParameters(KeyParameter(_key), 128, nonce, Uint8List(0)));

  String encrypt(String plain) {
    final nonce = _random(12);
    final out = _gcm(true, nonce).process(Uint8List.fromList(utf8.encode(plain)));
    return '$prefix${base64Encode([...nonce, ...out])}';
  }

  /// Throws if [stored] was tampered with or made with another key.
  String decrypt(String stored) {
    final bytes = base64Decode(stored.substring(prefix.length));
    if (bytes.length < 12 + 16) throw const FormatException('ciphertext too short');
    final nonce = Uint8List.sublistView(bytes, 0, 12);
    final body = Uint8List.sublistView(bytes, 12);
    return utf8.decode(_gcm(false, nonce).process(body));
  }

  static bool isEncrypted(String s) => s.startsWith(prefix);
}
