// Split bills: friends, groups, bills, settlements and history.
//
// All money is an integer number of paise (1/100 rupee), so shares always
// add up exactly to the bill. Everything is stored on the phone, encrypted
// with the same key as the rest of the app (see split_store.dart), and is
// part of the end-to-end encrypted backup.

/// The id of the phone's owner in every split.
const kMe = 'me';

/// Upper bound for one bill: ₹1 crore (avoids overflow and typos).
const kMaxBillPaise = 1000000000;

int _int(Object? v, [int def = 0]) => v is num && v.isFinite ? v.toInt() : def;
String _str(Object? v, [String def = '']) => v is String ? v : def;
Map<String, int> _intMap(Object? v) => {
      if (v is Map)
        for (final e in v.entries)
          if (e.key is String && e.value is num && (e.value as num).isFinite) e.key as String: (e.value as num).toInt(),
    };
List<String> _strList(Object? v) => [if (v is List) for (final x in v) if (x is String) x];

class Friend {
  const Friend({required this.id, required this.name, this.upi, this.phone, this.archived = false});
  final String id;
  final String name;
  final String? upi; // name@bank, for pay links
  final String? phone; // for WhatsApp / SMS requests
  final bool archived;

  bool get isMe => id == kMe;
  String get initial => name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();

  Friend copyWith({String? name, String? upi, String? phone, bool? archived, bool clearUpi = false, bool clearPhone = false}) => Friend(
        id: id,
        name: name ?? this.name,
        upi: clearUpi ? null : (upi ?? this.upi),
        phone: clearPhone ? null : (phone ?? this.phone),
        archived: archived ?? this.archived,
      );

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'upi': ?upi, 'phone': ?phone, if (archived) 'archived': true};
  static Friend fromJson(Map<String, dynamic> j) => Friend(
        id: _str(j['id']),
        name: _str(j['name'], 'Friend'),
        upi: j['upi'] is String ? j['upi'] as String : null,
        phone: j['phone'] is String ? j['phone'] as String : null,
        archived: j['archived'] == true,
      );
}

class SplitGroup {
  const SplitGroup({required this.id, required this.name, this.emoji = '👥', required this.members, this.simplify = true, this.archived = false});
  final String id;
  final String name;
  final String emoji;
  final List<String> members; // always includes kMe
  final bool simplify; // show minimum transfers instead of pairwise debts
  final bool archived;

  SplitGroup copyWith({String? name, String? emoji, List<String>? members, bool? simplify, bool? archived}) => SplitGroup(
        id: id,
        name: name ?? this.name,
        emoji: emoji ?? this.emoji,
        members: members ?? this.members,
        simplify: simplify ?? this.simplify,
        archived: archived ?? this.archived,
      );

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'emoji': emoji, 'members': members, 'simplify': simplify, if (archived) 'archived': true};
  static SplitGroup fromJson(Map<String, dynamic> j) => SplitGroup(
        id: _str(j['id']),
        name: _str(j['name'], 'Group'),
        emoji: _str(j['emoji'], '👥'),
        members: {kMe, ..._strList(j['members'])}.toList(),
        simplify: j['simplify'] != false,
        archived: j['archived'] == true,
      );
}

enum SplitMethod {
  equal('Equally'),
  items('By item'),
  exact('Exact'),
  percent('%'),
  shares('Shares'),
  adjust('Adjust');

  const SplitMethod(this.label);
  final String label;
  static SplitMethod parse(Object? v) => values.firstWhere((m) => m.name == v, orElse: () => equal);
}

class BillItem {
  const BillItem({required this.id, required this.name, this.qty = 1, required this.linePaise, required this.consumers, this.weights = const {}});
  final String id;
  final String name;
  final int qty;
  final int linePaise; // price × qty
  final List<String> consumers; // who had it
  final Map<String, int> weights; // optional, e.g. {rahul: 2, me: 1}

  BillItem copyWith({String? name, int? qty, int? linePaise, List<String>? consumers, Map<String, int>? weights}) => BillItem(
        id: id,
        name: name ?? this.name,
        qty: qty ?? this.qty,
        linePaise: linePaise ?? this.linePaise,
        consumers: consumers ?? this.consumers,
        weights: weights ?? this.weights,
      );

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'qty': qty, 'line': linePaise, 'who': consumers, if (weights.isNotEmpty) 'w': weights};
  static BillItem fromJson(Map<String, dynamic> j) => BillItem(
        id: _str(j['id']),
        name: _str(j['name'], 'Item'),
        qty: _int(j['qty'], 1).clamp(1, 999),
        linePaise: _int(j['line']).clamp(0, kMaxBillPaise),
        consumers: _strList(j['who']),
        weights: _intMap(j['w']),
      );
}

/// How tax, service, tip and discount are shared on an itemized bill.
enum ExtrasMode { proportional, equal }

class Bill {
  const Bill({
    required this.id,
    this.groupId,
    required this.title,
    required this.date,
    required this.totalPaise,
    required this.categoryId,
    required this.payers,
    required this.participants,
    this.method = SplitMethod.equal,
    this.values = const {},
    this.items = const [],
    this.taxPaise = 0,
    this.servicePaise = 0,
    this.tipPaise = 0,
    this.discountPaise = 0,
    this.extrasMode = ExtrasMode.proportional,
    this.owed = const {},
    this.notes = '',
    this.createdAt,
    this.updatedAt,
    this.deletedAt,
  });

  final String id;
  final String? groupId;
  final String title;
  final DateTime date;
  final int totalPaise;
  final String categoryId; // for my own share in the budget
  final Map<String, int> payers; // who paid how much
  final List<String> participants; // who shares the bill
  final SplitMethod method;

  /// Per-person input for exact (paise), percent (basis points: 100% =
  /// 10000), shares (weights) and adjust (± paise on top of an equal split).
  final Map<String, int> values;
  final List<BillItem> items;
  final int taxPaise, servicePaise, tipPaise, discountPaise;
  final ExtrasMode extrasMode;

  /// The computed result: what each person's share is, in paise.
  final Map<String, int> owed;
  final String notes;
  final DateTime? createdAt, updatedAt, deletedAt;

  bool get deleted => deletedAt != null;
  int get extrasPaise => taxPaise + servicePaise + tipPaise - discountPaise;
  int owedBy(String id) => owed[id] ?? 0;
  int paidBy(String id) => payers[id] ?? 0;
  Set<String> get people => {...participants, ...payers.keys};

  Bill copyWith({
    String? groupId,
    bool clearGroup = false,
    String? title,
    DateTime? date,
    int? totalPaise,
    String? categoryId,
    Map<String, int>? payers,
    List<String>? participants,
    SplitMethod? method,
    Map<String, int>? values,
    List<BillItem>? items,
    int? taxPaise,
    int? servicePaise,
    int? tipPaise,
    int? discountPaise,
    ExtrasMode? extrasMode,
    Map<String, int>? owed,
    String? notes,
    DateTime? updatedAt,
    DateTime? deletedAt,
    bool clearDeleted = false,
  }) =>
      Bill(
        id: id,
        groupId: clearGroup ? null : (groupId ?? this.groupId),
        title: title ?? this.title,
        date: date ?? this.date,
        totalPaise: totalPaise ?? this.totalPaise,
        categoryId: categoryId ?? this.categoryId,
        payers: payers ?? this.payers,
        participants: participants ?? this.participants,
        method: method ?? this.method,
        values: values ?? this.values,
        items: items ?? this.items,
        taxPaise: taxPaise ?? this.taxPaise,
        servicePaise: servicePaise ?? this.servicePaise,
        tipPaise: tipPaise ?? this.tipPaise,
        discountPaise: discountPaise ?? this.discountPaise,
        extrasMode: extrasMode ?? this.extrasMode,
        owed: owed ?? this.owed,
        notes: notes ?? this.notes,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        deletedAt: clearDeleted ? null : (deletedAt ?? this.deletedAt),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'group': ?groupId,
        'title': title,
        'date': date.toIso8601String().substring(0, 10),
        'total': totalPaise,
        'cat': categoryId,
        'payers': payers,
        'who': participants,
        'method': method.name,
        if (values.isNotEmpty) 'values': values,
        if (items.isNotEmpty) 'items': [for (final i in items) i.toJson()],
        if (taxPaise != 0) 'tax': taxPaise,
        if (servicePaise != 0) 'service': servicePaise,
        if (tipPaise != 0) 'tip': tipPaise,
        if (discountPaise != 0) 'discount': discountPaise,
        if (extrasMode != ExtrasMode.proportional) 'extras': extrasMode.name,
        'owed': owed,
        if (notes.isNotEmpty) 'notes': notes,
        'created': ?createdAt?.toIso8601String(),
        'updated': ?updatedAt?.toIso8601String(),
        'deleted': ?deletedAt?.toIso8601String(),
      };

  static Bill fromJson(Map<String, dynamic> j) => Bill(
        id: _str(j['id']),
        groupId: j['group'] is String ? j['group'] as String : null,
        title: _str(j['title'], 'Bill'),
        date: DateTime.tryParse(_str(j['date'])) ?? DateTime.now(),
        totalPaise: _int(j['total']).clamp(0, kMaxBillPaise),
        categoryId: _str(j['cat']),
        payers: _intMap(j['payers']),
        participants: _strList(j['who']),
        method: SplitMethod.parse(j['method']),
        values: _intMap(j['values']),
        items: [if (j['items'] is List) for (final i in j['items'] as List) if (i is Map) BillItem.fromJson(i.cast<String, dynamic>())],
        taxPaise: _int(j['tax']),
        servicePaise: _int(j['service']),
        tipPaise: _int(j['tip']),
        discountPaise: _int(j['discount']),
        extrasMode: j['extras'] == 'equal' ? ExtrasMode.equal : ExtrasMode.proportional,
        owed: _intMap(j['owed']),
        notes: _str(j['notes']),
        createdAt: DateTime.tryParse(_str(j['created'])),
        updatedAt: DateTime.tryParse(_str(j['updated'])),
        deletedAt: DateTime.tryParse(_str(j['deleted'])),
      );
}

enum SettleMethod {
  upi('UPI'),
  cash('Cash'),
  other('Other');

  const SettleMethod(this.label);
  final String label;
  static SettleMethod parse(Object? v) => values.firstWhere((m) => m.name == v, orElse: () => other);
}

/// Money that changed hands to clear a debt: [from] paid [to].
class Settlement {
  const Settlement({required this.id, this.groupId, required this.from, required this.to, required this.paise, required this.method, required this.at, this.ref});
  final String id;
  final String? groupId;
  final String from, to;
  final int paise;
  final SettleMethod method;
  final DateTime at;
  final String? ref; // UPI transaction reference we generated

  Map<String, dynamic> toJson() =>
      {'id': id, 'group': ?groupId, 'from': from, 'to': to, 'paise': paise, 'method': method.name, 'at': at.toIso8601String(), 'ref': ?ref};
  static Settlement fromJson(Map<String, dynamic> j) => Settlement(
        id: _str(j['id']),
        groupId: j['group'] is String ? j['group'] as String : null,
        from: _str(j['from']),
        to: _str(j['to']),
        paise: _int(j['paise']).clamp(0, kMaxBillPaise),
        method: SettleMethod.parse(j['method']),
        at: DateTime.tryParse(_str(j['at'])) ?? DateTime.now(),
        ref: j['ref'] is String ? j['ref'] as String : null,
      );
}

/// One line in the history timeline (append-only).
class SplitEvent {
  const SplitEvent({required this.id, required this.type, required this.text, required this.at, this.refId, this.groupId, this.people = const []});
  final String id;
  final String type; // bill_added, bill_edited, bill_deleted, bill_restored, settled, request_sent, group_created, member_added…
  final String text;
  final DateTime at;
  final String? refId;
  final String? groupId;
  final List<String> people;

  Map<String, dynamic> toJson() =>
      {'id': id, 'type': type, 'text': text, 'at': at.toIso8601String(), 'ref': ?refId, 'group': ?groupId, if (people.isNotEmpty) 'people': people};
  static SplitEvent fromJson(Map<String, dynamic> j) => SplitEvent(
        id: _str(j['id']),
        type: _str(j['type'], 'note'),
        text: _str(j['text']),
        at: DateTime.tryParse(_str(j['at'])) ?? DateTime.now(),
        refId: j['ref'] is String ? j['ref'] as String : null,
        groupId: j['group'] is String ? j['group'] as String : null,
        people: _strList(j['people']),
      );
}

/// A suggested or outstanding payment: [from] should pay [to].
class Transfer {
  const Transfer(this.from, this.to, this.paise);
  final String from, to;
  final int paise;
  @override
  String toString() => '$from→$to:$paise';
}

/// Validates a UPI id like name@okhdfc (NPCI virtual payment address).
bool isValidUpi(String v) => RegExp(r'^[\w.\-]{2,256}@[a-zA-Z]{2,64}$').hasMatch(v.trim());
