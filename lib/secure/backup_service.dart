import 'dart:isolate';
import 'dart:typed_data';

import '../data/seed.dart' show newId;
import '../split/split_store.dart';
import '../state/finance_store.dart';
import 'backup_crypto.dart';
import 'cloud_backup.dart';
import 'security_prefs.dart';
import 'snapshot.dart';

/// A backup found in the cloud, before it is opened.
class BackupListing {
  const BackupListing(this.info, this.keys);
  final Map<String, Object?> info;
  final Map<String, Object?> keys;
  DateTime? get createdAt => DateTime.tryParse(info['createdAt'] as String? ?? '')?.toLocal();
  int get size => (info['size'] as num?)?.toInt() ?? 0;
  int get seq => (info['seq'] as num?)?.toInt() ?? 0;
}

/// End-to-end encrypted backup and restore. Encryption, Argon2 and
/// decryption run in a background isolate so the UI stays smooth.
class BackupService {
  BackupService({required this.uid, required this.prefs, CloudBackupStore? cloud}) : cloud = cloud ?? CloudBackupStore(uid);

  final String uid;
  final SecurityPrefs prefs;
  final CloudBackupStore cloud;

  /// Step 1 of setup: make the keys. Returns the recovery code to show.
  /// Nothing is uploaded until [finishSetup].
  static Future<({Uint8List bmk, String recoveryCode, Map<String, Object?> keys})> createKeys(String passphrase) =>
      Isolate.run(() => BackupCrypto.setup(passphrase));

  /// Step 2: store the key file in the cloud and the key on this phone,
  /// then make the first backup.
  Future<int> finishSetup(FinanceStore store, ({Uint8List bmk, String recoveryCode, Map<String, Object?> keys}) k, {SplitStore? split}) async {
    await cloud.saveKeys(k.keys);
    await prefs.saveBackupKey(uid, k.bmk);
    await prefs.setBackupOn(uid, true);
    return backupNow(store, split: split);
  }

  /// Encrypts everything, checks the result opens, uploads it. Returns bytes.
  Future<int> backupNow(FinanceStore store, {SplitStore? split}) async {
    final bmk = await prefs.backupKey(uid);
    if (bmk == null) throw const BackupAuthError('This phone has no backup key yet. Set up backup again or restore first.');
    final plain = buildSnapshot(store, split: split);
    final seq = prefs.seq(uid) + 1;
    final header = <String, Object?>{
      'v': 1,
      'account': BackupCrypto.accountHash(uid),
      'seq': seq,
      'created': DateTime.now().toUtc().toIso8601String(),
      'records': store.expenses.length,
    };
    final data = await Isolate.run(() {
      final f = BackupCrypto.encryptSnapshot(bmk, header, plain);
      // Never upload a backup that doesn't open.
      final check = BackupCrypto.decryptSnapshot(bmk, f);
      if (check.plain.length != plain.length) throw const BackupAuthError('Backup check failed.');
      return f;
    });
    await cloud.upload(data, backupId: newId(), seq: seq, keyId: BackupCrypto.keyId(bmk));
    await prefs.setLastBackup(uid, DateTime.now(), data.length, seq);
    return data.length;
  }

  /// Daily automatic backup when the app is opened (only if backup is on).
  Future<void> backupIfDue(FinanceStore store, {SplitStore? split}) async {
    if (!prefs.backupOn(uid)) return;
    final last = prefs.lastBackup(uid);
    if (last != null && DateTime.now().difference(last) < const Duration(hours: 24)) return;
    try {
      await backupNow(store, split: split);
    } catch (_) {/* offline: try next time */}
  }

  Future<BackupListing?> find() async {
    final keys = await cloud.loadKeys();
    final info = await cloud.latest();
    if (keys == null || info == null) return null;
    return BackupListing(info, keys);
  }

  /// Opens the backup with the passphrase or recovery code, checks it
  /// belongs to this account, and returns its contents for a preview.
  Future<(SnapshotData, Uint8List)> open(BackupListing l, {String? passphrase, String? recoveryCode}) async {
    final keys = l.keys;
    final data = await cloud.download(l.info);
    final account = BackupCrypto.accountHash(uid);
    return Isolate.run(() {
      final bmk = recoveryCode != null
          ? BackupCrypto.unlockWithRecovery(keys, recoveryCode)
          : BackupCrypto.unlockWithPassphrase(keys, passphrase ?? '');
      final r = BackupCrypto.decryptSnapshot(bmk, data);
      if (r.header['account'] != account) throw const BackupAuthError('This backup belongs to a different account.');
      return (parseSnapshot(r.plain), bmk);
    });
  }

  /// Replaces this phone's data with an opened backup and keeps the key so
  /// later backups run silently.
  Future<void> restore(FinanceStore store, SnapshotData d, Uint8List bmk, int seq, {SplitStore? split}) async {
    await restoreSnapshot(store, d, split: split);
    await prefs.saveBackupKey(uid, bmk);
    await prefs.setBackupOn(uid, true);
    await prefs.setLastBackup(uid, DateTime.now(), 0, seq);
  }

  Future<void> changePassphrase(String newPassphrase) async {
    final bmk = await prefs.backupKey(uid);
    final keys = await cloud.loadKeys();
    if (bmk == null || keys == null) throw const BackupAuthError('Backup is not set up on this phone.');
    final updated = await Isolate.run(() => BackupCrypto.changePassphrase(keys, bmk, newPassphrase));
    await cloud.saveKeys(updated);
  }

  /// Turns backup off. With [deleteCloud] every backup file and key file is
  /// removed from the cloud as well.
  Future<void> turnOff({required bool deleteCloud}) async {
    if (deleteCloud) await cloud.deleteAll();
    await prefs.deleteBackupKey(uid);
    await prefs.setBackupOn(uid, false);
  }
}
