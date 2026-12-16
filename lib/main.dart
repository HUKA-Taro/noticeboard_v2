import 'dart:async';

import 'shared/app_version_gate.dart';
import 'shared/app_theme.dart';
import 'services/auth/auth_service.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_performance/firebase_performance.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:noticeboard/services/notifications/custom_push_service.dart';
import 'package:noticeboard/services/notification_history_service.dart';
import './routes/routing_constants.dart';
import './routes/routing.dart';
import 'global/global_constants.dart';

@pragma('vm:entry-point')
Future<void> notificationBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
  debugPrint(
      '[push] background message received; notification=${message.notification != null}; dataFields=${message.data.length}');
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await AppTheme.load();
  } catch (error) {
    debugPrint('Could not load appearance settings: $error');
  }
  runApp(ValueListenableBuilder<ThemeMode>(
    valueListenable: AppTheme.mode,
    builder: (_, mode, __) => AppVersionGate(
      prepareSession: _prepareSessionBeforeGate,
      start: _initializeApp,
      themeMode: mode,
      app: () => MyApp(themeMode: mode),
    ),
  ));
}

Future<void>? _firebaseInitialization;
bool _foregroundListenerAttached = false;

Future<void> _ensureFirebaseInitialized() {
  if (Firebase.apps.isNotEmpty) return Future<void>.value();
  final pending = _firebaseInitialization;
  if (pending != null) return pending;
  late final Future<void> attempt;
  attempt = Firebase.initializeApp().whenComplete(() {
    if (identical(_firebaseInitialization, attempt)) {
      _firebaseInitialization = null;
    }
  });
  _firebaseInitialization = attempt;
  return attempt;
}

Future<void> _prepareSessionBeforeGate() async {
  final auth = AuthService();
  try {
    if (!await auth.hasStoredSession().timeout(const Duration(seconds: 2))) {
      return;
    }
    if (!await auth
        .validateStoredSession()
        .timeout(const Duration(seconds: 12))) {
      return;
    }
  } on AuthServerUnavailableException {
    rethrow;
  } catch (error) {
    // A storage problem is handled by startup initialization after the gate.
    debugPrint('[startup] session restore unavailable (${error.runtimeType})');
    return;
  }

  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;

  try {
    await _ensureFirebaseInitialized().timeout(const Duration(seconds: 3));
    await auth
        .reportDeviceActivityOpened()
        .timeout(const Duration(seconds: 3));
  } catch (error) {
    // Reporting cached-session activity is best effort and cannot block the gate.
    debugPrint('[startup] activity report skipped (${error.runtimeType})');
  }
}

Future<void> _initializeApp() async {
  // Firebase telemetry and push are optional for viewing notices. Initialize
  // them in the background so token, topic, or Firestore delays cannot hold
  // the first screen open.
  unawaited(_initializeFirebaseServices());
}

Future<void> _initializeFirebaseServices() async {
  try {
    await _ensureFirebaseInitialized();
  } catch (error) {
    // Firebase supports push, status and telemetry. It must not prevent the
    // Channel i notice content from opening when Firebase is temporarily down.
    debugPrint('[firebase] initialization unavailable (${error.runtimeType})');
    return;
  }
  unawaited(_initializeTelemetry());
  try {
    FirebaseMessaging.onBackgroundMessage(notificationBackgroundHandler);
    unawaited(NotificationHistoryService.registerInstallation());
    FirebaseMessaging.instance.onTokenRefresh.listen((_) {
      unawaited(NotificationHistoryService.registerInstallation());
    });
    if (!_foregroundListenerAttached &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android) {
      const notifications = MethodChannel('noticeboard/notifications');
      FirebaseMessaging.onMessage.listen((message) async {
        debugPrint(
            '[push] foreground message received; notification=${message.notification != null}; dataFields=${message.data.length}');
        final notification = message.notification;
        if (notification == null) return;
        try {
          final isBackendStatus = message.data['type'] == 'backend_status';
          if (isBackendStatus) {
            if (!await CustomPushService.anyEnabled()) return;
          } else if (!await CustomPushService.enabled(
              'noticeboard_v2_alerts')) {
            return;
          }
          await notifications.invokeMethod('show', {
            'title': notification.title,
            'body': notification.body,
          });
        } catch (error) {
          debugPrint('Unable to display notification: ${error.runtimeType}');
        }
      });
      _foregroundListenerAttached = true;
    }
    await FirebaseMessaging.instance
        .setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      sound: true,
    );
    unawaited(_initializePushPreferences());
  } catch (error) {
    // FCM is optional for reading notices. Keep the feed available if a
    // Firebase messaging component is unavailable in the current build.
    debugPrint('[push] setup unavailable (${error.runtimeType})');
  }
}

Future<void> _initializePushPreferences() async {
  try {
    await CustomPushService.initialize();
  } catch (error) {
    debugPrint('[push] subscription setup unavailable (${error.runtimeType})');
  }
}

Future<void> _initializeTelemetry() async {
  try {
    await FirebasePerformance.instance.setPerformanceCollectionEnabled(true);
    final startupTrace = FirebasePerformance.instance.newTrace('app_startup');
    await startupTrace.start();
    try {
      await FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(true);
      await FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(true);

      // Keep the recorded error body generic. The original exception message can
      // contain a request URL or user-entered search text.
      FlutterError.onError = (details) {
        unawaited(FirebaseCrashlytics.instance.recordError(
          StateError('Flutter framework error'),
          details.stack ?? StackTrace.current,
          reason: 'flutter_framework_error',
          fatal: true,
        ));
        FlutterError.presentError(details);
      };
      PlatformDispatcher.instance.onError = (error, stack) {
        unawaited(FirebaseCrashlytics.instance.recordError(
          StateError('Uncaught asynchronous app error'),
          stack,
          reason: 'uncaught_async_error',
          fatal: true,
        ));
        return true;
      };
    } finally {
      await startupTrace.stop();
    }
  } catch (error) {
    debugPrint('[telemetry] setup unavailable (${error.runtimeType})');
  }
}

class MyApp extends StatefulWidget {
  const MyApp({super.key, required this.themeMode});

  final ThemeMode themeMode;

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  // This widget is the root of your application.
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshSessionAndReportActivity());
    }
  }

  Future<void> _refreshSessionAndReportActivity() async {
    final auth = AuthService();
    try {
      if (await auth.validateStoredSession()) {
        await auth.reportDeviceActivityOpened();
      }
    } on AuthServerUnavailableException {
      debugPrint('[auth] session refresh unavailable');
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        FocusScopeNode currentScope = FocusScope.of(context);
        if (!currentScope.hasPrimaryFocus && currentScope.hasFocus) {
          FocusManager.instance.primaryFocus!.unfocus();
        }
      },
      child: MaterialApp(
        themeAnimationDuration: const Duration(milliseconds: 350),
        themeAnimationCurve: Curves.easeInOut,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: widget.themeMode,
        onGenerateRoute: MyRouter.generateRoute,
        onGenerateInitialRoutes: (initialRoute) => [
          MyRouter.generateRoute(
            RouteSettings(name: initialRoute),
          ),
        ],
        initialRoute: launchingRoute,
        scaffoldMessengerKey: snackKey,
        navigatorKey: navigatorKey,
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
