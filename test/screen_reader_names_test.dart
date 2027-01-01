// What a screen reader finds on a page: each row once, each switch by name, and
// nothing to press without a name.

import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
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

Future<void> _show(WidgetTester t, Widget w) => t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(body: Center(child: w)),
    ));

/// Every node a finger can act on.
List<SemanticsNode> _pressable(WidgetTester t) {
  final out = <SemanticsNode>[];
  void walk(SemanticsNode n) {
    if (!n.isMergedIntoParent &&
        n.getSemanticsData().hasAction(SemanticsAction.tap)) {
      out.add(n);
    }
    n.visitChildren((c) {
      walk(c);
      return true;
    });
  }

  walk(t.binding.rootPipelineOwner.semanticsOwner?.rootSemanticsNode ??
      t.getSemantics(find.byType(Scaffold)));
  return out;
}

void main() {
  testWidgets('a settings row is read once', (t) async {
    final sem = t.ensureSemantics();
    await _show(
        t,
        SetRow(LucideIcons.search, C.blue, 'Title',
            sub: 'Line', onTap: () {}));
    expect(t.getSemantics(find.byType(SetRow)).label, 'Title. Line');
    sem.dispose();
  });

  testWidgets('a metric row is read once, with the line under its name',
      (t) async {
    final sem = t.ensureSemantics();
    await _show(
        t,
        MetricRow(LucideIcons.heart, C.red, 'HRV', '64',
            unit: 'ms', sub: 'last night', onTap: () {}));
    expect(t.getSemantics(find.byType(MetricRow)).label,
        'HRV, 64 ms, last night');
    sem.dispose();
  });

  testWidgets('the Apple Health switch has a name', (t) async {
    final sem = t.ensureSemantics();
    final app = _AppleApp()..healthSyncEnabled = true;
    addTearDown(app.dispose);
    await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: app,
      child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: const HealthStoreScreen()),
    ));
    await t.pumpAndSettle();
    final named = find.semantics.byPredicate((n) =>
        n.label == 'Write to Apple Health' &&
        n.getSemanticsData().flagsCollection.isToggled == Tristate.isTrue);
    expect(named, findsOne);
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    sem.dispose();
  });

  testWidgets('the panel under a chart is one button, with a name', (t) async {
    final sem = t.ensureSemantics();
    var opened = 0;
    await _show(
        t,
        ChartPanel(
          time: 'today',
          scrubbed: false,
          color: C.red,
          cells: const [ChartPanelCell('HRV', value: '64 ms')],
          openLabel: 'Open today',
          onOpen: () => opened++,
        ));
    expect(_pressable(t).map((n) => n.label), ['Open today']);
    await t.tap(find.byType(ChartPanel));
    expect(opened, 1);
    sem.dispose();
  });

  testWidgets('a tap on the edge of a text box starts typing', (t) async {
    final ctl = TextEditingController();
    addTearDown(ctl.dispose);
    await _show(t, OsTextField(controller: ctl, label: 'Note', fieldKey: const Key('box')));
    final box = t.getRect(find.byKey(const Key('box')));
    await t.tapAt(box.topLeft + const Offset(4, 4));
    await t.pump();
    expect(
        t
            .state<EditableTextState>(find.byType(EditableText))
            .widget
            .focusNode
            .hasFocus,
        isTrue);
    expect(box.height, greaterThanOrEqualTo(S.tap));
  });
}
