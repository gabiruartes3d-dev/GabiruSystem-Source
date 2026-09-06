import 'package:flutter/material.dart';

void showError(BuildContext context, Object error) {
  final scheme = Theme.of(context).colorScheme;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        backgroundColor: scheme.errorContainer,
        content: Row(
          children: [
            Icon(Icons.error_outline, color: scheme.onErrorContainer),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                error.toString(),
                style: TextStyle(color: scheme.onErrorContainer),
              ),
            ),
          ],
        ),
      ),
    );
}

void showSuccess(BuildContext context, String message) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  const lightBackground = Color(0xFFDCFCE7);
  const lightForeground = Color(0xFF14532D);
  const darkBackground = Color(0xFF123D2B);
  const darkForeground = Color(0xFFD5F7E0);
  final background = dark ? darkBackground : lightBackground;
  final foreground = dark ? darkForeground : lightForeground;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        backgroundColor: background,
        content: Row(
          children: [
            Icon(Icons.check_circle_outline, color: foreground),
            const SizedBox(width: 10),
            Expanded(child: Text(message, style: TextStyle(color: foreground))),
          ],
        ),
      ),
    );
}
