import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

/// What the phone can do with a reminder. Behind a door, so the rest is tested without Android.
abstract class Notices {
  /// Calls [tapped] for every tap from now on. True when a tap is what opened the app.
  Future<bool> start(void Function() tapped);
  Future<bool> allowed();
  Future<bool> ask();
  Future<void> openSettings();

  /// Numbers of the reminders that still wait, and of those the customer can see now.
  Future<Set<int>> waiting();
  Future<Set<int>> shown();

  /// [at] is a moment on the phone's own clock. The same number replaces the one before.
  Future<void> put(int id, DateTime at, {required String title, required String body, required String channel});
  Future<void> remove(int id);
}

class AndroidNotices implements Notices {
  static const _channel = 'reminders';
  final _plugin = FlutterLocalNotificationsPlugin();

  AndroidFlutterLocalNotificationsPlugin get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()!;

  @override
  Future<bool> start(void Function() tapped) async {
    await _plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('ic_key')),
      onDidReceiveNotificationResponse: (_) => tapped(),
    );
    return (await _plugin.getNotificationAppLaunchDetails())?.didNotificationLaunchApp ?? false;
  }

  @override
  Future<bool> allowed() async {
    if (!(await _android.areNotificationsEnabled() ?? false)) return false;
    // Android lets people block one category alone. It exists from the first reminder on.
    final channels = await _android.getNotificationChannels() ?? const [];
    return !channels.any((c) => c.id == _channel && c.importance == Importance.none);
  }

  @override
  Future<bool> ask() async => (await _android.requestNotificationsPermission() ?? false) && await allowed();
  @override
  Future<void> openSettings() => _plugin.openAppNotificationSettings();

  @override
  Future<Set<int>> waiting() async => {for (final p in await _plugin.pendingNotificationRequests()) p.id};
  @override
  Future<Set<int>> shown() async => {for (final n in await _plugin.getActiveNotifications()) ?n.id};

  @override
  Future<void> put(int id, DateTime at, {required String title, required String body, required String channel}) => _plugin.zonedSchedule(
    id: id,
    title: title,
    body: body,
    scheduledDate: tz.TZDateTime.from(at, tz.UTC),
    // Inexact needs no extra permission, and a reminder may be some minutes late.
    androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        _channel,
        channel,
        category: AndroidNotificationCategory.reminder,
        styleInformation: BigTextStyleInformation(body),
      ),
    ),
  );

  @override
  Future<void> remove(int id) => _plugin.cancel(id: id);
}
