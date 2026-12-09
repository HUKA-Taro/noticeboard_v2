import 'dart:async';

import 'shared/app_version_gate.dart';
import 'shared/app_theme.dart';
import 'services/auth/auth_service.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:noticeboard/services/notifications/custom_push_service.dart';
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
      start: _initializeApp,
      themeMode: mode,
      app: () => MyApp(themeMode: mode),
    ),
  ));
}

Future<void> _initializeApp() async {
  await Firebase.initializeApp();
  FirebaseMessaging.onBackgroundMessage(notificationBackgroundHandler);
  try {
    await CustomPushService.initialize();
  } catch (error) {
    debugPrint('[push] setup failed; app will continue without push: $error');
  }
  await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
    alert: true,
    badge: true,
    sound: true,
  );
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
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
        } else if (!await CustomPushService.enabled('noticeboard_v2_alerts')) {
          return;
        }
        await notifications.invokeMethod('show', {
          'title': notification.title,
          'body': notification.body,
        });
      } catch (error) {
        debugPrint('Unable to display notification: $error');
      }
    });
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
      unawaited(AuthService().reportDeviceActivityOpened());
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
