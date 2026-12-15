import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../auth/auth_service.dart';
import '../../secure/app_lock.dart';
import '../../secure/backup_crypto.dart';
import '../../secure/backup_service.dart';
import '../../secure/cloud_backup.dart';
import '../../secure/security_prefs.dart';
import '../../split/split_store.dart';
import '../../state/finance_store.dart';
import '../design/tokens.dart';
import '../format.dart';
import '../widgets/common.dart';

/// Privacy & security: where data lives, app lock, screenshots and the
/// end-to-end encrypted backup.
class SecurityScreen extends StatefulWidget {
  const SecurityScreen({super.key});

  @override
  State<SecurityScreen> createState() => _SecurityScreenState();
}

class _SecurityScreenState extends State<SecurityScreen> {
  bool _busy = false;
  bool? _legacy; // readable pre-1.4 copy still in the cloud?
  bool? _lockAvailable;

  @override
  void initState() {
    super.initState();
    DeviceAuth.available().then((v) => mounted ? setState(() => _lockAvailable = v) : null);
    final user = context.read<AuthService>().user;
    if (user is GoogleUser) {
      LegacyCloud.exists(user.storageKey).then((v) => mounted ? setState(() => _legacy = v) : null, onError: (_) {});
    }
  }

  Future<void> _guard(Future<void> Function() f) async {
    setState(() => _busy = true);
    try {
      await f();
    } on BackupAuthError catch (e) {
      if (mounted) toast(context, e.message);
    } catch (e) {
      if (mounted) toast(context, 'Something went wrong. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final sec = context.watch<SecurityPrefs>();
    final auth = context.watch<AuthService>();
    final user = auth.user;
    final google = user is GoogleUser ? user : null;

    Widget section(String title) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 8),
          child: Semantics(header: true, child: Text(title, style: MtText.section(t.ink))),
        );

    return Scaffold(
      backgroundColor: t.bg,
      appBar: AppBar(backgroundColor: t.bg, surfaceTintColor: Colors.transparent, title: const Text('Privacy & security')),
      body: AbsorbPointer(
        absorbing: _busy,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(padding: const EdgeInsets.only(bottom: 40), children: [
              if (_busy) const LinearProgressIndicator(),
              _InfoCard(
                icon: Icons.phone_android_rounded,
                color: t.save,
                title: 'Your data stays on this phone',
                body: 'Expenses, plans and settings are stored only here, encrypted with AES-256. '
                    'The key is kept in the phone\'s secure hardware (Android Keystore). Ask Penny runs on the phone too.',
              ),
              section('Lock'),
              SwitchListTile(
                value: sec.appLock,
                title: const Text('App lock'),
                subtitle: Text(_lockAvailable == false
                    ? 'Set a screen lock on your phone first.'
                    : 'Fingerprint, face or your phone PIN to open Penny.'),
                onChanged: _lockAvailable == false
                    ? null
                    : (v) async {
                        // Prove it's the owner before turning it on or off.
                        if (await DeviceAuth.unlock(v ? 'Turn on app lock' : 'Turn off app lock')) sec.appLock = v;
                      },
              ),
              if (sec.appLock)
                ListTile(
                  title: const Text('Lock again after'),
                  trailing: DropdownButton<int>(
                    value: sec.lockAfter,
                    underline: const SizedBox.shrink(),
                    items: const [
                      DropdownMenuItem(value: 0, child: Text('Immediately')),
                      DropdownMenuItem(value: 60, child: Text('1 minute')),
                      DropdownMenuItem(value: 300, child: Text('5 minutes')),
                      DropdownMenuItem(value: 900, child: Text('15 minutes')),
                    ],
                    onChanged: (v) => sec.lockAfter = v ?? 60,
                  ),
                ),
              SwitchListTile(
                value: sec.blockScreenshots,
                title: const Text('Block screenshots'),
                subtitle: const Text('Also hides Penny in the recent-apps screen.'),
                onChanged: (v) => sec.blockScreenshots = v,
              ),
              section('Encrypted backup'),
              if (google == null)
                _InfoCard(
                  icon: Icons.cloud_off_rounded,
                  color: t.want,
                  title: 'Not backed up',
                  body: 'If you lose or change this phone, your data can\'t be recovered. Sign in with Google to turn on '
                      'end-to-end encrypted backup. Your data comes with you.',
                  action: FilledButton(
                    onPressed: auth.busy
                        ? null
                        : () async {
                            final err = await context.read<AuthService>().signInWithGoogle();
                            if (err != null && context.mounted) toast(context, err);
                          },
                    child: const Text('Sign in with Google'),
                  ),
                )
              else
                _BackupSection(uid: google.storageKey, guard: _guard),
              if (google != null && _legacy == true) ...[
                section('Old cloud copy'),
                _InfoCard(
                  icon: Icons.warning_amber_rounded,
                  color: t.coral,
                  title: 'A readable copy is still in the cloud',
                  body: 'Versions before 1.4 stored your data unencrypted in your account. It is now on this phone. '
                      'Delete the old copy so only the encrypted backup remains.',
                  action: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: t.coral),
                    onPressed: () async {
                      final ok = await confirm(context,
                          title: 'Delete the old cloud copy?',
                          message: 'This removes the unencrypted data from the cloud. Your data on this phone and any encrypted backup are kept.',
                          action: 'Delete');
                      if (!ok) return;
                      await _guard(() async {
                        await LegacyCloud.delete(google.storageKey);
                        if (!context.mounted) return;
                        setState(() => _legacy = false);
                        toast(context, 'Old cloud copy deleted.');
                      });
                    },
                    child: const Text('Delete old copy'),
                  ),
                ),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

class _BackupSection extends StatelessWidget {
  const _BackupSection({required this.uid, required this.guard});
  final String uid;
  final Future<void> Function(Future<void> Function()) guard;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final sec = context.watch<SecurityPrefs>();
    final svc = BackupService(uid: uid, prefs: sec);
    final on = sec.backupOn(uid);
    final last = sec.lastBackup(uid);

    if (!on) {
      return _InfoCard(
        icon: Icons.lock_rounded,
        color: t.accent,
        title: 'End-to-end encrypted backup',
        body: 'Your data is encrypted on this phone before upload, with a passphrase only you know. '
            'Google, Firebase and the developer see only scrambled bytes. Use it to move to a new phone.',
        action: Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => BackupSetupScreen(uid: uid))),
            child: const Text('Turn on backup'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RestoreScreen(uid: uid))),
            child: const Text('Restore'),
          ),
        ]),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ListTile(
        leading: Icon(Icons.verified_user_rounded, color: t.save),
        title: const Text('Backup is on · end-to-end encrypted'),
        subtitle: Text(last == null
            ? 'Not backed up yet'
            : 'Last backup: ${relativeDay(last)} ${TimeOfDay.fromDateTime(last).format(context)}'
                '${sec.lastBackupBytes(uid) > 0 ? ' · ${(sec.lastBackupBytes(uid) / 1024).ceil()} KB' : ''}. Runs daily when you open Penny.'),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(
            icon: const Icon(Icons.cloud_upload_outlined),
            onPressed: () => guard(() async {
              final n = await svc.backupNow(context.read<FinanceStore>(), split: context.read<SplitStore>());
              if (context.mounted) toast(context, 'Backed up · ${(n / 1024).ceil()} KB · encrypted');
            }),
            label: const Text('Back up now'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RestoreScreen(uid: uid))),
            child: const Text('Restore'),
          ),
          OutlinedButton(
            onPressed: () async {
              final p = await _askNewPassphrase(context);
              if (p == null) return;
              await guard(() async {
                await svc.changePassphrase(p);
                if (context.mounted) toast(context, 'Passphrase changed. Your recovery code still works.');
              });
            },
            child: const Text('Change passphrase'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: t.coral),
            onPressed: () async {
              final choice = await showDialog<String>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Turn off backup?'),
                  content: const Text('Keep the encrypted backups in the cloud, or delete them? Without a backup, '
                      'data on this phone can\'t be recovered if the phone is lost.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                    TextButton(onPressed: () => Navigator.pop(ctx, 'delete'), child: const Text('Delete backups')),
                    TextButton(onPressed: () => Navigator.pop(ctx, 'keep'), child: const Text('Keep backups')),
                  ],
                ),
              );
              if (choice == null) return;
              await guard(() => svc.turnOff(deleteCloud: choice == 'delete'));
            },
            child: const Text('Turn off'),
          ),
        ]),
      ),
    ]);
  }
}

Future<String?> _askNewPassphrase(BuildContext context) => Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const _PassphraseScreen(title: 'New passphrase')),
    );

// ------------------------------------------------------------ setup wizard

/// Turn on backup: 1 passphrase · 2 recovery code · 3 first backup.
class BackupSetupScreen extends StatefulWidget {
  const BackupSetupScreen({super.key, required this.uid});
  final String uid;

  @override
  State<BackupSetupScreen> createState() => _BackupSetupScreenState();
}

class _BackupSetupScreenState extends State<BackupSetupScreen> {
  ({Uint8List bmk, String recoveryCode, Map<String, Object?> keys})? _keys;
  bool _saved = false;
  bool _busy = false;

  Future<void> _create(String passphrase) async {
    setState(() => _busy = true);
    final k = await BackupService.createKeys(passphrase);
    if (mounted) {
      setState(() {
        _keys = k;
        _busy = false;
      });
    }
  }

  Future<void> _finish() async {
    final k = _keys;
    if (k == null) return;
    setState(() => _busy = true);
    try {
      final svc = BackupService(uid: widget.uid, prefs: context.read<SecurityPrefs>());
      final n = await svc.finishSetup(context.read<FinanceStore>(), k, split: context.read<SplitStore>());
      if (!mounted) return;
      toast(context, 'Backed up · ${(n / 1024).ceil()} KB · encrypted');
      Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        toast(context, "Couldn't upload. Check your connection and try again.");
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final k = _keys;
    if (k == null) {
      return _PassphraseScreen(
        title: 'Create a backup passphrase',
        intro: 'This passphrase encrypts your backup on this phone. Nobody else has it, not even Penny\'s developer, '
            'so nobody can open your backup without it.',
        busy: _busy,
        onDone: _create,
      );
    }
    return Scaffold(
      backgroundColor: t.bg,
      appBar: AppBar(backgroundColor: t.bg, title: const Text('Save your recovery code')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(padding: const EdgeInsets.all(24), children: [
            Text(
              'If you forget your passphrase, this code is the only other way into your backup. '
              'Write it down or keep it in a password manager. If you lose both, nobody can recover your backup.',
              style: MtText.bodyLarge(t.ink),
            ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: t.accent, width: 1.5)),
              child: SelectableText(
                k.recoveryCode.replaceAll('-', ' '),
                style: MtText.keypad(t.ink).copyWith(fontFamily: 'monospace', letterSpacing: 1.5, height: 1.6),
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: k.recoveryCode));
                toast(context, 'Copied. Paste it into your password manager, then clear the clipboard.');
              },
              icon: const Icon(Icons.copy_rounded),
              label: const Text('Copy'),
            ),
            CheckboxListTile(
              value: _saved,
              onChanged: (v) => setState(() => _saved = v ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text("I've saved my recovery code somewhere safe"),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _saved && !_busy ? _finish : null,
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
              child: _busy
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                  : const Text('Turn on backup'),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Asks for a passphrase twice with a strength hint.
class _PassphraseScreen extends StatefulWidget {
  const _PassphraseScreen({required this.title, this.intro, this.onDone, this.busy = false});
  final String title;
  final String? intro;
  final Future<void> Function(String)? onDone;
  final bool busy;

  @override
  State<_PassphraseScreen> createState() => _PassphraseScreenState();
}

class _PassphraseScreenState extends State<_PassphraseScreen> {
  final _a = TextEditingController();
  final _b = TextEditingController();
  bool _show = false;

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  static String? problem(String p) {
    if (p.length < 12) return 'Use at least 12 characters. A few random words work well.';
    if (RegExp(r'^(.)\1+$').hasMatch(p)) return 'Too easy to guess.';
    const common = ['password', '123456', 'qwerty', 'penny', 'letmein', 'iloveyou'];
    if (common.any((c) => p.toLowerCase().contains(c)) && p.length < 16) return 'Too easy to guess.';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final err = _a.text.isEmpty ? null : problem(_a.text);
    final match = _b.text.isEmpty || _a.text == _b.text;
    final ok = _a.text.isNotEmpty && err == null && _a.text == _b.text;
    return Scaffold(
      backgroundColor: t.bg,
      appBar: AppBar(backgroundColor: t.bg, title: Text(widget.title)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(padding: const EdgeInsets.all(24), children: [
            if (widget.intro != null) ...[Text(widget.intro!, style: MtText.bodyLarge(t.ink)), const SizedBox(height: 20)],
            TextField(
              controller: _a,
              obscureText: !_show,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: TextInputType.visiblePassword,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Passphrase',
                errorText: err,
                suffixIcon: IconButton(
                  tooltip: _show ? 'Hide' : 'Show',
                  icon: Icon(_show ? Icons.visibility_off_rounded : Icons.visibility_rounded),
                  onPressed: () => setState(() => _show = !_show),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _b,
              obscureText: !_show,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: TextInputType.visiblePassword,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: 'Type it again', errorText: match ? null : "Doesn't match"),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: ok && !widget.busy
                  ? () async {
                      if (widget.onDone != null) {
                        await widget.onDone!(_a.text);
                      } else {
                        Navigator.pop(context, _a.text);
                      }
                    }
                  : null,
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
              child: widget.busy
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                  : const Text('Continue'),
            ),
          ]),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ restore

/// Restore from the encrypted backup with the passphrase or recovery code.
class RestoreScreen extends StatefulWidget {
  const RestoreScreen({super.key, required this.uid});
  final String uid;

  @override
  State<RestoreScreen> createState() => _RestoreScreenState();
}

class _RestoreScreenState extends State<RestoreScreen> {
  final _secret = TextEditingController();
  BackupListing? _listing;
  bool _loading = true;
  bool _busy = false;
  bool _useCode = false;
  int _fails = 0;
  DateTime? _waitUntil;

  late final BackupService _svc = BackupService(uid: widget.uid, prefs: context.read<SecurityPrefs>());

  @override
  void initState() {
    super.initState();
    _svc.find().then((l) {
      if (mounted) {
        setState(() {
          _listing = l;
          _loading = false;
        });
      }
    }, onError: (_) {
      if (mounted) setState(() => _loading = false);
    });
  }

  @override
  void dispose() {
    _secret.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    final l = _listing;
    if (l == null) return;
    final wait = _waitUntil;
    if (wait != null && DateTime.now().isBefore(wait)) {
      toast(context, 'Too many tries. Wait ${wait.difference(DateTime.now()).inSeconds + 1} s.');
      return;
    }
    setState(() => _busy = true);
    try {
      final (snap, bmk) = await _svc.open(l,
          passphrase: _useCode ? null : _secret.text, recoveryCode: _useCode ? _secret.text : null);
      if (!mounted) return;
      final sec = context.read<SecurityPrefs>();
      final older = l.seq < sec.seq(widget.uid);
      final ok = await confirm(
        context,
        title: 'Restore this backup?',
        message: '${snap.summary}.${older ? '\n\nThis backup is older than one this phone has seen.' : ''}\n\n'
            'Everything currently on this phone will be replaced.',
        action: 'Restore',
      );
      if (!ok || !mounted) return;
      await _svc.restore(context.read<FinanceStore>(), snap, bmk, l.seq, split: context.read<SplitStore>());
      if (!mounted) return;
      toast(context, 'Restored ${snap.summary}.');
      Navigator.of(context).popUntil((r) => r.isFirst);
    } on BackupAuthError catch (e) {
      _fails++;
      if (_fails >= 5) _waitUntil = DateTime.now().add(Duration(seconds: 30 * (1 << (_fails - 5).clamp(0, 6))));
      if (mounted) toast(context, e.message);
    } catch (_) {
      if (mounted) toast(context, "Couldn't download the backup. Check your connection.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final l = _listing;
    return Scaffold(
      backgroundColor: t.bg,
      appBar: AppBar(backgroundColor: t.bg, title: const Text('Restore backup')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : l == null
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text('No encrypted backup was found for this account.', style: MtText.bodyLarge(t.muted), textAlign: TextAlign.center),
                    )
                  : ListView(padding: const EdgeInsets.all(24), children: [
                      _InfoCard(
                        icon: Icons.cloud_done_rounded,
                        color: t.save,
                        title: 'Encrypted backup found',
                        body: '${l.createdAt == null ? '' : 'Made ${relativeDay(l.createdAt!)}'} · ${(l.size / 1024).ceil()} KB. '
                            'It opens only with your passphrase or recovery code.',
                      ),
                      const SizedBox(height: 16),
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(value: false, label: Text('Passphrase')),
                          ButtonSegment(value: true, label: Text('Recovery code')),
                        ],
                        selected: {_useCode},
                        onSelectionChanged: (v) => setState(() {
                          _useCode = v.first;
                          _secret.clear();
                        }),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _secret,
                        obscureText: !_useCode,
                        autocorrect: false,
                        enableSuggestions: false,
                        keyboardType: TextInputType.visiblePassword,
                        textCapitalization: _useCode ? TextCapitalization.characters : TextCapitalization.none,
                        decoration: InputDecoration(labelText: _useCode ? 'Recovery code' : 'Backup passphrase'),
                        onSubmitted: (_) => _open(),
                      ),
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: _busy ? null : _open,
                        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                        child: _busy
                            ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                            : const Text('Unlock & restore'),
                      ),
                    ]),
        ),
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.icon, required this.color, required this.title, required this.body, this.action});
  final IconData icon;
  final Color color;
  final String title, body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(20)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, color: color),
          const SizedBox(width: 10),
          Expanded(child: Text(title, style: MtText.rowTitle(t.ink))),
        ]),
        const SizedBox(height: 8),
        Text(body, style: MtText.body(t.muted)),
        if (action != null) ...[const SizedBox(height: 12), action!],
      ]),
    );
  }
}
