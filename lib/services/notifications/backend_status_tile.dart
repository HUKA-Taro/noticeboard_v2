import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'custom_push_service.dart';

class BackendStatusTile extends StatefulWidget {
  const BackendStatusTile({super.key});

  @override
  State<BackendStatusTile> createState() => _BackendStatusTileState();
}

class _BackendStatusTileState extends State<BackendStatusTile> {
  static const _project = String.fromEnvironment(
    'CHECKER_STATUS_PROJECT',
    defaultValue: 'placement-apps',
  );
  static const _database = String.fromEnvironment(
    'CHECKER_STATUS_DATABASE',
    defaultValue: 'checker-status',
  );
  static const _feed = 'notices';
  static const _notifications = MethodChannel('noticeboard/notifications');
  static const _storage = FlutterSecureStorage();
  static const _offlineKey = 'checker_backend_offline';
  static const _outageNotifiedKey = 'checker_backend_offline_notified';
  late final Timer _timer;
  final _client = http.Client();
  bool _checking = false;
  String _status = 'Checking backend status…';

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _refresh());
  }

  Future<void> _refresh() async {
    if (_checking) return;
    _checking = true;
    String status;
    try {
      final url = Uri.https('firestore.googleapis.com',
          '/v1/projects/$_project/databases/$_database/documents/checker_status/public');
      final response =
          await _client.get(url).timeout(const Duration(seconds: 5));
      if (response.statusCode == 404) {
        status = 'Notification backend is not up yet';
        await _handleAvailability(false);
      } else if (response.statusCode != 200) {
        status = 'Could not verify notification backend status';
      } else {
        final fields = (jsonDecode(response.body) as Map)['fields'] as Map;
        final expiryValue = fields['expires_at']?['timestampValue'];
        if (expiryValue is! String) {
          status = 'Could not verify notification backend status';
        } else if (!DateTime.now().toUtc().isBefore(DateTime.parse(expiryValue).toUtc())) {
          status = 'Notification backend is offline';
          await _handleAvailability(false);
        } else if (fields[_feed]?['booleanValue'] != true) {
          status = 'Backend is online, but the feed is not ready';
          await _handleAvailability(true);
        } else {
          status = 'Notification backend is online';
          await _handleAvailability(true);
        }
      }
    } catch (_) {
      status = 'Could not verify notification backend status';
    } finally {
      _checking = false;
    }
    if (mounted) setState(() => _status = status);
  }

  Future<void> _handleAvailability(bool online) async {
    try {
    final wasOffline = await _storage.read(key: _offlineKey) == 'true';
    final alreadyNotified = await _storage.read(key: _outageNotifiedKey) == 'true';
    if (!online) {
      await _storage.write(key: _offlineKey, value: 'true');
      if (!await CustomPushService.anyEnabled() || alreadyNotified) return;
      if (await _showBackendNotice(
        'Notification backend is offline',
        'Notifications are paused while the backend is unavailable. They will resume when it is back online.',
      )) {
        await _storage.write(key: _outageNotifiedKey, value: 'true');
      }
      return;
    }
    if (!wasOffline) return;
    if (alreadyNotified && await CustomPushService.anyEnabled()) {
      await _showBackendNotice(
        'Notification backend is back online',
        'Notification services will resume shortly.',
      );
    }
    await _storage.delete(key: _offlineKey);
    await _storage.delete(key: _outageNotifiedKey);
    } catch (_) {
      // Status remains visible even if local preference storage is unavailable.
    }
  }

  Future<bool> _showBackendNotice(String title, String body) async {
    try {
      if (!CustomPushService.supported ||
          !(await _notifications.invokeMethod<bool>('allowed') ?? false)) {
        return false;
      }
      await _notifications.invokeMethod<void>('show', {'title': title, 'body': body});
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() {
    _timer.cancel();
    _client.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListTile(
        leading: const Icon(Icons.cloud_outlined),
        title: Text(_status),
        trailing: IconButton(
          tooltip: 'Refresh backend status',
          icon: const Icon(Icons.refresh),
          onPressed: _refresh,
        ),
      );
}
