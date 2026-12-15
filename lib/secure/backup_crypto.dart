import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

/// Thrown when a passphrase or recovery code doesn't open the backup key,
/// or a backup file was damaged or modified.
class BackupAuthError implements Exception {
  const BackupAuthError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// End-to-end encryption for Penny's cloud backup. Everything here runs on
/// the phone; the cloud only ever receives the outputs (ciphertext and
/// wrapped keys), which are useless without the user's passphrase or
/// recovery code.
///
/// Key hierarchy:
///   BMK (backup master key, 256-bit random) encrypts every backup.
///   BMK is stored in the cloud only "wrapped" (AES-256-GCM encrypted) twice:
///     * by Argon2id(passphrase, salt)          -> wrapPass
///     * by the 256-bit random recovery key       -> wrapRecovery
///   On this phone BMK sits in Keystore/Keychain so daily backups need no
///   passphrase.
abstract final class BackupCrypto {
  static final _rng = Random.secure();

  /// Argon2id cost: 46 MiB, 2 passes, 1 lane (above OWASP's minimum).
  /// Stored with the keys, so it can be raised later without breaking old backups.
  static const defaultMemKiB = 47104;
  static const defaultIterations = 2;

  static Uint8List random(int n) => Uint8List.fromList(List.generate(n, (_) => _rng.nextInt(256)));

  static Uint8List deriveKey(String passphrase, Uint8List salt, {int memKiB = defaultMemKiB, int iterations = defaultIterations}) {
    final gen = Argon2BytesGenerator()
      ..init(Argon2Parameters(
        Argon2Parameters.ARGON2_id,
        salt,
        desiredKeyLength: 32,
        iterations: iterations,
        memory: memKiB,
        lanes: 1,
        version: Argon2Parameters.ARGON2_VERSION_13,
      ));
    return gen.process(Uint8List.fromList(utf8.encode(passphrase)));
  }

  static Uint8List _gcm(bool encrypt, Uint8List key, Uint8List nonce, Uint8List data, Uint8List aad) {
    final c = GCMBlockCipher(AESEngine())..init(encrypt, AEADParameters(KeyParameter(key), 128, nonce, aad));
    return c.process(data);
  }

  static Map<String, String> _wrap(Uint8List kek, Uint8List bmk, String label) {
    final nonce = random(12);
    return {'n': base64Encode(nonce), 'c': base64Encode(_gcm(true, kek, nonce, bmk, _ascii('penny-wrap-$label-v1')))};
  }

  static Uint8List _unwrap(Uint8List kek, Object? wrapped, String label) {
    if (wrapped is! Map) throw const BackupAuthError('Backup keys are damaged.');
    try {
      final nonce = base64Decode(wrapped['n'] as String);
      final ct = base64Decode(wrapped['c'] as String);
      final bmk = _gcm(false, kek, nonce, ct, _ascii('penny-wrap-$label-v1'));
      if (bmk.length != 32) throw const BackupAuthError('Backup keys are damaged.');
      return bmk;
    } on BackupAuthError {
      rethrow;
    } catch (_) {
      throw BackupAuthError(label == 'pass' ? "That passphrase doesn't match." : "That recovery code doesn't match.");
    }
  }

  /// Short id of a BMK, to tell keys apart without revealing them.
  static String keyId(Uint8List bmk) => base64Encode(SHA256Digest().process(Uint8List.fromList([...bmk, ..._ascii('id')]))).substring(0, 12);

  /// New backup keys. Returns the BMK (keep it in secure storage), the
  /// recovery code to show the user once, and the key file for the cloud.
  static ({Uint8List bmk, String recoveryCode, Map<String, Object?> keys}) setup(String passphrase,
      {int memKiB = defaultMemKiB, int iterations = defaultIterations}) {
    final bmk = random(32);
    final recovery = random(32);
    final keys = buildKeyFile(bmk, passphrase, recovery, memKiB: memKiB, iterations: iterations);
    return (bmk: bmk, recoveryCode: encodeRecovery(recovery), keys: keys);
  }

  static Map<String, Object?> buildKeyFile(Uint8List bmk, String passphrase, Uint8List recovery,
      {int memKiB = defaultMemKiB, int iterations = defaultIterations}) {
    final salt = random(16);
    final passKey = deriveKey(passphrase, salt, memKiB: memKiB, iterations: iterations);
    final out = {
      'v': 1,
      'kdf': {'alg': 'argon2id13', 'mem': memKiB, 'iter': iterations, 'lanes': 1, 'salt': base64Encode(salt)},
      'wrapPass': _wrap(passKey, bmk, 'pass'),
      'wrapRecovery': _wrap(recovery, bmk, 'recovery'),
      'keyId': keyId(bmk),
    };
    passKey.fillRange(0, passKey.length, 0);
    return out;
  }

  /// New passphrase, same BMK and recovery code: existing backups stay valid.
  static Map<String, Object?> changePassphrase(Map<String, Object?> keys, Uint8List bmk, String newPassphrase) {
    final kdf = keys['kdf'] as Map;
    final salt = random(16);
    final mem = (kdf['mem'] as num).toInt();
    final iter = (kdf['iter'] as num).toInt();
    final passKey = deriveKey(newPassphrase, salt, memKiB: mem, iterations: iter);
    return {
      ...keys,
      'kdf': {...kdf, 'salt': base64Encode(salt)},
      'wrapPass': _wrap(passKey, bmk, 'pass'),
    };
  }

  static Uint8List unlockWithPassphrase(Map<String, Object?> keys, String passphrase) {
    final kdf = keys['kdf'];
    if (keys['v'] != 1 || kdf is! Map || kdf['alg'] != 'argon2id13') throw const BackupAuthError('Unknown backup key format.');
    final mem = (kdf['mem'] as num).toInt();
    final iter = (kdf['iter'] as num).toInt();
    // Refuse absurd costs from a tampered key file (memory exhaustion).
    if (mem < 8192 || mem > 262144 || iter < 1 || iter > 10) throw const BackupAuthError('Backup keys are damaged.');
    final passKey = deriveKey(passphrase, base64Decode(kdf['salt'] as String), memKiB: mem, iterations: iter);
    final bmk = _unwrap(passKey, keys['wrapPass'], 'pass');
    passKey.fillRange(0, passKey.length, 0);
    _checkId(keys, bmk);
    return bmk;
  }

  static Uint8List unlockWithRecovery(Map<String, Object?> keys, String code) {
    final bmk = _unwrap(decodeRecovery(code), keys['wrapRecovery'], 'recovery');
    _checkId(keys, bmk);
    return bmk;
  }

  static void _checkId(Map<String, Object?> keys, Uint8List bmk) {
    if (keys['keyId'] != keyId(bmk)) throw const BackupAuthError('Backup keys are damaged.');
  }

  // ------------------------------------------------------ recovery code

  static const _b32 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

  /// 32 random bytes + 2 check bytes as base32 in groups of 5:
  /// "K7QM2-..." (55 letters/digits). Typos are caught by the check bytes.
  static String encodeRecovery(Uint8List key) {
    final sum = SHA256Digest().process(key).sublist(0, 2);
    final bytes = [...key, ...sum];
    final sb = StringBuffer();
    var buffer = 0, bits = 0;
    for (final b in bytes) {
      buffer = (buffer << 8) | b;
      bits += 8;
      while (bits >= 5) {
        sb.write(_b32[(buffer >> (bits - 5)) & 31]);
        bits -= 5;
      }
    }
    if (bits > 0) sb.write(_b32[(buffer << (5 - bits)) & 31]);
    final s = sb.toString();
    return [for (var i = 0; i < s.length; i += 5) s.substring(i, min(i + 5, s.length))].join('-');
  }

  static Uint8List decodeRecovery(String code) {
    // People mix up 0/O and 1/I when copying by hand.
    final s = code.toUpperCase().replaceAll('0', 'O').replaceAll('1', 'I').replaceAll(RegExp(r'[^A-Z2-7]'), '');
    if (s.length != 55) throw const BackupAuthError('A recovery code has 55 letters and numbers.');
    final out = <int>[];
    var buffer = 0, bits = 0;
    for (final ch in s.split('')) {
      buffer = (buffer << 5) | _b32.indexOf(ch);
      bits += 5;
      if (bits >= 8) {
        out.add((buffer >> (bits - 8)) & 0xFF);
        bits -= 8;
      }
    }
    final key = Uint8List.fromList(out.sublist(0, 32));
    final sum = SHA256Digest().process(key).sublist(0, 2);
    if (out[32] != sum[0] || out[33] != sum[1]) throw const BackupAuthError("That recovery code has a typo.");
    return key;
  }

  // ------------------------------------------------------- backup files

  static const _magic = 'MTB1';

  /// `MTB1 | v=1 | cipher=2 (AES-256-GCM) | header length (u16) | header JSON |
  /// nonce (12) | AES-GCM(gzip(snapshot JSON))`. The header (account hash,
  /// sequence number, date, counts) is authenticated as AAD, so changing any
  /// byte anywhere makes the file fail to open.
  static Uint8List encryptSnapshot(Uint8List bmk, Map<String, Object?> header, List<int> plain) {
    final hdr = utf8.encode(jsonEncode(header));
    if (hdr.length > 65535) throw ArgumentError('header too long');
    final prefix = BytesBuilder()
      ..add(_ascii(_magic))
      ..addByte(1)
      ..addByte(2)
      ..add((ByteData(2)..setUint16(0, hdr.length)).buffer.asUint8List())
      ..add(hdr);
    final aad = prefix.toBytes();
    final nonce = random(12);
    final ct = _gcm(true, bmk, nonce, Uint8List.fromList(gzip.encode(plain)), aad);
    return (BytesBuilder()
          ..add(aad)
          ..add(nonce)
          ..add(ct))
        .toBytes();
  }

  /// Reads just the (unencrypted but authenticated) header, for listings.
  static Map<String, Object?> peekHeader(Uint8List data) {
    if (data.length < 8 || String.fromCharCodes(data.sublist(0, 4)) != _magic) {
      throw const BackupAuthError('This is not a Penny backup.');
    }
    final n = ByteData.sublistView(data, 6, 8).getUint16(0);
    if (data.length < 8 + n + 12 + 16) throw const BackupAuthError('Backup is damaged or incomplete.');
    try {
      return (jsonDecode(utf8.decode(data.sublist(8, 8 + n))) as Map).cast<String, Object?>();
    } catch (_) {
      throw const BackupAuthError('Backup is damaged or was modified.');
    }
  }

  static ({Map<String, Object?> header, Uint8List plain}) decryptSnapshot(Uint8List bmk, Uint8List data) {
    final header = peekHeader(data);
    if (data[4] != 1 || data[5] != 2) throw const BackupAuthError('This backup needs a newer version of Penny.');
    final n = ByteData.sublistView(data, 6, 8).getUint16(0);
    final aad = Uint8List.sublistView(data, 0, 8 + n);
    final nonce = Uint8List.sublistView(data, 8 + n, 8 + n + 12);
    final ct = Uint8List.sublistView(data, 8 + n + 12);
    Uint8List zipped;
    try {
      zipped = _gcm(false, bmk, nonce, ct, aad);
    } catch (_) {
      throw const BackupAuthError('Backup is damaged or was modified.');
    }
    return (header: header, plain: Uint8List.fromList(gzip.decode(zipped)));
  }

  /// SHA-256 of the account id, written into each backup header so a file
  /// can't be passed off as another account's.
  static String accountHash(String uid) => base64Encode(SHA256Digest().process(Uint8List.fromList(utf8.encode('penny:$uid'))));

  static Uint8List _ascii(String s) => Uint8List.fromList(s.codeUnits);
}
