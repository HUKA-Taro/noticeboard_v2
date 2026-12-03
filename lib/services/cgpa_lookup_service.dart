import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'auth/auth_service.dart';

class SemesterCgpa {
  const SemesterCgpa(
      {required this.semester, required this.cgpa, required this.sgpa});

  final int semester;
  final double? cgpa;
  final double? sgpa;

  Map<String, Object?> toJson() =>
      {'semester': semester, 'cgpa': cgpa, 'sgpa': sgpa};

  factory SemesterCgpa.fromJson(Map value) => SemesterCgpa(
        semester: value['semester'] as int,
        cgpa: (value['cgpa'] as num?)?.toDouble(),
        sgpa: (value['sgpa'] as num?)?.toDouble(),
      );
}

class CgpaHistory {
  CgpaHistory(List<SemesterCgpa> entries)
      : entries = List.unmodifiable(
            entries.toList()..sort((a, b) => a.semester.compareTo(b.semester)));

  final List<SemesterCgpa> entries;
  SemesterCgpa? get latest => entries.isEmpty ? null : entries.last;
}

/// Reads only Channel i records explicitly marked visible and verified.
/// Positive results are cached locally for seven days; no auth token is stored.
class CgpaLookupService {
  static const cacheTtl = Duration(days: 7);
  static const _cachePrefix = 'student_academic_history_v2_';
  static final _preferences = SharedPreferencesAsync();

  final AuthService _auth;
  final http.Client _client;

  CgpaLookupService({AuthService? auth, http.Client? client})
      : _auth = auth ?? AuthService(),
        _client = client ?? http.Client();

  Future<CgpaHistory?> lookup(String enrollment) async {
    if (!RegExp(r'^\d{8}$').hasMatch(enrollment)) return null;
    final cached = await lookupCached(enrollment);
    if (cached != null) return cached;

    String token;
    try {
      token = (await _auth.fetchAccessToken()).accessToken ?? '';
    } catch (_) {
      return null;
    }
    if (token.isEmpty) return null;
    late http.Response response;
    try {
      response = await _request(enrollment, token);
      if (response.statusCode == 401) {
        final renewed = await _auth.fetchAccessTokenFromRefresh();
        final refreshed = renewed.accessToken;
        if (refreshed == null || refreshed.isEmpty) return null;
        await _auth.storeAccessToken(renewed);
        token = refreshed;
        response = await _request(enrollment, token);
      }
    } catch (_) {
      return null;
    }
    if (response.statusCode != 200) return null;
    try {
      final history = parseCgpaHistory(jsonDecode(response.body), enrollment);
      await _writeCache(enrollment, history);
      return history;
    } catch (_) {
      return null;
    }
  }

  /// Returns a fresh local result without making a network request.
  Future<CgpaHistory?> lookupCached(String enrollment) {
    if (!RegExp(r'^\d{8}$').hasMatch(enrollment)) {
      return Future.value(null);
    }
    return _readCache(enrollment);
  }

  Future<http.Response> _request(String enrollment, String token) =>
      _client.get(
        Uri.https('channeli.in',
            '/api/student_profile/current_education/$enrollment/handle/'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 12));

  Future<CgpaHistory?> _readCache(String enrollment) async {
    try {
      final raw = await _preferences.getString(_cachePrefix + enrollment);
      if (raw == null) return null;
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final savedAt = DateTime.parse(decoded['savedAt'] as String).toUtc();
      final age = DateTime.now().toUtc().difference(savedAt);
      if (age.isNegative || age >= cacheTtl) return null;
      final values = decoded['entries'] as List;
      return CgpaHistory(
          values.whereType<Map>().map(SemesterCgpa.fromJson).toList());
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCache(String enrollment, CgpaHistory history) async {
    try {
      await _preferences.setString(
        _cachePrefix + enrollment,
        jsonEncode({
          'savedAt': DateTime.now().toUtc().toIso8601String(),
          'entries': history.entries.map((entry) => entry.toJson()).toList(),
        }),
      );
    } catch (_) {}
  }

  static CgpaHistory parseCgpaHistory(dynamic payload, String enrollment) {
    dynamic rows = payload;
    if (payload is Map) {
      rows =
          payload['results'] ?? payload['data'] ?? payload['currentEducation'];
      rows ??= payload['semesterHistory'];
      rows ??= payload['records'];
    }
    if (rows is! List) return CgpaHistory(const []);
    final bySemester = <int, SemesterCgpa>{};
    for (final row in rows.whereType<Map>()) {
      final rowEnrollment = (row['enrollmentNumber'] ??
              row['enrolmentNumber'] ??
              row['enrollment_number'])
          ?.toString();
      if (rowEnrollment != null && rowEnrollment != enrollment) continue;
      if (!_isTrue(row['visibility']) || !_isTrue(row['verified'])) continue;
      final semester = _semesterNumber(
          row['semester'] ?? row['semesterNumber'] ?? row['sem']);
      if (semester == null) continue;
      final cgpa = _score(row['cgpa'] ?? row['CGPA'] ?? row['cGpa']);
      final sgpa = _score(row['sgpa'] ?? row['SGPA'] ?? row['sGpa']);
      bySemester[semester] =
          SemesterCgpa(semester: semester, cgpa: cgpa, sgpa: sgpa);
    }
    return CgpaHistory(bySemester.values.toList());
  }

  static double? _score(dynamic value) {
    final score = double.tryParse(value?.toString() ?? '');
    return score != null && score.isFinite ? score : null;
  }

  static bool _isTrue(dynamic value) =>
      value == true || value == 1 || value?.toString().toLowerCase() == 'true';

  static int? _semesterNumber(dynamic value) {
    if (value is num) return value.toInt();
    final match = RegExp(r'\d+').firstMatch(value?.toString() ?? '');
    return match == null ? null : int.tryParse(match.group(0)!);
  }
}
