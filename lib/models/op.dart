// lib/models/op.dart
//
// Core Op model for the Mandi app.
// Represents a single immutable operation/event that drives inventory, money flow and reports.
//
// Examples of op types:
// - BUY       : purchase from a supplier (adds inventory lots)
// - SELL      : sale to a retailer (removes inventory)
// - PAYMENT   : money paid to supplier or received from buyer (ties to related ops)
// - COMMISSION: commission paid to an intermediary (ties to related ops)
// - REVERSAL  : logical undo of an earlier op (references relatedOpId)

import 'dart:convert';

enum OpType { BUY, SELL, PAYMENT, COMMISSION, REVERSAL }

OpType opTypeFromString(String s) {
  switch (s.toUpperCase()) {
    case 'BUY':
      return OpType.BUY;
    case 'SELL':
      return OpType.SELL;
    case 'PAYMENT':
      return OpType.PAYMENT;
    case 'COMMISSION':
      return OpType.COMMISSION;
    case 'REVERSAL':
      return OpType.REVERSAL;
    default:
      throw ArgumentError('Unknown OpType: $s');
  }
}

String opTypeToString(OpType t) => t.toString().split('.').last;

/// The canonical Op model.
/// Keep it lightweight and serialisable for both SQLite and Firestore.
class Op {
  final String opId; // uuid
  final String day; // yyyy-MM-dd (primary partition)
  final OpType type;

  // produce details (optional for PAYMENT, COMMISSION)
  final String? produceId;
  final String? produceName;

  // quantity in the chosen unit (e.g. 3 crates)
  final double? quantity;
  final String? unit; // e.g. 'kg', 'crate'
  final double? unitMultiplier; // e.g. crate = 15.0 means 1 crate == 15 kg

  // pricing (unitPrice is price per base unit, e.g. per kg)
  // For SELL ops this is price locked for the day for this produce.
  final double? unitPrice; // price per base unit (kg)
  final double? total; // derived, but stored for immutability / auditing

  // parties
  final String? buyerId; // retailer (SELL)
  final String? supplierId; // supplier (BUY)
  final String? agentId; // seller/field agent (optional)

  // flags and bookkeeping
  final bool isCredit; // if true, money hasn't been paid by recipient on this op
  final int timestamp; // epoch ms
  final String? note;
  final String? relatedOpId; // link to referenced op (payment->sell, reversal->op)
  final bool synced; // client-side flag tracked locally (0/1 in sqlite)

  const Op({
    required this.opId,
    required this.day,
    required this.type,
    this.produceId,
    this.produceName,
    this.quantity,
    this.unit,
    this.unitMultiplier,
    this.unitPrice,
    this.total,
    this.buyerId,
    this.supplierId,
    this.agentId,
    this.isCredit = false,
    required this.timestamp,
    this.note,
    this.relatedOpId,
    this.synced = false,
  });

  /// Convenience: compute total from quantity * unitMultiplier * unitPrice.
  /// Returns null if any required field is missing.
  double? computeTotal() {
    if (quantity == null || unitMultiplier == null || unitPrice == null) return null;
    return quantity! * unitMultiplier! * unitPrice!;
  }

  /// Canonical conversion to base unit (kg) for inventory math.
  /// Returns null if quantity or unitMultiplier missing.
  double? quantityInBaseUnit() {
    if (quantity == null || unitMultiplier == null) return null;
    return quantity! * unitMultiplier!;
  }

  /// Copy with useful defaults for easy mutations in code (useful for tests).
  Op copyWith({
    String? opId,
    String? day,
    OpType? type,
    String? produceId,
    String? produceName,
    double? quantity,
    String? unit,
    double? unitMultiplier,
    double? unitPrice,
    double? total,
    String? buyerId,
    String? supplierId,
    String? agentId,
    bool? isCredit,
    int? timestamp,
    String? note,
    String? relatedOpId,
    bool? synced,
  }) {
    return Op(
      opId: opId ?? this.opId,
      day: day ?? this.day,
      type: type ?? this.type,
      produceId: produceId ?? this.produceId,
      produceName: produceName ?? this.produceName,
      quantity: quantity ?? this.quantity,
      unit: unit ?? this.unit,
      unitMultiplier: unitMultiplier ?? this.unitMultiplier,
      unitPrice: unitPrice ?? this.unitPrice,
      total: total ?? this.total,
      buyerId: buyerId ?? this.buyerId,
      supplierId: supplierId ?? this.supplierId,
      agentId: agentId ?? this.agentId,
      isCredit: isCredit ?? this.isCredit,
      timestamp: timestamp ?? this.timestamp,
      note: note ?? this.note,
      relatedOpId: relatedOpId ?? this.relatedOpId,
      synced: synced ?? this.synced,
    );
  }

  /// SQLite-friendly map (ints & simple types).
  Map<String, dynamic> toMap() {
    return {
      'opId': opId,
      'day': day,
      'type': opTypeToString(type),
      'produceId': produceId ?? '',
      'produceName': produceName ?? '',
      'quantity': quantity ?? 0.0,
      'unit': unit ?? '',
      'unitMultiplier': unitMultiplier ?? 1.0,
      'unitPrice': unitPrice ?? 0.0,
      'total': total ?? computeTotal() ?? 0.0,
      'buyerId': buyerId ?? '',
      'supplierId': supplierId ?? '',
      'agentId': agentId ?? '',
      'isCredit': isCredit ? 1 : 0,
      'timestamp': timestamp,
      'note': note ?? '',
      'relatedOpId': relatedOpId ?? '',
      'synced': synced ? 1 : 0,
    };
  }

  /// Firestore-friendly map (use serverTimestamp on the server side if needed).
  Map<String, dynamic> toFirestore() {
    return {
      'opId': opId,
      'day': day,
      'type': opTypeToString(type),
      'produceId': produceId,
      'produceName': produceName,
      'quantity': quantity,
      'unit': unit,
      'unitMultiplier': unitMultiplier,
      'unitPrice': unitPrice,
      'total': total ?? computeTotal(),
      'buyerId': buyerId,
      'supplierId': supplierId,
      'agentId': agentId,
      'isCredit': isCredit,
      'timestamp': timestamp,
      'note': note,
      'relatedOpId': relatedOpId,
      // synced should be client-only; do not send to server as authoritative.
    };
  }

  /// Construct from SQLite row map (inverse of toMap)
  factory Op.fromMap(Map<String, dynamic> m) {
    double _toDouble(dynamic v) {
      if (v == null) return 0.0;
      if (v is int) return v.toDouble();
      if (v is double) return v;
      return double.tryParse(v.toString()) ?? 0.0;
    }

    int _toInt(dynamic v) {
      if (v == null) return 0;
      if (v is int) return v;
      return int.tryParse(v.toString()) ?? 0;
    }

    return Op(
      opId: m['opId'] as String,
      day: m['day'] as String,
      type: opTypeFromString(m['type'] as String),
      produceId: (m['produceId'] as String?)?.isEmpty ?? true ? null : m['produceId'] as String?,
      produceName: (m['produceName'] as String?)?.isEmpty ?? true ? null : m['produceName'] as String?,
      quantity: _toDouble(m['quantity']),
      unit: (m['unit'] as String?)?.isEmpty ?? true ? null : m['unit'] as String?,
      unitMultiplier: _toDouble(m['unitMultiplier']),
      unitPrice: _toDouble(m['unitPrice']),
      total: _toDouble(m['total']),
      buyerId: (m['buyerId'] as String?)?.isEmpty ?? true ? null : m['buyerId'] as String?,
      supplierId: (m['supplierId'] as String?)?.isEmpty ?? true ? null : m['supplierId'] as String?,
      agentId: (m['agentId'] as String?)?.isEmpty ?? true ? null : m['agentId'] as String?,
      isCredit: (m['isCredit'] as int? ?? 0) == 1,
      timestamp: _toInt(m['timestamp']),
      note: (m['note'] as String?) ?? '',
      relatedOpId: (m['relatedOpId'] as String?)?.isEmpty ?? true ? null : m['relatedOpId'] as String?,
      synced: (m['synced'] as int? ?? 0) == 1,
    );
  }

  /// Construct from Firestore map (server doc)
  factory Op.fromFirestore(Map<String, dynamic> m) {
    double _toDouble(dynamic v) {
      if (v == null) return 0.0;
      if (v is int) return v.toDouble();
      if (v is double) return v;
      return double.tryParse(v.toString()) ?? 0.0;
    }

    int _toInt(dynamic v) {
      if (v == null) return 0;
      if (v is int) return v;
      if (v is DateTime) return v.millisecondsSinceEpoch;
      return int.tryParse(v.toString()) ?? 0;
    }

    return Op(
      opId: (m['opId'] as String?) ?? (m['clientGeneratedId'] as String?) ?? '',
      day: m['day'] as String? ?? '',
      type: m['type'] != null ? opTypeFromString(m['type'] as String) : OpType.SELL,
      produceId: m['produceId'] as String?,
      produceName: m['produceName'] as String?,
      quantity: _toDouble(m['quantity']),
      unit: m['unit'] as String?,
      unitMultiplier: _toDouble(m['unitMultiplier']),
      unitPrice: _toDouble(m['unitPrice']),
      total: _toDouble(m['total']),
      buyerId: m['buyerId'] as String?,
      supplierId: m['supplierId'] as String?,
      agentId: m['agentId'] as String?,
      isCredit: m['isCredit'] as bool? ?? false,
      timestamp: _toInt(m['timestamp']),
      note: m['note'] as String?,
      relatedOpId: m['relatedOpId'] as String?,
      synced: false,
    );
  }

  String toJson() => json.encode(toMap());

  factory Op.fromJson(String s) => Op.fromMap(json.decode(s) as Map<String, dynamic>);

  @override
  String toString() {
    return 'Op<$opId,$day,${opTypeToString(type)},produce:$produceName,qty:${quantity ?? 0}${unit ?? ''},total:${total ?? computeTotal()}> ';
  }
}
