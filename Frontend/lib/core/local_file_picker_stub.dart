import 'dart:typed_data';

class PickedLocalFile {
  const PickedLocalFile(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
}

Future<PickedLocalFile?> pickImageFile() async => null;
