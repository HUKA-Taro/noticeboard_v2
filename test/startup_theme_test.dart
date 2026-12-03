import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noticeboard/shared/app_theme.dart';
import 'package:noticeboard/screens/startup_screen.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets('startup background follows selected theme: dark=$dark', (tester) async {
      await tester.pumpWidget(MaterialApp(theme: dark ? AppTheme.dark : AppTheme.light, home: const StartupScreen()));
      expect(tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor, dark ? const Color(0xFF1C1D21) : const Color(0xFFF4F7FC));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
