import 'package:flutter/material.dart';

class BrandLogo extends StatelessWidget {
  const BrandLogo({super.key, this.height = 48, this.showNameOnError = true});

  static const assetPath = 'assets/brand_logo.png';

  final double height;
  final bool showNameOnError;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(height * .22),
      child: Image.asset(
        assetPath,
        width: height,
        height: height,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.view_in_ar_outlined, size: height * .72),
            if (showNameOnError) ...[
              const SizedBox(width: 10),
              const Text(
                'GABIRU SYSTEM 3D',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
