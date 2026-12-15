import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Settings that belong to this phone, not to the data: app lock, screenshot
/// blocking and backup bookkeeping. They are never backed up or restored, so
/// a backup can't switch off another phone's lock.
class SecurityPrefs extends ChangeNotifier {
  SecurityPrefs(this._prefs, {FlutterSecureStorage? storage}) : _storage = storage ?? const FlutterSecureStorage();

  final SharedPreferences _prefs;
  final FlutterSecureStorage _storage;
  static const _p = 'mt.sec.';

  bool get appLock => _prefs.getBool('${_p}appLock') ?? false;
  set appLock(bool v) => _set('appLock', v);

  /// Seconds in the background before the lock comes back (0 = at once).
  int get lockAfter => _prefs.getInt('${_p}lockAfter') ?? 60;
  set lockAfter(int v) {
    _prefs.setInt('${_p}lockAfter', v);
    notifyListeners();
  }

  /// Blocks screenshots and hides the app in the recent-apps screen.
  bool get blockScreenshots => _prefs.getBool('${_p}blockShots') ?? true;
  set blockScreenshots(bool v) => _set('blockShots', v);

  bool backupOn(String uid) => _prefs.getBool('${_p}backup.$uid') ?? false;
  Future<void> setBackupOn(String uid, bool v) async {
    await _prefs.setBool('${_p}backup.$uid', v);
    notifyListeners();
  }

  DateTime? lastBackup(String uid) => DateTime.tryParse(_prefs.getString('${_p}lastBackup.$uid') ?? '');
  int lastBackupBytes(String uid) => _prefs.getInt('${_p}lastBackupBytes.$uid') ?? 0;
  Future<void> setLastBackup(String uid, DateTime at, int bytes, int seq) async {
    await _prefs.setString('${_p}lastBackup.$uid', at.toIso8601String());
    await _prefs.setInt('${_p}lastBackupBytes.$uid', bytes);
    await _prefs.setInt('${_p}seq.$uid', seq);
    notifyListeners();
  }

  /// Highest backup number seen on this phone: restoring an older one is
  /// flagged (rollback protection).
  int seq(String uid) => _prefs.getInt('${_p}seq.$uid') ?? 0;

  /// The legacy (pre-1.4) Firestore copy has been moved onto this phone.
  bool migrated(String uid) => _prefs.getBool('${_p}migrated.$uid') ?? false;
  Future<void> setMigrated(String uid) => _prefs.setBool('${_p}migrated.$uid', true);

  void _set(String k, bool v) {
    _prefs.setBool('$_p$k', v);
    notifyListeners();
  }

  // ---------------------------------------------------- backup master key
  // Kept in Android Keystore / iOS Keychain ("this device only"), so daily
  // backups run without asking for the passphrase.
  String _bmkName(String uid) => 'penny.backupKey.v1.$uid';

  Future<Uint8List?> backupKey(String uid) async {
    try {
      final v = await _storage.read(key: _bmkName(uid));
      if (v == null) return null;
      final k = base64Decode(v);
      return k.length == 32 ? k : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveBackupKey(String uid, Uint8List key) => _storage.write(key: _bmkName(uid), value: base64Encode(key));
  Future<void> deleteBackupKey(String uid) => _storage.delete(key: _bmkName(uid));
}
