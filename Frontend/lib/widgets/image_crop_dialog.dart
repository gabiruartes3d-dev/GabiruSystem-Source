import 'dart:typed_data';

import 'package:crop_your_image/crop_your_image.dart';
import 'package:flutter/material.dart';

class ImageCropDialog extends StatefulWidget {
  const ImageCropDialog({super.key, required this.image});

  final Uint8List image;

  static Future<Uint8List?> show(BuildContext context, Uint8List image) =>
      showDialog<Uint8List>(
        context: context,
        barrierDismissible: false,
        builder: (_) => ImageCropDialog(image: image),
      );

  @override
  State<ImageCropDialog> createState() => _ImageCropDialogState();
}

class _ImageCropDialogState extends State<ImageCropDialog> {
  final _controller = CropController();
  double? _aspectRatio = 1;
  bool _ready = false;
  bool _cropping = false;
  String? _error;

  void _changeRatio(double? ratio) {
    _controller.aspectRatio = ratio;
    setState(() => _aspectRatio = ratio);
  }

  void _crop() {
    if (!_ready || _cropping) return;
    setState(() {
      _cropping = true;
      _error = null;
    });
    _controller.crop();
  }

  void _onCropped(CropResult result) {
    if (!mounted) return;
    switch (result) {
      case CropSuccess(:final croppedImage):
        Navigator.of(context).pop(croppedImage);
      case CropFailure(:final cause):
        setState(() {
          _cropping = false;
          _error = 'Não foi possível recortar esta imagem: $cause';
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final dialogHeight = (screen.height - 32).clamp(460.0, 720.0);
    final colors = Theme.of(context).colorScheme;
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: SizedBox(
          height: dialogHeight,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 10, 12),
                child: Row(
                  children: [
                    const Icon(Icons.crop_outlined),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Recortar imagem',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'Arraste para posicionar e use dois dedos para ampliar.',
                            style: TextStyle(fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Cancelar',
                      onPressed: _cropping
                          ? null
                          : () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _RatioChip(
                      label: 'Quadrada',
                      icon: Icons.crop_square,
                      selected: _aspectRatio == 1,
                      onPressed: () => _changeRatio(1),
                    ),
                    _RatioChip(
                      label: '4:3',
                      icon: Icons.crop_5_4,
                      selected: _aspectRatio == 4 / 3,
                      onPressed: () => _changeRatio(4 / 3),
                    ),
                    _RatioChip(
                      label: 'Livre',
                      icon: Icons.crop_free,
                      selected: _aspectRatio == null,
                      onPressed: () => _changeRatio(null),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ColoredBox(
                  color: Colors.black,
                  child: Crop(
                    image: widget.image,
                    controller: _controller,
                    aspectRatio: _aspectRatio,
                    interactive: true,
                    fixCropRect: true,
                    maskColor: Colors.black54,
                    baseColor: Colors.black,
                    radius: 8,
                    progressIndicator: const Center(
                      child: CircularProgressIndicator(),
                    ),
                    willUpdateScale: (scale) => scale <= 8,
                    onStatusChanged: (status) {
                      if (!mounted) return;
                      setState(() => _ready = status == CropStatus.ready);
                    },
                    onCropped: _onCropped,
                    overlayBuilder: (_, _) =>
                        const CustomPaint(painter: _CropGridPainter()),
                  ),
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: Text(
                    _error!,
                    style: TextStyle(color: colors.error, fontSize: 12),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: _cropping
                          ? null
                          : () => Navigator.of(context).pop(),
                      child: const Text('Cancelar'),
                    ),
                    FilledButton.icon(
                      onPressed: _ready && !_cropping ? _crop : null,
                      icon: _cropping
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.check, size: 18),
                      label: Text(_cropping ? 'Recortando...' : 'Usar recorte'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RatioChip extends StatelessWidget {
  const _RatioChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => FilterChip(
    selected: selected,
    onSelected: (_) => onPressed(),
    avatar: Icon(icon, size: 17),
    label: Text(label),
  );
}

class _CropGridPainter extends CustomPainter {
  const _CropGridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: .45)
      ..strokeWidth = 1;
    for (var part = 1; part < 3; part++) {
      final x = size.width * part / 3;
      final y = size.height * part / 3;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
