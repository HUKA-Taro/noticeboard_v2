import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppTheme {
  static const _key = 'appearance_theme';
  static final _preferences = SharedPreferencesAsync();
  static final mode = ValueNotifier(ThemeMode.system);

  static Future<void> load() async {
    final stored = await _preferences.getString(_key);
    mode.value = switch (stored) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    await _syncLaunchTheme();
  }

  static Future<void> save(ThemeMode selection) async {
    await _preferences.setString(_key, selection.name);
    mode.value = selection;
    await _syncLaunchTheme();
  }

  static Future<void> _syncLaunchTheme() async {
    try {
      await const MethodChannel('channeli/app_info')
          .invokeMethod<void>('setLaunchTheme', {'mode': mode.value.name});
    } catch (_) {
      // Theme selection remains usable on platforms without the Android channel.
    }
  }

  static final light = _theme(Brightness.light);
  static final dark = _theme(Brightness.dark);

  static ThemeData _theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    const brandBlue = Color(0xFF5288DA);
    final colors = ColorScheme.fromSeed(
      seedColor: brandBlue,
      brightness: brightness,
    ).copyWith(
      primary: brandBlue,
      onPrimary: Colors.white,
      secondary: brandBlue,
      onSecondary: Colors.white,
      surface: dark ? const Color(0xFF121821) : Colors.white,
      onSurface: dark ? null : const Color(0xFF444444),
      outline: dark ? null : const Color(0xFFC4C4C4),
    );
    return ThemeData(
      useMaterial3: false,
      colorScheme: colors,
      primaryColor: colors.primary,
      primarySwatch: Colors.blue,
      scaffoldBackgroundColor: dark ? const Color(0xFF121821) : Colors.white,
      appBarTheme: AppBarTheme(
        backgroundColor: dark ? const Color(0xFF121821) : brandBlue,
        foregroundColor: dark ? colors.primary : Colors.white,
        iconTheme: IconThemeData(color: dark ? colors.primary : Colors.white),
        titleTextStyle: TextStyle(
            color: dark ? colors.primary : Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w700),
        systemOverlayStyle:
            dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        elevation: 0,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: dark ? const Color(0xFF1C2633) : Colors.white,
        titleTextStyle: TextStyle(
            color: colors.onSurface, fontSize: 20, fontWeight: FontWeight.w500),
        contentTextStyle:
            TextStyle(color: colors.onSurfaceVariant, fontSize: 14),
      ),
      dividerColor: dark ? const Color(0xFF303A49) : const Color(0xFFC4C4C4),
      cardTheme: CardThemeData(
        color: dark ? const Color(0xFF1C2633) : Colors.white,
        elevation: dark ? 1 : 2,
        margin: const EdgeInsets.all(8),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: dark ? const Color(0xFF1C2633) : brandBlue,
        selectedItemColor: dark ? colors.primary : Colors.white,
        unselectedItemColor: dark
            ? colors.onSurfaceVariant
            : Colors.white.withValues(alpha: 0.82),
        selectedLabelStyle: const TextStyle(fontSize: 12),
        unselectedLabelStyle: const TextStyle(fontSize: 12),
        type: BottomNavigationBarType.fixed,
        elevation: 8,
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: colors.primary,
        foregroundColor: colors.onPrimary,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
            backgroundColor: colors.primary, foregroundColor: colors.onPrimary),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: colors.primary),
      ),
      visualDensity: VisualDensity.adaptivePlatformDensity,
    );
  }
}

extension NoticeboardTheme on BuildContext {
  ColorScheme get colors => Theme.of(this).colorScheme;
  Color get pageSurface => Theme.of(this).scaffoldBackgroundColor;
  Color get appBarSurface =>
      Theme.of(this).appBarTheme.backgroundColor ?? pageSurface;
  Color get appBarForeground =>
      Theme.of(this).appBarTheme.foregroundColor ?? colors.onSurface;
  bool get isDark => colors.brightness == Brightness.dark;
  Color get noticeTint =>
      isDark ? const Color(0xFF253449) : const Color(0xFFEDF4FF);
  Color get mutedText =>
      isDark ? colors.onSurfaceVariant : const Color(0xFF444444);
  Color get noticeAccent =>
      isDark ? const Color(0xFFFF7777) : const Color(0xFFD62727);
}
