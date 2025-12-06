import 'package:flutter/material.dart';
import '../services/local_db.dart';
import 'add_buy_screen.dart';
import 'add_sell_screen.dart';
// (later) import 'add_payment_screen.dart';

class DayViewScreen extends StatefulWidget {
  final String day;

  const DayViewScreen({required this.day, super.key});

  @override
  State<DayViewScreen> createState() => _DayViewScreenState();
}

class _DayViewScreenState extends State<DayViewScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  late LocalDb _db;

  final _buySearch = TextEditingController();
  final _sellSearch = TextEditingController();
  final _paymentSearch = TextEditingController();

  List<Map<String, dynamic>> _buyOps = [];
  List<Map<String, dynamic>> _sellOps = [];
  List<Map<String, dynamic>> _paymentOps = [];

  @override
  void initState() {
    super.initState();
    _db = LocalDb.instance;
    _tabController = TabController(length: 3, vsync: this);

    _loadOps();
  }

  Future<void> _loadOps() async {
    _buyOps = await _db.getOpsForDayByTypeRaw(widget.day, "BUY");
    _sellOps = await _db.getOpsForDayByTypeRaw(widget.day, "SELL");
    _paymentOps = await _db.getOpsForDayByTypeRaw(widget.day, "PAYMENT");

    setState(() {});
  }

  // -------------------------------------------------------------
  // Helpers
  // -------------------------------------------------------------

  Widget _empty(String msg) =>
      Center(child: Text(msg, style: TextStyle(fontSize: 15)));

  Widget _searchBar(TextEditingController ctrl, Function onChanged) {
    return Padding(
      padding: EdgeInsets.all(12),
      child: TextField(
        controller: ctrl,
        onChanged: (v) => onChanged(),
        decoration: InputDecoration(
          hintText: "Search...",
          prefixIcon: Icon(Icons.search),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    );
  }

  // -------------------------------------------------------------
  // BUY card
  // -------------------------------------------------------------
  Widget _buyCard(Map<String, dynamic> op) {
    return Card(
      margin: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: ListTile(
        leading: Icon(Icons.shopping_cart, color: Colors.blue),
        title: Text(
          op['produceName'] ?? '',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
            "Qty: ${op['quantity']} kg\nSupplier: ${op['supplierId'] == '' ? 'Unknown' : op['supplierId']}"),
        trailing: Text(
          "Comm: ${op['commissionPct'] ?? 0}%",
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        onTap: () {
          _showBuyDetails(op);
        },
      ),
    );
  }

  void _showBuyDetails(Map<String, dynamic> op) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text("BUY Details"),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("Produce: ${op['produceName']}"),
            Text("Quantity: ${op['quantity']} kg"),
            Text("Supplier: ${op['supplierId']}"),
            Text("Commission: ${op['commissionPct']}%"),
            Text("Time: ${DateTime.fromMillisecondsSinceEpoch(op['timestamp'])}"),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text("Close"))
        ],
      ),
    );
  }

  // -------------------------------------------------------------
  // SELL card
  // -------------------------------------------------------------
  Widget _sellCard(Map<String, dynamic> op) {
    final total = (op['total'] ?? 0).toDouble();
    return Card(
      margin: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: ListTile(
        leading: Icon(Icons.local_mall, color: Colors.green),
        title: Text(
          op['produceName'] ?? '',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle:
            Text("Qty: ${op['quantity']} kg\nBuyer: ${op['buyerId'] ?? ''}"),
        trailing: Text(
          "₹$total",
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        onTap: () => _showSellDetails(op),
      ),
    );
  }

  void _showSellDetails(Map<String, dynamic> op) async {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text("SELL Details"),
        content: Text("""
Produce: ${op['produceName']}
Quantity: ${op['quantity']} kg
Rate: ₹${op['unitPrice']}
Buyer: ${op['buyerId']}
"""),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text("OK")),
        ],
      ),
    );
  }

  // -------------------------------------------------------------
  // PAYMENT card
  // -------------------------------------------------------------
  Widget _paymentCard(Map<String, dynamic> op) {
    final amt = (op['total'] ?? 0).toDouble();
    final isSupplier = (op['supplierId'] ?? '').isNotEmpty;

    return Card(
      margin: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: ListTile(
        leading: Icon(Icons.payments, color: Colors.purple),
        title: Text(
          isSupplier ? "Supplier Payment" : "Buyer Collection",
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(isSupplier
            ? "Paid to supplier: ${op['supplierId']}"
            : "Collected from buyer: ${op['buyerId']}"),
        trailing: Text("₹$amt",
            style: TextStyle(fontWeight: FontWeight.bold)),
        onTap: () => _showPaymentDetails(op),
      ),
    );
  }

  void _showPaymentDetails(Map<String, dynamic> op) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text("Payment Details"),
        content: Text("""
Type: PAYMENT
Amount: ₹${op['total']}
Supplier: ${op['supplierId']}
Buyer: ${op['buyerId']}
Note: ${op['note']}
Time: ${DateTime.fromMillisecondsSinceEpoch(op['timestamp'])}
        """),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text("Close"))
        ],
      ),
    );
  }

  // -------------------------------------------------------------
  // FAB action
  // -------------------------------------------------------------
  void _onFabPress() async {
    final index = _tabController.index;

    if (index == 0) {
      final ok = await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => AddBuyScreen(day: widget.day),
        ),
      );
      if (ok == true) _loadOps();
    } else if (index == 1) {
      final ok = await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => AddSellScreen(day: widget.day),
        ),
      );
      if (ok == true) _loadOps();
    } else {
      // PAYMENT (manual) - will add later
    }
  }

  // -------------------------------------------------------------
  // BUILD
  // -------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text("Day: ${widget.day}"),
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: "BUY"),
            Tab(text: "SELL"),
            Tab(text: "PAYMENTS"),
          ],
        ),
      ),

      floatingActionButton: FloatingActionButton(
        onPressed: _onFabPress,
        child: Icon(Icons.add),
      ),

      body: TabBarView(
        controller: _tabController,
        children: [
          _buildBuyTab(),
          _buildSellTab(),
          _buildPaymentTab(),
        ],
      ),
    );
  }

  // -------------------------------------------------------------
  // Tab builders
  // -------------------------------------------------------------
  Widget _buildBuyTab() {
    return Column(
      children: [
        _searchBar(_buySearch, () {
          setState(() {});
        }),
        Expanded(
          child: _buyOps.isEmpty
              ? _empty("No BUY entries")
              : ListView.builder(
                  itemCount: _buyOps.length,
                  itemBuilder: (_, i) => _buyCard(_buyOps[i]),
                ),
        )
      ],
    );
  }

  Widget _buildSellTab() {
    return Column(
      children: [
        _searchBar(_sellSearch, () => setState(() {})),
        Expanded(
          child: _sellOps.isEmpty
              ? _empty("No SELL entries")
              : ListView.builder(
                  itemCount: _sellOps.length,
                  itemBuilder: (_, i) => _sellCard(_sellOps[i]),
                ),
        )
      ],
    );
  }

  Widget _buildPaymentTab() {
    return Column(
      children: [
        _searchBar(_paymentSearch, () => setState(() {})),
        Expanded(
          child: _paymentOps.isEmpty
              ? _empty("No PAYMENTS")
              : ListView.builder(
                  itemCount: _paymentOps.length,
                  itemBuilder: (_, i) => _paymentCard(_paymentOps[i]),
                ),
        )
      ],
    );
  }
}
