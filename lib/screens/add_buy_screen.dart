import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../services/local_db.dart';

class AddBuyScreen extends StatefulWidget {
  final String day;

  const AddBuyScreen({super.key, required this.day});

  @override
  State<AddBuyScreen> createState() => _AddBuyScreenState();
}

class _AddBuyScreenState extends State<AddBuyScreen> {
  final _formKey = GlobalKey<FormState>();
  final _qtyController = TextEditingController();
  final _commissionController = TextEditingController(text: "10");
  final _noteController = TextEditingController();

  String? _selectedProduceId;
  String? _selectedSupplierId;

  // simple unit UI — multiplier converts entered amount to kg
  String _unit = "kg";
  double _unitMultiplier = 1.0;

  bool _saving = false;

  final _uuid = Uuid();

  @override
  void dispose() {
    _qtyController.dispose();
    _commissionController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _showError(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: Colors.red),
    );
  }

  void _showInfo(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg)),
    );
  }

  Widget _buildDropdown<T>({
    required String title,
    required Future<List<Map<String, dynamic>>> Function() loader,
    required String? selectedId,
    required void Function(String id) onSelect,
  }) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: loader(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 8.0),
            child: LinearProgressIndicator(),
          );
        }

        final items = snapshot.data!;
        return DropdownButtonFormField<String>(
          decoration: InputDecoration(labelText: title),
          value: selectedId,
          items: items
              .map((m) => DropdownMenuItem(
                    value: m['id'] as String?,
                    child: Text(m['name'] ?? ''),
                  ))
              .toList(),
          onChanged: (v) {
            if (v != null) onSelect(v);
          },
        );
      },
    );
  }

  Widget _buildUnitSelector() {
    return Row(
      children: [
        const Text("Unit:"),
        const SizedBox(width: 12),
        ChoiceChip(
          label: const Text("Kg"),
          selected: _unit == "kg",
          onSelected: (_) {
            setState(() {
              _unit = "kg";
              _unitMultiplier = 1.0;
            });
          },
        ),
        const SizedBox(width: 8),
        ChoiceChip(
          label: const Text("Crate (~10kg)"),
          selected: _unit == "crate",
          onSelected: (_) {
            setState(() {
              _unit = "crate";
              _unitMultiplier = 10.0;
            });
          },
        ),
        const SizedBox(width: 8),
        ChoiceChip(
          label: const Text("Box (~5kg)"),
          selected: _unit == "box",
          onSelected: (_) {
            setState(() {
              _unit = "box";
              _unitMultiplier = 5.0;
            });
          },
        ),
      ],
    );
  }

  Future<void> _saveBuy() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) return;

    if (_selectedProduceId == null) {
      _showError("Select a produce.");
      return;
    }

    if (_selectedSupplierId == null) {
      _showError("Select a supplier.");
      return;
    }

    final qtyInput = double.tryParse(_qtyController.text.trim());
    if (qtyInput == null || qtyInput <= 0) {
      _showError("Enter a valid quantity.");
      return;
    }

    final commissionPct = double.tryParse(_commissionController.text.trim()) ?? 0.0;
    if (commissionPct < 0) {
      _showError("Commission cannot be negative.");
      return;
    }

    // convert to kg
    final qtyKg = qtyInput * _unitMultiplier;

    // create op + lot
    final opId = _uuid.v4();
    final lotId = _uuid.v4();
    final now = DateTime.now().millisecondsSinceEpoch;

    // load produce name and supplier verification (best-effort)
    final produceRows = await LocalDb.instance.listProduce(q: null);
    final supRows = await LocalDb.instance.listSuppliers(q: null);

    final produce = produceRows.firstWhere(
      (p) => p['id'] == _selectedProduceId,
      orElse: () => {'id': _selectedProduceId, 'name': ''},
    );
    final supplier = supRows.firstWhere(
      (s) => s['id'] == _selectedSupplierId,
      orElse: () => {'id': _selectedSupplierId, 'name': ''},
    );

    final buyOpMap = {
      'opId': opId,
      'day': widget.day,
      'type': 'BUY',
      'produceId': produce['id'] ?? '',
      'produceName': produce['name'] ?? '',
      'quantity': qtyKg,
      'unit': _unit,
      'unitMultiplier': _unitMultiplier,
      'unitPrice': 0.0, // price per kg unknown at buy time
      'total': 0.0, // total unknown until price locked at sell day
      'buyerId': '',
      'supplierId': supplier['id'] ?? '',
      'agentId': '',
      'isCredit': 0,
      'timestamp': now,
      'note': _noteController.text.trim(),
      'relatedOpId': '',
      'synced': 0,
    };

    final lotMap = {
      'lotId': lotId,
      'produceId': produce['id'] ?? '',
      'supplierId': supplier['id'] ?? '',
      'opId': opId,
      'quantityKg': qtyKg,
      'remainingKg': qtyKg,
      'commissionPercent': commissionPct, // store % here
      'settled': 0,
      'createdAt': now,
    };

    setState(() => _saving = true);

    try {
      // wrap in transaction-ish ordering (sqflite doesn't expose cross-method txn without passing txn)
      // We'll do sequential inserts; if you need stronger atomicity refactor into a transaction helper.
      await LocalDb.instance.insertOp(buyOpMap);
      await LocalDb.instance.insertInventoryLot(lotMap);

      _showInfo("Buy saved (lot added).");
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      _showError("Failed to save buy: $e");
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text("Buy Entry — ${widget.day}"),
        backgroundColor: Colors.green.shade700,
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: ListView(
            children: [
              _buildDropdown(
                title: "Select Produce",
                loader: () => LocalDb.instance.listProduce(),
                selectedId: _selectedProduceId,
                onSelect: (id) => setState(() => _selectedProduceId = id),
              ),
              const SizedBox(height: 12),
              _buildDropdown(
                title: "Select Supplier",
                loader: () => LocalDb.instance.listSuppliers(),
                selectedId: _selectedSupplierId,
                onSelect: (id) => setState(() => _selectedSupplierId = id),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _qtyController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: "Quantity (in selected unit)"),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) return "Enter quantity";
                  if (double.tryParse(v) == null) return "Enter a number";
                  return null;
                },
              ),
              const SizedBox(height: 12),
              _buildUnitSelector(),
              const SizedBox(height: 12),
              TextFormField(
                controller: _commissionController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: "Commission % (eg. 10)"),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _noteController,
                decoration: const InputDecoration(labelText: "Note (optional)"),
                maxLines: 2,
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _saving ? null : _saveBuy,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green.shade700,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: _saving ? const CircularProgressIndicator(color: Colors.white) : const Text("Save Buy"),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
