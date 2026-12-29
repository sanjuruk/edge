// One header on every tab: the profile stays put when the tab changes.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/profile/profile.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

import 'support/guide_r2_scenes.dart' show r2OpenDb;
import 'support/live_guide_harness.dart';

void main() {
  setUpAll(() => r2OpenDb('tab_header_test.db'));

  testWidgets('the profile button has one place on every tab', (t) async {
    tolerateKnownNextOverflows();
    final app = await pumpLiveGuideApp(t);
    await settleLiveGuide(t);
    final button = find.byType(ProfileButton).hitTestable();
    final home = t.getRect(button);
    for (final tab in ['Activity', 'Health']) {
      await t.tap(find.text(tab).last);
      await settleLiveGuide(t);
      expect(t.getRect(button), home, reason: tab);
    }
    app.dispose();
  });

  testWidgets('large text keeps the whole name and the buttons', (t) async {
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(3.1)),
        child: Scaffold(
          body: Builder(
            builder: (c) => const TabHeader('Monday, 28 December',
                actions: SizedBox(width: 160, height: 44)),
          ),
        ),
      ),
    ));
    expect(t.takeException(), isNull);
    final text = t.widget<Text>(find.text('Monday, 28 December'));
    expect(text.maxLines, isNull);
  });
}
