// A reading in a list sits on your own usual range: the dot shows where, the
// words say it when it is outside, and the value is never cut.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

import 'support/bundled_fonts.dart';

const _usual = UsualRange(50, 60);

Future<void> _show(WidgetTester t, Widget w, {double scale = 1}) async {
  t.view.physicalSize = const Size(390 * 3, 1600 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: buildTheme(Brightness.light),
    home: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(scale)),
      child: Scaffold(body: ListView(children: [w])),
    ),
  ));
  await t.pumpAndSettle();
}

void main() {
  test('the hue is a verdict only where a direction is better', () {
    const p = P(false);
    Color ink(double v, Rising g) => UsualMark(v, _usual, rising: g).ink(p);
    expect(ink(70, Rising.good), p.on(C.green));
    expect(ink(40, Rising.good), p.on(C.orange));
    expect(ink(70, Rising.bad), p.on(C.orange));
    expect(ink(40, Rising.bad), p.on(C.green));
    expect(ink(70, Rising.neither), p.ink);
    expect(ink(55, Rising.good), p.ink);
  });

  test('the range is the middle third, and the dot stays on the track', () {
    expect(UsualTrackPainter.at(50, _usual), closeTo(1 / 3, 1e-9));
    expect(UsualTrackPainter.at(60, _usual), closeTo(2 / 3, 1e-9));
    expect(UsualTrackPainter.at(500, _usual), 1);
    expect(UsualTrackPainter.at(-500, _usual), 0);
  });

  testWidgets('a row shows its side in words only when outside, and always says it',
      (t) async {
    final h = t.ensureSemantics();
    await _show(
        t,
        Column(children: [
          MetricRow('HRV', '68',
              unit: 'ms', usual: const UsualMark(68, _usual), onTap: () {}),
          MetricRow('Resting heart rate', '55',
              unit: 'bpm', usual: const UsualMark(55, _usual), onTap: () {}),
          MetricRow('Respiratory rate', '14.2', unit: 'br/min', onTap: () {}),
        ]));
    expect(find.text('Above usual'), findsOneWidget);
    expect(find.byType(UsualTrack), findsNWidgets(2),
        reason: 'no range yet, no track');
    expect(find.bySemanticsLabel(RegExp(r'^HRV, 68 ms, Above usual')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^Resting heart rate, 55 bpm, .+')),
        findsOneWidget);
    h.dispose();
  });

  for (final scale in [1.0, 2.0, 3.1]) {
    testWidgets('the value is whole beside the track at ${scale}x', (t) async {
      await _show(
          t,
          const MetricRow('Resting heart rate', '60',
              sub: 'Overnight', unit: 'bpm', usual: UsualMark(60, _usual)),
          scale: scale);
      expect(t.takeException(), isNull);
      expect(find.text('60'), findsOneWidget);
      expect(find.byType(UsualTrack), findsOneWidget);
    });
  }

  testWidgets('a long name keeps its words whole on a narrow phone', (t) async {
    await t.runAsync(loadFonts);
    Future<void> show(double width, double scale) => t.pumpWidget(MaterialApp(
          theme: buildTheme(Brightness.light),
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width - 64,
                child: const Material(
                  child: MetricRow('Respiratory rate', '13.5',
                      unit: 'br/min',
                      usual: UsualMark(13.5, UsualRange(13, 15))),
                ),
              ),
            ),
          ),
        ));
    final name = find.text('Respiratory rate');
    for (final (width, scale) in [(390.0, 1.0), (360.0, 1.3), (320.0, 1.3)]) {
      await show(width, scale);
      expect(t.takeException(), isNull);
      final line = t.renderObject<RenderParagraph>(name);
      expect(line.getMinIntrinsicWidth(double.infinity),
          lessThanOrEqualTo(line.constraints.maxWidth),
          reason: '$width at $scale');
    }
    // Beside the track where there is room, above it where there is not.
    await show(390, 1);
    expect(t.getCenter(find.byType(UsualTrack)).dx,
        greaterThan(t.getRect(name).right));
    await show(360, 1.3);
    expect(t.getTopLeft(find.byType(UsualTrack)).dy,
        greaterThan(t.getRect(name).bottom - 1));
  });
}
