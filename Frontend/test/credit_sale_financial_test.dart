import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/core/api_client.dart';
import 'package:gabiru_app/offline/local_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('venda fiada não cria lançamento financeiro automático removido', () async {
    SharedPreferences.setMockInitialValues({
      'gabiru_data_mode': DataMode.localOnly.name,
    });
    final api = ApiClient(localDatabase: LocalDatabase());
    await api.initialize();
    await api.configureIdentity(
      userId: 'user-fiado',
      companyId: 'company-fiado',
    );

    final order = await api.createEntity('Order', {
      'id': 'order-fiado-1',
      'client_id': 'client-1',
      'client_name': 'Cliente Teste',
      'client_phone': '73999999999',
      'payment_method': 'fiado',
      'credit_due_date': '2026-09-30',
      'total_price': 125.50,
      'status': 'finished',
    });

    final entries = await api.list('FinancialEntry');
    expect(entries, isEmpty);

    await api.updateEntity('Order', order['id'].toString(), {
      'payment_method': 'pix',
    });
    expect(await api.list('FinancialEntry'), isEmpty);
    api.dispose();
  });
}
