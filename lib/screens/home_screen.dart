import 'package:flutter/material.dart';
import '../services/local_db.dart';
import 'buyers_screen.dart';
import 'suppliers_screen.dart';
import 'produce_screen.dart';
import 'day_view_screen.dart'; // ★ ADDED

class HomeScreen extends StatefulWidget {
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late LocalDb _db;
  List<String> days = [];
  bool todayExists = false;

  @override
  void initState() {
    super.initState();
    _db = LocalDb.instance;
    _loadDays();
  }

  // ---- LOAD DAYS ----
  Future<void> _loadDays() async {
    final list = await _db.getAllDays();
    final today = _todayString();

    setState(() {
      todayExists = list.contains(today);
      days = list.where((d) => d != today).toList();
    });
  }

  // ---- TODAY STRING ----
  String _todayString() {
    final now = DateTime.now();
    return "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";
  }

  // ---- DRAWER ----
  void _openBuyers() {
    Navigator.pop(context);
    Navigator.push(context, MaterialPageRoute(builder: (_) => BuyersScreen()));
  }

  void _openSuppliers() {
    Navigator.pop(context);
    Navigator.push(context, MaterialPageRoute(builder: (_) => SuppliersScreen()));
  }

  void _openProduce() {
    Navigator.pop(context);
    Navigator.push(context, MaterialPageRoute(builder: (_) => ProduceScreen()));
  }

  Widget _buildDrawer() {
    return Drawer(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          DrawerHeader(
            decoration: BoxDecoration(color: Colors.indigo),
            child: Text(
              "Mandi Trader",
              style: TextStyle(color: Colors.white, fontSize: 22),
            ),
          ),
          ListTile(
            leading: Icon(Icons.people),
            title: Text("Buyers"),
            onTap: _openBuyers,
          ),
          ListTile(
            leading: Icon(Icons.local_shipping),
            title: Text("Suppliers"),
            onTap: _openSuppliers,
          ),
          ListTile(
            leading: Icon(Icons.eco),
            title: Text("Produce"),
            onTap: _openProduce,
          ),
        ],
      ),
    );
  }

  // ---- ADD DAY ----
  Future<void> _addToday() async {
    final today = _todayString();
    if (!todayExists) {
      await _db.addDay(today);
    }
    await _loadDays();
  }

  Future<void> _addDay() async {
    final now = DateTime.now();

    final picked = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: now.subtract(Duration(days: 7)),
      lastDate: now.add(Duration(days: 1)),
    );

    if (picked == null) return;

    final dayStr =
        "${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}";

    final exists = await _db.dayExists(dayStr);
    if (exists) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Day already exists")),
      );
      return;
    }

    await _db.addDay(dayStr);
    await _loadDays();
  }

  // ---- DELETE DAY DIALOG ----
  Future<void> _confirmDeleteDay(String day) async {
    int timer = 4;
    bool enabled = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setState) {
            if (timer == 4) {
              Future.doWhile(() async {
                await Future.delayed(Duration(seconds: 1));
                setState(() {
                  timer -= 1;
                  if (timer <= 0) {
                    enabled = true;
                  }
                });
                return timer > 0;
              });
            }

            return AlertDialog(
              title: Text("Delete $day ?"),
              content: Text(
                "This will delete all BUY, SELL, PAYMENT, price-locks and inventory "
                "entries for this day.\n\n"
                "You cannot undo locally.",
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text("Cancel"),
                ),
                ElevatedButton(
                  onPressed: enabled
                      ? () async {
                          await _db.deleteDay(day);
                          Navigator.pop(ctx);
                          await _loadDays();
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text("$day deleted")),
                          );
                        }
                      : null,
                  child: Text(enabled ? "Delete" : "Delete ($timer)"),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // ---- TODAY TILE ----
  Widget _todayTile() {
    final today = _todayString();

    if (todayExists) {
      return Column(
        children: [
          ListTile(
            title: Text(
              "$today (Today)",
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Text("0 buys • ₹0 due   |   0 sells • ₹0 due"),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => DayViewScreen(day: today),
                ),
              );
            },
            onLongPress: () => _confirmDeleteDay(today),
            trailing: Icon(Icons.chevron_right),
          ),
          Divider(thickness: 2),
        ],
      );
    }

    return Column(
      children: [
        ListTile(
          title: Text(
            "$today (Today)",
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          subtitle: Text("Tap to create today's entry"),
          trailing: ElevatedButton(
            onPressed: _addToday,
            child: Text("Add"),
          ),
          onTap: _addToday,
        ),
        Divider(thickness: 2),
      ],
    );
  }

  // ---- OTHER DAY TILE ----
  Widget _dayTile(String day) {
    return Column(
      children: [
        ListTile(
          title: Text(day),
          subtitle: Text("0 buys • ₹0 due   |   0 sells • ₹0 due"),
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => DayViewScreen(day: day),
              ),
            );
          },
          onLongPress: () => _confirmDeleteDay(day),
          trailing: Icon(Icons.chevron_right),
        ),
        Divider(height: 1),
      ],
    );
  }

  // ---- BUILD ----
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text("Mandi Trader")),
      drawer: _buildDrawer(),

      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addDay,
        label: Text("Add Day"),
        icon: Icon(Icons.add),
      ),

      body: RefreshIndicator(
        onRefresh: _loadDays,
        child: ListView(
          children: [
            _todayTile(),
            ...days.map(_dayTile).toList(),
          ],
        ),
      ),
    );
  }
}
