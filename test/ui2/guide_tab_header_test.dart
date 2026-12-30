// The header of Today, Activity and Health is chrome, like a title or an app bar: it is not
// dimmed on a guide's step, and nothing covers its profile button on any tab.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/ui2/grammar.dart' show TabHeader;
import 'package:openstrap_edge/ui2/guides/guide_dim.dart';
import 'package:openstrap_edge/ui2/guides/guide_markers.dart' show liveStatusRects;
import 'package:openstrap_edge/ui2/guides/guide_run.dart' show GuideAtStep;
import 'package:openstrap_edge/ui2/guides/tree_geometry.dart';
import 'package:openstrap_edge/ui2/profile/profile.dart' show ProfileButton;
import 'package:openstrap_edge/ui2/screens/coach.dart' show CoachButton;
import 'package:openstrap_edge/ui2/skeleton/skeleton.dart' show isGuideControl;

import '../support/guide_r2_scenes.dart';
import '../support/live_guide_harness.dart';

/// What is wrong with the tab header of [page] right now. Away from the step everything dims
/// but the way back, so [lit] is only asked for on it.
List<String> _wrong(WidgetTester t, Element page, {required bool lit}) {
  final header = onstageElements(page).firstWhere((e) => e.widget is TabHeader);
  final out = <String>[];
  for (final e in [header, ...onstageElements(header)]) {
    final looks = GuideDimScope.controllerOf(e)?.looks;
    if (lit && isGuideControl(e.widget) && looks?.lookOf(e) != null) {
      out.add('${e.widget.runtimeType} is ${looks!.lookOf(e)}');
    }
    final ro = e is RenderObjectElement ? e.renderObject : null;
    if (lit && ro is RenderParagraph && looks is GuideLooseLooks) {
      final look = looks.looseLookOf(ro);
      // The small Coach label inside its own button is loose text to a guide.
      final coach = e.findAncestorWidgetOfExactType<CoachButton>() != null;
      if (look != null && !coach) out.add('"${ro.text.toPlainText()}" is $look');
    }
    if (e.widget is ProfileButton) {
      final box = laidOutBox(e)!;
      final hit = HitTestResult();
      WidgetsBinding.instance.hitTestInView(
          hit, box.localToGlobal(box.size.center(Offset.zero)), t.view.viewId);
      if (!hit.path.any((h) => identical(h.target, box))) {
        out.add('the profile button is covered');
      }
    }
  }
  final title = rectInRoot(laidOutBox(header)!, laidOutBox(page)!);
  if (!liveStatusRects(page).any(title.overlaps)) {
    out.add('the title is not kept clear');
  }
  return out;
}

void main() {
  setUpAll(() => r2OpenDb('guide_tab_header.db'));
  tearDownAll(LocalDb.close);

  for (final id in ['heart-rate-zones/open-strain', 'delete-workout/open-history']) {
    testWidgets('$id: the tab header is lit on the step and never covered', (t) async {
      final m = await pumpR2Scene(t, r2Scenes.firstWhere((s) => s.id == id),
          singlePending: false, size: const Size(412, 900));
      var steps = 0;
      try {
        for (final tab in ['Today', 'Activity', 'Health']) {
          await t.tapAt(t.getCenter(find.text(tab).last));
          await settleLiveGuide(t, frames: 18);
          final onStep = m.run.state is GuideAtStep;
          steps += onStep ? 1 : 0;
          expect(_wrong(t, m.app.runner.routes.page!, lit: onStep), isEmpty, reason: tab);
        }
        expect(steps, 1, reason: 'one of the tabs is the step');
      } finally {
        await disposeR2(t, m);
      }
    });
  }
}
