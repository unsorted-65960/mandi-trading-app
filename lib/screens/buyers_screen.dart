import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../services/local_db.dart';

class BuyersScreen extends StatefulWidget {
  @override
  State<BuyersScreen> createState() => _BuyersScreenState();
}

class _BuyersScreenState extends State<BuyersScreen> {
  late LocalDb _db;
  final TextEditingController _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _buyers = [];

  @override
  void initState() {
    super.initState();
    _db = LocalDb.instance;
    _loadBuyers();
  }

  Future<void> _loadBuyers() async {
    final list = await _db.listBuyers(q: _searchCtrl.text.trim());
    setState(() => _buyers = list);
  }

  // ------------------------------------------------------------
  // ADD / EDIT SHEET
  // ------------------------------------------------------------
  void _showAddEditSheet({Map<String, dynamic>? existing}) {
    final isEdit = existing != null;

    final TextEditingController nameCtrl =
        TextEditingController(text: existing?['name'] ?? '');
    final TextEditingController phoneCtrl =
        TextEditingController(text: existing?['phone'] ?? '');
    final TextEditingController addressCtrl =
        TextEditingController(text: existing?['meta'] ?? '');

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                isEdit ? "Edit Buyer" : "Add Buyer",
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 16),

              TextField(
                controller: nameCtrl,
                decoration: InputDecoration(
                  labelText: "Name",
                  border: OutlineInputBorder(),
                ),
              ),

              SizedBox(height: 12),

              TextField(
                controller: phoneCtrl,
                decoration: InputDecoration(
                  labelText: "Phone Number",
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.phone,
              ),

              SizedBox(height: 12),

              TextField(
                controller: addressCtrl,
                decoration: InputDecoration(
                  labelText: "Address",
                  border: OutlineInputBorder(),
                ),
                maxLines: 2,
              ),

              SizedBox(height: 20),

              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    child: Text("Cancel"),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                  SizedBox(width: 12),
                  ElevatedButton(
                    child: Text(isEdit ? "Save" : "Add"),
                    onPressed: () async {
                      final name = nameCtrl.text.trim();
                      if (name.isEmpty) return;

                      final map = {
                        'id': isEdit ? existing!['id'] : Uuid().v4(),
                        'name': name,
                        'phone': phoneCtrl.text.trim(),
                        'meta': addressCtrl.text.trim(),
                        'last_used': DateTime.now().millisecondsSinceEpoch,
                      };

                      await _db.insertBuyer(map);
                      Navigator.pop(ctx);
                      await _loadBuyers();
                    },
                  ),
                ],
              )
            ],
          ),
        );
      },
    );
  }

  // ------------------------------------------------------------
  // INFO POPUP
  // ------------------------------------------------------------
  void _showInfoPopup(Map<String, dynamic> item) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(item['name']),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (item['phone'] != null && item['phone'].toString().isNotEmpty)
              Text("📞 ${item['phone']}"),
            SizedBox(height: 8),
            if (item['meta'] != null && item['meta'].toString().isNotEmpty)
              Text("📍 ${item['meta']}"),
          ],
        ),
        actions: [
          TextButton(
            child: Text("Close"),
            onPressed: () => Navigator.pop(ctx),
          )
        ],
      ),
    );
  }

  // ------------------------------------------------------------
  // DELETE CONFIRMATION
  // ------------------------------------------------------------
  void _confirmDelete(Map<String, dynamic> item) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text("Delete '${item['name']}'?"),
        content: Text("This will permanently remove the buyer."),
        actions: [
          TextButton(
            child: Text("Cancel"),
            onPressed: () => Navigator.pop(ctx),
          ),
          ElevatedButton(
            child: Text("Delete"),
            onPressed: () async {
              await _db.deleteBuyer(item['id']);  // ⭐ FIXED
              Navigator.pop(ctx);
              await _loadBuyers();
            },
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------
  // BUYER CARD
  // ------------------------------------------------------------
  Widget _buyerCard(Map<String, dynamic> item) {
    return Card(
      margin: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ListTile(
        leading: Icon(Icons.person, color: Colors.indigo),
        title: Text(
          item['name'],
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        subtitle: item['phone'] != null && item['phone'].toString().isNotEmpty
            ? Text(item['phone'])
            : null,
        onTap: () => _showInfoPopup(item),
        onLongPress: () => _confirmDelete(item),
        trailing: IconButton(
          icon: Icon(Icons.edit),
          onPressed: () => _showAddEditSheet(existing: item),
        ),
      ),
    );
  }

  // ------------------------------------------------------------
  // BUILD UI
  // ------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text("Buyers"),
      ),

      floatingActionButton: FloatingActionButton(
        child: Icon(Icons.add),
        onPressed: () => _showAddEditSheet(),
      ),

      body: Column(
        children: [
          SizedBox(height: 12),

          // SEARCH BAR
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 12),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (v) => _loadBuyers(),
              decoration: InputDecoration(
                hintText: "Search buyers...",
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),

          SizedBox(height: 12),

          Expanded(
            child: _buyers.isEmpty
                ? Center(child: Text("No buyers found"))
                : ListView.builder(
                    itemCount: _buyers.length,
                    itemBuilder: (ctx, i) => _buyerCard(_buyers[i]),
                  ),
          ),
        ],
      ),
    );
  }
}
