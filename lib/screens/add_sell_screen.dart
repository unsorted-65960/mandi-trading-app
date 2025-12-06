import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../services/local_db.dart';

class AddSellScreen extends StatefulWidget {
  final String day;

  const AddSellScreen({super.key, required this.day});

  @override
  State<AddSellScreen> createState() => _AddSellScreenState();
}

class _AddSellScreenState extends State<AddSellScreen> {
  final LocalDb _db = LocalDb.instance;
  final _uuid = Uuid();

  String? _selectedProduceId;
  String? _selectedProduceName;
  String? _selectedBuyerId;
  String? _selectedBuyerName;

  final TextEditingController _qtyCtrl = TextEditingController();
  final TextEditingController _unitPriceCtrl = TextEditingController();
  final TextEditingController _noteCtrl = TextEditingController();

  List<Map<String, dynamic>> _produceList = [];
  List<Map<String, dynamic>> _buyerList = [];

  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadMasters();
  }

  Future<void> _loadMasters() async {
    final p = await _db.listProduce();
    final b = await _db.listBuyers();
    setState(() {
      _produceList = p;
      _buyerList = b;
      _loading = false;
    });
  }

  void _showError(String msg) {
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Error"),
        content: Text(msg),
        actions: [
          TextButton(child: const Text("OK"), onPressed: () => Navigator.pop(ctx)),
        ],
      ),
    );
  }

  void _showInfo(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _createSell() async {
    if (_saving) return;

    if (_selectedProduceId == null) {
      _showError("Select a produce.");
      return;
    }
    if (_selectedBuyerId == null) {
      _showError("Select a buyer.");
      return;
    }

    final qty = double.tryParse(_qtyCtrl.text.trim());
    if (qty == null || qty <= 0) {
      _showError("Enter valid quantity.");
      return;
    }

    final price = double.tryParse(_unitPriceCtrl.text.trim());
    if (price == null || price <= 0) {
      _showError("Enter valid unit price.");
      return;
    }

    final opId = _uuid.v4();
    final now = DateTime.now().millisecondsSinceEpoch;
    final total = qty * price;

    final sellOp = {
      'opId': opId,
      'day': widget.day,
      'type': 'SELL',
      'produceId': _selectedProduceId!,
      'produceName': _selectedProduceName ?? '',
      'quantity': qty,
      'unit': 'kg',
      'unitMultiplier': 1.0,
      'unitPrice': price,
      'total': total,
      'buyerId': _selectedBuyerId!,
      'supplierId': '',
      'agentId': '',
      'isCredit': 0,
      'timestamp': now,
      'note': _noteCtrl.text.trim(),
      'relatedOpId': '',
      'synced': 0
    };

    setState(() => _saving = true);

    try {
      // Insert sell op
      await _db.insertOp(sellOp);

      // Attempt FIFO consumption; this throws if not enough inventory
      final consumed = await _db.consumeInventoryForSell(opId, qty);

      _showInfo("Sell saved. Consumed ${consumed.length} lot(s).");
      if (mounted) Navigator.pop(context, true);
    } catch (err) {
      // rollback the sell op if inserted
      try {
        await _db.deleteOp(opId);
      } catch (_) {}
      _showError("Failed to create sell: ${err.toString()}");
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _buildProduceDropdown() {
    return DropdownButtonFormField<String>(
      decoration: const InputDecoration(
        labelText: "Produce",
        border: OutlineInputBorder(),
      ),
      value: _selectedProduceId,
      items: _produceList
          .map((p) => DropdownMenuItem(
                value: p['id'] as String?,
                child: Text(p['name'] ?? ''),
              ))
          .toList(),
      onChanged: (v) {
        setState(() {
          _selectedProduceId = v;
          _selectedProduceName = v == null ? null : _produceList.firstWhere((p) => p['id'] == v)['name'];
        });
      },
    );
  }

  Widget _buildBuyerDropdown() {
    return DropdownButtonFormField<String>(
      decoration: const InputDecoration(
        labelText: "Buyer",
        border: OutlineInputBorder(),
      ),
      value: _selectedBuyerId,
      items: _buyerList
          .map((b) => DropdownMenuItem(
                value: b['id'] as String?,
                child: Text(b['name'] ?? ''),
              ))
          .toList(),
      onChanged: (v) {
        setState(() {
          _selectedBuyerId = v;
          _selectedBuyerName = v == null ? null : _buyerList.firstWhere((b) => b['id'] == v)['name'];
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text("Add Sell")),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text("Add Sell")),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            _buildProduceDropdown(),
            const SizedBox(height: 12),
            _buildBuyerDropdown(),
            const SizedBox(height: 12),
            TextField(
              controller: _qtyCtrl,
              decoration: const InputDecoration(labelText: "Quantity (kg)", border: OutlineInputBorder()),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _unitPriceCtrl,
              decoration: const InputDecoration(labelText: "Selling price per kg (₹)", border: OutlineInputBorder()),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _noteCtrl,
              decoration: const InputDecoration(labelText: "Note (optional)", border: OutlineInputBorder()),
              maxLines: 2,
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _saving ? null : _createSell,
                child: _saving ? const CircularProgressIndicator(color: Colors.white) : const Text("Add Sell"),
              ),
            )
          ],
        ),
      ),
    );
  }
}
