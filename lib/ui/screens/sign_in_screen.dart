import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../auth/auth_service.dart';
import '../design/motion.dart';
import '../design/penny.dart';
import '../design/tokens.dart';
import '../widgets/common.dart';

/// Welcome (§5.1): Penny cheering, "Hi, I'm Penny.", Google or guest.
class SignInScreen extends StatelessWidget {
  const SignInScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    final t = context.mt;

    Future<void> google() async {
      final err = await context.read<AuthService>().signInWithGoogle();
      if (err != null && context.mounted) toast(context, err);
    }

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
              child: Column(children: [
                const Spacer(),
                const Pop(delay: Duration(milliseconds: 100), child: Penny(mood: PennyMood.cheer, size: 230)),
                const SizedBox(height: 18),
                Rise(
                  delay: const Duration(milliseconds: 250),
                  child: Text("Hi, I'm Penny.", style: MtText.welcome(t.ink), textAlign: TextAlign.center),
                ),
                const SizedBox(height: 10),
                Rise(
                  delay: const Duration(milliseconds: 330),
                  child: Text(
                    'I split your salary into Needs, Wants and Savings, and cheer you on as you stick to it.',
                    style: MtText.bodyLarge(t.muted),
                    textAlign: TextAlign.center,
                  ),
                ),
                const Spacer(),
                Rise(
                  delay: const Duration(milliseconds: 420),
                  child: MtPress(
                    semanticLabel: 'Continue with Google',
                    onTap: auth.busy ? null : google,
                    child: Container(
                      height: 58,
                      decoration: BoxDecoration(color: t.ink, borderRadius: BorderRadius.circular(29)),
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        if (auth.busy)
                          SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: t.bg))
                        else
                          const _GoogleG(),
                        const SizedBox(width: 12),
                        Text('Continue with Google', style: MtText.button(t.bg).copyWith(fontWeight: FontWeight.w800)),
                      ]),
                    ),
                  ),
                ),
                if (!auth.firebaseReady)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text('Google sign-in needs Firebase setup (see README).',
                        style: MtText.subtitle(t.coral), textAlign: TextAlign.center),
                  ),
                const SizedBox(height: 6),
                Rise(
                  delay: const Duration(milliseconds: 480),
                  child: TextButton(
                    onPressed: auth.busy ? null : auth.continueAsGuest,
                    style: TextButton.styleFrom(foregroundColor: t.ink, minimumSize: const Size.fromHeight(52)),
                    child: Text('Start without an account', style: MtText.label(t.ink)),
                  ),
                ),
                Text('Either way, your data stays on this phone, encrypted. Google is only used for an '
                    'end-to-end encrypted backup, so you can move to a new phone.',
                    style: MtText.subtitle(t.muted), textAlign: TextAlign.center),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _GoogleG extends StatelessWidget {
  const _GoogleG();
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 26,
      height: 26,
      decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
      alignment: Alignment.center,
      child: const Text('G', style: TextStyle(color: Color(0xFF4285F4), fontWeight: FontWeight.w900, fontSize: 16)),
    );
  }
}
