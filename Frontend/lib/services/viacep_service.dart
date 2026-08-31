import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class ViaCepAddress {
  const ViaCepAddress({
    required this.cep,
    required this.street,
    required this.neighborhood,
    required this.city,
    required this.state,
  });

  final String cep;
  final String street;
  final String neighborhood;
  final String city;
  final String state;
}

class ViaCepException implements Exception {
  const ViaCepException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ViaCepService {
  ViaCepService({http.Client? client})
    : _client = client ?? http.Client(),
      _ownsClient = client == null;

  final http.Client _client;
  final bool _ownsClient;

  Future<ViaCepAddress> findAddress(String cep) async {
    final digits = cep.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 8) {
      throw const ViaCepException('Informe um CEP com 8 dígitos.');
    }

    try {
      final response = await _client
          .get(Uri.https('viacep.com.br', '/ws/$digits/json/'))
          .timeout(const Duration(seconds: 8));
      if (response.statusCode == 400) {
        throw const ViaCepException('O formato do CEP é inválido.');
      }
      if (response.statusCode != 200) {
        throw const ViaCepException(
          'Não foi possível consultar o ViaCEP. Preencha o endereço manualmente.',
        );
      }

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, dynamic>) {
        throw const ViaCepException('O ViaCEP retornou uma resposta inválida.');
      }
      if (decoded['erro'] == true || decoded['erro']?.toString() == 'true') {
        throw const ViaCepException(
          'CEP não encontrado. Confira o número ou preencha o endereço manualmente.',
        );
      }

      return ViaCepAddress(
        cep: _text(decoded['cep']).isEmpty ? digits : _text(decoded['cep']),
        street: _text(decoded['logradouro']),
        neighborhood: _text(decoded['bairro']),
        city: _text(decoded['localidade']),
        state: _text(decoded['uf']).toUpperCase(),
      );
    } on ViaCepException {
      rethrow;
    } on TimeoutException {
      throw const ViaCepException(
        'A consulta do CEP demorou demais. Preencha o endereço manualmente.',
      );
    } on FormatException {
      throw const ViaCepException('O ViaCEP retornou uma resposta inválida.');
    } catch (_) {
      throw const ViaCepException(
        'Não foi possível consultar o ViaCEP. Preencha o endereço manualmente.',
      );
    }
  }

  void close() {
    if (_ownsClient) _client.close();
  }
}

String _text(Object? value) => value?.toString().trim() ?? '';
