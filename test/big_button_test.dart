import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

/// The one shape every long button shares, and how it answers a finger.
void main() {
  Future<void> pump(WidgetTester t, Widget w,
          {double scale = 1, bool contrast = false}) =>
      t.pumpWidget(MaterialApp(
        theme: buildTheme(Brightness.light),
        home: MediaQuery(
          data: MediaQueryData(
              textScaler: TextScaler.linear(scale), highContrast: contrast),
          child: Scaffold(
              body: ListView(padding: const EdgeInsets.all(16), children: [w])),
        ),
      ));

  ButtonFace face(WidgetTester t) => t
      .widgetList<Container>(find.descendant(
          of: find.byType(BigButton), matching: find.byType(Container)))
      .map((c) => c.decoration)
      .whereType<ButtonFace>()
      .first;
  Color ink(WidgetTester t, String s) =>
      t.widget<Text>(find.text(s)).style!.color!;

  List<String> buzzes(WidgetTester t) {
    final out = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform, (m) async {
      if (m.method == 'HapticFeedback.vibrate') {
        out.add('${m.arguments}'.split('.').last);
      }
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    return out;
  }

  testWidgets('as wide as the cards, and as its words inside one', (t) async {
    var taps = 0;
    await pump(t, BigButton('Log a nap', onTap: () => taps++));
    expect(t.getSize(find.byType(Pressable)), const Size(768, 54));
    await t.tap(find.text('Log a nap'));
    expect(taps, 1);
    await pump(t, Surface(child: BigButton('Log a nap', onTap: () {})));
    final inCard = find.descendant(
        of: find.byType(BigButton), matching: find.byType(Container));
    expect(t.getSize(inCard).width, lessThan(200));
    expect(t.getSize(inCard).height, 42);
  });

  testWidgets('large text keeps the whole label', (t) async {
    const label = 'Eine ziemlich lange Beschriftung, die umbricht';
    await pump(t, SizedBox(width: 200, child: BigButton(label, onTap: () {})),
        scale: 2);
    expect(t.takeException(), isNull);
    final text = t.getRect(find.text(label));
    final box = t.getRect(find.byType(Pressable));
    expect(box.contains(text.topLeft) && box.contains(text.bottomRight), isTrue);
  });

  testWidgets('main, second, last step and off are told apart', (t) async {
    const p = P(false);
    await pump(t, BigButton('Go', onTap: () {}));
    expect(face(t).fill, p.main);
    await pump(t, BigButton('Go', danger: true, onTap: () {}));
    expect(face(t).fill, p.fill(C.red));
    await pump(t, BigButton('Go', soft: true, onTap: () {}));
    expect(face(t).fill, p.second);
    expect(ink(t, 'Go'), p.ink);
    await pump(t, BigButton('Go', soft: true, danger: true, onTap: () {}));
    expect(face(t).fill, p.second);
    expect(ink(t, 'Go'), p.removing);
    await pump(t, const BigButton('Go'));
    expect(face(t).fill, p.waiting);
    expect(ink(t, 'Go'), p.onWaiting);
    // Work in progress is not the same as switched off, and does not resize.
    await pump(t, Surface(child: BigButton('Save the day', onTap: () {})));
    final box = find.descendant(
        of: find.byType(BigButton), matching: find.byType(Container));
    final idle = t.getSize(box);
    await pump(t, const Surface(child: BigButton('Save the day', busy: true)));
    expect(face(t).fill, p.main);
    expect(t.getSize(box), idle);
  });

  testWidgets('Increase Contrast draws a full outline', (t) async {
    await pump(t, BigButton('Go', soft: true, onTap: () {}), contrast: true);
    expect((face(t).top, face(t).width), (ink(t, 'Go'), 1.5));
  });

  testWidgets('each kind has its own vibration', (t) async {
    final felt = buzzes(t);
    await pump(t, BigButton('Go', onTap: () {}));
    await t.tap(find.text('Go'));
    await pump(t, BigButton('Go', soft: true, onTap: () {}));
    await t.tap(find.text('Go'));
    await pump(t, BigButton('Go', danger: true, onTap: () {}));
    await t.tap(find.text('Go'));
    await pump(t, PickPill('Coffee', picked: false, onTap: () {}));
    await t.tap(find.text('Coffee'));
    expect(felt, ['lightImpact', 'warningNotification', 'selectionClick']);
  });

  testWidgets('a waiting button points to what is missing', (t) async {
    final felt = buzzes(t);
    final key = GlobalKey<PointAtState>();
    await pump(
        t,
        Column(children: [
          PointAt(key: key, child: const Text('Pick one')),
          BigButton('Go', missing: () => key.currentState!.point()),
        ]));
    final still = t.getCenter(find.text('Pick one'));
    await t.tap(find.text('Go'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 40));
    expect(t.getCenter(find.text('Pick one')), isNot(still));
    await t.pumpAndSettle();
    expect(t.getCenter(find.text('Pick one')), still);
    expect(felt, ['errorNotification']);
  });

  testWidgets('a quick tap is seen; sliding off is no tap', (t) async {
    var taps = 0;
    await pump(t, BigButton('Go', onTap: () => taps++));
    double shade() => t
        .widget<Opacity>(find.descendant(
            of: find.byType(Pressable), matching: find.byType(Opacity)))
        .opacity;
    await t.tap(find.text('Go'));
    await t.pump();
    expect(taps, 1);
    expect(shade(), lessThan(1));
    await t.pumpAndSettle();
    expect(shade(), 1);
    final finger = await t.startGesture(t.getCenter(find.text('Go')));
    await t.pump(const Duration(milliseconds: 200));
    expect(shade(), lessThan(1));
    await finger.moveBy(const Offset(0, 90));
    await finger.up();
    await t.pumpAndSettle();
    expect((taps, shade()), (1, 1));
  });
}
