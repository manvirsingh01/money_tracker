import 'dart:async';

import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../ui/design/penny.dart';
import '../ui/design/tokens.dart';
import 'security_prefs.dart';

/// Screenshot blocking (Android FLAG_SECURE): also blanks the app in the
/// recent-apps screen.
abstract final class PrivacyScreen {
  static const _ch = MethodChannel('money_tracker/security');
  static Future<void> apply(bool secure) async {
    try {
      await _ch.invokeMethod<void>('setSecure', {'secure': secure});
    } catch (_) {/* not on Android */}
  }
}

/// Unlock with fingerprint, face or the phone's screen lock (PIN, pattern,
/// password). Penny never sees or stores the PIN: the system checks it.
abstract final class DeviceAuth {
  static final _auth = LocalAuthentication();

  static Future<bool> available() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  static Future<bool> unlock(String reason) async {
    try {
      return await _auth.authenticate(localizedReason: reason, persistAcrossBackgrounding: true);
    } catch (_) {
      return false;
    }
  }
}

/// Covers the app until the owner unlocks it: on start and after the app
/// was in the background longer than the auto-lock time.
class AppLockGate extends StatefulWidget {
  const AppLockGate({super.key, required this.child});
  final Widget child;

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  late final SecurityPrefs _sec = context.read<SecurityPrefs>();
  late bool _locked = _sec.appLock;
  DateTime? _hiddenAt;
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sec.addListener(_onPrefs);
    PrivacyScreen.apply(_sec.blockScreenshots);
    if (_locked) WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
  }

  void _onPrefs() => PrivacyScreen.apply(_sec.blockScreenshots);

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sec.removeListener(_onPrefs);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_asking) return; // the system unlock prompt itself pauses the app
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _hiddenAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final away = _hiddenAt == null ? Duration.zero : DateTime.now().difference(_hiddenAt!);
      _hiddenAt = null;
      if (_sec.appLock && !_locked && away.inSeconds >= _sec.lockAfter) {
        setState(() => _locked = true);
        _unlock();
      }
    }
  }

  Future<void> _unlock() async {
    if (_asking || !mounted) return;
    _asking = true;
    final ok = await DeviceAuth.unlock('Unlock Penny');
    _asking = false;
    _hiddenAt = null;
    if (ok && mounted) setState(() => _locked = false);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      // Keep the app alive underneath but unreachable while locked.
      Offstage(offstage: _locked, child: TickerMode(enabled: !_locked, child: widget.child)),
      if (_locked) _LockScreen(onUnlock: _unlock),
    ]);
  }
}

class _LockScreen extends StatelessWidget {
  const _LockScreen({required this.onUnlock});
  final VoidCallback onUnlock;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    return Scaffold(
      backgroundColor: t.bg,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Penny(mood: PennyMood.sleepy, size: 120),
              const SizedBox(height: 20),
              Text('Penny is locked', style: MtText.title(t.ink), textAlign: TextAlign.center),
              const SizedBox(height: 8),
              Text('Unlock with your fingerprint, face or phone PIN.', style: MtText.bodyLarge(t.muted), textAlign: TextAlign.center),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: onUnlock,
                icon: const Icon(Icons.lock_open_rounded),
                label: const Text('Unlock'),
                style: FilledButton.styleFrom(minimumSize: const Size(200, 52)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
