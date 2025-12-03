// lib/widgets/dialogs.dart
import 'package:flutter/material.dart';
import 'package:tablet_ui/themes/colors.dart';
import '../model/tablet_model.dart';

/// ---------------------------------------------------------------------------
/// 🔷 Helper function to animate dialogs with smooth pop & scale effect
/// ---------------------------------------------------------------------------
Future<void> _showAnimatedDialog({
  required BuildContext context,
  required Widget child,
  bool dismissible = true,
}) {
  return showGeneralDialog(
    context: context,
    barrierDismissible: dismissible,
    barrierLabel: '',
    barrierColor: Colors.black.withOpacity(0.4),
    transitionDuration: const Duration(milliseconds: 300),
    pageBuilder: (_, __, ___) => child,
    transitionBuilder: (_, anim, __, child) {
      return Transform.scale(
        scale: Curves.easeOutBack.transform(anim.value),
        child: Opacity(opacity: anim.value, child: child),
      );
    },
  );
}

/// ---------------------------------------------------------------------------
/// 🔷 Reusable Custom Dialog Template
/// ---------------------------------------------------------------------------
class _CustomDialog extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String message;
  final List<Widget> actions;

  const _CustomDialog({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.message,
    required this.actions,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 30),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: AppColors.backgroundWhite,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.2),
              blurRadius: 16,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: iconColor.withOpacity(0.15),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: iconColor, size: 38),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Poppins',
                fontWeight: FontWeight.bold,
                fontSize: 18,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'Poppins',
                fontSize: 15,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 18),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: actions),
          ],
        ),
      ),
    );
  }
}

/// ---------------------------------------------------------------------------
/// 🔹 Loading Dialog — used in _triggerDispense()
/// ---------------------------------------------------------------------------
void showCustomLoadingDialog(BuildContext context, String message) {
  showGeneralDialog(
    barrierDismissible: false,
    barrierColor: Colors.black.withOpacity(0.4),
    transitionDuration: const Duration(milliseconds: 250),
    context: context,
    pageBuilder: (_, __, ___) => const SizedBox.shrink(),
    transitionBuilder: (_, animation, __, ___) {
      return ScaleTransition(
        scale: CurvedAnimation(parent: animation, curve: Curves.easeOutBack),
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          backgroundColor: AppColors.backgroundWhite,
          content: Row(
            children: [
              const CircularProgressIndicator(
                color: AppColors.primaryGreenLight,
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Text(
                  message,
                  style: const TextStyle(
                    fontFamily: 'Poppins',
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w500,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// ---------------------------------------------------------------------------
/// 🔹 Timeout Dialog
/// ---------------------------------------------------------------------------
void showTimeoutDialog(BuildContext context) {
  _showAnimatedDialog(
    context: context,
    child: _CustomDialog(
      icon: Icons.timer_off_rounded,
      iconColor: Colors.orange,
      title: 'Timeout',
      message: 'Payment not received in time.\nTransaction has been cancelled.',
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            'OK',
            style: TextStyle(
              color: Colors.orange,
              fontWeight: FontWeight.bold,
              fontFamily: 'Poppins',
            ),
          ),
        ),
      ],
    ),
  );
}

/// ---------------------------------------------------------------------------
/// 🔹 Error Dialog
/// ---------------------------------------------------------------------------
void showErrorDialog(BuildContext context) {
  _showAnimatedDialog(
    context: context,
    child: _CustomDialog(
      icon: Icons.error_outline_rounded,
      iconColor: Colors.redAccent,
      title: 'Error',
      message: 'Failed to dispense the product.\nPlease try again.',
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            'OK',
            style: TextStyle(
              color: Colors.redAccent,
              fontWeight: FontWeight.bold,
              fontFamily: 'Poppins',
            ),
          ),
        ),
      ],
    ),
  );
}

/// ---------------------------------------------------------------------------
/// 🔹 Success Dialog
/// ---------------------------------------------------------------------------
void showSuccessDialog(BuildContext context, TabletProduct product) {
  _showAnimatedDialog(
    context: context,
    child: _CustomDialog(
      icon: Icons.check_circle_outline_rounded,
      iconColor: AppColors.primaryGreenLight,
      title: 'Payment Successful!',
      message: '${product.productName} has been dispensed successfully.',
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            'OK',
            style: TextStyle(
              color: AppColors.primaryGreenLight,
              fontWeight: FontWeight.bold,
              fontFamily: 'Poppins',
            ),
          ),
        ),
      ],
    ),
  );
}

/// ---------------------------------------------------------------------------
/// 🔹 Confirmation Dialog
/// ---------------------------------------------------------------------------
void showConfirmationDialog(
  BuildContext context,
  TabletProduct product,
  Function() onConfirm,
) {
  _showAnimatedDialog(
    context: context,
    child: _CustomDialog(
      icon: Icons.shopping_cart_checkout_rounded,
      iconColor: AppColors.primaryGreenLight,
      title: 'Confirm Purchase',
      message:
          'Do you want to buy ${product.productName} for ₱${product.price}?',
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            'Cancel',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontFamily: 'Poppins',
            ),
          ),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primaryGreenLight,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          ),
          onPressed: () {
            Navigator.pop(context);
            onConfirm();
          },
          child: Text('Confirm', style: TextStyle(fontFamily: 'Poppins')),
        ),
      ],
    ),
  );
}
