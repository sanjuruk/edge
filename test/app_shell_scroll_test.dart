import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/app_shell.dart';
import 'package:openstrap_edge/ui2/theme.dart';

void main() {
  Future<void> mount(WidgetTester t, {bool still = false}) async {
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c).copyWith(
              disableAnimations: still, padding: const EdgeInsets.only(top: 40)),
          child: child!),
      home: AppShell(
        builder: (_, d) => ListView(key: ValueKey(d), children: [
          for (var i = 0; i < 40; i++)
            SizedBox(height: 60, child: Text('${d.name} $i')),
        ]),
      ),
    ));
    await t.pumpAndSettle();
  }

  double at(WidgetTester t, ShellDomain d) => t
      .state<ScrollableState>(find.descendant(
          of: find.byKey(ValueKey(d), skipOffstage: false),
          matching: find.byType(Scrollable, skipOffstage: false)))
      .position
      .pixels;

  Future<void> scroll(WidgetTester t, ShellDomain d) async {
    await t.drag(find.byKey(ValueKey(d)), const Offset(0, -500));
    await t.pumpAndSettle();
    expect(at(t, d), greaterThan(300));
  }

  testWidgets('a tap on the open tab scrolls that tab, and only it, to its top',
      (t) async {
    await mount(t);
    await scroll(t, ShellDomain.today);
    await t.tap(find.text('Health'));
    await t.pumpAndSettle();
    await scroll(t, ShellDomain.health);

    await t.tap(find.text('Health'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(at(t, ShellDomain.health), greaterThan(0), reason: 'it glides');
    await t.pumpAndSettle();
    expect(at(t, ShellDomain.health), 0);
    expect(at(t, ShellDomain.today), greaterThan(300));
  });

  testWidgets('switching back to a tab keeps its place', (t) async {
    await mount(t);
    await scroll(t, ShellDomain.today);
    final was = at(t, ShellDomain.today);
    await t.tap(find.text('Health'));
    await t.pumpAndSettle();
    await t.tap(find.text('Today'));
    await t.pumpAndSettle();
    expect(at(t, ShellDomain.today), was);
  });

  testWidgets('reduced motion jumps', (t) async {
    await mount(t, still: true);
    await scroll(t, ShellDomain.today);
    await t.tap(find.text('Today'));
    await t.pump();
    expect(at(t, ShellDomain.today), 0);
  });

  testWidgets('a tap on the iPhone status bar scrolls the open tab only',
      (t) async {
    await mount(t);
    await scroll(t, ShellDomain.today);
    await t.tap(find.text('Health'));
    await t.pumpAndSettle();
    await scroll(t, ShellDomain.health);
    await t.binding.defaultBinaryMessenger.handlePlatformMessage(
        'flutter/status_bar',
        const JSONMethodCodec()
            .encodeMethodCall(const MethodCall('handleScrollToTop')),
        (_) {});
    await t.pumpAndSettle();
    expect(at(t, ShellDomain.health), 0);
    expect(at(t, ShellDomain.today), greaterThan(300));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
