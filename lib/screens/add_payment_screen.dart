import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../services/local_db.dart';

class AddPaymentScreen extends StatefulWidget {
  final String day; // YYYY-MM-DD

  const AddPaymentScreen({required this.day, super.key});

  @override
  State<AddPaymentScreen> createState() => _AddPaymentScreenState();
}

class _AddPaymentScreenState extends State<AddPaymentScreen> {
  late LocalDb _db;

  String _paymentFor = "supplier"; // supplier | buyer
  String? _selectedId;
  List<Map<String, dynamic>> _masterList = [];

  final TextEditingController _amountCtrl = TextEditingController();
  final TextEditingController _noteCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _db = LocalDb.instance;
    _loadMasterList();
  }

  Future<void> _loadMasterList() async {
    if (_paymentFor == "supplier") {
      _masterList = await _db.listSuppliers();
    } else {
      _masterList = await _db.listBuyers();
    }
    setState(() {});
  }

  Future<void> _savePayment() async {
    final amount = double.tryParse(_amountCtrl.text.trim()) ?? 0;
    if (amount <= 0) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text("Enter valid amount")));
      return;
    }

    if (_selectedId == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text("Select a person")));
      return;
    }

    final id = Uuid().v4();
    final now = DateTime.now().millisecondsSinceEpoch;

    final op = {
      'opId': id,
      'day': widget.day,
      'type': 'PAYMENT',
      'produceId': '',
      'produceName': '',
      'quantity': 0.0,
      'unit': '',
      'unitMultiplier': 1.0,
      'unitPrice': 0.0,
      'total': amount,
      'buyerId': _paymentFor == "buyer" ? _selectedId : "",
      'supplierId': _paymentFor == "supplier" ? _selectedId : "",
      'agentId': '',
      'isCredit': 0,
      'timestamp': now,
      'note': _noteCtrl.text.trim(),
      'relatedOpId': '',
      'synced': 0
    };

    await _db.insertOp(op);

    Navigator.pop(context, true); // return success
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text("Add Payment"),
      ),

      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // who is this payment for?
            Text("Payment To:", style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            Row(
              children: [
                Radio(
                  value: "supplier",
                  groupValue: _paymentFor,
                  onChanged: (v) {
                    _paymentFor = "supplier";
                    _selectedId = null;
                    _loadMasterList();
                  },
                ),
                Text("Supplier"),

                Radio(
                  value: "buyer",
                  groupValue: _paymentFor,
                  onChanged: (v) {
                    _paymentFor = "buyer";
                    _selectedId = null;
                    _loadMasterList();
                  },
                ),
                Text("Buyer"),
              ],
            ),

            SizedBox(height: 16),

            Text("Select Person"),
            SizedBox(height: 6),

            DropdownButtonFormField<String>(
              value: _selectedId,
              items: _masterList
                  .map((e) => DropdownMenuItem(
                        value: e['id'],
                        child: Text(e['name']),
                      ))
                  .toList(),
              onChanged: (v) {
                setState(() => _selectedId = v);
              },
              decoration: InputDecoration(
                border: OutlineInputBorder(),
                hintText: "Choose",
              ),
            ),

            SizedBox(height: 16),

            TextField(
              controller: _amountCtrl,
              decoration: InputDecoration(
                labelText: "Amount (₹)",
                border: OutlineInputBorder(),
              ),
              keyboardType: TextInputType.number,
            ),

            SizedBox(height: 16),

            TextField(
              controller: _noteCtrl,
              decoration: InputDecoration(
                labelText: "Note (optional)",
                border: OutlineInputBorder(),
              ),
              maxLines: 2,
            ),

            Spacer(),

            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _savePayment,
                child: Text("Add Payment"),
              ),
            )
          ],
        ),
      ),
    );
  }
}
