import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as image;

/// Produz uma imagem de catálogo leve o bastante para envio e miniaturas,
/// preservando uma resolução confortável para a visualização detalhada.
///
/// No Android e desktop o processamento ocorre em um isolate, evitando que a
/// interface fique bloqueada enquanto a câmera envia fotos muito grandes.
Future<Uint8List> optimizeProductImage(Uint8List source) =>
    compute(_optimizeProductImage, source);

Uint8List _optimizeProductImage(Uint8List source) {
  final decoded = image.decodeImage(source);
  if (decoded == null) return source;

  const maxDimension = 1600;
  final longestSide = decoded.width > decoded.height
      ? decoded.width
      : decoded.height;
  final resized = longestSide <= maxDimension
      ? decoded
      : image.copyResize(
          decoded,
          width: decoded.width >= decoded.height ? maxDimension : null,
          height: decoded.height > decoded.width ? maxDimension : null,
          interpolation: image.Interpolation.average,
        );
  return Uint8List.fromList(image.encodeJpg(resized, quality: 84));
}

String optimizedProductImageFileName(String originalName) {
  final normalized = originalName.trim().replaceAll('\\', '/');
  final name = normalized.split('/').last;
  final dot = name.lastIndexOf('.');
  final baseName = dot <= 0 ? name : name.substring(0, dot);
  return '${baseName}_otimizada.jpg';
}
