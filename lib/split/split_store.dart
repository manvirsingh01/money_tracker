import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/local_cipher.dart';
import '../data/seed.dart' show newId;
import '../models/models.dart';
import '../state/finance_store.dart';
import 'balances.dart';
import 'split_math.dart';
import 'split_models.dart';

/// Split bills, on the phone. Stored as one AES-GCM encrypted document per
/// account (same device key as the rest of the app) and included in the
/// encrypted backup.
///
/// My share of each bill becomes an ordinary expense (id `split_<billId>`)
/// so the budget shows what I actually consumed. Money I fronted for others
/// is a receivable here, never spending; paying back is never income.
class SplitStore extends ChangeNotifier {
  SplitStore(this._prefs, {required String namespace, LocalCipher? cipher, required this.finance, String? defaultName})
      : _key = 'mt.$namespace.split',
        // ignore: prefer_initializing_formals
        _cipher = cipher {
    if (defaultName != null && defaultName.trim().isNotEmpty) myName = defaultName.trim();
    _load();
  }

  final SharedPreferences _prefs;
  final String _key;
  final LocalCipher? _cipher;
  final FinanceStore finance;

  final List<Friend> _friends = [];
  final List<SplitGroup> _groups = [];
  final List<Bill> _bills = [];
  final List<Settlement> _settlements = [];
  final List<SplitEvent> _events = [];
  String myName = 'Me';
  String? myUpi;
  bool loadFailed = false;
  bool _disposed = false;

  static const undoDays = 30;
  static const maxEvents = 2000;

  // ------------------------------------------------------------ reading
  List<Friend> get friends => _friends.where((f) => !f.archived).toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  List<SplitGroup> get groups => _groups.where((g) => !g.archived).toList();
  List<SplitGroup> get archivedGroups => _groups.where((g) => g.archived).toList();
  List<Bill> get bills => _bills.where((b) => !b.deleted).toList()..sort((a, b) => b.date.compareTo(a.date));
  List<Bill> get deletedBills => _bills.where((b) => b.deleted).toList();
  List<Settlement> get settlements => List.unmodifiable(_settlements);
  List<SplitEvent> get events => _events.reversed.toList();
  bool get isEmpty => _bills.isEmpty && _friends.isEmpty && _groups.isEmpty;

  Friend friend(String id) => id == kMe
      ? Friend(id: kMe, name: myName, upi: myUpi)
      : _friends.firstWhere((f) => f.id == id, orElse: () => Friend(id: id, name: 'Someone'));
  String nameOf(String id) => id == kMe ? 'You' : friend(id).name;
  SplitGroup? group(String? id) => id == null ? null : _groups.where((g) => g.id == id).firstOrNull;
  Bill? bill(String id) => _bills.where((b) => b.id == id).firstOrNull;

  List<Bill> billsIn(String? groupId) => bills.where((b) => b.groupId == groupId).toList();
  List<Settlement> settlementsIn(String? groupId) => _settlements.where((s) => s.groupId == groupId).toList();

  /// What's still to be paid in a group (or among bills with no group).
  List<Transfer> outstanding(String? groupId) => transfersFor(
        billsIn(groupId),
        settlementsIn(groupId),
        simplify: group(groupId)?.simplify ?? false,
      );

  /// Pairwise payments the group would need without simplifying (for the
  /// "Instead of 7 payments → 3" card).
  int pairwiseCount(String? groupId) => pairwise(billsIn(groupId), settlementsIn(groupId)).length;

  /// Each friend: positive = owes me, negative = I owe them.
  Map<String, int> get balances => myBalances([
        outstanding(null),
        for (final g in _groups) outstanding(g.id),
      ]);

  int get toGet => balances.values.where((v) => v > 0).fold(0, (a, b) => a + b);
  int get toPay => balances.values.where((v) => v < 0).fold(0, (a, b) => a - b);

  /// My net in one group (positive = I get back).
  int groupNet(String? groupId) => nets(billsIn(groupId), settlementsIn(groupId))[kMe] ?? 0;

  /// The oldest unsettled bill with [friendId] (for "worried" Penny).
  int daysOpenWith(String friendId) {
    if ((balances[friendId] ?? 0) == 0) return 0;
    final shared = bills.where((b) => b.people.contains(friendId) && b.people.contains(kMe));
    if (shared.isEmpty) return 0;
    final last = _settlements.where((s) => {s.from, s.to}.containsAll([friendId, kMe])).map((s) => s.at);
    final since = [shared.map((b) => b.date).reduce((a, b) => a.isBefore(b) ? a : b), ...last].reduce((a, b) => a.isAfter(b) ? a : b);
    return DateTime.now().difference(since).inDays;
  }

  // ------------------------------------------------------------ friends
  Future<Friend> addFriend(String name, {String? upi, String? phone}) async {
    final clean = name.trim();
    final existing = _friends.where((f) => f.name.toLowerCase() == clean.toLowerCase() && !f.archived).firstOrNull;
    if (existing != null) return existing;
    final f = Friend(id: newId(), name: clean.isEmpty ? 'Friend' : clean, upi: upi, phone: phone);
    _friends.add(f);
    await _save();
    return f;
  }

  Future<void> updateFriend(Friend f) async {
    final i = _friends.indexWhere((x) => x.id == f.id);
    if (i >= 0) _friends[i] = f;
    await _save();
  }

  Future<void> setMe({String? name, String? upi}) async {
    if (name != null && name.trim().isNotEmpty) myName = name.trim();
    myUpi = upi == null || upi.trim().isEmpty ? null : upi.trim();
    await _save();
  }

  /// Finds a friend by a spoken/typed name ("rahul", "Rahul S", "me").
  Friend? findFriend(String name) {
    final n = name.trim().toLowerCase();
    if (n.isEmpty) return null;
    if (const {'me', 'i', 'myself', 'mine', 'you'}.contains(n)) return friend(kMe);
    final live = friends;
    return live.where((f) => f.name.toLowerCase() == n).firstOrNull ??
        live.where((f) => f.name.toLowerCase().split(' ').first == n).firstOrNull ??
        live.where((f) => f.name.toLowerCase().startsWith(n) && n.length >= 3).firstOrNull;
  }

  /// People I split with most often (for suggestions).
  List<Friend> get frequent {
    final count = <String, int>{};
    for (final b in bills.take(100)) {
      for (final id in b.people) {
        if (id != kMe) count[id] = (count[id] ?? 0) + 1;
      }
    }
    final ids = count.keys.toList()..sort((a, b) => count[b]!.compareTo(count[a]!));
    return [for (final id in ids) if (_friends.any((f) => f.id == id && !f.archived)) friend(id), ...friends.where((f) => !count.containsKey(f.id))];
  }

  // ------------------------------------------------------------- groups
  Future<SplitGroup> addGroup(String name, String emoji, List<String> members) async {
    final g = SplitGroup(id: newId(), name: name.trim().isEmpty ? 'Group' : name.trim(), emoji: emoji, members: {kMe, ...members}.toList());
    _groups.add(g);
    _log('group_created', 'Created ${g.emoji} ${g.name} with ${members.length} ${members.length == 1 ? 'friend' : 'friends'}', refId: g.id, groupId: g.id, people: members);
    await _save();
    return g;
  }

  Future<void> updateGroup(SplitGroup g) async {
    final i = _groups.indexWhere((x) => x.id == g.id);
    if (i < 0) return;
    final added = g.members.where((m) => !_groups[i].members.contains(m)).toList();
    _groups[i] = g;
    if (added.isNotEmpty) _log('member_added', 'Added ${added.map(nameOf).join(', ')} to ${g.name}', groupId: g.id, people: added);
    await _save();
  }

  // -------------------------------------------------------------- bills
  /// Computes shares, saves the bill, logs it and updates my expense.
  /// Throws [SplitError] if the split doesn't add up.
  Future<Bill> saveBill(Bill draft) async {
    final now = DateTime.now();
    final old = bill(draft.id);
    final b = settleShares(draft).copyWith(updatedAt: now);
    final i = _bills.indexWhere((x) => x.id == b.id);
    if (i >= 0) {
      _bills[i] = b;
      final diffs = [
        for (final id in {...b.owed.keys, ...?old?.owed.keys})
          if (id != kMe && (b.owedBy(id) - (old?.owedBy(id) ?? 0)) != 0) '${nameOf(id)} ${_signed(b.owedBy(id) - (old?.owedBy(id) ?? 0))}',
      ];
      _log('bill_edited', 'Edited ${b.title}${diffs.isEmpty ? '' : ': ${diffs.join(', ')}'}', refId: b.id, groupId: b.groupId, people: b.people.toList(), amount: b.totalPaise);
    } else {
      _bills.add(b);
      _log('bill_added', '${b.title}: ${_rs(b.totalPaise)}, paid by ${b.payers.keys.map(nameOf).join(' & ')}',
          refId: b.id, groupId: b.groupId, people: b.people.toList(), amount: b.totalPaise);
    }
    await _save();
    await _linkExpense(b);
    return b;
  }

  /// Soft delete: can be undone for 30 days from History.
  Future<void> deleteBill(String id) async {
    final i = _bills.indexWhere((b) => b.id == id);
    if (i < 0) return;
    final b = _bills[i] = _bills[i].copyWith(deletedAt: DateTime.now());
    _log('bill_deleted', 'Deleted ${b.title} (${_rs(b.totalPaise)})', refId: id, groupId: b.groupId, people: b.people.toList());
    await _save();
    await _linkExpense(b);
  }

  Future<void> restoreBill(String id) async {
    final i = _bills.indexWhere((b) => b.id == id);
    if (i < 0) return;
    final b = _bills[i] = _bills[i].copyWith(clearDeleted: true);
    _log('bill_restored', 'Restored ${b.title}', refId: id, groupId: b.groupId, people: b.people.toList());
    await _save();
    await _linkExpense(b);
  }

  /// Keeps "my share" in the personal budget in step with the bill.
  Future<void> _linkExpense(Bill b) async {
    final id = 'split_${b.id}';
    final mine = b.deleted ? 0 : b.owedBy(kMe);
    final existing = finance.expenses.where((e) => e.id == id).firstOrNull;
    if (mine <= 0) {
      if (existing != null) await finance.deleteExpense(existing);
      return;
    }
    final cat = finance.categories.where((c) => c.id == b.categoryId).firstOrNull ?? finance.categories.firstOrNull;
    if (cat == null) return;
    final mode = existing?.paymentModeId ?? finance.paymentModes.firstOrNull?.id ?? '';
    await finance.saveExpense(Expense(
      id: id,
      date: b.date,
      description: 'Split: ${b.title}',
      categoryId: cat.id,
      amount: mine / 100,
      paymentModeId: mode,
      type: cat.type,
      notes: 'My share of ${_rs(b.totalPaise)}${b.groupId == null ? '' : ' · ${group(b.groupId)?.name ?? ''}'}',
      createdAt: existing?.createdAt ?? DateTime.now(),
      sourceRef: 'split:${b.id}',
    ));
  }

  // -------------------------------------------------------- settlements
  Future<Settlement> settle({required String from, required String to, required int paise, String? groupId, SettleMethod method = SettleMethod.cash, String? ref}) async {
    if (paise <= 0 || paise > kMaxBillPaise) throw const SplitError('Enter an amount.');
    final s = Settlement(id: newId(), groupId: groupId, from: from, to: to, paise: paise, method: method, at: DateTime.now(), ref: ref);
    _settlements.add(s);
    _log('settled', '${nameOf(from)} paid ${from == kMe ? nameOf(to) : (to == kMe ? 'you' : nameOf(to))} ${_rs(paise)} by ${method.label}',
        refId: s.id, groupId: groupId, people: [from, to], amount: paise);
    await _save();
    return s;
  }

  Future<void> undoSettlement(String id) async {
    final s = _settlements.where((x) => x.id == id).firstOrNull;
    if (s == null) return;
    _settlements.remove(s);
    _log('settle_undone', 'Undid ${nameOf(s.from)} → ${nameOf(s.to)} ${_rs(s.paise)}', groupId: s.groupId, people: [s.from, s.to]);
    await _save();
  }

  Future<void> logRequest(String friendId, int paise, String channel) async {
    _log('request_sent', 'Asked ${nameOf(friendId)} for ${_rs(paise)} via $channel', people: [friendId], amount: paise);
    await _save();
  }

  // ------------------------------------------------------------ history
  void _log(String type, String text, {String? refId, String? groupId, List<String> people = const [], int? amount}) {
    _events.add(SplitEvent(id: newId(), type: type, text: text, at: DateTime.now(), refId: refId, groupId: groupId, people: people));
    if (_events.length > maxEvents) _events.removeRange(0, _events.length - maxEvents);
  }

  /// Bills, items, shares and settlements as CSV (for export).
  String toCsv() {
    String q(Object? v) => '"${'$v'.replaceAll('"', '""').replaceAll(RegExp(r'^[=+\-@]'), "'")}"';
    final b = StringBuffer('type,date,title,group,person,paid,share,method\n');
    for (final x in bills) {
      for (final id in x.people) {
        b.writeln([
          'bill', x.date.toIso8601String().substring(0, 10), q(x.title), q(group(x.groupId)?.name ?? ''), q(nameOf(id)),
          (x.paidBy(id) / 100).toStringAsFixed(2), (x.owedBy(id) / 100).toStringAsFixed(2), x.method.name,
        ].join(','));
      }
    }
    for (final s in _settlements) {
      b.writeln(['settlement', s.at.toIso8601String().substring(0, 10), q('${nameOf(s.from)} → ${nameOf(s.to)}'), q(group(s.groupId)?.name ?? ''),
        q(nameOf(s.from)), (s.paise / 100).toStringAsFixed(2), '0.00', s.method.name].join(','));
    }
    return b.toString();
  }

  // -------------------------------------------------------- persistence
  Map<String, Object?> toJson() => {
        'v': 1,
        'me': {'name': myName, 'upi': ?myUpi},
        'friends': [for (final f in _friends) f.toJson()],
        'groups': [for (final g in _groups) g.toJson()],
        'bills': [for (final b in _bills) b.toJson()],
        'settlements': [for (final s in _settlements) s.toJson()],
        'events': [for (final e in _events) e.toJson()],
      };

  void _fromJson(Map<String, dynamic> j) {
    List<T> list<T>(String k, T Function(Map<String, dynamic>) f) => [
          if (j[k] is List)
            for (final x in j[k] as List)
              if (x is Map)
                ...(() {
                  try {
                    return [f(x.cast<String, dynamic>())];
                  } catch (_) {
                    return <T>[];
                  }
                })(),
        ];
    final me = j['me'];
    if (me is Map) {
      myName = me['name'] is String && (me['name'] as String).isNotEmpty ? me['name'] as String : 'Me';
      myUpi = me['upi'] is String ? me['upi'] as String : null;
    }
    _friends
      ..clear()
      ..addAll(list('friends', Friend.fromJson).where((f) => f.id.isNotEmpty && f.id != kMe));
    _groups
      ..clear()
      ..addAll(list('groups', SplitGroup.fromJson));
    final cutoff = DateTime.now().subtract(const Duration(days: undoDays));
    _bills
      ..clear()
      ..addAll(list('bills', Bill.fromJson).where((b) => b.deletedAt == null || b.deletedAt!.isAfter(cutoff)));
    _settlements
      ..clear()
      ..addAll(list('settlements', Settlement.fromJson).where((s) => s.paise > 0));
    _events
      ..clear()
      ..addAll(list('events', SplitEvent.fromJson));
  }

  void _load() {
    final raw = _prefs.getString(_key);
    if (raw == null) return;
    try {
      final text = LocalCipher.isEncrypted(raw) ? _cipher!.decrypt(raw) : raw;
      final j = jsonDecode(text);
      if (j is Map) _fromJson(j.cast<String, dynamic>());
    } catch (_) {
      loadFailed = true; // keep the stored value untouched
    }
  }

  /// Replaces everything (restore from backup).
  Future<void> restore(Map<String, dynamic>? j) async {
    _friends.clear();
    _groups.clear();
    _bills.clear();
    _settlements.clear();
    _events.clear();
    if (j != null) _fromJson(j);
    loadFailed = false;
    await _save();
  }

  Future<void> _save() async {
    if (_disposed) return;
    notifyListeners();
    if (loadFailed) return; // never overwrite data we couldn't read
    final text = jsonEncode(toJson());
    await _prefs.setString(_key, _cipher == null ? text : _cipher.encrypt(text));
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

String _rs(int paise) {
  final r = paise ~/ 100, p = paise % 100;
  final s = r.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d\d)+\d$)'), (m) => '${m[1]},');
  return '₹$s${p == 0 ? '' : '.${p.toString().padLeft(2, '0')}'}';
}

String _signed(int paise) => paise > 0 ? '+${_rs(paise)}' : '−${_rs(-paise)}';

/// Formats paise for display (₹1,23,456 or ₹612.50).
String rupees(int paise, {String symbol = '₹'}) => _rs(paise).replaceFirst('₹', symbol);
