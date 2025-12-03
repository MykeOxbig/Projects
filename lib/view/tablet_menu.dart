import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tablet_ui/database/tablet_db.dart';
import 'package:tablet_ui/widgets/dialogs.dart';
import '../model/tablet_model.dart';
import 'package:http/http.dart' as http;
import 'package:wakelock_plus/wakelock_plus.dart';

class TabletMenu extends StatefulWidget {
  const TabletMenu({super.key});

  @override
  State<TabletMenu> createState() => _TabletMenuState();
}

class _TabletMenuState extends State<TabletMenu> with WidgetsBindingObserver {
  final ProductDatabase _productDatabase = ProductDatabase();
  final SupabaseClient _client = Supabase.instance.client;

  // ESP32 Configuration
  static const String esp32Ip = "192.168.100.95";
  
  final PageController _carouselController = PageController(
    viewportFraction: 0.9,
  );
  Timer? _carouselTimer;
  int _carouselLength = 0;
  int _carouselIndex = 0;

  @override
  void initState() {
    super.initState();
    
    // Prevent screen from sleeping
    WakelockPlus.enable();
    
    // Add lifecycle observer
    WidgetsBinding.instance.addObserver(this);
    
    _carouselTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted || _carouselLength <= 1 || !_carouselController.hasClients) return;
      final current = (_carouselController.page ?? 0).round();
      final next = (current + 1) % _carouselLength;
      _carouselController.animateToPage(
        next,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeInOut,
      );
    });
  }

  @override
  void dispose() {
    // Re-enable sleep when leaving the screen
    WakelockPlus.disable();
    
    // Remove lifecycle observer
    WidgetsBinding.instance.removeObserver(this);
    
    _carouselTimer?.cancel();
    _carouselController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    
    // Re-enable wakelock when app comes back to foreground
    if (state == AppLifecycleState.resumed) {
      print('📱 App resumed - ensuring wakelock is active');
      WakelockPlus.enable();
    }
  }

  // Reset coin payment on ESP32
  Future<void> _resetESP32Payment() async {
    try {
      final response = await http.get(Uri.parse('http://$esp32Ip/reset')).timeout(
        const Duration(seconds: 3),
      );
      print('Reset ESP32: ${response.statusCode}');
    } catch (e) {
      print('Failed to reset ESP32 payment: $e');
    }
  }

  // Send dispense command to ESP32
  Future<bool> _sendDispenseCommand(int row, int col) async {
    try {
      final response = await http.get(
        Uri.parse('http://$esp32Ip/dispense?row=$row&col=$col'),
      ).timeout(const Duration(seconds: 5));
      
      print('Dispense command: ${response.statusCode}');
      return response.statusCode == 200;
    } catch (e) {
      print('Failed to send dispense command: $e');
      return false;
    }
  }

  // STEP 1: Show confirmation modal
  void _showConfirmationDialog(BuildContext context, TabletProduct product) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Confirm Purchase',
          style: TextStyle(fontWeight: FontWeight.bold, fontFamily: 'Poppins'),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.network(
                _publicImageUrl(product.imageUrl, width: 200, height: 200),
                height: 120,
                width: 120,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Image.asset(
                  'assets/images/Kondom.jpg',
                  height: 120,
                  width: 120,
                  fit: BoxFit.cover,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              product.productName,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                fontFamily: 'Poppins',
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Price: ₱${product.price}',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Color(0xFF8C2222),
                fontFamily: 'Poppins',
              ),
            ),
            if (product.coilRow != null && product.coilCol != null) ...[
              const SizedBox(height: 4),
              Text(
                'Location: Row ${product.coilRow}, Col ${product.coilCol}',
                style: TextStyle(
                  fontSize: 13,
                  color: Colors.grey[600],
                  fontFamily: 'Poppins',
                ),
              ),
            ],
          ],
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(context),
            style: OutlinedButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text('CANCEL'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context);
              Future.microtask(() {
                if (mounted) {
                  _startPaymentCountdown(this.context, product);
                }
              });
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF8C2222),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text(
              'CONFIRM',
              style: TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  // STEP 2: Payment countdown with real-time polling
  void _startPaymentCountdown(BuildContext context, TabletProduct product) async {
    int remainingSeconds = 60;
    bool paymentComplete = false;
    Timer? countdownTimer;
    Timer? paymentPollingTimer;

    final double requiredAmount = double.tryParse(product.price) ?? 0;
    double amountPaid = 0.0;

    // Reset payment FIRST
    print('🔄 Resetting payment...');
    await _resetESP32Payment();
    await Future.delayed(const Duration(milliseconds: 500));

    if (!context.mounted) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => WillPopScope(
        onWillPop: () async => false,
        child: StatefulBuilder(
          builder: (context, setState) {
            // Start countdown
            countdownTimer ??= Timer.periodic(const Duration(seconds: 1), (timer) {
              if (!mounted || paymentComplete) {
                timer.cancel();
                return;
              }

              if (remainingSeconds <= 0) {
                timer.cancel();
                paymentPollingTimer?.cancel();
                if (Navigator.canPop(dialogContext)) {
                  Navigator.pop(dialogContext);
                  _showTimeoutDialog(context);
                }
              } else {
                setState(() => remainingSeconds--);
              }
            });

            // Poll Supabase every 500ms for payment updates
            paymentPollingTimer ??= Timer.periodic(const Duration(milliseconds: 500), (timer) async {
              if (!mounted || paymentComplete) {
                timer.cancel();
                return;
              }

              try {
                // Query the coin_payments table for id=1
                final response = await _client
                    .from('coin_payments')
                    .select('total_amount')
                    .eq('id', 1)
                    .maybeSingle();

                if (response != null && mounted) {
                  final newAmount = (response['total_amount'] ?? 0).toDouble();
                  
                  // Only update if amount changed
                  if (newAmount != amountPaid) {
                    print('💰 Payment update: ₱$newAmount');
                    setState(() => amountPaid = newAmount);

                    // Check if payment is complete
                    if (amountPaid >= requiredAmount) {
                      print('✅ Payment complete!');
                      paymentComplete = true;
                      countdownTimer?.cancel();
                      paymentPollingTimer?.cancel();
                      
                      if (Navigator.canPop(dialogContext)) {
                        Navigator.pop(dialogContext);
                        _processSuccessfulPayment(context, product);
                      }
                    }
                  }
                }
              } catch (e) {
                print('Error polling payment: $e');
              }
            });

            final remainingAmount = (requiredAmount - amountPaid).clamp(0, requiredAmount);

            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              title: Row(
                children: const [
                  Icon(Icons.payment, color: Color(0xFF8C2222), size: 28),
                  SizedBox(width: 12),
                  Text(
                    'Insert Coins',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Poppins',
                    ),
                  ),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Countdown
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.orange.shade50,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.orange.shade200),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.timer, color: Colors.orange.shade700),
                        const SizedBox(width: 8),
                        Text(
                          '$remainingSeconds seconds',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                            color: Colors.orange.shade700,
                            fontFamily: 'Poppins',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Amount display
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          const Color(0xFF8C2222),
                          const Color(0xFFbd1819),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      children: [
                        const Text(
                          'Remaining Amount',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 14,
                            fontFamily: 'Poppins',
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '₱${remainingAmount.toStringAsFixed(2)}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 36,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'Poppins',
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Paid: ₱${amountPaid.toStringAsFixed(2)} / ₱${requiredAmount.toStringAsFixed(2)}',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 13,
                            fontFamily: 'Poppins',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Progress bar
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: requiredAmount > 0 ? (amountPaid / requiredAmount).clamp(0.0, 1.0) : 0.0,
                      minHeight: 12,
                      backgroundColor: Colors.grey[300],
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        Color(0xFF8C2222),
                      ),
                    ),
                  ),
                ],
              ),
              actions: [
                OutlinedButton(
                  onPressed: () {
                    countdownTimer?.cancel();
                    paymentPollingTimer?.cancel();
                    _resetESP32Payment();
                    Navigator.pop(dialogContext);
                  },
                  style: OutlinedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('CANCEL'),
                ),
              ],
            );
          },
        ),
      ),
    ).then((_) {
      countdownTimer?.cancel();
      paymentPollingTimer?.cancel();
    });
  }

  // STEP 3: Process successful payment
  Future<void> _processSuccessfulPayment(
    BuildContext context,
    TabletProduct product,
  ) async {
    if (!context.mounted) return;
    
    print('📱 Showing loading dialog...');
    
    // Store dialog context
    BuildContext? dialogContext;
    
    // Show simple loading dialog
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        dialogContext = ctx; // Store the context
        return WillPopScope(
          onWillPop: () async => false,
          child: Dialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(
                    valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF8C2222)),
                  ),
                  const SizedBox(width: 20),
                  Expanded(
                    child: Text(
                      "Dispensing ${product.productName}...",
                      style: const TextStyle(
                        fontFamily: 'Poppins',
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

    try {
      print('🔄 Processing payment for ${product.productName}...');
      
      // Deduct stock
      print('📦 Deducting stock...');
      await _client.rpc(
        'sell_product',
        params: {'p_product_id': product.id, 'p_qty': 1},
      ).select().maybeSingle();

      // Send dispense command
      print('🎁 Sending dispense command: Row ${product.coilRow}, Col ${product.coilCol}');
      final dispensed = await _sendDispenseCommand(
        product.coilRow ?? 1,
        product.coilCol ?? 1,
      );

      if (!dispensed) {
        throw Exception('Failed to communicate with vending machine');
      }

      print('📝 Logging transaction...');
      // Log transaction
      await _logTransaction(product);

      print('✅ Payment processing complete!');
      
      // Close loading dialog using stored context
      print('🚪 Closing loading dialog...');
      if (dialogContext != null && dialogContext!.mounted) {
        Navigator.of(dialogContext!).pop();
        print('✅ Loading dialog closed');
      } else {
        print('⚠️ Dialog context not available');
      }
      
      // Small delay
      await Future.delayed(const Duration(milliseconds: 300));
      
      // Show success dialog
      print('🎉 Showing success dialog...');
      if (context.mounted) {
        _showSuccessDialogSafe(context, product);
      }
      
      // Reset after success (don't await)
      _resetESP32Payment().catchError((e) {
        print('Background reset failed: $e');
      });
    } catch (e) {
      print('❌ Error processing payment: $e');
      
      // Close loading dialog
      if (dialogContext != null && dialogContext!.mounted) {
        Navigator.of(dialogContext!).pop();
      }
      
      await Future.delayed(const Duration(milliseconds: 300));
      
      if (context.mounted) {
        showErrorDialog(context);
      }
    }
  }

  Future<void> _logTransaction(TabletProduct product) async {
    try {
      await _client.from('transaction_logs').insert({
        'product_id': product.id,
        'action': 'purchase',
        'description': 'Product dispensed: ${product.productName}',
      });
    } catch (e) {
      print('Failed to log transaction: $e');
    }
  }

  // Safe success dialog that won't have navigation issues
  void _showSuccessDialogSafe(BuildContext context, TabletProduct product) {
    // Ensure context is still valid after idle period
    if (!context.mounted) {
      print('⚠️ Context not mounted, cannot show success dialog');
      return;
    }
    
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => WillPopScope(
        onWillPop: () async => false,
        child: AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  color: Colors.green.shade50,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.check_circle,
                  color: Colors.green,
                  size: 60,
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                'Payment Successful!',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Poppins',
                ),
              ),
              const SizedBox(height: 12),
              Text(
                product.productName,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 16,
                  fontFamily: 'Poppins',
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Enjoy your purchase!',
                style: TextStyle(
                  color: Colors.grey,
                  fontFamily: 'Poppins',
                ),
              ),
            ],
          ),
          actions: [
            ElevatedButton(
              onPressed: () {
                print('👆 OK button pressed on success dialog');
                if (mounted && Navigator.canPop(dialogContext)) {
                  Navigator.pop(dialogContext);
                  print('✅ Success dialog closed');
                } else {
                  print('⚠️ Could not close success dialog - context issue');
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF8C2222),
                minimumSize: const Size(double.infinity, 45),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text(
                'OK',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontFamily: 'Poppins',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showTimeoutDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: const [
            Icon(Icons.error_outline, color: Colors.orange, size: 28),
            SizedBox(width: 12),
            Text('Payment Timeout'),
          ],
        ),
        content: const Text(
          'Payment time has expired. Please try again.',
          style: TextStyle(fontFamily: 'Poppins'),
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(context),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF8C2222),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text(
              'OK',
              style: TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopCard(TabletProduct product) {
    final bool canBuy = (product.listed == true) && ((product.currentStock ?? 0) > 0);

    return SizedBox(
      height: 160,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFF8C2222),
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.15),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 132,
              height: 132,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
              ),
              padding: const EdgeInsets.all(8),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.network(
                  _publicImageUrl(product.imageUrl, width: 600, height: 600),
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Image.asset(
                    'assets/images/Kondom.jpg',
                    fit: BoxFit.cover,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.productName,
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      fontFamily: 'Poppins',
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    product.description.isEmpty ? 'No description' : product.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: Colors.white70,
                      fontFamily: 'Poppins',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Flexible(
                        flex: 0,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.18),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.inventory_2_outlined, size: 14, color: Colors.white),
                              const SizedBox(width: 3),
                              Text(
                                "${product.currentStock ?? 0}",
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  fontFamily: 'Poppins',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        flex: 1,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(18),
                          onTap: canBuy ? () => _showConfirmationDialog(context, product) : null,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(canBuy ? 0.22 : 0.1),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: Colors.white.withOpacity(0.30),
                                width: 1,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: const [
                                Text(
                                  "BUY",
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                    fontFamily: 'Poppins',
                                  ),
                                ),
                                SizedBox(width: 3),
                                Icon(Icons.arrow_right_alt_rounded, size: 16, color: Colors.white),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDots(int length) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(length, (i) {
        final bool active = i == _carouselIndex;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          margin: const EdgeInsets.symmetric(horizontal: 4),
          width: active ? 16 : 8,
          height: 8,
          decoration: BoxDecoration(
            color: active ? const Color(0xFF8C2222) : Colors.grey.shade400,
            borderRadius: BorderRadius.circular(4),
          ),
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[300],
      appBar: AppBar(
        backgroundColor: const Color(0xFF9d1718),
        title: const Text(
          "Convendy Products",
          style: TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
        foregroundColor: Colors.white,
      ),
      body: StreamBuilder<List<TabletProduct>>(
        stream: _productDatabase.streamTabletProducts,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final products = snapshot.data!;
          return SingleChildScrollView(
            child: Column(
              children: [
                const SizedBox(height: 10),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: Text(
                      "Popular products",
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 18,
                        fontFamily: 'Poppins',
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                FutureBuilder<List<TabletProduct>>(
                  future: _productDatabase.fetchTopPurchasedProducts(limit: 3),
                  builder: (context, snap) {
                    if (!snap.hasData || snap.data!.isEmpty) {
                      return const SizedBox(height: 170);
                    }
                    final top = snap.data!;
                    _carouselLength = top.length;
                    return Column(
                      children: [
                        SizedBox(
                          height: 170,
                          child: PageView.builder(
                            controller: _carouselController,
                            onPageChanged: (i) => setState(() => _carouselIndex = i),
                            itemCount: top.length,
                            itemBuilder: (context, i) => _buildTopCard(top[i]),
                          ),
                        ),
                        const SizedBox(height: 6),
                        _buildDots(top.length),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 20),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: Text(
                      "Welcome Customer!",
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 18,
                        fontFamily: 'Poppins',
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: products.length,
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      childAspectRatio: 0.6,
                    ),
                    itemBuilder: (context, index) => _buildProductCard(context, products[index]),
                  ),
                ),
                const SizedBox(height: 20),
              ],
            ),
          );
        },
      ),
    );
  }

  String _publicImageUrl(String? raw, {int? width, int? height}) {
    if (raw == null || raw.isEmpty) return '';
    if (raw.startsWith('http')) return raw;
    final path = raw.startsWith('/') ? raw.substring(1) : raw;
    return Supabase.instance.client.storage.from('product_img').getPublicUrl(path);
  }

  Widget _buildProductCard(BuildContext context, TabletProduct product) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.network(
                _publicImageUrl(product.imageUrl),
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) =>
                    Image.asset('assets/images/Kondom.jpg', fit: BoxFit.cover),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            product.productName,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 15,
              fontFamily: 'Poppins',
            ),
          ),
          if (product.coilRow != null && product.coilCol != null) ...[
            const SizedBox(height: 2),
            Text(
              'Row ${product.coilRow} • Col ${product.coilCol}',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey[700],
                fontFamily: 'Poppins',
              ),
            ),
          ],
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                "₱${product.price}",
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Poppins',
                ),
              ),
              Row(
                children: [
                  const Icon(Icons.inventory_2_outlined, size: 16),
                  const SizedBox(width: 4),
                  Text(
                    "${product.currentStock ?? 0}",
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          ElevatedButton.icon(
            onPressed: (product.listed && (product.currentStock ?? 0) > 0)
                ? () => _showConfirmationDialog(context, product)
                : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFbd1819),
              minimumSize: const Size.fromHeight(36),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: const Icon(
              Icons.shopping_cart,
              size: 16,
              color: Colors.white,
            ),
            label: const Text(
              "BUY NOW",
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                fontFamily: 'Poppins',
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}