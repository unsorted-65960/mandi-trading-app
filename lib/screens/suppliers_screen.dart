import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../services/local_db.dart';

class SuppliersScreen extends StatefulWidget {
  @override
  State<SuppliersScreen> createState() => _SuppliersScreenState();
}

class _SuppliersScreenState extends State<SuppliersScreen> {
  late LocalDb _db;
  final TextEditingController _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _suppliers = [];

  @override
  void initState() {
    super.initState();
    _db = LocalDb.instance;
    _loadSuppliers();
  }

  Future<void> _loadSuppliers() async {
    final list = await _db.listSuppliers(q: _searchCtrl.text.trim());
    setState(() => _suppliers = list);
  }

  // ------------------------------------------------------------
  // ADD / EDIT bottom sheet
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
                isEdit ? "Edit Supplier" : "Add Supplier",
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

                      await _db.insertSupplier(map);
                      Navigator.pop(ctx);
                      await _loadSuppliers();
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
  // Info popup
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
  // Delete confirmation
  // ------------------------------------------------------------
  void _confirmDelete(Map<String, dynamic> item) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text("Delete '${item['name']}'?"),
        content: Text("This will remove the supplier from your list."),
        actions: [
          TextButton(
            child: Text("Cancel"),
            onPressed: () => Navigator.pop(ctx),
          ),
          ElevatedButton(
            child: Text("Delete"),
            onPressed: () async {
              await _db.deleteSupplier(item['id']);   // ⭐ FIXED
              Navigator.pop(ctx);
              await _loadSuppliers();
            },
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------
  // Card widget
  // ------------------------------------------------------------
  Widget _supplierCard(Map<String, dynamic> item) {
    return Card(
      margin: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ListTile(
        leading: Icon(Icons.local_shipping, color: Colors.deepOrange),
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
        title: Text("Suppliers"),
      ),

      floatingActionButton: FloatingActionButton(
        child: Icon(Icons.add),
        onPressed: () => _showAddEditSheet(),
      ),

      body: Column(
        children: [
          SizedBox(height: 12),

          // search bar
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 12),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (v) => _loadSuppliers(),
              decoration: InputDecoration(
                hintText: "Search suppliers...",
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),

          SizedBox(height: 12),

          Expanded(
            child: _suppliers.isEmpty
                ? Center(child: Text("No suppliers found"))
                : ListView.builder(
                    itemCount: _suppliers.length,
                    itemBuilder: (ctx, i) => _supplierCard(_suppliers[i]),
                  ),
          ),
        ],
      ),
    );
  }
}
