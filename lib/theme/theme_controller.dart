// Theme controller — owns the user's appearance choice (System / Light / Dark),
// tracks the OS brightness, and resolves the two into the *effective* mode that
// MaterialApp paints. It also drives the system status-bar icon brightness and
// tells the iOS widget which mode to draw. The colours are lib/ui2/theme.dart's.
//
// First launch follows the OS. The choice is persisted
// and editable later from onboarding and Profile; UI updates live on change.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../widget/widget_service.dart';

/// What the user picked. `system` defers to the OS brightness.
enum AppThemeChoice { system, light, dark }

extension AppThemeChoiceLabel on AppThemeChoice {
  String get label => switch (this) {
        AppThemeChoice.system => 'System',
        AppThemeChoice.light => 'Light',
        AppThemeChoice.dark => 'Dark',
      };
}

class ThemeController extends ChangeNotifier {
  static const String _kChoice = 'theme_choice'; // 'system' | 'light' | 'dark'

  /// Android: `MainActivity` attached a new window to this running Dart side.
  @visibleForTesting
  static const window = MethodChannel('openstrap/window');

  static const String _kWidgetChoice = 'widget_theme_choice';

  AppThemeChoice _choice;
  Brightness _platform;

  /// Null until someone picks one.
  AppThemeChoice? _widgetChoice;

  ThemeController._(this._choice, this._platform, [this._widgetChoice]) {
    _syncWidget();
  }

  /// Build synchronously from already-loaded inputs (used by [bootstrap]).
  factory ThemeController.seed(AppThemeChoice choice, Brightness platform) =>
      ThemeController._(choice, platform);

  /// Load the persisted choice + current OS brightness BEFORE the first frame.
  /// Call from main() before runApp so onboarding already renders in the right
  /// mode.
  static Future<ThemeController> bootstrap() async {
    final prefs = await SharedPreferences.getInstance();
    final choice = _parse(prefs.getString(_kChoice));
    final platform =
        WidgetsBinding.instance.platformDispatcher.platformBrightness;
    final c = ThemeController._(
        choice, platform, _parseWidget(prefs.getString(_kWidgetChoice)));
    c._applySystemChrome();
    window.setMethodCallHandler((_) async => c._resendSystemChrome());
    return c;
  }

  static AppThemeChoice _parse(String? s) => switch (s) {
        'light' => AppThemeChoice.light,
        'dark' => AppThemeChoice.dark,
        _ => AppThemeChoice.system,
      };

  static AppThemeChoice? _parseWidget(String? s) =>
      s == null ? null : _parse(s);

  AppThemeChoice get choice => _choice;

  /// The home-screen widgets' own choice. The app's until one is picked, so
  /// widgets placed before there was a choice look the same.
  AppThemeChoice get widgetChoice => _widgetChoice ?? _choice;

  Future<void> setWidgetChoice(AppThemeChoice choice) async {
    if (_widgetChoice == choice) return;
    _widgetChoice = choice;
    _syncWidget();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kWidgetChoice, choice.name);
  }

  /// The brightness actually being rendered.
  Brightness get effective => switch (_choice) {
        AppThemeChoice.light => Brightness.light,
        AppThemeChoice.dark => Brightness.dark,
        AppThemeChoice.system => _platform,
      };

  bool get isDark => effective == Brightness.dark;

  /// We resolve `system` ourselves and hand MaterialApp an explicit mode, so the
  /// rendered brightness can never drift from [isDark].
  ThemeMode get materialThemeMode =>
      isDark ? ThemeMode.dark : ThemeMode.light;

  /// User picked a mode (onboarding / profile). Updates live + persists.
  Future<void> setChoice(AppThemeChoice choice) async {
    if (_choice == choice) return;
    _choice = choice;
    _syncWidget();
    _applySystemChrome();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kChoice, choice.name);
  }

  /// Adopt an imported choice without writing it back.
  Future<void> reloadFromPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final next = _parse(prefs.getString(_kChoice));
    final widgets = _parseWidget(prefs.getString(_kWidgetChoice));
    if (next == _choice && widgets == _widgetChoice) return;
    _choice = next;
    _widgetChoice = widgets;
    _syncWidget();
    _applySystemChrome();
    notifyListeners();
  }

  /// Called when the OS brightness changes (only matters under `system`).
  void updatePlatformBrightness(Brightness b) {
    if (_platform == b) return;
    _platform = b;
    if (_choice == AppThemeChoice.system) {
      _syncWidget();
      _applySystemChrome();
      notifyListeners();
    }
  }

  void _syncWidget() {
    // The Live Activity and the watch take the app's mode, the widgets their
    // own (best-effort).
    WidgetService.setThemeDark(isDark, widgets: widgetChoice.name);
  }

  /// Status-bar (and Android nav-bar) icon brightness must oppose the surface.
  /// The app root carries it too, so a page with a style of its own (the year
  /// story) gives this one back when it closes.
  SystemUiOverlayStyle get systemChrome => SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor:
          isDark ? const Color(0xFF14110D) : const Color(0xFFF4F1EC),
      systemNavigationBarIconBrightness:
          isDark ? Brightness.light : Brightness.dark,
    );

  void _applySystemChrome() =>
      SystemChrome.setSystemUIOverlayStyle(systemChrome);

  /// A new window starts with white status icons. [SystemChrome] drops a style
  /// equal to the last one it sent, so an empty one goes first.
  void _resendSystemChrome() {
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle());
    scheduleMicrotask(_applySystemChrome);
  }
}
