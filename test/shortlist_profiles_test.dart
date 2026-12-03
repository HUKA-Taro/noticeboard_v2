import 'package:flutter_test/flutter_test.dart';
import 'package:noticeboard/screens/shortlist_profiles.dart';

void main() {
  test('finds unlabeled enrollment candidates in raw notice content', () {
    final profiles = ShortlistProfiles('<p>Alice 23118048 Bob 23118049</p><p>123456789 is not eight digits</p>');
    expect(profiles.total, 2);
    expect(profiles.markup, isNot(contains('student_profile/23118048')));
    profiles.dispose();
  });
  test('deduplicates candidates while retaining room assignments', () {
    final profiles = ShortlistProfiles('<table><tr><th>Enrollment No</th><th>Room</th></tr><tr><td>23118048</td><td>A1</td></tr></table><p>23118048</p>');
    expect(profiles.total, 1);
    expect(profiles.roomCounts['A1'], 1);
    profiles.dispose();
  });
}
