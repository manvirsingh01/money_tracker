import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../state/finance_store.dart';

/// A newer release found on GitHub.
class AppUpdate {
  const AppUpdate({required this.version, required this.notes, required this.downloadUrl, required this.pageUrl});
  final String version; // e.g. 1.0.1
  final String notes; // release description
  final String? downloadUrl; // APK asset for this phone's CPU, if attached
  final String pageUrl; // the release page on github.com
}

/// Checks GitHub Releases of [kGithubRepo] for a newer version than the one
/// installed. Android only: iOS apps can't be updated outside the App Store.
class UpdateService {
  static const _skipKey = 'update.skippedVersion';

  static bool get enabled => kGithubRepo.isNotEmpty && Platform.isAndroid;

  /// Returns the latest release if it is newer than the installed app, else null.
  /// Never throws: no network, rate limits etc. just mean "no update".
  static Future<AppUpdate?> check({bool ignoreSkipped = false}) async {
    if (!enabled) return null;
    try {
      final installed = (await PackageInfo.fromPlatform()).version;
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      final req = await client.getUrl(Uri.parse('https://api.github.com/repos/$kGithubRepo/releases/latest'));
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      req.headers.set(HttpHeaders.userAgentHeader, 'money-tracker-app');
      final res = await req.close().timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) {
        client.close();
        return null;
      }
      final json = jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>;
      client.close();

      final latest = _clean(json['tag_name'] as String? ?? '');
      if (latest.isEmpty || compareVersions(latest, installed) <= 0) return null;
      if (!ignoreSkipped) {
        final prefs = await SharedPreferences.getInstance();
        if (prefs.getString(_skipKey) == latest) return null;
      }

      final apks = ((json['assets'] as List?) ?? const [])
          .cast<Map<String, dynamic>>()
          .where((a) => (a['name'] as String? ?? '').toLowerCase().endsWith('.apk'))
          .toList();
      // Prefer the split APK built for this phone's CPU, then a universal one.
      final abi = _abiName();
      Map<String, dynamic>? pick;
      for (final a in apks) {
        if (abi != null && (a['name'] as String).contains(abi)) pick = a;
      }
      pick ??= apks.where((a) => !RegExp(r'arm64-v8a|armeabi-v7a|x86_64').hasMatch(a['name'] as String)).firstOrNull;
      pick ??= apks.firstOrNull;

      return AppUpdate(
        version: latest,
        notes: (json['body'] as String? ?? '').trim(),
        downloadUrl: trustedDownload(pick?['browser_download_url']),
        pageUrl: trustedPage(json['html_url']),
      );
    } catch (_) {
      return null;
    }
  }

  /// Release notes of the GitHub release tagged `v<version>`, or null if offline / missing.
  static Future<({String title, String notes})?> notesFor(String version) async {
    if (kGithubRepo.isEmpty) return null;
    try {
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      final req = await client.getUrl(Uri.parse('https://api.github.com/repos/$kGithubRepo/releases/tags/v$version'));
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      req.headers.set(HttpHeaders.userAgentHeader, 'money-tracker-app');
      final res = await req.close().timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) {
        client.close();
        return null;
      }
      final json = jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>;
      client.close();
      return (title: (json['name'] as String?)?.trim() ?? 'v$version', notes: (json['body'] as String? ?? '').trim());
    } catch (_) {
      return null;
    }
  }

  static const _seenKey = 'update.lastSeenVersion';

  static Future<void> markSeen() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(_seenKey) == null) {
      await prefs.setString(_seenKey, (await PackageInfo.fromPlatform()).version);
    }
  }

  /// After the app was updated, shows "What's new" once for the new version.
  /// [existingUser] tells a first install (no screen) from an update of a
  /// version that predates this feature (show it).
  static Future<void> showWhatsNewIfUpdated(BuildContext context, {required bool existingUser}) async {
    final prefs = await SharedPreferences.getInstance();
    final current = (await PackageInfo.fromPlatform()).version;
    final seen = prefs.getString(_seenKey);
    final updated = seen == null ? existingUser : compareVersions(current, seen) > 0;
    if (!updated) {
      if (seen == null) await prefs.setString(_seenKey, current);
      return;
    }
    final r = await notesFor(current);
    if (r == null || !context.mounted) return; // offline: try again next start
    await prefs.setString(_seenKey, current);
    if (context.mounted) await showWhatsNew(context, version: current, title: r.title, notes: r.notes);
  }

  static Future<void> skip(String version) async =>
      (await SharedPreferences.getInstance()).setString(_skipKey, version);

  /// Opens the APK link; the browser downloads it and Android offers to install.
  static Future<void> download(AppUpdate u) =>
      launchUrl(Uri.parse(trustedDownload(u.downloadUrl) ?? trustedPage(u.pageUrl)), mode: LaunchMode.externalApplication);

  /// Only APK links from this repo's own GitHub releases are ever opened
  /// (security audit #8). A tampered API response pointing elsewhere is
  /// ignored and the release page is opened instead. Android also refuses to
  /// install an update that isn't signed with Penny's release key.
  static String? trustedDownload(Object? url) {
    if (url is! String) return null;
    final u = Uri.tryParse(url);
    if (u == null || u.scheme != 'https' || u.host != 'github.com' || u.userInfo.isNotEmpty || u.hasPort) return null;
    final prefix = '/$kGithubRepo/releases/download/';
    if (!u.path.startsWith(prefix) || u.path.contains('..') || !u.path.toLowerCase().endsWith('.apk')) return null;
    return u.toString();
  }

  static String trustedPage(Object? url) {
    final fallback = 'https://github.com/$kGithubRepo/releases/latest';
    if (url is! String) return fallback;
    final u = Uri.tryParse(url);
    if (u == null || u.scheme != 'https' || u.host != 'github.com' || u.userInfo.isNotEmpty || u.hasPort) return fallback;
    if (!u.path.startsWith('/$kGithubRepo/releases') || u.path.contains('..')) return fallback;
    return u.toString();
  }

  static String _clean(String tag) => tag.trim().replaceFirst(RegExp(r'^[vV]'), '').split('+').first;

  static String? _abiName() => switch (Abi.current()) {
        Abi.androidArm64 => 'arm64-v8a',
        Abi.androidArm => 'armeabi-v7a',
        Abi.androidX64 => 'x86_64',
        _ => null,
      };
}

/// Compares dotted versions numerically: 1.0.10 > 1.0.9. Returns <0, 0 or >0.
int compareVersions(String a, String b) {
  List<int> parts(String v) => v.split('.').map((p) => int.tryParse(RegExp(r'^\d+').stringMatch(p) ?? '') ?? 0).toList();
  final x = parts(a), y = parts(b);
  for (var i = 0; i < (x.length > y.length ? x.length : y.length); i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d;
  }
  return 0;
}

/// Shows the "Update available" dialog for [u].
Future<void> showUpdateDialog(BuildContext context, AppUpdate u) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.system_update_rounded),
      title: Text('Update available · v${u.version}'),
      content: SingleChildScrollView(
        child: Text(u.notes.isEmpty ? 'A new version of Penny is ready to install.' : u.notes),
      ),
      actions: [
        TextButton(
          onPressed: () {
            UpdateService.skip(u.version);
            Navigator.pop(ctx);
          },
          child: const Text('Skip'),
        ),
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Later')),
        FilledButton(
          onPressed: () {
            Navigator.pop(ctx);
            UpdateService.download(u);
          },
          child: const Text('Update'),
        ),
      ],
    ),
  );
}

/// Full-height sheet listing what changed in [version]. GitHub release notes
/// are Markdown: `- item` lines become bullets, `## Heading` lines headings.
Future<void> showWhatsNew(BuildContext context, {required String version, required String title, required String notes}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      final t = Theme.of(ctx).textTheme;
      String plain(String l) => l.replaceAll('**', '').replaceAll('__', '').replaceAll('`', '').trim();
      final lines = notes.split(RegExp(r'\r?\n')).map((l) => l.trimRight()).where((l) => l.trim().isNotEmpty);
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: .75,
        minChildSize: .4,
        maxChildSize: 1,
        builder: (ctx, scroll) => Column(children: [
          Expanded(
            child: ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(24, 0, 24, 16), children: [
              Row(children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(18)),
                  child: Icon(Icons.auto_awesome_rounded, color: cs.onPrimaryContainer, size: 30),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text("What's new", style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                    Text('Updated to v$version', style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
                  ]),
                ),
              ]),
              const SizedBox(height: 20),
              if (title.isNotEmpty && title != 'v$version')
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(title, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                ),
              if (notes.isEmpty) Text('Bug fixes and improvements.', style: t.bodyLarge),
              for (final l in lines)
                if (RegExp(r'^\s*[-*•]\s+').hasMatch(l))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Icon(Icons.check_circle_rounded, size: 20, color: cs.primary),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: Text(plain(l.replaceFirst(RegExp(r'^\s*[-*•]\s+'), '')), style: t.bodyLarge)),
                    ]),
                  )
                else if (l.startsWith('#'))
                  Padding(
                    padding: const EdgeInsets.only(top: 8, bottom: 10),
                    child: Text(plain(l.replaceFirst(RegExp(r'^#+\s*'), '')),
                        style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(plain(l), style: t.bodyLarge?.copyWith(color: cs.onSurfaceVariant)),
                  ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Got it')),
            ),
          ),
        ]),
      );
    },
  );
}

/// Wrap the signed-in app with this: it checks for an update once, a moment
/// after start, and shows the dialog if there is one.
class UpdateGate extends StatefulWidget {
  const UpdateGate({super.key, required this.child});
  final Widget child;

  @override
  State<UpdateGate> createState() => _UpdateGateState();
}

class _UpdateGateState extends State<UpdateGate> {
  @override
  void initState() {
    super.initState();
    if (UpdateService.enabled) {
      Future.delayed(const Duration(seconds: 2), () async {
        if (!mounted) return;
        final store = context.read<FinanceStore>();
        // Cloud data can take a moment to arrive; wait up to ~15 s for it.
        for (var i = 0; i < 30 && !store.ready && mounted; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
        if (!mounted || !store.ready) return;
        // Users from v1.0.0 (before the setup screen existed) have expenses but no "onboarded" flag.
        final existing = store.settings.onboarded || store.expenses.isNotEmpty;
        if (existing) {
          await UpdateService.showWhatsNewIfUpdated(context, existingUser: store.expenses.isNotEmpty);
        } else {
          // First run (setup screen showing): remember this version as seen.
          await UpdateService.markSeen();
        }
        if (!mounted) return;
        final u = await UpdateService.check();
        if (u != null && mounted) await showUpdateDialog(context, u);
      });
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
