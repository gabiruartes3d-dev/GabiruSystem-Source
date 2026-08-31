import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/core/api_client.dart';
import 'package:gabiru_app/core/app_controller.dart';
import 'package:gabiru_app/screens/settings_screen.dart';

void main() {
  testWidgets('dono do SaaS visualiza o uso da Azure em configurações', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = AppController(_UsageApi())
      ..user = {
        'id': 'owner-1',
        'role': 'admin',
        'donoDoSAAS': true,
        'email': 'owner@gabiru.test',
      }
      ..company = {'name': 'Gabiru'};

    await tester.pumpWidget(
      MaterialApp(home: SettingsScreen(controller: controller)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Uso da Azure'), findsOneWidget);
    expect(find.text('Free'), findsOneWidget);
    expect(find.text('Armazenamento persistente'), findsOneWidget);
    expect(find.text('Memória da API'), findsOneWidget);
    expect(find.text('Uploads'), findsOneWidget);
    expect(find.text('Requisições'), findsOneWidget);
  });

  testWidgets(
    'cliente comum não visualiza o consumo global da infraestrutura',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final controller = AppController(_UsageApi())
        ..user = {'id': 'user-1', 'role': 'admin', 'email': 'user@gabiru.test'}
        ..company = {'name': 'Cliente'};

      await tester.pumpWidget(
        MaterialApp(home: SettingsScreen(controller: controller)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Configurações'), findsOneWidget);
      expect(find.text('Uso da Azure'), findsNothing);
    },
  );
}

class _UsageApi extends ApiClient {
  @override
  Future<Map<String, dynamic>> systemUsage() async => {
    'azure': {
      'is_azure': true,
      'site_name': 'mongoloide',
      'plan': 'Free',
      'region': 'Brazil South',
      'operating_system': 'Windows',
    },
    'storage': {
      'used_bytes': 128 * 1024 * 1024,
      'limit_bytes': 1024 * 1024 * 1024,
      'usage_percent': 12.5,
      'file_count': 42,
      'uploads_bytes': 32 * 1024 * 1024,
      'uploads_file_count': 6,
    },
    'runtime': {
      'memory_bytes': 96 * 1024 * 1024,
      'memory_limit_bytes': 1024 * 1024 * 1024,
      'memory_usage_percent': 9.4,
      'cpu_seconds': 120,
      'uptime_seconds': 3600,
      'request_count': 150,
      'server_error_count': 0,
      'average_request_ms': 42.3,
    },
  };
}
