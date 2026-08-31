import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/services/notification_service.dart';

void main() {
  test('preferências preservam categorias, prazos e modo silencioso', () {
    final preferences = NotificationPreferences.fromMap({
      'id': 'pref-1',
      'enabled_categories': ['orders', 'stock'],
      'order_lead_days': [3, 1, 0],
      'alert_overdue': true,
      'quiet_enabled': true,
      'quiet_start': '21:30',
      'quiet_end': '07:15',
      'daily_summary': true,
      'daily_summary_time': '08:30',
      'production_safety_minutes': 360,
    });

    final serialized = preferences.toMap('user-1');
    expect(preferences.enabledCategories, {'orders', 'stock'});
    expect(serialized['user_id'], 'user-1');
    expect(serialized['quiet_start'], '21:30');
    expect(serialized['production_safety_minutes'], 360);
  });
}
