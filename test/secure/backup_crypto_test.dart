import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_tracker/secure/backup_crypto.dart';

void main() {
  // Lower Argon2 cost in tests only; the app uses 46 MiB / 2 passes.
  const mem = 8192, iter = 1;

  test('setup, unlock with passphrase and with recovery code', () {
    final s = BackupCrypto.setup('correct horse battery', memKiB: mem, iterations: iter);
    expect(BackupCrypto.unlockWithPassphrase(s.keys, 'correct horse battery'), s.bmk);
    expect(BackupCrypto.unlockWithRecovery(s.keys, s.recoveryCode), s.bmk);
    expect(BackupCrypto.unlockWithRecovery(s.keys, s.recoveryCode.toLowerCase().replaceAll('-', ' ')), s.bmk);
    // The key file holds nothing readable.
    expect(jsonEncode(s.keys), isNot(contains('correct horse')));
  });

  test('wrong passphrase or code fails', () {
    final s = BackupCrypto.setup('correct horse battery', memKiB: mem, iterations: iter);
    expect(() => BackupCrypto.unlockWithPassphrase(s.keys, 'wrong horse battery'), throwsA(isA<BackupAuthError>()));
    final other = BackupCrypto.encodeRecovery(BackupCrypto.random(32));
    expect(() => BackupCrypto.unlockWithRecovery(s.keys, other), throwsA(isA<BackupAuthError>()));
    // A one-letter typo is caught by the check bytes.
    final chars = s.recoveryCode.split('');
    chars[0] = chars[0] == 'A' ? 'B' : 'A';
    expect(() => BackupCrypto.decodeRecovery(chars.join()), throwsA(isA<BackupAuthError>()));
  });

  test('changing the passphrase keeps the same key', () {
    final s = BackupCrypto.setup('first passphrase', memKiB: mem, iterations: iter);
    final k2 = BackupCrypto.changePassphrase(s.keys, s.bmk, 'second passphrase');
    expect(BackupCrypto.unlockWithPassphrase(k2, 'second passphrase'), s.bmk);
    expect(() => BackupCrypto.unlockWithPassphrase(k2, 'first passphrase'), throwsA(isA<BackupAuthError>()));
    expect(BackupCrypto.unlockWithRecovery(k2, s.recoveryCode), s.bmk);
  });

  test('tampered key files are refused', () {
    final s = BackupCrypto.setup('pass phrase 123', memKiB: mem, iterations: iter);
    final bad = {...s.keys, 'kdf': {...(s.keys['kdf'] as Map), 'mem': 1 << 30}};
    expect(() => BackupCrypto.unlockWithPassphrase(bad, 'pass phrase 123'), throwsA(isA<BackupAuthError>()));
  });

  group('backup files', () {
    final bmk = BackupCrypto.random(32);
    final plain = utf8.encode(jsonEncode({'expenses': [{'description': 'chai', 'amount': 30}]}));
    final header = {'v': 1, 'uid': BackupCrypto.accountHash('abc'), 'seq': 3, 'records': 1};

    test('round trip, and no plaintext inside', () {
      final f = BackupCrypto.encryptSnapshot(bmk, header, plain);
      expect(latin1.decode(f, allowInvalid: true), isNot(contains('chai')));
      final r = BackupCrypto.decryptSnapshot(bmk, f);
      expect(r.plain, plain);
      expect(r.header['seq'], 3);
    });

    test('any changed byte, header or body, is detected', () {
      final f = BackupCrypto.encryptSnapshot(bmk, header, plain);
      for (final i in [10, f.length ~/ 2, f.length - 1]) {
        final copy = Uint8List.fromList(f)..[i] ^= 1;
        expect(() => BackupCrypto.decryptSnapshot(bmk, copy), throwsA(isA<BackupAuthError>()), reason: 'byte $i');
      }
      expect(() => BackupCrypto.decryptSnapshot(bmk, Uint8List.sublistView(f, 0, f.length - 5)), throwsA(isA<BackupAuthError>()));
      expect(() => BackupCrypto.decryptSnapshot(BackupCrypto.random(32), f), throwsA(isA<BackupAuthError>()));
      expect(() => BackupCrypto.decryptSnapshot(bmk, Uint8List.fromList(utf8.encode('hello world, not a backup'))),
          throwsA(isA<BackupAuthError>()));
    });
  });

  test('real Argon2 cost runs in reasonable time', () {
    final sw = Stopwatch()..start();
    BackupCrypto.deriveKey('a passphrase', BackupCrypto.random(16));
    // ignore: avoid_print
    print('argon2id 46MiB/2 took ${sw.elapsedMilliseconds} ms');
    expect(sw.elapsed, lessThan(const Duration(seconds: 20)));
  });
}
