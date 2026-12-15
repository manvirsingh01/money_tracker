import 'package:material_ui/material_ui.dart';

/// What the tab screens need from the shell: the theme toggle (with its
/// circular reveal), the expense that was just added (it pops in), and
/// whether the save celebration is showing.
class ShellScope extends InheritedWidget {
  const ShellScope({
    super.key,
    required super.child,
    required this.toggleTheme,
    required this.lastAddedId,
    required this.celebrating,
  });

  final VoidCallback toggleTheme;
  final String? lastAddedId;
  final bool celebrating;

  static ShellScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellScope>() ??
      ShellScope(toggleTheme: () {}, lastAddedId: null, celebrating: false, child: const SizedBox());

  @override
  bool updateShouldNotify(ShellScope old) => old.lastAddedId != lastAddedId || old.celebrating != celebrating;
}
