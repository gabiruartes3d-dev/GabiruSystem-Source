// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:html' as html;
import 'dart:typed_data';

class PickedLocalFile {
  const PickedLocalFile(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
}

Future<PickedLocalFile?> pickImageFile() async {
  final input = html.FileUploadInputElement()
    ..accept =
        'image/png,image/jpeg,image/webp,image/gif,image/bmp,.jpg,.jpeg,.jpe,.jfif,.png,.webp,.gif,.bmp';
  input.click();
  await input.onChange.first;
  final files = input.files;
  if (files == null || files.isEmpty) return null;
  final file = files.first;
  final reader = html.FileReader()..readAsArrayBuffer(file);
  await reader.onLoad.first;
  final result = reader.result;
  final bytes = _bytesFromReaderResult(result);
  return bytes == null || bytes.isEmpty
      ? null
      : PickedLocalFile(file.name, bytes);
}

Future<PickedLocalFile?> pickApkFile() =>
    _pickFile(accept: '.apk,application/vnd.android.package-archive');

Future<PickedLocalFile?> pick3mfFile() => _pickFile(
  accept: '.3mf,model/3mf,application/vnd.ms-package.3dmanufacturing-3dmodel+xml',
);

Future<PickedLocalFile?> _pickFile({required String accept}) async {
  final input = html.FileUploadInputElement()..accept = accept;
  input.click();
  await input.onChange.first;
  final files = input.files;
  if (files == null || files.isEmpty) return null;
  final file = files.first;
  final reader = html.FileReader()..readAsArrayBuffer(file);
  await reader.onLoad.first;
  final result = reader.result;
  final bytes = _bytesFromReaderResult(result);
  return bytes == null || bytes.isEmpty
      ? null
      : PickedLocalFile(file.name, bytes);
}

Uint8List? _bytesFromReaderResult(dynamic result) => switch (result) {
  Uint8List bytes => bytes,
  ByteBuffer buffer => Uint8List.view(buffer),
  _ => null,
};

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
