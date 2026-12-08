import 'dart:async';
import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class CustomPushService {
  static const topics = {
    'noticeboard_v2_alerts': 'New and updated notices',
  };

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static bool defaultEnabled(String topic) => topic != 'placement_v2_deadlines';

  static const _storage = FlutterSecureStorage();
  static const _notifications = MethodChannel('noticeboard/notifications');
  static final _statusClient = http.Client();
  static Timer? _backendTimer;
  static bool _checkingBackend = false;
  static const _backendOfflineKey = 'checker_backend_offline';
  static const _backendNotifiedKey = 'checker_backend_offline_notified';
  static const _statusProject = String.fromEnvironment(
    'CHECKER_STATUS_PROJECT', defaultValue: 'placement-apps');
  static const _statusDatabase = String.fromEnvironment(
    'CHECKER_STATUS_DATABASE', defaultValue: 'checker-status');
  static Future<bool> enabled(String topic) async =>
      (await _storage.read(key: 'push_$topic')) != 'false';
  static Future<bool> anyEnabled() async {
    for (final topic in topics.keys) {
      if (await enabled(topic)) return true;
    }
    return false;
  }
  static Future<void> _save(String topic, bool value) =>
      _storage.write(key: 'push_$topic', value: value.toString());

  static Future<void> setEnabled(String topic, bool value) async {
    await _save(topic, value);
    await _sync(topic, value);
  }

  static Future<void> _sync(String topic, bool value) async {
    if (!supported) return;
    final messaging = FirebaseMessaging.instance;
    if (!value) {
      await messaging.unsubscribeFromTopic(topic);
      return;
    }
    final permission = await messaging.requestPermission();
    if (permission.authorizationStatus == AuthorizationStatus.authorized ||
        permission.authorizationStatus == AuthorizationStatus.provisional) {
      await messaging.subscribeToTopic(topic);
    }
  }

  static Future<void> initialize() async {
    if (!supported) return;
    for (final topic in topics.keys) {
      try {
        await _sync(topic, await enabled(topic));
      } catch (error) {
        debugPrint('Unable to sync notification preference for $topic: $error');
      }
    }
    _backendTimer?.cancel();
    unawaited(checkBackendAvailability());
    _backendTimer = Timer.periodic(
      const Duration(seconds: 30), (_) => unawaited(checkBackendAvailability()));
  }

  static Future<void> checkBackendAvailability() async {
    if (!supported || _checkingBackend) return;
    _checkingBackend = true;
    try {
      final url = Uri.https('firestore.googleapis.com',
          '/v1/projects/$_statusProject/databases/$_statusDatabase/documents/checker_status/public');
      final response = await _statusClient.get(url).timeout(const Duration(seconds: 5));
      if (response.statusCode == 404) {
        await _handleBackendAvailability(false);
        return;
      }
      if (response.statusCode != 200) return;
      final fields = (jsonDecode(response.body) as Map)['fields'] as Map;
      final expiry = fields['expires_at']?['timestampValue'];
      if (expiry is! String) return;
      final online = DateTime.now().toUtc().isBefore(DateTime.parse(expiry).toUtc());
      await _handleBackendAvailability(online);
    } catch (error) {
      debugPrint('Unable to check Checker availability: $error');
    } finally {
      _checkingBackend = false;
    }
  }

  static Future<void> _handleBackendAvailability(bool online) async {
    final offline = await _storage.read(key: _backendOfflineKey) == 'true';
    final alreadyNotified = await _storage.read(key: _backendNotifiedKey) == 'true';
    final anyEnabled = await anyNotificationEnabled();
    final allowed = anyEnabled &&
        (await _notifications.invokeMethod<bool>('allowed') ?? false);
    if (!online) {
      await _storage.write(key: _backendOfflineKey, value: 'true');
      if (!allowed || alreadyNotified) return;
      await _notifications.invokeMethod<void>('show', {
        'title': 'Noticeboard backend is offline',
        'body': 'Notifications are paused while the backend is unavailable.',
      });
      await _storage.write(key: _backendNotifiedKey, value: 'true');
      return;
    }
    if (!offline) return;
    if (!anyEnabled) {
      await _clearBackendOutageState();
      return;
    }
    if (alreadyNotified) {
      if (!allowed) return;
      await _notifications.invokeMethod<void>('show', {
        'title': 'Noticeboard backend is back online',
        'body': 'Notification services will resume shortly.',
      });
    }
    await _clearBackendOutageState();
  }

  static Future<bool> anyNotificationEnabled() async {
    for (final topic in topics.keys) {
      if (await enabled(topic)) return true;
    }
    return false;
  }

  static Future<void> _clearBackendOutageState() async {
    await _storage.delete(key: _backendOfflineKey);
    await _storage.delete(key: _backendNotifiedKey);
  }
}
