import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holdwell/keep/notices.dart';

/// What Android answers, and whether a reminder can really come.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const line = MethodChannel('dexterous.com/flutter/local_notifications');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  Map<String, Object?> channel(String id, int importance) => {
    'id': id,
    'name': 'Reminders',
    'description': null,
    'groupId': null,
    'showBadge': true,
    'importance': importance,
    'bypassDnd': false,
    'playSound': true,
    'enableLights': false,
    'enableVibration': true,
    'vibrationPattern': null,
    'ledColor': 0,
    'audioAttributesUsage': 5,
  };

  setUp(AndroidFlutterLocalNotificationsPlugin.registerWith);
  tearDown(() => messenger.setMockMethodCallHandler(line, null));

  for (final (why, app, channels, can) in [
    ('nothing is blocked', true, [channel('reminders', 3)], true),
    ('no reminder was ever made', true, <Map<String, Object?>>[], true),
    ('another category is blocked', true, [channel('other', 0), channel('reminders', 3)], true),
    ('only the category is blocked', true, [channel('reminders', 0)], false),
    ('the whole app is blocked', false, [channel('reminders', 3)], false),
  ]) {
    test('$why: reminders ${can ? 'can' : 'can not'} come', () async {
      messenger.setMockMethodCallHandler(
        line,
        (call) async => switch (call.method) {
          'areNotificationsEnabled' || 'requestNotificationsPermission' => app,
          'getNotificationChannels' => channels,
          _ => null,
        },
      );
      expect([await AndroidNotices().allowed(), await AndroidNotices().ask()], [can, can]);
    });
  }
}
