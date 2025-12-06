import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../services/local_db.dart';

class ProduceScreen extends StatefulWidget {
  @override
  State<ProduceScreen> createState() => _ProduceScreenState();
}

class _ProduceScreenState extends State<ProduceScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  late LocalDb _db;
  List<Map<String, dynamic>> _produce = [];

  @override
  void initState() {
    super.initState();
    _db = LocalDb.instance;
    _loadProduce();
  }

  Future<void> _loadProduce() async {
    final list = await _db.listProduce(q: _searchCtrl.text.trim());
    setState(() => _produce = list);
  }

  // -------------------------------
  // ADD / EDIT BOTTOM SHEET
  // -------------------------------
  void _showAddEditSheet({Map<String, dynamic>? existing}) {
    final isEdit = existing != null;
    final TextEditingController nameCtrl =
        TextEditingController(text: existing?['name'] ?? '');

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
                isEdit ? "Edit Produce" : "Add Produce",
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 16),

              TextField(
                controller: nameCtrl,
                decoration: InputDecoration(
                  labelText: "Produce Name",
                  border: OutlineInputBorder(),
                ),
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
                        'meta': '',
                        'last_used': DateTime.now().millisecondsSinceEpoch,
                      };

                      await _db.insertProduce(map);
                      Navigator.pop(ctx);
                      await _loadProduce();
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

  // -------------------------------
  // DELETE CONFIRMATION
  // -------------------------------
  void _confirmDelete(Map<String, dynamic> item) {
    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: Text("Delete '${item['name']}'?"),
          content: Text("This will remove it from the produce list."),
          actions: [
            TextButton(
              child: Text("Cancel"),
              onPressed: () => Navigator.pop(ctx),
            ),
            ElevatedButton(
              child: Text("Delete"),
              onPressed: () async {
                await _db.deleteProduce(item['id']);   // ⭐ FIXED
                Navigator.pop(ctx);
                await _loadProduce();
              },
            ),
          ],
        );
      },
    );
  }

  // -------------------------------
  // CARD TILE
  // -------------------------------
  Widget _produceCard(Map<String, dynamic> item) {
    return Card(
      margin: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ListTile(
        leading: Icon(Icons.eco, color: Colors.green),
        title: Text(
          item['name'],
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        onTap: () => _showAddEditSheet(existing: item),
        onLongPress: () => _confirmDelete(item),
        trailing: Icon(Icons.chevron_right),
      ),
    );
  }

  // -------------------------------
  // BUILD
  // -------------------------------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text("Produce"),
      ),

      floatingActionButton: FloatingActionButton(
        child: Icon(Icons.add),
        onPressed: () => _showAddEditSheet(),
      ),

      body: Column(
        children: [
          SizedBox(height: 12),

          Padding(
            padding: EdgeInsets.symmetric(horizontal: 12),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (v) => _loadProduce(),
              decoration: InputDecoration(
                hintText: "Search produce...",
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),

          SizedBox(height: 12),

          Expanded(
            child: _produce.isEmpty
                ? Center(child: Text("No produce found"))
                : ListView.builder(
                    itemCount: _produce.length,
                    itemBuilder: (ctx, i) => _produceCard(_produce[i]),
                  ),
          ),
        ],
      ),
    );
  }
}
