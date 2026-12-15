import 'dart:async';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../data/firestore_repository.dart';
import '../data/local_repository.dart';
import '../models/models.dart';

/// Where an encrypted backup lives: the user's own Firestore tree, readable
/// only by them (see firestore.rules). The server only ever stores:
///
///   users/{uid}/backup/keys           wrapped backup key + Argon2 salt
///   users/{uid}/backup/latest         backup id, size, date, sequence
///   users/{uid}/backupChunks/{id_i}   the encrypted file in ≤700 KB parts
///
/// Without the passphrase or recovery code none of it can be read, by
/// Google, Firebase, the developer or anyone who gets into the account.
class CloudBackupStore {
  CloudBackupStore(this.uid, {FirebaseFirestore? db}) : _db = db ?? FirebaseFirestore.instance;

  final String uid;
  final FirebaseFirestore _db;
  static const chunkSize = 700 * 1024;
  static const _timeout = Duration(seconds: 60);

  DocumentReference<Map<String, dynamic>> get _user => _db.collection('users').doc(uid);
  DocumentReference<Map<String, dynamic>> get _keys => _user.collection('backup').doc('keys');
  DocumentReference<Map<String, dynamic>> get _latest => _user.collection('backup').doc('latest');
  CollectionReference<Map<String, dynamic>> get _chunks => _user.collection('backupChunks');

  Future<Map<String, Object?>?> loadKeys() async {
    final d = await _keys.get(const GetOptions(source: Source.server)).timeout(_timeout);
    return d.data()?.cast<String, Object?>();
  }

  Future<void> saveKeys(Map<String, Object?> keys) => _keys.set(keys).timeout(_timeout);

  Future<Map<String, Object?>?> latest() async {
    final d = await _latest.get(const GetOptions(source: Source.server)).timeout(_timeout);
    return d.data()?.cast<String, Object?>();
  }

  /// Uploads all parts first, then points `latest` at them, then removes the
  /// previous backup: an interrupted upload never replaces a good backup.
  Future<void> upload(Uint8List data, {required String backupId, required int seq, required String keyId}) async {
    final previous = (await latest())?['backupId'];
    final parts = (data.length / chunkSize).ceil();
    for (var i = 0; i < parts; i++) {
      final part = Uint8List.sublistView(data, i * chunkSize, ((i + 1) * chunkSize).clamp(0, data.length));
      await _chunks.doc('${backupId}_$i').set({'b': backupId, 'i': i, 'd': Blob(part)}).timeout(_timeout);
    }
    await _latest.set({
      'backupId': backupId,
      'parts': parts,
      'size': data.length,
      'seq': seq,
      'keyId': keyId,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    }).timeout(_timeout);
    if (previous is String && previous != backupId) await _deleteParts(previous);
  }

  Future<Uint8List> download(Map<String, Object?> info) async {
    final id = info['backupId'];
    final parts = info['parts'];
    if (id is! String || parts is! int || parts < 1 || parts > 200) throw const FormatException('Backup listing is damaged.');
    final out = BytesBuilder(copy: false);
    for (var i = 0; i < parts; i++) {
      final d = await _chunks.doc('${id}_$i').get(const GetOptions(source: Source.server)).timeout(_timeout);
      final bytes = d.data()?['d'];
      if (bytes is! Blob) throw const FormatException('Backup is incomplete.');
      out.add(bytes.bytes);
    }
    return out.toBytes();
  }

  Future<void> _deleteParts(String backupId) async {
    final snap = await _chunks.where('b', isEqualTo: backupId).get().timeout(_timeout);
    for (final d in snap.docs) {
      await d.reference.delete();
    }
  }

  /// Removes every backup file and the key file.
  Future<void> deleteAll() async {
    final snap = await _chunks.get().timeout(_timeout);
    for (final d in snap.docs) {
      await d.reference.delete();
    }
    await _latest.delete();
    await _keys.delete();
  }
}

/// Versions before 1.4 kept signed-in users' data readable in Firestore.
/// This moves it onto the phone (encrypted) once, and can delete the
/// cloud copy afterwards.
abstract final class LegacyCloud {
  static Future<void> moveToDevice(String uid, LocalRepository local) async {
    final cloud = FirestoreRepository(uid);
    const t = Duration(seconds: 30);
    final cats = await cloud.watchCategories().first.timeout(t);
    if (cats.isEmpty) return; // nothing was ever stored in the cloud
    final modes = await cloud.watchPaymentModes().first.timeout(t);
    final plans = await cloud.watchYearPlans().first.timeout(t);
    final settings = await cloud.watchSettings().first.timeout(t);
    final expenses = await cloud.watchExpenses().first.timeout(t);
    for (final c in cats) {
      await local.upsertCategory(c);
    }
    for (final m in modes) {
      await local.upsertPaymentMode(m);
    }
    for (final p in plans) {
      await local.upsertYearPlan(p);
    }
    await local.addExpenses(expenses);
    await local.saveSettings(settings.isValid ? settings : const AppSettings());
  }

  /// True if readable (pre-1.4) data is still in this account's cloud tree.
  static Future<bool> exists(String uid) async {
    final db = FirebaseFirestore.instance;
    final user = db.collection('users').doc(uid);
    final c = await user.collection('categories').limit(1).get(const GetOptions(source: Source.server));
    final e = await user.collection('expenses').limit(1).get(const GetOptions(source: Source.server));
    final u = await user.get(const GetOptions(source: Source.server));
    return c.docs.isNotEmpty || e.docs.isNotEmpty || (u.data()?['settings'] != null);
  }

  /// Deletes the readable cloud copy (the encrypted backup is untouched).
  static Future<void> delete(String uid) async {
    final db = FirebaseFirestore.instance;
    final user = db.collection('users').doc(uid);
    for (final name in ['expenses', 'categories', 'paymentModes', 'yearPlans']) {
      while (true) {
        final snap = await user.collection(name).limit(400).get(const GetOptions(source: Source.server));
        if (snap.docs.isEmpty) break;
        final batch = db.batch();
        for (final d in snap.docs) {
          batch.delete(d.reference);
        }
        await batch.commit();
      }
    }
    await user.delete();
  }
}
