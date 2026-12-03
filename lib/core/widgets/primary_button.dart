import 'package:flutter/material.dart';

/// Primary action button with rounded clinical styling and optional spinner.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.isLoading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final effectiveOnPressed = isLoading ? null : onPressed;

    if (icon == null && !isLoading) {
      return FilledButton(
        onPressed: effectiveOnPressed,
        child: Text(label, overflow: TextOverflow.ellipsis),
      );
    }

    return FilledButton.icon(
      onPressed: effectiveOnPressed,
      icon: isLoading
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          : Icon(icon, size: 18),
      label: Text(label, overflow: TextOverflow.ellipsis),
    );
  }
}
