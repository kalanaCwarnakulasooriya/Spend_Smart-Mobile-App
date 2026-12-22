import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Singleton service wrapping `flutter_local_notifications` to handle
/// Android notification initialization, Android 13+ runtime permission
/// requests, and high-priority budget threshold alerts.
class NotificationService {
  /// Global singleton instance.
  static final NotificationService instance = NotificationService._internal();

  NotificationService._internal();

  /// Underlying plugin instance.
  final FlutterLocalNotificationsPlugin _notificationsPlugin =
      FlutterLocalNotificationsPlugin();

  /// Dedicated Android channel metadata for budget warnings and over-limit alerts.
  static const String _budgetChannelId = 'spendsmart_budget_alerts';
  static const String _budgetChannelName = 'Budget Alerts';
  static const String _budgetChannelDescription =
      'High-priority notifications triggered when monthly spending reaches '
      '80% or exceeds 100% of your SpendSmart budget limit.';

  /// Tracks whether initialization has already completed.
  bool _isInitialized = false;

  /// Monotonically increasing notification ID so alerts do not overwrite
  /// distinct warnings unexpectedly.
  int _nextNotificationId = 1000;

  /// Initializes local notifications for Android using the app launcher icon
  /// (`@mipmap/ic_launcher`) and safely requests Android 13+ (`POST_NOTIFICATIONS`)
  /// runtime permission.
  Future<void> init() async {
    if (_isInitialized) {
      return;
    }

    // Safely no-op on platforms where Android notifications are not applicable
    // (such as web or desktop tests).
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return;
    }

    try {
      const AndroidInitializationSettings androidSettings =
          AndroidInitializationSettings('@mipmap/ic_launcher');

      const InitializationSettings initializationSettings =
          InitializationSettings(android: androidSettings);

      await _notificationsPlugin.initialize(settings: initializationSettings);

      // Request runtime notification permission on Android 13 (API 33) and above.
      final AndroidFlutterLocalNotificationsPlugin? androidPlugin =
          _notificationsPlugin
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >();
      await androidPlugin?.requestNotificationsPermission();

      _isInitialized = true;
    } catch (error) {
      debugPrint('NotificationService initialization skipped/failed: $error');
    }
  }

  /// Displays a high-priority local notification alerting the user about their
  /// monthly budget usage (e.g., >= 80% warning or > 100% exceeded).
  Future<void> showBudgetAlert(String title, String body) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return;
    }

    try {
      if (!_isInitialized) {
        await init();
      }

      const AndroidNotificationDetails androidDetails =
          AndroidNotificationDetails(
            _budgetChannelId,
            _budgetChannelName,
            channelDescription: _budgetChannelDescription,
            importance: Importance.high,
            priority: Priority.high,
            playSound: true,
            enableVibration: true,
            ticker: 'SpendSmart Budget Alert',
          );

      const NotificationDetails notificationDetails = NotificationDetails(
        android: androidDetails,
      );

      await _notificationsPlugin.show(
        id: _nextNotificationId++,
        title: title,
        body: body,
        notificationDetails: notificationDetails,
      );
    } catch (error) {
      debugPrint('Failed to display budget alert notification: $error');
    }
  }
}
