import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;

import '../services/auth/auth_service.dart';
import '../services/cgpa_lookup_service.dart';

final _enrollment = RegExp(r'^\d{8}$');
final _label = RegExp(
  r'\b(?:enrol{1,2}ment|roll)\s*(?:no\.?|number|#)?\s*[:#-]?\s*(\d{8})\b',
  caseSensitive: false,
);

dom.Element _link(String id) => dom.Element.tag('a')
  ..attributes['href'] = 'https://channeli.in/student_profile/$id/'
  ..text = id;

final _enrollmentHeader = RegExp(
  r'^(?:enrol{1,2}ment|roll)(?:\s*(?:no\.?|number|#))?$',
  caseSensitive: false,
);
final _roomHeader = RegExp(
  r'^(?:(?:test|exam|interview)\s+)?room(?:\s*(?:no\.?|number|#))?$',
  caseSensitive: false,
);
final _roomLabel = RegExp(
  r'^room(?:\s*(?:no\.?|number|#))?(?:\s*[:#-]\s*|\s+)([a-z0-9]+(?:[- ][a-z0-9]+){0,3})$',
  caseSensitive: false,
);

String _cellText(dom.Element cell) =>
    cell.text.replaceAll(RegExp(r'\s+'), ' ').trim();

dom.Element? _parentTable(dom.Element element) {
  for (var parent = element.parent; parent != null; parent = parent.parent) {
    if (parent.localName == 'table') return parent;
  }
  return null;
}

class ShortlistProfiles extends ChangeNotifier {
  ShortlistProfiles(String source)
      : _source = source,
        _body = html.parse(source).body! {
    String? sectionRoom;
    for (final element in _body.querySelectorAll('h1,h2,h3,h4,h5,h6,p,table')) {
      if (element.localName != 'table') {
        if (_parentTable(element) == null) {
          sectionRoom = _roomLabel.firstMatch(_cellText(element))?.group(1) ??
              (element.localName == 'p' ? sectionRoom : null);
        }
        continue;
      }
      final caption = element.querySelector('caption');
      var room = caption == null
          ? sectionRoom
          : _roomLabel.firstMatch(_cellText(caption))?.group(1) ?? sectionRoom;
      var enrollmentColumn = -1;
      var roomColumn = -1;
      final carried = <int, (dom.Element, int)>{};
      for (final row in element.querySelectorAll('tr')) {
        if (_parentTable(row) != element) continue;
        final cells = <int, dom.Element>{};
        for (final column in carried.keys.toList()) {
          final (cell, remaining) = carried[column]!;
          cells[column] = cell;
          if (remaining == 1) {
            carried.remove(column);
          } else {
            carried[column] = (cell, remaining - 1);
          }
        }
        var column = 0;
        for (final cell in row.children.where(
            (cell) => cell.localName == 'td' || cell.localName == 'th')) {
          final width = (int.tryParse(cell.attributes['colspan'] ?? '') ?? 1)
              .clamp(1, 100);
          final height = (int.tryParse(cell.attributes['rowspan'] ?? '') ?? 1)
              .clamp(1, 10000);
          for (var i = 0; i < width; i++) {
            while (cells.containsKey(column)) {
              column++;
            }
            cells[column] = cell;
            if (height > 1) carried[column] = (cell, height - 1);
            column++;
          }
        }
        final roomHeading = row.children.length == 1
            ? _roomLabel.firstMatch(_cellText(row.children.single))?.group(1)
            : null;
        if (roomHeading != null) {
          room = roomHeading;
          continue;
        }
        final headers = cells.entries.where(
            (entry) => _enrollmentHeader.hasMatch(_cellText(entry.value)));
        if (headers.isNotEmpty) {
          enrollmentColumn = headers.first.key;
          roomColumn = -1;
          for (final entry in cells.entries) {
            if (_roomHeader.hasMatch(_cellText(entry.value))) {
              roomColumn = entry.key;
              break;
            }
          }
          continue;
        }
        final cell = cells[enrollmentColumn];
        if (cell == null) continue;
        final id = _cellText(cell);
        if (!_enrollment.hasMatch(id)) continue;
        final roomCell = cells[roomColumn];
        final assigned = roomCell == null ? room : _cellText(roomCell);
        if (assigned != null && assigned.isNotEmpty && assigned != '-') {
          _rooms.putIfAbsent(id, () => {}).add(assigned.toUpperCase());
        }
        final existing = cell.querySelector('a');
        if (existing != null) {
          final links = _entries.putIfAbsent(id, () => []);
          if (!links.contains(existing)) links.add(existing);
          continue;
        }
        final link = _link(id);
        cell.nodes
          ..clear()
          ..add(link);
        _entries.putIfAbsent(id, () => []).add(link);
      }
    }
    _collectLinkedNumbers(_body);
    _linkLabelledNumbers(_body);
    _linkUnlabelledNumbers(_body);
  }

  final dom.Element _body;
  final String _source;
  final _entries = <String, List<dom.Element>>{};
  final _rooms = <String, Set<String>>{};
  final _branches = <String, String>{};
  final _finished = <String>{};
  final _cgpa = <String, CgpaHistory>{};
  final _cgpaFinished = <String>{};
  bool _disposed = false;
  bool _academicLoadStarted = false;
  bool _cgpaLoading = false;
  bool signInRequired = false;
  bool get hasLinks => _entries.isNotEmpty;
  int get total => _entries.length;
  int get confirmed => _branches.length;
  int get pending => total - _finished.length;
  int get unavailable => _finished.length - _branches.length;
  int get unknownRooms =>
      _entries.keys.where((id) => !_rooms.containsKey(id)).length;
  String get markup => _body.innerHtml;
  Iterable<String> get enrollmentNumbers => _entries.keys;
  CgpaHistory? cgpaHistory(String id) => _cgpa[id];

  String get cgpaMarkup => _renderCgpaMarkup(_source);
  String get markupWithCgpa => _renderCgpaMarkup(markup);

  Future<void> loadCgpaDetails() async {
    if (_cgpaLoading || _disposed) return;
    _cgpaLoading = true;
    final lookup = CgpaLookupService();
    final ids =
        _entries.keys.where((id) => !_cgpaFinished.contains(id)).toList();
    try {
      // Resolve fresh local cache entries together so cached CGPA/SGPA is
      // rendered in one pass. Only cache misses need the staggered API flow.
      final cached =
          await Future.wait(ids.map((id) => lookup.lookupCached(id)));
      if (_disposed) return;
      final uncached = <String>[];
      for (var index = 0; index < ids.length; index++) {
        final id = ids[index];
        final history = cached[index];
        if (history == null) {
          uncached.add(id);
        } else {
          _cgpa[id] = history;
          _cgpaFinished.add(id);
        }
      }
      if (cached.any((history) => history != null)) notifyListeners();

      for (var offset = 0; offset < uncached.length; offset += 4) {
        final batch = uncached.skip(offset).take(4).toList();
        final histories = await Future.wait(batch.map((id) async {
          try {
            return await lookup.lookup(id);
          } catch (_) {
            return null;
          }
        }));
        if (_disposed) return;
        for (var index = 0; index < batch.length; index++) {
          final history = histories[index];
          if (history != null) _cgpa[batch[index]] = history;
          _cgpaFinished.add(batch[index]);
        }
        notifyListeners();
        if (offset + 4 < uncached.length) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
      }
    } finally {
      _cgpaLoading = false;
      if (!_disposed) notifyListeners();
    }
  }

  String _renderCgpaMarkup(String source) {
    final body = html.parse(source).body!;
    final linked = <String, List<dom.Element>>{};
    final ids = _entries.keys.toSet();
    final enrollmentPattern = RegExp(r'(?<!\d)(\d{8})(?!\d)');

    void registerLink(String id, dom.Element link) {
      linked.putIfAbsent(id, () => []).add(link);
    }

    dom.Element profileLink(String id) => dom.Element.tag('a')
      ..attributes['href'] = 'https://channeli.in/student_profile/$id/'
      ..text = id;

    void addOriginalText(List<dom.Node> fragments, String text, String? href) {
      if (text.isEmpty) return;
      if (href != null && href.isNotEmpty) {
        fragments.add(dom.Element.tag('a')
          ..attributes['href'] = href
          ..text = text);
      } else {
        fragments.add(dom.Text(text));
      }
    }

    void visit(dom.Element element) {
      if (const {'script', 'style'}.contains(element.localName)) return;
      if (element.localName == 'a') {
        final matches = enrollmentPattern
            .allMatches(element.text)
            .where((match) => ids.contains(match.group(1)))
            .toList();
        if (matches.isEmpty) return;
        final raw = element.text;
        final originalHref = element.attributes['href'];
        final fragments = <dom.Node>[];
        var cursor = 0;
        for (final match in matches) {
          addOriginalText(
              fragments, raw.substring(cursor, match.start), originalHref);
          final id = match.group(1)!;
          final link = profileLink(id);
          fragments.add(link);
          registerLink(id, link);
          cursor = match.end;
        }
        addOriginalText(fragments, raw.substring(cursor), originalHref);
        final parent = element.parent;
        if (parent != null) {
          for (final fragment in fragments) {
            parent.insertBefore(fragment, element);
          }
          element.remove();
        } else {
          element.nodes
            ..clear()
            ..addAll(fragments);
        }
        return;
      }
      for (final node in element.nodes.toList()) {
        if (node is dom.Element) {
          visit(node);
        } else if (node is dom.Text) {
          final matches = enrollmentPattern
              .allMatches(node.text)
              .where((match) => ids.contains(match.group(1)))
              .toList();
          if (matches.isEmpty) continue;
          final raw = node.text;
          final fragments = <dom.Node>[];
          var cursor = 0;
          for (final match in matches) {
            fragments.add(dom.Text(raw.substring(cursor, match.start)));
            final id = match.group(1)!;
            final link = profileLink(id);
            fragments.add(link);
            registerLink(id, link);
            cursor = match.end;
          }
          fragments.add(dom.Text(raw.substring(cursor)));
          final index = element.nodes.indexOf(node);
          final reference = index + 1 < element.nodes.length
              ? element.nodes[index + 1]
              : null;
          node.remove();
          for (final fragment in fragments)
            element.insertBefore(fragment, reference);
        }
      }
    }

    visit(body);
    for (final entry in linked.entries) {
      for (final link in entry.value) {
        final parent = link.parent;
        if (parent == null) continue;
        final children = parent.nodes;
        final index = children.indexOf(link);
        parent.insertBefore(
            _cgpaBadge(entry.key),
            index >= 0 && index + 1 < children.length
                ? children[index + 1]
                : null);
      }
    }
    return body.innerHtml;
  }

  dom.Element _cgpaBadge(String id) {
    final latest = _cgpa[id]?.latest;
    final badge = dom.Element.tag('small')
      ..attributes['style'] = 'margin-left:6px; white-space:nowrap;';
    badge.append(dom.Text(
        'CGPA (Sem ${latest?.semester ?? '—'}): ${latest?.cgpa?.toStringAsFixed(2) ?? (_cgpaFinished.contains(id) ? 'Unavailable' : 'Loading…')} | '));
    badge.append(dom.Element.tag('a')
      ..attributes['href'] = 'noticeboardv2://cgpa-history/$id'
      ..text = 'History');
    return badge;
  }

  void _collectLinkedNumbers(dom.Element element) {
    if (const {'script', 'style'}.contains(element.localName)) return;
    for (final child in element.children.toList()) {
      if (child.localName == 'a') {
        final ids = RegExp(r'(?<!\d)(\d{8})(?!\d)')
            .allMatches(child.text)
            .map((match) => match.group(1)!)
            .toSet();
        for (final id in ids) {
          final links = _entries.putIfAbsent(id, () => []);
          if (!links.contains(child)) links.add(child);
        }
      } else {
        _collectLinkedNumbers(child);
      }
    }
  }

  Map<String, int> _counts(Iterable<String> groups) {
    final counts = <String, int>{};
    for (final group in groups) {
      counts.update(group, (value) => value + 1, ifAbsent: () => 1);
    }
    return Map.fromEntries(
        counts.entries.toList()..sort((a, b) => a.key.compareTo(b.key)));
  }

  Map<String, int> get roomCounts =>
      _counts(_entries.keys.expand((id) => _rooms[id] ?? const <String>{}));
  Map<String, int> get branchCounts => _counts(_branches.values);

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _linkLabelledNumbers(dom.Element element) {
    if (const {'a', 'script', 'style'}.contains(element.localName)) return;
    for (final node in element.nodes.toList()) {
      if (node is dom.Element) {
        _linkLabelledNumbers(node);
      } else if (node is dom.Text) {
        final raw = node.text;
        final matches = _label.allMatches(raw).toList();
        if (matches.isEmpty) continue;
        var start = 0;
        for (final match in matches) {
          final id = match.group(1)!;
          final offset = match.end - id.length;
          element.insertBefore(dom.Text(raw.substring(start, offset)), node);
          final link = _link(id);
          element.insertBefore(link, node);
          _entries.putIfAbsent(id, () => []).add(link);
          start = match.end;
        }
        element.insertBefore(dom.Text(raw.substring(start)), node);
        node.remove();
      }
    }
  }

  void _linkUnlabelledNumbers(dom.Element element) {
    if (const {'a', 'script', 'style'}.contains(element.localName)) return;
    for (final node in element.nodes.toList()) {
      if (node is dom.Element) {
        _linkUnlabelledNumbers(node);
      } else if (node is dom.Text) {
        final raw = node.text;
        final matches =
            RegExp(r'(?<![0-9])([0-9]{8})(?![0-9])').allMatches(raw).toList();
        if (matches.isEmpty) continue;
        var start = 0;
        for (final match in matches) {
          element.insertBefore(
              dom.Text(raw.substring(start, match.start)), node);
          final id = match.group(1)!;
          final candidate = dom.Element.tag('span')..text = id;
          element.insertBefore(candidate, node);
          _entries.putIfAbsent(id, () => []).add(candidate);
          start = match.end;
        }
        element.insertBefore(dom.Text(raw.substring(start)), node);
        node.remove();
      }
    }
  }

  static final _cache = SharedPreferencesAsync();

  Future<Map<String, dynamic>?> _cached(String id) async {
    try {
      final raw = await _cache.getString('student_lookup_v1_' + id);
      if (raw == null) return null;
      final entry = jsonDecode(raw) as Map<String, dynamic>;
      final age = DateTime.now()
          .toUtc()
          .difference(DateTime.parse(entry['savedAt'] as String));
      if (age.isNegative || age >= const Duration(days: 7)) return null;
      return Map<String, dynamic>.from(entry['student'] as Map);
    } catch (_) {
      return null;
    }
  }

  Future<void> loadAcademicDetails() async {
    if (_academicLoadStarted || _disposed) return;
    _academicLoadStarted = true;
    final auth = AuthService();
    final client = http.Client();
    Future<String?>? refresh;
    var access = '';
    try {
      final ids = <String>[];
      for (final id in _entries.keys) {
        final cached = await _cached(id);
        if (_disposed) return;
        if (cached != null) {
          _applyStudent(id, cached);
          _finished.add(id);
        } else {
          ids.add(id);
        }
      }
      if (!_disposed) notifyListeners();
      if (ids.isEmpty) return;
      access = (await auth.fetchAccessToken()).accessToken ?? '';
      if (access.isEmpty) {
        signInRequired = true;
        return;
      }
      for (var offset = 0; offset < ids.length && !_disposed; offset += 4) {
        final batch = ids.skip(offset).take(4);
        await Future.wait(batch.map((id) async {
          final uri =
              Uri.https('channeli.in', '/api/people_search/student_search/', {
            'query': id,
            'page': '1',
            'categoryOptions[]': 'enrollment',
          });
          for (var attempt = 0; attempt < 3 && !_disposed; attempt++) {
            try {
              final token = access;
              final request = http.Request('GET', uri)..followRedirects = false;
              request.headers['Authorization'] = 'Bearer $token';
              final response = await client
                  .send(request)
                  .then(http.Response.fromStream)
                  .timeout(const Duration(seconds: 10));
              if (_disposed) return;
              if (response.statusCode == 401) {
                if (token == access) {
                  final updated = await (refresh ??= () async {
                    try {
                      final renewed = await auth
                          .fetchAccessTokenFromRefresh()
                          .timeout(const Duration(seconds: 10));
                      final value = renewed.accessToken;
                      if (value == null || value.isEmpty || value == token)
                        return null;
                      await auth.storeAccessToken(renewed);
                      return value;
                    } catch (_) {
                      return null;
                    }
                  }());
                  if (updated == null || updated == token) {
                    signInRequired = true;
                    return;
                  }
                  access = updated;
                }
                continue;
              }
              if (response.statusCode == 200) {
                await _addAcademicDetails(id, response.bodyBytes);
                return;
              }
              if (response.statusCode != 429 && response.statusCode < 500)
                return;
              final retry = int.tryParse(response.headers['retry-after'] ?? '');
              if (retry != null && retry > 30) return;
              if (attempt < 2) {
                await Future<void>.delayed(
                    Duration(seconds: retry ?? (2 << attempt)));
              }
            } catch (_) {
              if (attempt < 2) {
                await Future<void>.delayed(Duration(seconds: 2 << attempt));
              }
            }
          }
        }));
        if (_disposed) return;
        _finished.addAll(batch);
        if (signInRequired) break;
        notifyListeners();
        if (offset + 4 < ids.length) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
      }
    } catch (_) {
      // Keep profile links and room counts usable if lookup cannot start.
    } finally {
      client.close();
      if (!_disposed) {
        _finished.addAll(_entries.keys);
        notifyListeners();
      }
    }
  }

  Future<void> _addAcademicDetails(String id, List<int> body) async {
    final result = jsonDecode(utf8.decode(body));
    final rows = result is Map ? result['results'] : result;
    if (rows is! List) return;
    for (final row in rows.whereType<Map>()) {
      if ((row['enrolmentNumber'] ?? row['enrollmentNumber'])?.toString() !=
          id) {
        continue;
      }
      final student = <String, dynamic>{
        'branchName': row['branchName'],
        'currentYear': row['currentYear'],
        'currentSemester': row['currentSemester'] ?? row['semester'],
      };
      try {
        await _cache.setString(
            'student_lookup_v1_' + id,
            jsonEncode({
              'savedAt': DateTime.now().toUtc().toIso8601String(),
              'student': student,
            }));
      } catch (_) {}
      if (!_disposed) _applyStudent(id, student);
      return;
    }
  }

  void _applyStudent(String id, Map<String, dynamic> row) {
    final branch = row['branchName'];
    if (branch is String && branch.trim().isNotEmpty)
      _branches[id] = branch.trim();
    final parts = [
      _branches[id] ?? 'Branch unavailable',
      if (row['currentYear'] != null) 'Year ${row['currentYear']}',
      if (row['currentSemester'] != null) 'Semester ${row['currentSemester']}',
    ];
    for (final candidate in _entries[id]!) {
      dom.Element link = candidate;
      if (candidate.localName != 'a') {
        link = _link(id);
        candidate.replaceWith(link);
      }
      final parent = link.parent;
      if (parent == null) continue;
      final line = dom.Element.tag('small')..text = parts.join(' · ');
      final index = parent.nodes.indexOf(link) + 1;
      final next = index < parent.nodes.length ? parent.nodes[index] : null;
      parent.insertBefore(dom.Element.tag('br'), next);
      parent.insertBefore(line, next);
    }
  }
}
