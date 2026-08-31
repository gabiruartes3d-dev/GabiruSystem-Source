import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

class LocalNotificationService {
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> initialize({void Function(String payload)? onSelected}) async {
    if (_initialized || kIsWeb) return;
    tz_data.initializeTimeZones();
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    );
    try {
      await _plugin.initialize(
        settings,
        onDidReceiveNotificationResponse: (response) {
          final payload = response.payload;
          if (payload?.isNotEmpty == true) onSelected?.call(payload!);
        },
      );
      _initialized = true;
    } catch (_) {
      // O plugin não existe no navegador e no runner de testes. A central
      // interna permanece funcional mesmo sem notificações do sistema.
      _initialized = false;
    }
  }

  Future<bool> requestPermission() async {
    if (kIsWeb || !_initialized) return false;
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    return await android?.requestNotificationsPermission() ?? true;
  }

  Future<void> show({
    required int id,
    required String title,
    required String body,
    String? payload,
    bool urgent = false,
  }) async {
    if (!_initialized || kIsWeb) return;
    await _plugin.show(
      id,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          urgent ? 'gabiru_urgent' : 'gabiru_alerts',
          urgent ? 'Alertas urgentes' : 'Alertas e lembretes',
          channelDescription: 'Prazos, produção e lembretes do Gabiru System',
          importance: urgent ? Importance.max : Importance.high,
          priority: urgent ? Priority.max : Priority.high,
          enableVibration: true,
        ),
      ),
      payload: payload,
    );
  }

  Future<void> schedule({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledAt,
    String? payload,
    String repeat = 'none',
    bool urgent = false,
  }) async {
    if (!_initialized || kIsWeb || !scheduledAt.isAfter(DateTime.now())) return;
    final match = switch (repeat) {
      'daily' => DateTimeComponents.time,
      'weekly' => DateTimeComponents.dayOfWeekAndTime,
      'monthly' => DateTimeComponents.dayOfMonthAndTime,
      'yearly' => DateTimeComponents.dateAndTime,
      _ => null,
    };
    await _plugin.zonedSchedule(
      id,
      title,
      body,
      tz.TZDateTime.from(scheduledAt.toUtc(), tz.UTC),
      NotificationDetails(
        android: AndroidNotificationDetails(
          urgent ? 'gabiru_urgent' : 'gabiru_reminders',
          urgent ? 'Alertas urgentes' : 'Lembretes',
          channelDescription: 'Lembretes agendados do Gabiru System',
          importance: urgent ? Importance.max : Importance.high,
          priority: urgent ? Priority.max : Priority.high,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      payload: payload,
      matchDateTimeComponents: match,
    );
  }

  Future<void> cancel(int id) async {
    if (_initialized && !kIsWeb) await _plugin.cancel(id);
  }

  Future<void> cancelAll() async {
    if (_initialized && !kIsWeb) await _plugin.cancelAll();
  }
}
