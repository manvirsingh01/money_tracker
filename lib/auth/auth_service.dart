import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import '../data/local_repository.dart';

/// Who is using the app right now.
sealed class AppUser {
  const AppUser();
  String get displayName;
  String? get email => null;
  String? get photoUrl => null;
  String get storageKey;

  /// Where this person's data lives on the phone (always local and
  /// encrypted; the cloud only ever holds an end-to-end encrypted backup).
  String get localNamespace;
}

class GoogleUser extends AppUser {
  const GoogleUser(this.user);
  final User user;
  @override
  String get displayName => user.displayName ?? user.email ?? 'You';
  @override
  String? get email => user.email;
  @override
  String? get photoUrl => user.photoURL;
  @override
  String get storageKey => user.uid;
  @override
  String get localNamespace => 'u_${user.uid.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '')}';
}

class GuestUser extends AppUser {
  const GuestUser();
  @override
  String get displayName => 'Guest';
  @override
  String get storageKey => 'guest';
  @override
  String get localNamespace => 'guest';
}

/// Google Sign-In (google_sign_in 7.x) -> Firebase Auth.
class AuthService extends ChangeNotifier {
  AuthService({required this.firebaseReady, required this.prefs});

  final SharedPreferences prefs;
  static const _guestKey = 'mt.guestMode';

  /// False when Firebase isn't configured yet; then only guest mode works.
  final bool firebaseReady;

  AppUser? _user;
  AppUser? get user => _user;

  bool _busy = false;
  bool get busy => _busy;

  bool _initialized = false;
  bool get initialized => _initialized;

  StreamSubscription<User?>? _sub;

  Future<void> init() async {
    if (firebaseReady) {
      try {
        await GoogleSignIn.instance.initialize(
          clientId: kGoogleIosClientId.isEmpty ? null : kGoogleIosClientId,
          serverClientId: kGoogleServerClientId.isEmpty ? null : kGoogleServerClientId,
        );
      } catch (e) {
        debugPrint('GoogleSignIn.initialize failed: $e');
      }
      final current = FirebaseAuth.instance.currentUser;
      if (current != null) _user = GoogleUser(current);
      _sub = FirebaseAuth.instance.authStateChanges().listen((u) {
        if (u != null) {
          _user = GoogleUser(u);
        } else if (_user is GoogleUser) {
          _user = null;
        }
        notifyListeners();
      });
    }
    if (_user == null && (prefs.getBool(_guestKey) ?? false)) _user = const GuestUser();
    _initialized = true;
    notifyListeners();
  }

  /// Shows the Google account picker and signs into Firebase with the result.
  /// Returns an error message, or null on success / user cancel.
  Future<String?> signInWithGoogle() async {
    if (!firebaseReady) {
      return 'Firebase is not configured yet. Add google-services.json / GoogleService-Info.plist (see README).';
    }
    _busy = true;
    notifyListeners();
    try {
      final account = await GoogleSignIn.instance.authenticate();
      final idToken = account.authentication.idToken;
      final credential = GoogleAuthProvider.credential(idToken: idToken);
      final result = await FirebaseAuth.instance.signInWithCredential(credential);
      final wasGuest = _user is GuestUser;
      final google = GoogleUser(result.user!);
      // A guest who signs in (to turn on backup) keeps their data.
      if (wasGuest) await LocalRepository.moveNamespace(prefs, 'guest', google.localNamespace);
      _user = google;
      await prefs.remove(_guestKey);
      return null;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return null;
      return 'Google sign-in failed: ${e.description ?? e.code.name}';
    } on FirebaseAuthException catch (e) {
      return 'Firebase sign-in failed: ${e.message ?? e.code}';
    } catch (e) {
      return 'Sign-in failed: $e';
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// Rebuilds listeners after a change outside sign-in (e.g. data moved).
  void refresh() => notifyListeners();

  void continueAsGuest() {
    prefs.setBool(_guestKey, true);
    _user = const GuestUser();
    notifyListeners();
  }

  /// Signs out. With [eraseGuestData] every record of this account on this
  /// device is deleted, so the next person to use the phone starts empty
  /// (security audit #9).
  Future<void> signOut({bool eraseGuestData = false}) async {
    final ns = _user?.localNamespace;
    if (eraseGuestData && ns != null) await LocalRepository.wipe(prefs, namespace: ns);
    if (_user is GoogleUser) {
      await FirebaseAuth.instance.signOut();
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {}
    }
    await prefs.remove(_guestKey);
    _user = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
