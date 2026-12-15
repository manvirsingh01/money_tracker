import 'package:flutter/foundation.dart';

/// Navigation + selected period, shared between tabs.
class UiState extends ChangeNotifier {
  int tab = 0;
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);

  void goTo(int t) {
    tab = t;
    notifyListeners();
  }

  void setMonth(DateTime m) {
    month = DateTime(m.year, m.month);
    notifyListeners();
  }
}
