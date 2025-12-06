// lib/services/local_db.dart
// LocalDb v4: production-grade ops+masters schema for Mandi app.
//
// Key changes in v4:
// - DB version bumped to 4
// - ops table: added commissionPct (stores commission if set at BUY op level)
// - inventory_lots: added commissionPercent REAL DEFAULT 0, settled INTEGER DEFAULT 0
// - new table sell_lot_map (maps SELL ops -> inventory lots consumed with qty/unitPrice/total)
// - new transactional helpers:
//    - createBuyOpWithLot(...)  -> inserts BUY op + inventory_lot atomically
//    - consumeInventoryForSell(...) -> FIFO consumption for a SELL op (transactional)
//    - computeSettlementForLot(...) -> returns payable/revenue/commission per lot
//    - createSettlementPaymentForLot(...) -> creates PAYMENT op and marks lot settled
//
// Migration strategy:
// - onCreate creates latest schema
// - onUpgrade migrates older DBs to v4 safely: adds columns and tables where necessary.
//
// Notes:
// - All mutating multi-step operations use transactions to keep DB consistent.
// - Uses client-generated UUIDs (via `uuid` package) for idempotency (helpful for remote sync).

import 'dart:async';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

class LocalDb {
  LocalDb._internal();
  static final LocalDb instance = LocalDb._internal();

  Database? _db;

  // bumped to v4
  static const int _dbVersion = 4;
  static final Uuid _uuid = Uuid();

  Future<void> init() async {
    if (_db != null) return;

    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'mandi.db');

    _db = await openDatabase(
      path,
      version: _dbVersion,
      onCreate: (db, ver) async {
        debugPrint("Creating DB version $ver");

        // v1 legacy trades table (kept for migration)
        await db.execute('''
          CREATE TABLE IF NOT EXISTS trades(
            id TEXT PRIMARY KEY,
            description TEXT,
            amount REAL,
            timestamp INTEGER,
            synced INTEGER DEFAULT 0
          );
        ''');

        // v2 days table
        await db.execute('''
          CREATE TABLE IF NOT EXISTS days(
            day TEXT PRIMARY KEY,
            createdAt INTEGER
          );
        ''');

        // create latest v4 schema
        await _createV4Tables(db);
      },

      onUpgrade: (db, oldV, newV) async {
        debugPrint("Upgrading DB from $oldV → $newV");

        // if upgrading from versions <2, ensure days exists
        if (oldV < 2 && newV >= 2) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS days(
              day TEXT PRIMARY KEY,
              createdAt INTEGER
            );
          ''');
        }

        // v3 tables: ensure core v3 items exist
        if (oldV < 3 && newV >= 3) {
          await _createV3Tables(db);
        }

        // v4 migrations: add new columns/tables as needed
        if (oldV < 4 && newV >= 4) {
          // ops: add commissionPct column if missing
          try {
            await db.execute('ALTER TABLE ops ADD COLUMN commissionPct REAL DEFAULT 0;');
          } catch (e) {
            debugPrint('ops.commissionPct already exists or alter failed: $e');
          }

          // inventory_lots: add commissionPercent, settled if missing
          try {
            await db.execute('ALTER TABLE inventory_lots ADD COLUMN commissionPercent REAL DEFAULT 0;');
          } catch (e) {
            debugPrint('inventory_lots.commissionPercent exists or alter failed: $e');
          }
          try {
            await db.execute('ALTER TABLE inventory_lots ADD COLUMN settled INTEGER DEFAULT 0;');
          } catch (e) {
            debugPrint('inventory_lots.settled exists or alter failed: $e');
          }

          // create sell_lot_map if does not exist
          await db.execute('''
            CREATE TABLE IF NOT EXISTS sell_lot_map(
              id TEXT PRIMARY KEY,
              sellOpId TEXT,
              lotId TEXT,
              qtyKg REAL,
              unitPrice REAL,
              total REAL,
              timestamp INTEGER
            );
          ''');

          // ensure indexes
          await db.execute('CREATE INDEX IF NOT EXISTS idx_sell_map_lot ON sell_lot_map(lotId);');
          await db.execute('CREATE INDEX IF NOT EXISTS idx_sell_map_sell ON sell_lot_map(sellOpId);');

          // create any missing indexes used in v4
          await db.execute('CREATE INDEX IF NOT EXISTS idx_ops_day ON ops(day);');
          await db.execute('CREATE INDEX IF NOT EXISTS idx_ops_type_day ON ops(type, day);');
        }
      },

      onOpen: (db) async {
        debugPrint("Opened DB at $path (v$_dbVersion)");
      },
    );

    debugPrint('Local DB initialized at $path (v$_dbVersion)');
  }

  // --------------------------
  // v3 table creation (for intermediate upgrades)
  // --------------------------
  static Future<void> _createV3Tables(Database db) async {
    // ops table (v3 baseline, commissionPct may be added in v4 migration)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ops(
        opId TEXT PRIMARY KEY,
        day TEXT,
        type TEXT,
        produceId TEXT,
        produceName TEXT,
        quantity REAL,
        unit TEXT,
        unitMultiplier REAL,
        unitPrice REAL,
        total REAL,
        buyerId TEXT,
        supplierId TEXT,
        agentId TEXT,
        isCredit INTEGER DEFAULT 0,
        timestamp INTEGER,
        note TEXT,
        relatedOpId TEXT,
        synced INTEGER DEFAULT 0
      );
    ''');

    // masters
    await db.execute('''
      CREATE TABLE IF NOT EXISTS buyers(
        id TEXT PRIMARY KEY,
        name TEXT,
        phone TEXT,
        meta TEXT,
        last_used INTEGER
      );
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS suppliers(
        id TEXT PRIMARY KEY,
        name TEXT,
        phone TEXT,
        meta TEXT,
        last_used INTEGER
      );
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS produce(
        id TEXT PRIMARY KEY,
        name TEXT,
        baseUnit TEXT,
        defaultUnitMultiplier REAL,
        meta TEXT,
        last_used INTEGER
      );
    ''');

    // price locks per day+produce
    await db.execute('''
      CREATE TABLE IF NOT EXISTS price_locks(
        key TEXT PRIMARY KEY,
        day TEXT,
        produceId TEXT,
        unitPrice REAL,
        createdAt INTEGER
      );
    ''');

    // inventory_lots baseline (commissionPercent/settled added in v4)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS inventory_lots(
        lotId TEXT PRIMARY KEY,
        produceId TEXT,
        supplierId TEXT,
        opId TEXT,
        quantityKg REAL,
        remainingKg REAL,
        createdAt INTEGER
      );
    ''');

    // day snapshots (v3)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS day_snapshots(
        day TEXT PRIMARY KEY,
        json TEXT,
        generatedAt INTEGER
      );
    ''');

    // sync queue (v3)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_queue(
        id TEXT PRIMARY KEY,
        payload TEXT,
        createdAt INTEGER
      );
    ''');

    // indexes
    await db.execute('CREATE INDEX IF NOT EXISTS idx_ops_day ON ops(day);');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_ops_type_day ON ops(type, day);');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_ops_timestamp ON ops(timestamp);');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_inventory_produce ON inventory_lots(produceId);');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_price_lock_day_prod ON price_locks(day, produceId);');
  }

  // --------------------------
  // create v4 schema (latest)
  // --------------------------
  static Future<void> _createV4Tables(Database db) async {
    // Start from ops with commissionPct included
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ops(
        opId TEXT PRIMARY KEY,
        day TEXT,
        type TEXT,
        produceId TEXT,
        produceName TEXT,
        quantity REAL,
        unit TEXT,
        unitMultiplier REAL,
        unitPrice REAL,
        total REAL,
        buyerId TEXT,
        supplierId TEXT,
        agentId TEXT,
        isCredit INTEGER DEFAULT 0,
        timestamp INTEGER,
        note TEXT,
        relatedOpId TEXT,
        synced INTEGER DEFAULT 0,
        commissionPct REAL DEFAULT 0
      );
    ''');

    // masters
    await db.execute('''
      CREATE TABLE IF NOT EXISTS buyers(
        id TEXT PRIMARY KEY,
        name TEXT,
        phone TEXT,
        meta TEXT,
        last_used INTEGER
      );
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS suppliers(
        id TEXT PRIMARY KEY,
        name TEXT,
        phone TEXT,
        meta TEXT,
        last_used INTEGER
      );
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS produce(
        id TEXT PRIMARY KEY,
        name TEXT,
        baseUnit TEXT,
        defaultUnitMultiplier REAL,
        meta TEXT,
        last_used INTEGER
      );
    ''');

    // price locks per day+produce
    await db.execute('''
      CREATE TABLE IF NOT EXISTS price_locks(
        key TEXT PRIMARY KEY,
        day TEXT,
        produceId TEXT,
        unitPrice REAL,
        createdAt INTEGER
      );
    ''');

    // inventory lots - v4 includes commissionPercent and settled flag
    await db.execute('''
      CREATE TABLE IF NOT EXISTS inventory_lots(
        lotId TEXT PRIMARY KEY,
        produceId TEXT,
        supplierId TEXT,
        opId TEXT,
        quantityKg REAL,
        remainingKg REAL,
        commissionPercent REAL DEFAULT 0,
        settled INTEGER DEFAULT 0,
        createdAt INTEGER
      );
    ''');

    // sell_lot_map: mapping SELL ops -> which lots (and qty) they consumed
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sell_lot_map(
        id TEXT PRIMARY KEY,
        sellOpId TEXT,
        lotId TEXT,
        qtyKg REAL,
        unitPrice REAL,
        total REAL,
        timestamp INTEGER
      );
    ''');

    // day snapshot cache
    await db.execute('''
      CREATE TABLE IF NOT EXISTS day_snapshots(
        day TEXT PRIMARY KEY,
        json TEXT,
        generatedAt INTEGER
      );
    ''');

    // sync queue
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_queue(
        id TEXT PRIMARY KEY,
        payload TEXT,
        createdAt INTEGER
      );
    ''');

    // Indexes
    await db.execute('CREATE INDEX IF NOT EXISTS idx_ops_day ON ops(day);');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_ops_type_day ON ops(type, day);');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_ops_timestamp ON ops(timestamp);');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_inventory_produce ON inventory_lots(produceId);');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_price_lock_day_prod ON price_locks(day, produceId);');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_sell_map_lot ON sell_lot_map(lotId);');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_sell_map_sell ON sell_lot_map(sellOpId);');

    // Additional index to speed up supplier queries
    await db.execute('CREATE INDEX IF NOT EXISTS idx_ops_supplier ON ops(supplierId);');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_ops_produce ON ops(produceId);');
  }

  // --------------------------
  // DAYS helpers
  // --------------------------
  Future<bool> dayExists(String day) async {
    final rows = await _db!.query('days', where: 'day = ?', whereArgs: [day], limit: 1);
    return rows.isNotEmpty;
  }

  Future<void> addDay(String day) async {
    final exists = await dayExists(day);
    if (exists) return;
    await _db!.insert('days', {'day': day, 'createdAt': DateTime.now().millisecondsSinceEpoch},
        conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  Future<List<String>> getAllDays() async {
    final rows = await _db!.query('days', orderBy: 'day ASC');
    return rows.map((r) => r['day'] as String).toList();
  }

  Future<int> countDays() async {
    final rows = await _db!.rawQuery('SELECT COUNT(*) AS c FROM days');
    return rows.first['c'] as int;
  }

  // --------------------------
  // DELETE DAY (safe)
  // --------------------------
  Future<void> deleteDay(String day) async {
    if (_db == null) throw Exception('DB not initialized');

    // do deletion in transaction
    await _db!.transaction((txn) async {
      final opIdRows = await txn.rawQuery('SELECT opId FROM ops WHERE day = ?', [day]);
      final opIds = opIdRows.map((r) => r['opId'] as String).toList();

      if (opIds.isNotEmpty) {
        final placeholders = List.filled(opIds.length, '?').join(',');
        await txn.delete('inventory_lots', where: 'opId IN ($placeholders)', whereArgs: opIds);
        await txn.delete('sell_lot_map', where: 'sellOpId IN ($placeholders)', whereArgs: opIds);
      }

      await txn.delete('ops', where: 'day = ?', whereArgs: [day]);
      await txn.delete('price_locks', where: 'day = ?', whereArgs: [day]);
      await txn.delete('day_snapshots', where: 'day = ?', whereArgs: [day]);
      await txn.delete('days', where: 'day = ?', whereArgs: [day]);
    });
  }

  // --------------------------
  // OPS helpers
  // --------------------------
  Future<void> insertOp(Map<String, dynamic> opMap) async {
    if (_db == null) throw Exception('DB not initialized');
    await _db!.insert('ops', opMap, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<Map<String, dynamic>>> getOpsForDayRaw(String day) async {
    return await _db!.query('ops', where: 'day = ?', whereArgs: [day], orderBy: 'timestamp ASC');
  }

  Future<List<Map<String, dynamic>>> getOpsForDayByTypeRaw(String day, String type) async {
    return await _db!.query('ops', where: 'day = ? AND type = ?', whereArgs: [day, type], orderBy: 'timestamp ASC');
  }

  Future<int> getOpsCountForDayByType(String day, String type) async {
    final rows = await _db!.rawQuery('SELECT COUNT(*) AS c FROM ops WHERE day = ? AND type = ?', [day, type]);
    return rows.first['c'] as int;
  }

  Future<void> markOpSynced(String opId) async {
    await _db!.update('ops', {'synced': 1}, where: 'opId = ?', whereArgs: [opId]);
  }

  Future<void> deleteOp(String opId) async {
    // Basic delete - does not reverse inventory consumption automatically.
    await _db!.delete('ops', where: 'opId = ?', whereArgs: [opId]);
  }

  // --------------------------
  // Progressive pending helpers (unchanged)
  // --------------------------
  Future<double> getBuyPendingAmountForDay(String day) async {
    final buyTotal = (await _db!.rawQuery('SELECT SUM(total) AS s FROM ops WHERE day = ? AND type = ?', [day, 'BUY'])).first['s'] as num?;
    final buy = buyTotal?.toDouble() ?? 0.0;

    final paidTotal = (await _db!.rawQuery('SELECT SUM(total) AS s FROM ops WHERE day = ? AND type = ? AND supplierId != ""', [day, 'PAYMENT'])).first['s'] as num?;
    final paid = paidTotal?.toDouble() ?? 0.0;

    return buy - paid;
  }

  Future<double> getSellPendingAmountForDay(String day) async {
    final sellTotal = (await _db!.rawQuery('SELECT SUM(total) AS s FROM ops WHERE day = ? AND type = ?', [day, 'SELL'])).first['s'] as num?;
    final sell = sellTotal?.toDouble() ?? 0.0;

    final receivedTotal = (await _db!.rawQuery('SELECT SUM(total) AS s FROM ops WHERE day = ? AND type = ? AND buyerId != ""', [day, 'PAYMENT'])).first['s'] as num?;
    final received = receivedTotal?.toDouble() ?? 0.0;

    return sell - received;
  }

  Future<int> getBuyCountForDay(String day) => getOpsCountForDayByType(day, 'BUY');
  Future<int> getSellCountForDay(String day) => getOpsCountForDayByType(day, 'SELL');

  // --------------------------
  // Master Data
  // --------------------------
  Future<void> insertBuyer(Map<String, dynamic> b) async {
    await _db!.insert('buyers', b, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> insertSupplier(Map<String, dynamic> s) async {
    await _db!.insert('suppliers', s, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> insertProduce(Map<String, dynamic> p) async {
    // ensure minimal defaults for baseUnit/defaultUnitMultiplier to avoid null surprises
    final map = Map<String, dynamic>.from(p);
    if (!map.containsKey('baseUnit')) map['baseUnit'] = 'kg';
    if (!map.containsKey('defaultUnitMultiplier')) map['defaultUnitMultiplier'] = 1.0;
    await _db!.insert('produce', map, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // --------------------------
  // Master Data Delete Helpers
  // --------------------------
  Future<void> deleteBuyer(String id) async {
    await _db!.delete('buyers', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteSupplier(String id) async {
    await _db!.delete('suppliers', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteProduce(String id) async {
    await _db!.delete('produce', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Map<String, dynamic>>> listBuyers({String? q}) async {
    if (q == null || q.isEmpty) return await _db!.query('buyers', orderBy: 'name ASC');
    return await _db!.query('buyers', where: 'name LIKE ?', whereArgs: ['%$q%'], orderBy: 'name ASC');
  }

  Future<List<Map<String, dynamic>>> listSuppliers({String? q}) async {
    if (q == null || q.isEmpty) return await _db!.query('suppliers', orderBy: 'name ASC');
    return await _db!.query('suppliers', where: 'name LIKE ?', whereArgs: ['%$q%'], orderBy: 'name ASC');
  }

  Future<List<Map<String, dynamic>>> listProduce({String? q}) async {
    if (q == null || q.isEmpty) return await _db!.query('produce', orderBy: 'name ASC');
    return await _db!.query('produce', where: 'name LIKE ?', whereArgs: ['%$q%'], orderBy: 'name ASC');
  }

  // --------------------------
  // Price locks
  // --------------------------
  Future<void> insertPriceLock(String key, String day, String produceId, double unitPrice) async {
    await _db!.insert('price_locks', {
      'key': key,
      'day': day,
      'produceId': produceId,
      'unitPrice': unitPrice,
      'createdAt': DateTime.now().millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<double?> getPriceLock(String day, String produceId) async {
    final key = '${day}_$produceId';
    final rows = await _db!.query('price_locks', where: 'key = ?', whereArgs: [key], limit: 1);
    if (rows.isEmpty) return null;
    final val = rows.first['unitPrice'];
    if (val == null) return null;
    return (val as num).toDouble();
  }

  // --------------------------
  // Inventory helpers
  // --------------------------
  Future<void> insertInventoryLot(Map<String, dynamic> lot) async {
    await _db!.insert('inventory_lots', lot, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<Map<String, dynamic>>> getInventoryLotsForProduce(String produceId) async {
    return await _db!.query('inventory_lots', where: 'produceId = ?', whereArgs: [produceId], orderBy: 'createdAt ASC');
  }

  Future<double> getTotalInventoryKgForProduce(String produceId) async {
    final rows = await _db!.rawQuery('SELECT SUM(remainingKg) AS s FROM inventory_lots WHERE produceId = ?', [produceId]);
    final sum = rows.first['s'] as num?;
    return (sum ?? 0).toDouble();
  }

  /// createBuyOpWithLot
  /// Inserts a BUY op and a linked inventory_lot in a single transaction.
  /// Required fields for buyOpMap: day, produceId, produceName, quantity, unit, unitMultiplier, supplierId, commissionPct (optional)
  Future<String> createBuyOpWithLot(Map<String, dynamic> buyOpMap) async {
    if (_db == null) throw Exception('DB not initialized');
    return await _db!.transaction((txn) async {
      final opId = buyOpMap['opId'] as String? ?? _uuid.v4();
      final timestamp = DateTime.now().millisecondsSinceEpoch;

      final op = Map<String, dynamic>.from(buyOpMap);
      op['opId'] = opId;
      op['type'] = 'BUY';
      op['timestamp'] = op['timestamp'] ?? timestamp;
      op['synced'] = op['synced'] ?? 0;
      op['commissionPct'] = (op['commissionPct'] is num) ? (op['commissionPct'] as num).toDouble() : (op['commissionPct'] ?? 0.0);

      // compute total = 0 for BUY (we don't know sell price yet).
      op['unitPrice'] = op['unitPrice'] ?? null;
      op['total'] = op['total'] ?? 0.0;

      await txn.insert('ops', op);

      // insert inventory lot
      final lotId = _uuid.v4();
      final qty = (op['quantity'] as num?)?.toDouble() ?? 0.0;
      final multiplier = (op['unitMultiplier'] as num?)?.toDouble() ?? 1.0;
      final qtyKg = qty * multiplier;

      final lot = {
        'lotId': lotId,
        'produceId': op['produceId'],
        'supplierId': op['supplierId'],
        'opId': opId,
        'quantityKg': qtyKg,
        'remainingKg': qtyKg,
        'commissionPercent': op['commissionPct'] ?? 0.0,
        'settled': 0,
        'createdAt': timestamp,
      };

      await txn.insert('inventory_lots', lot);

      // bump last_used for supplier & produce
      try {
        if (op['supplierId'] != null && (op['supplierId'] as String).isNotEmpty) {
          // attempt an upsert for supplier last_used: replace row with last_used updated
          await txn.insert('suppliers', {
            'id': op['supplierId'],
            'name': op['supplierName'] ?? '',
            'phone': op['supplierPhone'] ?? '',
            'meta': op['supplierMeta'] ?? '',
            'last_used': timestamp
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
        if (op['produceId'] != null && (op['produceId'] as String).isNotEmpty) {
          await txn.insert('produce', {
            'id': op['produceId'],
            'name': op['produceName'] ?? '',
            'meta': op['produceMeta'] ?? '',
            'last_used': timestamp,
            'baseUnit': op['baseUnit'] ?? 'kg',
            'defaultUnitMultiplier': op['unitMultiplier'] ?? 1.0,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
      } catch (e) {
        debugPrint('Warning: failed to update last_used for masters: $e');
      }

      return opId;
    });
  }

  // --------------------------
  // consumeInventoryForSell
  // Performs FIFO consumption of inventory for a SELL op, creates mapping rows.
  // NOTE: SELL op must already exist with unitPrice set.
  Future<List<Map<String, dynamic>>> consumeInventoryForSell(String sellOpId, double qtyKg) async {
    if (_db == null) throw Exception('DB not initialized');

    return await _db!.transaction((txn) async {
      // fetch the sell op to get produceId & unitPrice
      final sellRows = await txn.query('ops', where: 'opId = ?', whereArgs: [sellOpId], limit: 1);
      if (sellRows.isEmpty) throw Exception('Sell op not found: $sellOpId');
      final sellOp = sellRows.first;
      final produceId = sellOp['produceId'] as String? ?? '';
      final unitPriceVal = sellOp['unitPrice'];
      if (unitPriceVal == null) throw Exception('Sell op must have unitPrice set before consuming inventory.');
      final unitPrice = (unitPriceVal as num).toDouble();

      double left = qtyKg;
      final lots = await txn.query('inventory_lots', where: 'produceId = ? AND remainingKg > 0', whereArgs: [produceId], orderBy: 'createdAt ASC');

      final List<Map<String, dynamic>> consumed = [];

      for (final lot in lots) {
        if (left <= 0) break;
        final rem = (lot['remainingKg'] as num).toDouble();
        final take = rem < left ? rem : left;
        final newRem = rem - take;

        await txn.update('inventory_lots', {'remainingKg': newRem}, where: 'lotId = ?', whereArgs: [lot['lotId']]);

        final mapId = _uuid.v4();
        final total = take * unitPrice;

        await txn.insert('sell_lot_map', {
          'id': mapId,
          'sellOpId': sellOpId,
          'lotId': lot['lotId'],
          'qtyKg': take,
          'unitPrice': unitPrice,
          'total': total,
          'timestamp': DateTime.now().millisecondsSinceEpoch,
        });

        consumed.add({
          'lotId': lot['lotId'],
          'qty': take,
          'unitPrice': unitPrice,
          'total': total,
        });

        left -= take;
      }

      if (left > 0) {
        // Not enough inventory — rollback by throwing
        throw Exception('Not enough inventory to fulfill sell. Short by ${left.toStringAsFixed(3)} kg.');
      }

      return consumed;
    });
  }

  // --------------------------
  // computeSettlementForLot
  // Returns settlement breakdown for the lot.
  Future<Map<String, dynamic>> computeSettlementForLot(String lotId) async {
    if (_db == null) throw Exception('DB not initialized');

    final lotRows = await _db!.query('inventory_lots', where: 'lotId = ?', whereArgs: [lotId], limit: 1);
    if (lotRows.isEmpty) throw Exception('Lot not found: $lotId');
    final lot = lotRows.first;

    final orig = (lot['quantityKg'] as num?)?.toDouble() ?? 0.0;
    final remaining = (lot['remainingKg'] as num?)?.toDouble() ?? 0.0;
    final sold = orig - remaining;

    if (sold <= 0) {
      return {
        'origQty': orig,
        'soldQty': sold,
        'soldRevenue': 0.0,
        'commission': 0.0,
        'supplierPayable': 0.0,
        'canSettle': false,
      };
    }

    final revenueRow = await _db!.rawQuery('SELECT SUM(total) as s FROM sell_lot_map WHERE lotId = ?', [lotId]);
    final soldRevenue = (revenueRow.first['s'] as num?)?.toDouble() ?? 0.0;

    final commissionPercent = (lot['commissionPercent'] as num?)?.toDouble() ?? 0.0;
    final commission = soldRevenue * (commissionPercent / 100.0);
    final payable = soldRevenue - commission;

    return {
      'origQty': orig,
      'soldQty': sold,
      'soldRevenue': soldRevenue,
      'commission': commission,
      'supplierPayable': payable,
      'canSettle': true,
      'commissionPercent': commissionPercent,
      'remainingKg': remaining,
      'supplierId': lot['supplierId'],
      'buyOpId': lot['opId'],
    };
  }

  // --------------------------
  // createSettlementPaymentForLot
  // Creates a PAYMENT op for supplier for the sold portion of the lot and marks lot settled.
  Future<String> createSettlementPaymentForLot(String lotId, {String? paymentDay}) async {
    if (_db == null) throw Exception('DB not initialized');

    return await _db!.transaction((txn) async {
      final rs = await txn.query('inventory_lots', where: 'lotId = ?', whereArgs: [lotId], limit: 1);
      if (rs.isEmpty) throw Exception('Lot not found: $lotId');
      final lot = rs.first;
      final supplierId = lot['supplierId'] as String? ?? '';
      final buyOpId = lot['opId'] as String? ?? '';

      // compute soldRevenue from sell_lot_map
      final revenueRow = await txn.rawQuery('SELECT SUM(total) as s FROM sell_lot_map WHERE lotId = ?', [lotId]);
      final soldRevenue = (revenueRow.first['s'] as num?)?.toDouble() ?? 0.0;
      final commissionPercent = (lot['commissionPercent'] as num?)?.toDouble() ?? 0.0;
      final commission = soldRevenue * (commissionPercent / 100.0);
      final payable = soldRevenue - commission;

      if (soldRevenue <= 0) {
        throw Exception('Nothing sold for lot $lotId; cannot create settlement payment.');
      }

      // create PAYMENT op
      final paymentOpId = _uuid.v4();
      final now = DateTime.now().millisecondsSinceEpoch;
      final dayStr = paymentDay ?? _dayFromTimestamp(now);

      final paymentOp = {
        'opId': paymentOpId,
        'day': dayStr,
        'type': 'PAYMENT',
        'produceId': lot['produceId'],
        'produceName': '',
        'quantity': 0.0,
        'unit': '',
        'unitMultiplier': 1.0,
        'unitPrice': 0.0,
        'total': payable,
        'buyerId': '',
        'supplierId': supplierId,
        'agentId': '',
        'isCredit': 0,
        'timestamp': now,
        'note': 'Settlement for lot $lotId (buyOp $buyOpId). SoldRevenue: $soldRevenue, commission: $commission',
        'relatedOpId': lotId,
        'synced': 0,
      };

      await txn.insert('ops', paymentOp);

      // mark lot settled
      await txn.update('inventory_lots', {'settled': 1}, where: 'lotId = ?', whereArgs: [lotId]);

      return paymentOpId;
    });
  }

  // --------------------------
  // Day snapshots
  // --------------------------
  Future<void> saveDaySnapshot(String day, String json) async {
    await _db!.insert('day_snapshots', {'day': day, 'json': json, 'generatedAt': DateTime.now().millisecondsSinceEpoch},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<String?> getDaySnapshot(String day) async {
    final rows = await _db!.query('day_snapshots', where: 'day = ?', whereArgs: [day], limit: 1);
    if (rows.isEmpty) return null;
    return rows.first['json'] as String?;
  }

  // --------------------------
  // Sync queue
  // --------------------------
  Future<void> addToSyncQueue(String id, String payload) async {
    await _db!.insert('sync_queue', {'id': id, 'payload': payload, 'createdAt': DateTime.now().millisecondsSinceEpoch},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<Map<String, dynamic>>> getSyncQueueItems() async {
    return await _db!.query('sync_queue', orderBy: 'createdAt ASC');
  }

  Future<void> removeFromSyncQueue(String id) async {
    await _db!.delete('sync_queue', where: 'id = ?', whereArgs: [id]);
  }

  // --------------------------
  // Legacy Trades Migration
  // --------------------------
  Future<void> migrateLegacyTradesToOps({bool dropLegacyTrades = false}) async {
    if (_db == null) throw Exception('DB not initialized');
    final legacy = await _db!.query('trades');

    for (final row in legacy) {
      final id = row['id'] as String;
      final desc = row['description'] as String? ?? '';
      final amount = (row['amount'] as num?)?.toDouble() ?? 0.0;
      final ts = row['timestamp'] as int? ?? DateTime.now().millisecondsSinceEpoch;

      final op = {
        'opId': id,
        'day': _dayFromTimestamp(ts),
        'type': 'SELL',
        'produceId': '',
        'produceName': desc,
        'quantity': 0.0,
        'unit': 'kg',
        'unitMultiplier': 1.0,
        'unitPrice': amount,
        'total': amount,
        'buyerId': '',
        'supplierId': '',
        'agentId': '',
        'isCredit': 0,
        'timestamp': ts,
        'note': desc,
        'relatedOpId': '',
        'synced': row['synced'] ?? 0,
        'commissionPct': 0.0,
      };

      await insertOp(op);
    }

    if (dropLegacyTrades) {
      await _db!.execute('DROP TABLE IF EXISTS trades;');
    }
  }

  // --------------------------
  // Utils
  // --------------------------
  String _dayFromTimestamp(int ts) {
    final d = DateTime.fromMillisecondsSinceEpoch(ts);
    return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }
}
