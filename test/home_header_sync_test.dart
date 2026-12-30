// While the band syncs, the line under the greeting says only that, and its
// spinner stands where the text starts. An iPhone's spinner is 20 points wide
// whatever box it gets, so it stuck out to the left.
import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';

import 'support/loading_tabs_repo.dart';

class _Syncing extends LoadingTabsApp {
  @override
  bool get syncingNow => true;
}

void main() {
  testWidgets('a running sync', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final semantics = t.ensureSemantics();
    try {
      await mountLoadingTab(t, LoadingTabsRepo(), const HomeScreen(hour: 9),
          providedApp: _Syncing());
      final spinner = find.descendant(
          of: find.byType(DayNav),
          matching: find.byType(CupertinoActivityIndicator));
      final box = t.getRect(spinner);
      expect(box.width, moreOrLessEquals(12, epsilon: .1));
      expect(box.left,
          moreOrLessEquals(t.getRect(find.text('Good morning, Alex')).left,
              epsilon: .1));
      final header = find.descendant(
          of: find.byType(DayNav),
          matching: find.textContaining(RegExp('Synced through|No band data')));
      expect(header, findsOneWidget, reason: 'it keeps its place');
      expect(
          find.semantics
              .byLabel(RegExp('Synced through|No band data|Band data')),
          findsNothing);
      await t.pumpWidget(const SizedBox());
    } finally {
      semantics.dispose();
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
