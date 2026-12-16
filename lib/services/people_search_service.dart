import 'dart:convert';

import 'package:http/http.dart' as http;

import 'auth/auth_service.dart';

class PeopleSearchService {
  PeopleSearchService({AuthService? auth, http.Client? client})
      : _auth = auth ?? AuthService(),
        _client = client ?? http.Client();

  final AuthService _auth;
  final http.Client _client;

  static const profileSections = <StudentProfileSection>[
    StudentProfileSection('interest', 'Interests'),
    StudentProfileSection('achievement', 'Achievements'),
    StudentProfileSection('previous_education', 'Previous education'),
    StudentProfileSection('position', 'Positions'),
    StudentProfileSection('experience', 'Experience'),
    StudentProfileSection('project', 'Projects'),
    StudentProfileSection('book', 'Books'),
    StudentProfileSection('paper', 'Papers'),
    StudentProfileSection('referee', 'References'),
    StudentProfileSection('skill', 'Skills'),
    StudentProfileSection('social_link', 'Social links'),
  ];

  static const _internalProfileFields = <String>{
    'id',
    'student',
    'priority',
    'visibility',
    'visible',
    'isvisible',
    'verified',
    'isverified',
    'studentid',
    'isfulldate',
    'ispercentage',
  };

  void close() => _client.close();

  Future<PeopleSearchPage> search(String query, {int page = 1}) async {
    final normalized = query.trim();
    if (normalized.isEmpty) {
      return const PeopleSearchPage(
          results: [], currentPage: 1, totalPages: 1, hasMore: false);
    }
    var token = (await _auth.fetchAccessToken()).accessToken ?? '';
    if (token.isEmpty)
      throw const PeopleSearchException(
          'Sign in to Channel i to search people.');

    final uri = Uri.https('channeli.in', '/api/people_search/student_search/', {
      'query': normalized,
      'page': page.toString(),
      if (RegExp(r'^\d{8}$').hasMatch(normalized))
        'categoryOptions[]': 'enrollment',
    });
    var response = await _get(uri, token);
    if (response.statusCode == 401) {
      final refreshed = await _auth.fetchAccessTokenFromRefresh();
      token = refreshed.accessToken ?? '';
      if (token.isEmpty)
        throw const PeopleSearchException(
            'Your Channel i session has expired. Sign in again.');
      await _auth.storeAccessToken(refreshed);
      response = await _get(uri, token);
    }
    if (response.statusCode != 200) {
      throw PeopleSearchException(
          'People Search could not complete (HTTP ${response.statusCode}).');
    }
    final decoded = jsonDecode(response.body);
    final envelope = decoded is Map ? decoded : null;
    final rows = decoded is List ? decoded : envelope?['results'];
    if (rows is! List) {
      return PeopleSearchPage(
          results: const [],
          currentPage: page,
          totalPages: page,
          hasMore: false);
    }
    final people = rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
    final matches = RegExp(r'^\d{8}$').hasMatch(normalized)
        ? people
            .where((person) =>
                (person['enrolmentNumber'] ?? person['enrollmentNumber'])
                    ?.toString() ==
                normalized)
            .toList()
        : people;
    final currentPage = _int(envelope?['current']) ?? page;
    final totalPages = _int(envelope?['totalPages']) ?? currentPage;
    final hasMore = envelope?['next'] != null || currentPage < totalPages;
    return PeopleSearchPage(
      results: matches,
      currentPage: currentPage,
      totalPages: totalPages,
      hasMore: hasMore,
    );
  }

  Future<Map<String, dynamic>> fetchProfile(String enrollment) async {
    if (!RegExp(r'^\d{8}$').hasMatch(enrollment)) {
      throw const PeopleSearchException('This profile is unavailable.');
    }
    var token = (await _auth.fetchAccessToken()).accessToken ?? '';
    if (token.isEmpty) {
      throw const PeopleSearchException(
          'Sign in to Channel i to view student profiles.');
    }
    final uri = Uri.https(
        'channeli.in', '/api/student_profile/profile/$enrollment/handle/');
    var response = await _get(uri, token);
    if (response.statusCode == 401) {
      final refreshed = await _auth.fetchAccessTokenFromRefresh();
      token = refreshed.accessToken ?? '';
      if (token.isEmpty) {
        throw const PeopleSearchException(
            'Your Channel i session has expired. Sign in again.');
      }
      await _auth.storeAccessToken(refreshed);
      response = await _get(uri, token);
    }
    if (response.statusCode != 200) {
      throw PeopleSearchException(
          'Student profile could not be loaded (HTTP ${response.statusCode}).');
    }
    final decoded = jsonDecode(response.body);
    dynamic profile = decoded;
    if (decoded is Map) {
      profile = decoded['data'] ?? decoded['profile'] ?? decoded;
    }
    if (profile is List) profile = profile.isEmpty ? null : profile.first;
    if (profile is! Map) {
      throw const PeopleSearchException('This profile is unavailable.');
    }
    return Map<String, dynamic>.from(profile);
  }

  /// Loads the student's visible public profile sections. Individual section
  /// failures are isolated so one unavailable route does not hide other data.
  /// Responses remain in memory only and are never written to local storage.
  Future<StudentProfileSections> fetchProfileSections(String enrollment) async {
    if (!RegExp(r'^\d{8}$').hasMatch(enrollment)) {
      throw const PeopleSearchException('This profile is unavailable.');
    }
    var token = (await _auth.fetchAccessToken()).accessToken ?? '';
    if (token.isEmpty) {
      throw const PeopleSearchException(
          'Sign in to Channel i to view student profiles.');
    }

    Future<String>? refreshInProgress;
    Future<String> refreshToken() => refreshInProgress ??= () async {
          final refreshed = await _auth.fetchAccessTokenFromRefresh();
          final accessToken = refreshed.accessToken ?? '';
          if (accessToken.isEmpty) {
            throw const PeopleSearchException(
                'Your Channel i session has expired. Sign in again.');
          }
          await _auth.storeAccessToken(refreshed);
          return accessToken;
        }();

    final sections = <String, List<Map<String, dynamic>>>{};
    final failedSections = <String>[];

    // Keep concurrent portal requests bounded while still loading the page
    // promptly. A profile view makes at most eleven read-only section calls.
    for (var start = 0; start < profileSections.length; start += 4) {
      final batch = profileSections.skip(start).take(4).toList();
      final results = await Future.wait(batch.map((section) async {
        final uri = Uri.https('channeli.in',
            '/api/student_profile/${section.route}/$enrollment/handle/');
        try {
          var response = await _get(uri, token);
          if (response.statusCode == 401) {
            token = await refreshToken();
            response = await _get(uri, token);
          }
          if (response.statusCode != 200) {
            return (section.route, <Map<String, dynamic>>[], true);
          }
          return (
            section.route,
            _visibleRows(jsonDecode(response.body), section.route),
            false
          );
        } catch (_) {
          // Do not log or expose raw profile payloads or endpoint errors.
          return (section.route, <Map<String, dynamic>>[], true);
        }
      }));

      for (final result in results) {
        sections[result.$1] = result.$2;
        if (result.$3) failedSections.add(result.$1);
      }
    }
    return StudentProfileSections(
      sections: sections,
      failedSections: failedSections,
    );
  }

  static List<Map<String, dynamic>> _visibleRows(
      dynamic payload, String section) {
    dynamic rows = payload;
    if (payload is Map) {
      rows = payload['results'] ??
          payload['data'] ??
          payload['records'] ??
          payload[section] ??
          payload[_camelCase(section)];
      if (rows is Map) {
        final nested = rows['results'] ??
            rows['records'] ??
            rows[section] ??
            rows[_camelCase(section)];
        rows = nested ??
            (rows.containsKey('visibility') ||
                    rows.containsKey('visible') ||
                    rows.containsKey('isVisible')
                ? [rows]
                : null);
      }
      if (rows == null && payload.containsKey('visibility')) rows = [payload];
    }
    if (rows is! List) return const [];

    return rows
        .whereType<Map>()
        .where((row) {
          final visibility =
              row['visibility'] ?? row['visible'] ?? row['isVisible'];
          return _isVisible(visibility);
        })
        .map((row) {
          final clean = <String, dynamic>{};
          for (final entry in row.entries) {
            final normalized =
                entry.key.toString().toLowerCase().replaceAll('_', '');
            if (_internalProfileFields.contains(normalized)) continue;
            if (_hasDisplayValue(entry.value)) {
              clean[entry.key.toString()] = entry.value;
            }
          }
          return clean;
        })
        .where((row) => row.isNotEmpty)
        .toList();
  }

  static bool _isVisible(dynamic value) =>
      value == true ||
      value == 1 ||
      const {'true', '1', 'visible', 'public'}
          .contains(value?.toString().trim().toLowerCase());

  static bool _hasDisplayValue(dynamic value) {
    if (value == null) return false;
    if (value is String) return value.trim().isNotEmpty;
    if (value is List) return value.any(_hasDisplayValue);
    if (value is Map) return value.values.any(_hasDisplayValue);
    return true;
  }

  static String _camelCase(String value) => value.replaceAllMapped(
      RegExp(r'_([a-z])'), (match) => match.group(1)!.toUpperCase());

  static int? _int(dynamic value) =>
      value is num ? value.toInt() : int.tryParse(value?.toString() ?? '');

  Future<http.Response> _get(Uri uri, String token) =>
      _client.get(uri, headers: {'Authorization': 'Bearer $token'}).timeout(
          const Duration(seconds: 12));
}

class StudentProfileSection {
  const StudentProfileSection(this.route, this.title);

  final String route;
  final String title;
}

class StudentProfileSections {
  StudentProfileSections({
    required Map<String, List<Map<String, dynamic>>> sections,
    required Iterable<String> failedSections,
  })  : sections = Map.unmodifiable(sections),
        failedSections = Set.unmodifiable(failedSections);

  final Map<String, List<Map<String, dynamic>>> sections;
  final Set<String> failedSections;
}

class PeopleSearchPage {
  const PeopleSearchPage({
    required this.results,
    required this.currentPage,
    required this.totalPages,
    required this.hasMore,
  });

  final List<Map<String, dynamic>> results;
  final int currentPage;
  final int totalPages;
  final bool hasMore;
}

class PeopleSearchException implements Exception {
  const PeopleSearchException(this.message);
  final String message;
  @override
  String toString() => message;
}
