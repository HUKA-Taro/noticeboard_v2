import 'package:flutter_test/flutter_test.dart';
import 'package:noticeboard/services/cgpa_lookup_service.dart';

void main() {
  group('CgpaLookupService.parseCgpaHistory', () {
    test(
        'keeps only visible and verified matching CGPA rows and sorts semesters',
        () {
      final history = CgpaLookupService.parseCgpaHistory({
        'results': [
          {
            'enrollmentNumber': '23118033',
            'semester': 3,
            'cgpa': '8.10',
            'sgpa': '7.90',
            'visibility': true,
            'verified': true
          },
          {
            'enrollmentNumber': '23118033',
            'semester': 5,
            'cgpa': 8.6,
            'sgpa': 8.3,
            'visibility': true,
            'verified': true
          },
          {
            'enrollmentNumber': '23118033',
            'semester': 6,
            'cgpa': 9.1,
            'visibility': false,
            'verified': true
          },
          {
            'enrollmentNumber': '23118033',
            'semester': 7,
            'cgpa': 9.2,
            'visibility': true,
            'verified': false
          },
          {
            'enrollmentNumber': '23118048',
            'semester': 8,
            'cgpa': 9.5,
            'visibility': true,
            'verified': true
          },
        ],
      }, '23118033');

      expect(history.entries.map((entry) => entry.semester), [3, 5]);
      expect(history.latest?.semester, 5);
      expect(history.latest?.cgpa, 8.6);
      expect(history.latest?.sgpa, 8.3);
    });

    test('retains a semester when a score is unavailable', () {
      final history = CgpaLookupService.parseCgpaHistory([
        {
          'semester': 4,
          'cgpa': null,
          'sgpa': 7.4,
          'visibility': true,
          'verified': true,
        },
      ], '23118033');

      expect(history.latest?.semester, 4);
      expect(history.latest?.cgpa, isNull);
      expect(history.latest?.sgpa, 7.4);
    });

    test('returns no history for hidden, unverified, or malformed rows', () {
      final history = CgpaLookupService.parseCgpaHistory([
        {'semester': 2, 'cgpa': 8.0, 'visibility': false, 'verified': true},
        {'semester': 3, 'cgpa': 8.1, 'visibility': true, 'verified': false},
        {
          'semester': 'unknown',
          'cgpa': 'n/a',
          'visibility': true,
          'verified': true
        },
      ], '23118033');

      expect(history.entries, isEmpty);
      expect(history.latest, isNull);
    });
  });
}
