import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

class Reminder {
  final DateTime when;
  final String title;
  final String body;
  const Reminder(this.when, this.title, this.body);
}

/// Rappels locaux programmés sur l'appareil (aucun serveur nécessaire).
class NotificationService {
  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  Future<void> init() async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    try {
      final name = (await FlutterTimezone.getLocalTimezone()).identifier;
      tz.setLocalLocation(tz.getLocation(name));
    } catch (_) {
      tz.setLocalLocation(tz.getLocation('Europe/Paris'));
    }
    await _plugin.initialize(const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
    _ready = true;
  }

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  Future<bool> requestPermission() async {
    await init();
    return (await _android?.requestNotificationsPermission()) ?? false;
  }

  Future<bool> enabled() async {
    await init();
    return (await _android?.areNotificationsEnabled()) ?? false;
  }

  Future<void> cancelAll() async {
    await init();
    await _plugin.cancelAll();
  }

  /// Remplace tous les rappels programmés par [reminders].
  Future<int> scheduleAll(List<Reminder> reminders) async {
    await init();
    await _plugin.cancelAll();
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'poeme_rappels',
        'Rappels quotidiens',
        channelDescription: 'Rappel du matin : poèmes à réciter aujourd\'hui',
        importance: Importance.high,
        priority: Priority.high,
        styleInformation: BigTextStyleInformation(''),
      ),
    );
    var id = 1;
    var n = 0;
    final now = tz.TZDateTime.now(tz.local);
    for (final r in reminders) {
      final when = tz.TZDateTime.from(r.when, tz.local);
      if (!when.isAfter(now)) continue;
      await _plugin.zonedSchedule(
        id++,
        r.title,
        r.body,
        when,
        NotificationDetails(
          android: AndroidNotificationDetails(
            'poeme_rappels',
            'Rappels quotidiens',
            channelDescription: 'Rappel du matin : poèmes à réciter aujourd\'hui',
            importance: Importance.high,
            priority: Priority.high,
            styleInformation: BigTextStyleInformation(r.body),
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
      n++;
    }
    // `details` reste utile pour un test immédiat
    details.hashCode;
    return n;
  }

  Future<void> showNow(String title, String body) async {
    await init();
    await _plugin.show(
      0,
      title,
      body,
      const NotificationDetails(
        android: AndroidNotificationDetails('poeme_rappels', 'Rappels quotidiens', importance: Importance.high, priority: Priority.high),
      ),
    );
  }
}
