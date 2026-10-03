import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/core/local_file_picker.dart';
import 'package:gabiru_app/widgets/image_crop_dialog.dart';
import 'package:image/image.dart' as image_lib;

void main() {
  test('nomeia a imagem recortada com a extensão PNG de saída', () {
    expect(croppedImageFileName('produto.jpg'), 'produto_recortada.png');
    expect(
      croppedImageFileName(r'C:\fotos\peça final.PNG'),
      'peça final_recortada.png',
    );
    expect(croppedImageFileName('produto'), 'produto_recortada.png');
  });

  testWidgets('editor de recorte cabe no Android e produz uma imagem', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    Uint8List? result;
    final source = image_lib.Image(width: 64, height: 64);
    final image = Uint8List.fromList(image_lib.encodePng(source));
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () async {
                result = await ImageCropDialog.show(context, image);
              },
              child: const Text('Abrir editor'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir editor'));
    await tester.pump();
    for (var attempt = 0; attempt < 30; attempt++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Usar recorte'),
      );
      if (button.onPressed != null) break;
    }

    expect(find.text('Recortar imagem'), findsOneWidget);
    expect(find.text('Quadrada'), findsOneWidget);
    expect(find.text('4:3'), findsOneWidget);
    expect(find.text('Livre'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final cropButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Usar recorte'),
    );
    expect(cropButton.onPressed, isNotNull);
    await tester.tap(find.text('Usar recorte'));
    for (var attempt = 0; attempt < 30 && result == null; attempt++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
    }

    expect(result, isNotNull);
    expect(result, isNotEmpty);
    expect(find.text('Recortar imagem'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
