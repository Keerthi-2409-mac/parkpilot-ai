import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'firebase_options.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ParkPilot AI',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        primaryColor: const Color(0xFF00E5C7),
        scaffoldBackgroundColor: const Color(0xFF0D1117),
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF00E5C7), brightness: Brightness.dark),
        cardColor: const Color(0xFF161B22),
      ),
      home: const LotsListScreen(),
    );
  }
}

// ---------------- SEED DATA (clean reset: mostly free slots) ----------------

Future<void> seedDatabase(BuildContext context) async {
  final cities = [
    {'city': 'Chennai', 'name': 'Chennai Central Parking', 'address': 'Chennai', 'carPrice': 40.0, 'bikePrice': 15.0},
    {'city': 'Madurai', 'name': 'Madurai Junction Parking', 'address': 'Madurai', 'carPrice': 30.0, 'bikePrice': 10.0},
    {'city': 'Trichy', 'name': 'Trichy Town Parking', 'address': 'Trichy', 'carPrice': 30.0, 'bikePrice': 10.0},
    {'city': 'Coimbatore', 'name': 'Coimbatore City Parking', 'address': 'Coimbatore', 'carPrice': 35.0, 'bikePrice': 12.0},
    {'city': 'Tirunelveli', 'name': 'Tirunelveli Main Parking', 'address': 'Tirunelveli', 'carPrice': 25.0, 'bikePrice': 10.0},
    {'city': 'Thoothukudi', 'name': 'Thoothukudi Port Parking', 'address': 'Thoothukudi', 'carPrice': 25.0, 'bikePrice': 10.0},
  ];

  final firestore = FirebaseFirestore.instance;

  // Delete old lots + slots
  final existing = await firestore.collection('parking_lots').get();
  for (var doc in existing.docs) {
    final slots = await doc.reference.collection('slots').get();
    for (var s in slots.docs) {
      await s.reference.delete();
    }
    await doc.reference.delete();
  }

  // Delete old booking history
  final oldBookings = await firestore.collection('bookings').get();
  for (var b in oldBookings.docs) {
    await b.reference.delete();
  }

  // Recreate cities with mostly free slots (only 2 occupied per city)
  for (var cityData in cities) {
    final lotRef = await firestore.collection('parking_lots').add({
      'name': cityData['name'],
      'city': cityData['city'],
      'address': cityData['address'],
      'carPrice': cityData['carPrice'],
      'bikePrice': cityData['bikePrice'],
      'basePrice': cityData['carPrice'],
      'totalSlots': 20,
    });

    final batch = firestore.batch();
    for (int i = 1; i <= 20; i++) {
      final slotType = i <= 10 ? 'car' : 'bike';
      final slotStatus = (i == 4 || i == 15) ? 'occupied' : 'free';
      final slotRef = lotRef.collection('slots').doc();
      batch.set(slotRef, {'slotNumber': 'A$i', 'type': slotType, 'status': slotStatus});
    }
    await batch.commit();
  }

  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Reset complete! Clean slots + booking history cleared.')),
    );
  }
}

// ---------------- HOME / LOTS LIST ----------------

class LotsListScreen extends StatelessWidget {
  const LotsListScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ParkPilot AI'),
        backgroundColor: const Color(0xFF0D1117),
        actions: [
          IconButton(
            icon: const Icon(Icons.cloud_upload),
            tooltip: 'Reset Demo Data',
            onPressed: () async {
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  backgroundColor: const Color(0xFF161B22),
                  title: const Text('Reset Database?'),
                  content: const Text('This clears all bookings and resets slots to mostly free (1-2 occupied per city). Continue?'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                    ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('Reset')),
                  ],
                ),
              );
              if (confirmed == true && context.mounted) {
                await seedDatabase(context);
              }
            },
          ),
          IconButton(
            icon: const Icon(Icons.map),
            tooltip: 'Parking Map',
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (context) => const ParkingMapScreen())),
          ),
          IconButton(
            icon: const Icon(Icons.bar_chart),
            tooltip: 'Analytics',
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (context) => const AnalyticsScreen())),
          ),
          IconButton(
            icon: const Icon(Icons.qr_code_scanner),
            tooltip: 'Scan QR at Gate',
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (context) => const ScannerScreen())),
          ),
        ],
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance.collection('parking_lots').snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) return Center(child: Text('Error: ${snapshot.error}'));
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final lots = snapshot.data!.docs;
          if (lots.isEmpty) {
            return Center(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Text('No parking lots found.'),
                const SizedBox(height: 12),
                const Text('Tap the cloud icon (top right) to seed demo data.', textAlign: TextAlign.center),
              ]),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: lots.length,
            itemBuilder: (context, index) {
              final lot = lots[index];
              final data = lot.data() as Map<String, dynamic>;
              return Card(
                margin: const EdgeInsets.only(bottom: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: ListTile(
                  contentPadding: const EdgeInsets.all(16),
                  leading: const Icon(Icons.local_parking, color: Color(0xFF00E5C7), size: 32),
                  title: Text(data['name'] ?? 'Unnamed Lot', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('${data['city'] ?? data['address'] ?? ''}\n${data['totalSlots'] ?? 0} slots • Car ₹${data['carPrice'] ?? data['basePrice'] ?? 0}/hr • Bike ₹${data['bikePrice'] ?? 0}/hr'),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => SlotsScreen(
                        lotId: lot.id,
                        lotName: data['name'] ?? '',
                        carPrice: (data['carPrice'] ?? data['basePrice'] ?? 0).toDouble(),
                        bikePrice: (data['bikePrice'] ?? 0).toDouble(),
                      ),
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

// ---------------- SLOTS GRID + BOOKING FORM ----------------

class SlotsScreen extends StatelessWidget {
  final String lotId;
  final String lotName;
  final double carPrice;
  final double bikePrice;
  const SlotsScreen({super.key, required this.lotId, required this.lotName, required this.carPrice, required this.bikePrice});

  Future<void> _openBookingForm(BuildContext context, String slotId, String slotNumber, String slotType) async {
    final driverNameController = TextEditingController();
    final plateController = TextEditingController();
    DateTime? arrival;
    DateTime? departure;

    final result = await showDialog<bool>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              backgroundColor: const Color(0xFF161B22),
              title: Text('Book Slot $slotNumber ($slotType)'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(controller: driverNameController, decoration: const InputDecoration(labelText: 'Driver Name')),
                    const SizedBox(height: 12),
                    TextField(controller: plateController, decoration: const InputDecoration(labelText: 'Vehicle Plate Number')),
                    const SizedBox(height: 16),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(arrival == null ? 'Select Arrival Date & Time' : 'Arrival: ${arrival!.day}/${arrival!.month}/${arrival!.year} ${arrival!.hour}:${arrival!.minute.toString().padLeft(2, '0')}'),
                      trailing: const Icon(Icons.calendar_today, size: 18),
                      onTap: () async {
                        final date = await showDatePicker(context: context, initialDate: DateTime.now(), firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 30)));
                        if (date == null) return;
                        final time = await showTimePicker(context: context, initialTime: TimeOfDay.now());
                        if (time == null) return;
                        setState(() => arrival = DateTime(date.year, date.month, date.day, time.hour, time.minute));
                      },
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(departure == null ? 'Select Departure Date & Time' : 'Departure: ${departure!.day}/${departure!.month}/${departure!.year} ${departure!.hour}:${departure!.minute.toString().padLeft(2, '0')}'),
                      trailing: const Icon(Icons.calendar_today, size: 18),
                      onTap: () async {
                        final date = await showDatePicker(context: context, initialDate: arrival ?? DateTime.now(), firstDate: arrival ?? DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 31)));
                        if (date == null) return;
                        final time = await showTimePicker(context: context, initialTime: TimeOfDay.now());
                        if (time == null) return;
                        setState(() => departure = DateTime(date.year, date.month, date.day, time.hour, time.minute));
                      },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                ElevatedButton(
                  onPressed: () {
                    if (driverNameController.text.trim().isEmpty || plateController.text.trim().isEmpty || arrival == null || departure == null) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please fill all fields')));
                      return;
                    }
                    if (departure!.isBefore(arrival!)) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Departure must be after arrival')));
                      return;
                    }
                    Navigator.pop(context, true);
                  },
                  child: const Text('Continue to Payment'),
                ),
              ],
            );
          },
        );
      },
    );

    if (result != true) return;

    final hours = departure!.difference(arrival!).inMinutes / 60.0;
    final pricePerHour = slotType == 'car' ? carPrice : bikePrice;
    final totalPrice = (hours * pricePerHour).clamp(pricePerHour, double.infinity);

    if (context.mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => PaymentScreen(
            lotId: lotId,
            lotName: lotName,
            slotId: slotId,
            slotNumber: slotNumber,
            slotType: slotType,
            driverName: driverNameController.text.trim(),
            vehiclePlate: plateController.text.trim(),
            arrival: arrival!,
            departure: departure!,
            amount: totalPrice,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(lotName)),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance.collection('parking_lots').doc(lotId).collection('slots').snapshots(),
        builder: (context, snapshot) {
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final slots = snapshot.data!.docs;
          final total = slots.length;
          final free = slots.where((s) => (s.data() as Map<String, dynamic>)['status'] == 'free').length;

          return Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                color: const Color(0xFF161B22),
                child: Text('$free of $total slots free', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF00E5C7)), textAlign: TextAlign.center),
              ),
              Expanded(
                child: GridView.builder(
                  padding: const EdgeInsets.all(16),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, mainAxisSpacing: 10, crossAxisSpacing: 10),
                  itemCount: slots.length,
                  itemBuilder: (context, index) {
                    final slot = slots[index];
                    final data = slot.data() as Map<String, dynamic>;
                    final isFree = data['status'] == 'free';
                    final slotNumber = data['slotNumber'] ?? '';
                    final slotType = data['type'] ?? 'car';
                    return GestureDetector(
                      onTap: isFree ? () => _openBookingForm(context, slot.id, slotNumber, slotType) : null,
                      child: Container(
                        decoration: BoxDecoration(
                          color: isFree ? (slotType == 'car' ? Colors.green.shade700 : Colors.blue.shade700) : Colors.grey.shade800,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(slotType == 'car' ? Icons.directions_car : Icons.two_wheeler, color: Colors.white, size: 18),
                              Text(slotNumber, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white)),
                              Text(isFree ? 'FREE' : 'BOOKED', style: const TextStyle(fontSize: 8, color: Colors.white70)),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// ---------------- PAYMENT SCREEN ----------------

class PaymentScreen extends StatefulWidget {
  final String lotId, lotName, slotId, slotNumber, slotType, driverName, vehiclePlate;
  final DateTime arrival, departure;
  final double amount;
  const PaymentScreen({
    super.key,
    required this.lotId,
    required this.lotName,
    required this.slotId,
    required this.slotNumber,
    required this.slotType,
    required this.driverName,
    required this.vehiclePlate,
    required this.arrival,
    required this.departure,
    required this.amount,
  });

  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends State<PaymentScreen> {
  String _method = 'upi';
  bool _processing = false;

  Future<void> _pay() async {
    setState(() => _processing = true);
    await Future.delayed(const Duration(seconds: 2));

    final bookingRef = await FirebaseFirestore.instance.collection('bookings').add({
      'lotId': widget.lotId,
      'lotName': widget.lotName,
      'slotId': widget.slotId,
      'slotNumber': widget.slotNumber,
      'slotType': widget.slotType,
      'driverName': widget.driverName,
      'vehiclePlate': widget.vehiclePlate,
      'arrivalTime': Timestamp.fromDate(widget.arrival),
      'departureTime': Timestamp.fromDate(widget.departure),
      'price': widget.amount,
      'paymentMethod': _method,
      'paymentStatus': 'paid',
      'status': 'confirmed',
      'createdAt': FieldValue.serverTimestamp(),
    });

    await FirebaseFirestore.instance.collection('parking_lots').doc(widget.lotId).collection('slots').doc(widget.slotId).update({'status': 'occupied'});

    if (mounted) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (context) => BookingConfirmationScreen(
            bookingId: bookingRef.id,
            slotNumber: widget.slotNumber,
            lotName: widget.lotName,
            driverName: widget.driverName,
            price: widget.amount,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Payment')),
      body: _processing
          ? const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircularProgressIndicator(color: Color(0xFF00E5C7)),
                  SizedBox(height: 20),
                  Text('Processing payment...', style: TextStyle(fontSize: 16)),
                ],
              ),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Card(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Order Summary', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                          const SizedBox(height: 12),
                          Text('${widget.lotName} • Slot ${widget.slotNumber}'),
                          Text('Driver: ${widget.driverName} • ${widget.vehiclePlate}', style: const TextStyle(color: Colors.white54, fontSize: 13)),
                          const Divider(height: 24),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Amount to Pay', style: TextStyle(fontSize: 16)),
                              Text('₹${widget.amount.toStringAsFixed(0)}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Color(0xFF00E5C7))),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  const Text('Select Payment Method', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                  const SizedBox(height: 12),
                  _paymentOption('upi', 'UPI', Icons.qr_code, 'Pay via Google Pay, PhonePe, Paytm'),
                  _paymentOption('card', 'Credit / Debit Card', Icons.credit_card, 'Visa, Mastercard, RuPay'),
                  _paymentOption('wallet', 'Wallet', Icons.account_balance_wallet, 'ParkPilot Wallet Balance'),
                  const SizedBox(height: 32),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
                    onPressed: _pay,
                    child: Text('Pay ₹${widget.amount.toStringAsFixed(0)}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _paymentOption(String value, String title, IconData icon, String subtitle) {
    final selected = _method == value;
    return GestureDetector(
      onTap: () => setState(() => _method = value),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFF161B22),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: selected ? const Color(0xFF00E5C7) : Colors.transparent, width: 2),
        ),
        child: Row(
          children: [
            Icon(icon, color: selected ? const Color(0xFF00E5C7) : Colors.white70),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text(subtitle, style: const TextStyle(fontSize: 11, color: Colors.white54)),
                ],
              ),
            ),
            Radio<String>(value: value, groupValue: _method, onChanged: (v) => setState(() => _method = v!), activeColor: const Color(0xFF00E5C7)),
          ],
        ),
      ),
    );
  }
}

// ---------------- BOOKING CONFIRMATION (QR) ----------------

class BookingConfirmationScreen extends StatelessWidget {
  final String bookingId, slotNumber, lotName, driverName;
  final double price;
  const BookingConfirmationScreen({super.key, required this.bookingId, required this.slotNumber, required this.lotName, required this.driverName, required this.price});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Booking Confirmed'), automaticallyImplyLeading: false),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.check_circle, color: Color(0xFF00E5C7), size: 64),
              const SizedBox(height: 12),
              const Text('Payment Successful', style: TextStyle(color: Color(0xFF00E5C7), fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text('Slot $slotNumber booked at $lotName', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
              Text('Driver: $driverName', style: const TextStyle(color: Colors.white70)),
              Text('Paid: ₹${price.toStringAsFixed(0)}', style: const TextStyle(color: Color(0xFF00E5C7), fontWeight: FontWeight.bold)),
              const SizedBox(height: 24),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                child: QrImageView(data: bookingId, version: QrVersions.auto, size: 220),
              ),
              const SizedBox(height: 16),
              Text('Booking ID: $bookingId', style: const TextStyle(fontSize: 12, color: Colors.white54)),
              const SizedBox(height: 32),
              ElevatedButton(
                onPressed: () => Navigator.popUntil(context, (route) => route.isFirst),
                child: const Text('Back to Home'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------- QR SCANNER (GATE) ----------------

class ScannerScreen extends StatefulWidget {
  const ScannerScreen({super.key});
  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen> {
  bool _handled = false;
  String? _resultText;
  bool _success = false;

  Future<void> _handleScan(String bookingId) async {
    if (_handled) return;
    setState(() => _handled = true);
    try {
      final doc = await FirebaseFirestore.instance.collection('bookings').doc(bookingId).get();
      if (!doc.exists) {
        setState(() { _resultText = 'Invalid booking. Access denied.'; _success = false; });
        return;
      }
      final data = doc.data()!;
      await FirebaseFirestore.instance.collection('bookings').doc(bookingId).update({'status': 'active'});
      setState(() {
        _resultText = 'Welcome ${data['driverName'] ?? ''}!\nSlot ${data['slotNumber']} at ${data['lotName']}.\nGate Opening...';
        _success = true;
      });
    } catch (e) {
      setState(() { _resultText = 'Error validating booking.'; _success = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Scan Entry QR')),
      body: _resultText == null
          ? MobileScanner(onDetect: (capture) {
              final barcodes = capture.barcodes;
              if (barcodes.isNotEmpty && barcodes.first.rawValue != null) _handleScan(barcodes.first.rawValue!);
            })
          : Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(_success ? Icons.check_circle : Icons.error, color: _success ? const Color(0xFF00E5C7) : Colors.redAccent, size: 72),
                    const SizedBox(height: 20),
                    Text(_resultText!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 32),
                    ElevatedButton(onPressed: () => setState(() { _resultText = null; _handled = false; }), child: const Text('Scan Another')),
                  ],
                ),
              ),
            ),
    );
  }
}

// ---------------- ANALYTICS ----------------

class AnalyticsScreen extends StatelessWidget {
  const AnalyticsScreen({super.key});

  String _formatDate(Timestamp? ts) {
    if (ts == null) return '-';
    final d = ts.toDate();
    return '${d.day}/${d.month}/${d.year} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Parking Analytics')),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance.collection('bookings').orderBy('createdAt', descending: true).snapshots(),
        builder: (context, bookingSnapshot) {
          final bookings = bookingSnapshot.data?.docs ?? [];
          final totalBookings = bookings.length;
          double totalRevenue = 0;
          for (var b in bookings) {
            final d = b.data() as Map<String, dynamic>;
            totalRevenue += (d['price'] ?? 0).toDouble();
          }
          return StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance.collection('parking_lots').snapshots(),
            builder: (context, lotSnapshot) {
              if (!lotSnapshot.hasData) return const Center(child: CircularProgressIndicator());
              final lots = lotSnapshot.data!.docs;
              final totalLocations = lots.length;
              return FutureBuilder<List<QuerySnapshot>>(
                future: Future.wait(lots.map((lot) => lot.reference.collection('slots').get()).toList()),
                builder: (context, slotsSnapshot) {
                  if (!slotsSnapshot.hasData) return const Center(child: CircularProgressIndicator());
                  int totalSlots = 0, totalOccupied = 0;
                  for (var slotQuery in slotsSnapshot.data!) {
                    totalSlots += slotQuery.docs.length;
                    totalOccupied += slotQuery.docs.where((s) => (s.data() as Map<String, dynamic>)['status'] == 'occupied').length;
                  }
                  return ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      GridView.count(
                        crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
                        mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 1.4,
                        children: [
                          _statCard('Total Bookings', '$totalBookings', Icons.receipt_long, Colors.orangeAccent),
                          _statCard('Revenue', '₹${totalRevenue.toStringAsFixed(0)}', Icons.currency_rupee, Colors.greenAccent),
                          _statCard('Occupied Slots', '$totalOccupied / $totalSlots', Icons.local_parking, Colors.redAccent),
                          _statCard('Locations', '$totalLocations', Icons.location_city, const Color(0xFF00E5C7)),
                        ],
                      ),
                      const SizedBox(height: 24),
                      const Text('Per-Location Breakdown', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 12),
                      ...lots.map((lot) {
                        final lotData = lot.data() as Map<String, dynamic>;
                        return StreamBuilder<QuerySnapshot>(
                          stream: lot.reference.collection('slots').snapshots(),
                          builder: (context, slotSnap) {
                            if (!slotSnap.hasData) return const SizedBox();
                            final slots = slotSnap.data!.docs;
                            final total = slots.length;
                            final occupied = slots.where((s) => (s.data() as Map<String, dynamic>)['status'] == 'occupied').length;
                            final free = total - occupied;
                            final pct = total == 0 ? 0.0 : (occupied / total * 100);
                            return Card(
                              margin: const EdgeInsets.only(bottom: 16),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Row(
                                  children: [
                                    SizedBox(
                                      height: 90, width: 90,
                                      child: PieChart(PieChartData(sectionsSpace: 2, centerSpaceRadius: 20, sections: [
                                        PieChartSectionData(value: occupied == 0 ? 0.001 : occupied.toDouble(), color: Colors.redAccent, title: '', radius: 30),
                                        PieChartSectionData(value: free == 0 ? 0.001 : free.toDouble(), color: const Color(0xFF00E5C7), title: '', radius: 30),
                                      ])),
                                    ),
                                    const SizedBox(width: 16),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(lotData['name'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                                          Text('${pct.toStringAsFixed(0)}% full • $occupied/$total occupied', style: const TextStyle(color: Colors.white54, fontSize: 12)),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        );
                      }),
                      const SizedBox(height: 24),
                      const Text('Recent Bookings', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 12),
                      if (bookings.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 20), child: Text('No bookings yet.', style: TextStyle(color: Colors.white54))),
                      ...bookings.map((b) {
                        final d = b.data() as Map<String, dynamic>;
                        return Card(
                          margin: const EdgeInsets.only(bottom: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text('${d['driverName'] ?? 'Unknown'} • ${d['vehiclePlate'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                                    Text('₹${(d['price'] ?? 0).toStringAsFixed(0)}', style: const TextStyle(color: Color(0xFF00E5C7), fontWeight: FontWeight.bold)),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text('${d['lotName'] ?? ''} • Slot ${d['slotNumber'] ?? ''} • ${(d['paymentMethod'] ?? 'upi').toString().toUpperCase()}', style: const TextStyle(color: Colors.white54, fontSize: 12)),
                                const SizedBox(height: 8),
                                Row(children: [const Icon(Icons.login, size: 14, color: Colors.greenAccent), const SizedBox(width: 4), Text('Start: ${_formatDate(d['arrivalTime'])}', style: const TextStyle(fontSize: 12))]),
                                const SizedBox(height: 4),
                                Row(children: [const Icon(Icons.logout, size: 14, color: Colors.redAccent), const SizedBox(width: 4), Text('End: ${_formatDate(d['departureTime'])}', style: const TextStyle(fontSize: 12))]),
                              ],
                            ),
                          ),
                        );
                      }),
                    ],
                  );
                },
              );
            },
          );
        },
      ),
    );
  }

  Widget _statCard(String label, String value, IconData icon, Color color) {
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 26),
            const SizedBox(height: 8),
            Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            Text(label, style: const TextStyle(fontSize: 12, color: Colors.white54)),
          ],
        ),
      ),
    );
  }
}

// ---------------- REAL MAP (OpenStreetMap - Free) ----------------

class ParkingMapScreen extends StatelessWidget {
  const ParkingMapScreen({super.key});
  static const Map<String, LatLng> cityCoords = {
    'Chennai': LatLng(13.0827, 80.2707),
    'Madurai': LatLng(9.9252, 78.1198),
    'Trichy': LatLng(10.7905, 78.7047),
    'Coimbatore': LatLng(11.0168, 76.9558),
    'Tirunelveli': LatLng(8.7139, 77.7567),
    'Thoothukudi': LatLng(8.7642, 78.1348),
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Parking Map')),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance.collection('parking_lots').snapshots(),
        builder: (context, snapshot) {
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final lots = snapshot.data!.docs;
          List<Marker> markers = [];
          for (var lot in lots) {
            final data = lot.data() as Map<String, dynamic>;
            final city = data['city'] ?? data['address'] ?? '';
            final coord = cityCoords[city] ?? const LatLng(11.1271, 78.6569);
            markers.add(Marker(
              point: coord, width: 60, height: 60,
              child: GestureDetector(
                onTap: () {
                  showModalBottomSheet(
                    context: context,
                    backgroundColor: const Color(0xFF161B22),
                    builder: (context) => Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(data['name'] ?? '', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 8),
                          Text('${data['totalSlots'] ?? 0} slots • Car ₹${data['carPrice'] ?? data['basePrice'] ?? 0}/hr'),
                          const SizedBox(height: 16),
                          ElevatedButton(
                            onPressed: () {
                              Navigator.pop(context);
                              Navigator.push(context, MaterialPageRoute(builder: (context) => SlotsScreen(
                                lotId: lot.id, lotName: data['name'] ?? '',
                                carPrice: (data['carPrice'] ?? data['basePrice'] ?? 0).toDouble(),
                                bikePrice: (data['bikePrice'] ?? 0).toDouble(),
                              )));
                            },
                            child: const Text('View Slots'),
                          ),
                        ],
                      ),
                    ),
                  );
                },
                child: const Icon(Icons.location_on, color: Color(0xFF00E5C7), size: 40),
              ),
            ));
          }
          return FlutterMap(
            options: const MapOptions(initialCenter: LatLng(11.1271, 78.6569), initialZoom: 7),
            children: [
              TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'com.example.parkpilot_ai'),
              MarkerLayer(markers: markers),
            ],
          );
        },
      ),
    );
  }
}