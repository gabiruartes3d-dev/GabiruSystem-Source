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
  if (dot <= 0 || dot == name.length - 1) return '${name}_recortada.png';
  return '${name.substring(0, dot)}_recortada${name.substring(dot)}';
}
