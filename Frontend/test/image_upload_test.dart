import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/core/api_client.dart';
import 'package:http/http.dart' as http;

void main() {
  test('envia a imagem recortada como multipart para a API', () async {
    late http.MultipartRequest captured;
    final client = _MultipartClient((request) {
      captured = request;
      return http.StreamedResponse(
        Stream.value(
          utf8.encode(
            jsonEncode({
              'file_url':
                  'https://mongoloide.azurewebsites.net/uploads/produto.png',
            }),
          ),
        ),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final api = ApiClient(client: client);

    final url = await api.upload(
      'produto_recortada.png',
      Uint8List.fromList([1, 2, 3, 4]),
    );

    expect(url, 'https://mongoloide.azurewebsites.net/uploads/produto.png');
    expect(captured.method, 'POST');
    expect(captured.url.path, '/api/files');
    expect(captured.files, hasLength(1));
    expect(captured.files.single.field, 'file');
    expect(captured.files.single.filename, 'produto_recortada.png');
    expect(captured.files.single.length, 4);
  });
}

class _MultipartClient extends http.BaseClient {
  _MultipartClient(this.handler);

  final http.StreamedResponse Function(http.MultipartRequest request) handler;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    expect(request, isA<http.MultipartRequest>());
    return handler(request as http.MultipartRequest);
  }
}
