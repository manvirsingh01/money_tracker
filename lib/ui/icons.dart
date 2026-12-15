import 'package:material_ui/material_ui.dart';

/// Icons users can pick for categories / payment modes. Stored by key so the
/// icon font can still be tree-shaken.
abstract final class AppIcons {
  static const Map<String, IconData> all = {
    'category': Icons.category_rounded,
    'home': Icons.home_rounded,
    'savings': Icons.savings_rounded,
    'fitness': Icons.fitness_center_rounded,
    'gift': Icons.card_giftcard_rounded,
    'celebration': Icons.celebration_rounded,
    'food': Icons.restaurant_rounded,
    'coffee': Icons.local_cafe_rounded,
    'grocery': Icons.local_grocery_store_rounded,
    'transport': Icons.directions_car_rounded,
    'flight': Icons.flight_rounded,
    'shopping': Icons.shopping_bag_rounded,
    'health': Icons.favorite_rounded,
    'medical': Icons.medical_services_rounded,
    'education': Icons.school_rounded,
    'book': Icons.menu_book_rounded,
    'movie': Icons.movie_rounded,
    'music': Icons.music_note_rounded,
    'game': Icons.sports_esports_rounded,
    'pet': Icons.pets_rounded,
    'kids': Icons.child_care_rounded,
    'bills': Icons.receipt_long_rounded,
    'phone': Icons.smartphone_rounded,
    'wifi': Icons.wifi_rounded,
    'power': Icons.bolt_rounded,
    'invest': Icons.trending_up_rounded,
    'work': Icons.work_rounded,
    'credit_card': Icons.credit_card_rounded,
    'card': Icons.payment_rounded,
    'qr': Icons.qr_code_2_rounded,
    'cash': Icons.payments_rounded,
    'bank': Icons.account_balance_rounded,
    'wallet': Icons.account_balance_wallet_rounded,
  };

  static IconData of(String key) => all[key] ?? Icons.category_rounded;
}

/// Colour swatches offered in the editors.
const List<int> kSwatches = [
  0xFF4F6BED, 0xFF1B9C6B, 0xFFE8862A, 0xFFD6457A, 0xFF8E4FD6, 0xFFB3261E,
  0xFF0061A4, 0xFF5B3CC4, 0xFF2E7D32, 0xFF00696E, 0xFF7D5260, 0xFF9A6700,
  0xFF006874, 0xFF8B5000, 0xFF3A6A1E, 0xFF6750A4,
];
