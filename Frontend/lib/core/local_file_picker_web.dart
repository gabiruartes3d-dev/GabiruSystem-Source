// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:html' as html;
import 'dart:typed_data';

class PickedLocalFile {
  const PickedLocalFile(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
}

Future<PickedLocalFile?> pickImageFile() async {
  final input = html.FileUploadInputElement()..accept = 'image/*';
  input.click();
  await input.onChange.first;
  final files = input.files;
  if (files == null || files.isEmpty) return null;
  final file = files.first;
  final reader = html.FileReader()..readAsArrayBuffer(file);
  await reader.onLoad.first;
  final result = reader.result;
  if (result is! Uint8List) return null;
  return PickedLocalFile(file.name, result);
}
