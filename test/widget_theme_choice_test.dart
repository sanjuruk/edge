import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/theme/theme_controller.dart';
import 'package:openstrap_edge/ui2/profile/settings.dart';
import 'package:openstrap_edge/ui2/ui2.dart' show buildTheme;
import 'package:openstrap_edge/widget/widget_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Settings, Appearance, Widgets: the home-screen widgets' own theme.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final written = <String, Object?>{};

  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('home_widget'),
            (call) async {
      if (call.method == 'saveWidgetData') {
        final a = call.arguments as Map;
        written['${a['id']}'] = a['data'];
      }
      return true;
    });
    // Its first run takes longer than the queue below is pumped for.
    await WidgetService.init();
    written.clear();
  });

  Future<ThemeController> start(Map<String, Object> prefs) async {
    SharedPreferences.setMockInitialValues(prefs);
    final c = await ThemeController.bootstrap();
    await pumpEventQueue();
    return c;
  }

  test('a new install follows the phone', () async {
    await start({});
    expect(written['theme_widgets'], 'system');
  });

  test('with no choice of their own, widgets keep the app\'s', () async {
    final c = await start({'theme_choice': 'dark'});
    expect(written['theme_widgets'], 'dark');
    await c.setChoice(AppThemeChoice.light);
    await pumpEventQueue();
    expect(written['theme_widgets'], 'light');
  });

  test('a choice is kept apart from the app\'s, and saved', () async {
    final c = await start({'theme_choice': 'dark'});
    await c.setWidgetChoice(AppThemeChoice.light);
    await pumpEventQueue();
    expect(written['theme_widgets'], 'light');
    expect(written['theme_dark'], true);
    expect(c.effective, Brightness.dark);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('widget_theme_choice'), 'light');
    await c.setChoice(AppThemeChoice.system);
    expect(c.widgetChoice, AppThemeChoice.light);
  });

  test('a restored backup is taken up without a restart', () async {
    final c = await start({'theme_choice': 'dark'});
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('widget_theme_choice', 'system');
    await c.reloadFromPrefs();
    await pumpEventQueue();
    expect(c.widgetChoice, AppThemeChoice.system);
    expect(written['theme_widgets'], 'system');
  });

  testWidgets('the settings row shows the choice and cycles on tap', (t) async {
    t.view.physicalSize = const Size(390 * 3, 3000 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    var taps = 0;
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: MoreSettingsView(
          units: 'Metric',
          appearance: 'Dark',
          widgetAppearance: 'Light',
          onCycleWidgetAppearance: () => taps++),
    ));
    await t.pump();
    expect(find.text('Light'), findsOneWidget);
    await t.tap(find.text('Widgets'));
    expect(taps, 1);
  });
}
