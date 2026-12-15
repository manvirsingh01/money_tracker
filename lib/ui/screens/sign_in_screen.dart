import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../auth/auth_service.dart';
import '../theme.dart';
import '../widgets/common.dart';

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(seconds: 24))..repeat();

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  Future<void> _google() async {
    final err = await context.read<AuthService>().signInWithGoogle();
    if (err != null && mounted) toast(context, err);
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final ios = isCupertino(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                children: [
                  const Spacer(),
                  // Rotating expressive "cookie" shape behind the logo.
                  SizedBox(
                    width: 200,
                    height: 200,
                    child: Stack(alignment: Alignment.center, children: [
                      RotationTransition(
                        turns: _spin,
                        child: Container(
                          width: 190,
                          height: 190,
                          decoration: ShapeDecoration(
                            color: cs.primaryContainer,
                            shape: const StarBorder(points: 12, innerRadiusRatio: .86, pointRounding: .6, valleyRounding: .4),
                          ),
                        ),
                      ),
                      Container(
                        width: 108,
                        height: 108,
                        decoration: BoxDecoration(color: cs.primary, borderRadius: BorderRadius.circular(36)),
                        child: Icon(Icons.account_balance_wallet_rounded, size: 56, color: cs.onPrimary),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 36),
                  Text('Money Tracker',
                      style: t.displaySmall?.copyWith(fontWeight: FontWeight.w900, letterSpacing: -1),
                      textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  Text(
                    'Track every rupee with the 50 · 30 · 20 rule.\nNeeds, wants and savings - at a glance.',
                    style: t.bodyLarge?.copyWith(color: cs.onSurfaceVariant),
                    textAlign: TextAlign.center,
                  ),
                  const Spacer(),
                  SizedBox(
                    width: double.infinity,
                    height: 60,
                    child: FilledButton.icon(
                      onPressed: auth.busy ? null : _google,
                      icon: auth.busy
                          ? SizedBox(width: 24, height: 24, child: ios ? const CircularProgressIndicator.adaptive() : const LoadingIndicator())
                          : const _GoogleG(),
                      label: const Text('Continue with Google', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                    ),
                  ),
                  if (!auth.firebaseReady)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        'Google sign-in needs Firebase setup (see README).',
                        style: t.bodySmall?.copyWith(color: cs.error),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: OutlinedButton(
                      onPressed: auth.busy ? null : auth.continueAsGuest,
                      child: const Text('Use without an account', style: TextStyle(fontSize: 16)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text('Guest data stays on this device only.', style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                ],
              ),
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
