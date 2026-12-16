import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class HistoryNotification {
  const HistoryNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.createdAt,
    required this.historyExpiresAt,
    required this.pinned,
    required this.pinExpiresAt,
    required this.feed,
    required this.audience,
    required this.origin,
  });

  final String id;
  final String title;
  final String body;
  final DateTime createdAt;
  final DateTime historyExpiresAt;
  final bool pinned;
  final DateTime? pinExpiresAt;
  final String? feed;
  final String audience;
  final String? origin;

  bool get activePin =>
      pinned && pinExpiresAt != null && pinExpiresAt!.isAfter(DateTime.now());
}

class NotificationHistorySnapshot {
  const NotificationHistorySnapshot(
      {required this.broadcast, required this.targeted});
  final List<HistoryNotification> broadcast;
  final List<HistoryNotification> targeted;
  Iterable<HistoryNotification> get all => [...broadcast, ...targeted];
}

class NotificationHistoryService {
  NotificationHistoryService({FirebaseFirestore? firestore})
      : _providedFirestore = firestore;

  final FirebaseFirestore? _providedFirestore;
  FirebaseFirestore get _firestore => _providedFirestore ??
      FirebaseFirestore.instanceFor(
        app: Firebase.app(),
        databaseId: 'checker-status',
      );
  static const _androidInfo = MethodChannel('channeli/app_info');

  /// Creates or refreshes the private UID-keyed token mapping. This is best-effort:
  /// anonymous auth or Firestore rules may not be enabled/deployed yet.
  static Future<void> registerInstallation() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final messaging = FirebaseMessaging.instance;
      final token = await messaging.getToken();
      if (token == null || token.isEmpty) return;
      final hash = await _androidInfo.invokeMethod<String>('androidIdHash');
      if (hash == null || !RegExp(r'^[a-f0-9]{64}$').hasMatch(hash)) return;
      final auth = FirebaseAuth.instance;
      final user = auth.currentUser ?? (await auth.signInAnonymously()).user;
      if (user == null || user.uid.isEmpty) return;
      await FirebaseFirestore.instanceFor(
        app: Firebase.app(),
        databaseId: 'checker-status',
      ).collection('notification_installations').doc(user.uid).set({
        'app_id': 'noticeboardv2',
        'fcm_token': token,
        'android_id_hash': hash,
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } on FirebaseException catch (error) {
      debugPrint(
          '[notification history] installation setup unavailable (${error.code})');
    } catch (error) {
      debugPrint(
          '[notification history] installation setup unavailable (${error.runtimeType})');
    }
  }

  Future<NotificationHistorySnapshot> load() async {
    // Resolve lazily so an early screen construction cannot throw before the
    // FutureBuilder can render its unavailable/retry state.
    final firestore = _firestore;
    final now = DateTime.now().toUtc();
    final cutoff = now.subtract(const Duration(days: 7));
    final broadcast = <HistoryNotification>[];
    final targeted = <HistoryNotification>[];
    try {
      final snapshot = await firestore
          .collection('notification_history')
          .doc('noticeboardv2')
          .collection('items')
          .where('created_at',
              isGreaterThanOrEqualTo: Timestamp.fromDate(cutoff))
          .orderBy('created_at', descending: true)
          .limit(100)
          .get();
      broadcast.addAll(_parse(snapshot.docs, 'Broadcast', now));
    } catch (error) {
      debugPrint(
          '[notification history] broadcast read unavailable (${error.runtimeType})');
    }

    try {
      final user = FirebaseAuth.instance.currentUser ??
          (await FirebaseAuth.instance.signInAnonymously()).user;
      if (user != null && user.uid.isNotEmpty) {
        final snapshot = await firestore
            .collection('notification_targets')
            .doc(user.uid)
            .collection('items')
            .where('created_at',
                isGreaterThanOrEqualTo: Timestamp.fromDate(cutoff))
            .orderBy('created_at', descending: true)
            .limit(100)
            .get();
        targeted.addAll(_parse(snapshot.docs, 'For you', now));
      }
    } catch (error) {
      debugPrint(
          '[notification history] targeted read unavailable (${error.runtimeType})');
    }

    // Older targeted items can remain visible while their pin lease is active,
    // even when they are outside the seven-day history window.
    try {
      final user = FirebaseAuth.instance.currentUser ??
          (await FirebaseAuth.instance.signInAnonymously()).user;
      if (user != null && user.uid.isNotEmpty) {
        final snapshot = await firestore
            .collection('notification_targets')
            .doc(user.uid)
            .collection('items')
            .where('pinned', isEqualTo: true)
            .where('pin_expires_at', isGreaterThan: Timestamp.fromDate(now))
            .limit(100)
            .get();
        targeted.addAll(_parse(snapshot.docs, 'For you', now)
            .where((item) => item.activePin));
      }
    } catch (error) {
      debugPrint(
          '[notification history] targeted pinned read unavailable (${error.runtimeType})');
    }

    // Query the independent active-pin set too, so a pin created before the
    // seven-day history window can still appear while its pin lease is active.
    try {
      final snapshot = await firestore
          .collection('notification_history')
          .doc('noticeboardv2')
          .collection('items')
          .where('pinned', isEqualTo: true)
          .where('pin_expires_at', isGreaterThan: Timestamp.fromDate(now))
          .limit(100)
          .get();
      broadcast.addAll(_parse(snapshot.docs, 'Broadcast', now)
          .where((item) => item.activePin));
    } catch (error) {
      debugPrint(
          '[notification history] pinned read unavailable (${error.runtimeType})');
    }

    final unique = <String, HistoryNotification>{};
    for (final item in [...broadcast, ...targeted]) {
      if (!item.historyExpiresAt.isAfter(now) && !item.activePin) continue;
      unique.putIfAbsent('${item.audience}:${item.id}', () => item);
    }
    final sorted = unique.values.toList()
      ..sort((a, b) {
        if (a.activePin != b.activePin) return a.activePin ? -1 : 1;
        return b.createdAt.compareTo(a.createdAt);
      });
    final capped = sorted.take(100).toList();
    return NotificationHistorySnapshot(
      broadcast: capped.where((item) => item.audience == 'Broadcast').toList(),
      targeted: capped.where((item) => item.audience == 'For you').toList(),
    );
  }

  List<HistoryNotification> _parse(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
      String source,
      DateTime now) {
    final output = <HistoryNotification>[];
    for (final doc in docs) {
      final data = doc.data();
      final created = _date(data['created_at']);
      final expires = _date(data['history_expires_at']);
      final pinExpires = _date(data['pin_expires_at']);
      final pinned = data['pinned'] == true &&
          pinExpires != null &&
          pinExpires.isAfter(now);
      if (created == null ||
          expires == null ||
          (created.isBefore(now.subtract(const Duration(days: 7))) && !pinned))
        continue;
      if (!expires.isAfter(now) && !pinned) continue;
      output.add(HistoryNotification(
        id: doc.id,
        title: (data['title'] ?? '').toString(),
        body: (data['body'] ?? '').toString(),
        createdAt: created,
        historyExpiresAt: expires,
        pinned: data['pinned'] == true,
        pinExpiresAt: pinExpires,
        feed: data['feed']?.toString(),
        audience: source,
        origin: data['source']?.toString(),
      ));
    }
    return output;
  }

  static DateTime? _date(dynamic value) {
    if (value is Timestamp) return value.toDate().toUtc();
    if (value is DateTime) return value.toUtc();
    if (value is String) return DateTime.tryParse(value)?.toUtc();
    return null;
  }
}
