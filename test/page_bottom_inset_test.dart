// A long page runs to the bottom edge of the screen, under the gesture bar, and
// its last line can still be scrolled clear of the bar.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/ui2/profile/health_store.dart';
import 'package:openstrap_edge/ui2/profile/profile.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:provider/provider.dart';

class _AppleApp extends AppState {
  _AppleApp() : super.forTesting();
  @override
  bool get healthIsApple => true;
  @override
  String get healthStoreName => 'Apple Health';
  @override
  Future<void> refreshHealthPermissions() async {}
}

const _bar = 34.0;
const _screen = Size(390, 500);

void main() {
  Future<void> show(WidgetTester t, Widget page) async {
    t.view.physicalSize = _screen;
    t.view.devicePixelRatio = 1;
    t.view.padding = const FakeViewPadding(top: 47, bottom: _bar);
    addTearDown(t.view.reset);
    final app = _AppleApp()..healthSyncEnabled = true;
    addTearDown(app.dispose);
    await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: app,
      child: MaterialApp(theme: buildTheme(Brightness.light), home: page),
    ));
    await t.pumpAndSettle();
  }

  final pages = <String, (Widget, Finder)>{
    'a detail page': (
      Builder(
          builder: (c) => detailScaffold(c, 'Detail', [
                for (var i = 0; i < 40; i++)
                  SizedBox(height: 40, child: Text('line $i')),
              ])),
      find.text('line 39'),
    ),
    'the Apple Health page': (
      const HealthStoreScreen(),
      find.byType(SetRow),
    ),
  };

  pages.forEach((name, page) {
    testWidgets('$name runs under the gesture bar', (t) async {
      final (screen, last) = page;
      await show(t, screen);
      expect(t.getRect(find.byType(ListView)).bottom, _screen.height);

      await t.fling(find.byType(ListView), const Offset(0, -4000), 5000);
      await t.pumpAndSettle();
      expect(t.getRect(last.last).bottom,
          lessThanOrEqualTo(_screen.height - _bar));
    });
  });
}
