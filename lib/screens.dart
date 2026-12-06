import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'common.dart';

class DeliveryHome extends StatefulWidget {
  const DeliveryHome({super.key});
  @override
  State<DeliveryHome> createState() => _DeliveryHomeState();
}

class _DeliveryHomeState extends State<DeliveryHome> {
  StreamSubscription? sub;
  bool first = true;
  int available = 0;

  @override
  void initState() {
    super.initState();
    sub = db.collection('orders').where('status', isEqualTo: 'ready').where('deliveryUid', isEqualTo: '').snapshots().listen((s) {
      if (!mounted) return;
      final fresh = !first && s.docChanges.any((c) => c.type == DocumentChangeType.added);
      first = false;
      setState(() => available = s.docs.length);
      if (fresh) ringAlert(context, '🛵 New delivery available!', 'Open the Available tab and tap Accept.');
    }, onError: (_) {});
  }

  @override
  void dispose() {
    sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 3,
        child: Scaffold(
          appBar: AppBar(
            title: Text('Delivery • ${session.name}'),
            actions: [IconButton(icon: const Icon(Icons.logout), tooltip: 'Logout', onPressed: logout)],
            bottom: TabBar(labelColor: kOrange, indicatorColor: kOrange, tabs: [
              Tab(text: available > 0 ? 'Available ($available)' : 'Available'),
              const Tab(text: 'My active'),
              const Tab(text: 'History'),
            ]),
          ),
          body: const TabBarView(children: [DeliveryAvailable(), DeliveryMine(active: true), DeliveryMine(active: false)]),
        ),
      );
}

Widget deliveryCard(BuildContext context, String id, Json o, List<Widget> actions) {
  final r = catalog.restaurantById((o['restaurantId'] ?? '') as String);
  final pickup = (r == null || r.address.isEmpty) ? '${o['restaurantName']}' : '${o['restaurantName']}\n${r.address}';
  return Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('Collect cash: ₹${o['total']}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
          Chip(label: Text(kLabel[o['status']] ?? '${o['status']}', style: const TextStyle(fontSize: 11)), visualDensity: VisualDensity.compact),
        ]),
        const SizedBox(height: 4),
        Text(itemsText(o)),
        const SizedBox(height: 6),
        const Text('Pickup from:', style: bold),
        Text(pickup),
        const SizedBox(height: 6),
        const Text('Deliver to:', style: bold),
        Text('${o['customerName']}'),
        SelectableText('📱 ${o['customerMobile']}'),
        Text('${o['address']}'),
        if (actions.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Wrap(spacing: 8, children: actions)),
      ]),
    ),
  );
}

class DeliveryAvailable extends StatelessWidget {
  const DeliveryAvailable({super.key});

  Future<void> accept(BuildContext context, String id) async {
    try {
      await db.runTransaction((t) async {
        final ref = db.collection('orders').doc(id);
        final s = await t.get(ref);
        final m = s.data() ?? <String, dynamic>{};
        if (m['status'] != 'ready' || (m['deliveryUid'] ?? '') != '') {
          throw 'This order was already taken by someone else';
        }
        t.update(ref, {'status': 'assigned', 'deliveryUid': session.uid, 'deliveryName': session.name, 'deliveryMobile': session.mobile});
      });
      if (context.mounted) snack(context, 'Order accepted ✅ See it in "My active"');
    } catch (e) {
      if (context.mounted) snack(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) => Live(
        db.collection('orders').where('status', isEqualTo: 'ready').where('deliveryUid', isEqualTo: ''),
        (c, docs) {
          if (docs.isEmpty) return const Center(child: Text('No orders waiting for delivery 🛵'));
          return ListView(
            padding: const EdgeInsets.all(12),
            children: docs.map((d) => deliveryCard(c, d.id, d.data(), [FilledButton(onPressed: () => accept(c, d.id), child: const Text('Accept delivery'))])).toList(),
          );
        },
      );
}

class DeliveryMine extends StatelessWidget {
  final bool active;
  const DeliveryMine({super.key, required this.active});

  @override
  Widget build(BuildContext context) => Live(
        db.collection('orders').where('deliveryUid', isEqualTo: session.uid),
        (c, docs) {
          final list = docs.where((d) {
            final s = d.data()['status'];
            final isActive = s == 'assigned' || s == 'picked' || s == 'out';
            return active ? isActive : !isActive;
          }).toList();
          if (list.isEmpty) return Center(child: Text(active ? 'No active deliveries' : 'No past deliveries yet'));
          return ListView(
            padding: const EdgeInsets.all(12),
            children: list.map((d) {
              final st = d.data()['status'] as String;
              final List<Widget> a = [];
              if (st == 'assigned') {
                a.add(FilledButton(onPressed: () => updateOrder(c, d.id, {'status': 'picked'}), child: const Text('Picked up')));
              } else if (st == 'picked') {
                a.add(FilledButton(onPressed: () => updateOrder(c, d.id, {'status': 'out'}), child: const Text('Out for delivery')));
              } else if (st == 'out') {
                a.add(FilledButton(onPressed: () => updateOrder(c, d.id, {'status': 'delivered'}), child: const Text('Delivered (cash collected)')));
              }
              return deliveryCard(c, d.id, d.data(), a);
            }).toList(),
          );
        },
      );
}
