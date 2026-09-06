import 'dart:typed_data';

import 'package:file_selector/file_selector.dart' as selector;
import 'package:image_picker/image_picker.dart';

class PickedLocalFile {
  const PickedLocalFile(this.name, this.bytes);

  final String name;
  final Uint8List bytes;
}

Future<PickedLocalFile?> pickApkFile() async {
  final file = await selector.openFile(
    acceptedTypeGroups: const [
      selector.XTypeGroup(
        label: 'Aplicativo Android',
        extensions: ['apk'],
        mimeTypes: ['application/vnd.android.package-archive'],
      ),
    ],
  );
  if (file == null) return null;
  final bytes = await file.readAsBytes();
  return bytes.isEmpty ? null : PickedLocalFile(file.name, bytes);
}

Future<PickedLocalFile?> pick3mfFile() async {
  final file = await selector.openFile(
    acceptedTypeGroups: const [
      selector.XTypeGroup(
        label: 'Modelo 3MF',
        extensions: ['3mf'],
        mimeTypes: ['model/3mf'],
      ),
    ],
  );
  if (file == null) return null;
  final bytes = await file.readAsBytes();
  return bytes.isEmpty ? null : PickedLocalFile(file.name, bytes);
}

Future<PickedLocalFile?> pickImageFile() async {
  final image = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    maxWidth: 4096,
    maxHeight: 4096,
    imageQuality: 92,
    requestFullMetadata: false,
  );
  if (image == null) return null;
  final bytes = await image.readAsBytes();
  return bytes.isEmpty ? null : PickedLocalFile(image.name, bytes);
}

String croppedImageFileName(String originalName) {
  final normalized = originalName.trim().replaceAll('\\', '/');
  final name = normalized.split('/').last;
  final dot = name.lastIndexOf('.');
  // O recortador exporta pixels em PNG. Mesmo que a imagem original seja
  // WEBP, o nome precisa refletir o conteúdo para passar na validação segura
  // do servidor e abrir corretamente em todos os clientes.
  final baseName = dot <= 0 ? name : name.substring(0, dot);
  return '${baseName}_recortada.png';
}
