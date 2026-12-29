// A ring's colour runs from a neighbouring hue into its own and ends deeper.
// That must not change what the ring says: which colour it is, where the arc
// ends, or that an empty ring is empty.
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

const _side = 200, _stroke = 20.0;

Future<Color Function(double lap, double out)> _probe(CustomPainter p) async {
  final rec = ui.PictureRecorder();
  p.paint(Canvas(rec), const Size(200, 200));
  final img = await rec.endRecording().toImage(_side, _side);
  final d = (await img.toByteData())!;
  // The pixel [lap] clockwise from 12, [out] strokes outside the centre line.
  return (lap, out) {
    final r = 90 + out * _stroke, a = 2 * pi * lap;
    final x = (100 + r * sin(a)).floor(), y = (100 - r * cos(a)).floor();
    final i = (y * _side + x) * 4;
    return Color.fromARGB(
        d.getUint8(i + 3), d.getUint8(i), d.getUint8(i + 1), d.getUint8(i + 2));
  };
}

/// The largest difference in one channel, 0 to 255.
double _apart(Color a, Color b) =>
    255 * [(a.r - b.r).abs(), (a.g - b.g).abs(), (a.b - b.b).abs()].reduce(max);

double _hue(Color c) => HSVColor.fromColor(c).hue;

/// Degrees from [a] to [b] the short way, positive clockwise.
double _turn(double a, double b) => (b - a + 540) % 360 - 180;

void main() {
  final semantics = TestWidgetsFlutterBinding.ensureInitialized();

  for (final b in Brightness.values) {
    final p = P(b == Brightness.dark);
    Ring ring(double v, Color color, {bool? glass}) => Ring(v, color, p.track,
        stroke: _stroke, solid: true, background: p.card, glass: glass);

    testWidgets('${b.name}: runs into its own colour, ending where it ends',
        (t) async {
      await t.runAsync(() async {
        for (final accent in [C.green, C.purple, C.blue]) {
          final color = p.mark(accent);
          final lit = await _probe(ring(.5, color));
          final flat = await _probe(ring(.5, color, glass: false));
          final run = [for (final l in [.04, .15, .3, .4, .46]) lit(l, 0)];
          for (var i = 0; i < run.length; i++) {
            if (i > 0) {
              expect(run[i].computeLuminance(),
                  lessThan(run[i - 1].computeLuminance()));
            }
          }
          // The start is another hue, not a pale tint; then the colour itself.
          expect(_turn(_hue(run[0]), _hue(color)).abs(), greaterThan(12));
          expect(HSVColor.fromColor(run[0]).saturation, greaterThan(.42));
          expect(_apart(run[2], color), lessThan(5));
          expect(_hue(run.last), closeTo(_hue(color), 6));
          // Past the end, the track is the track.
          final empty = await _probe(ring(0, color));
          for (final lap in [.6, .75, .9]) {
            expect(lit(lap, 0), flat(lap, 0));
            expect(empty(lap, 0), flat(lap, 0));
          }
          expect(empty(0, 0), flat(.75, 0));
        }
      });
    });

    testWidgets('${b.name}: low and full', (t) async {
      await t.runAsync(() async {
        final color = p.mark(C.green);
        // A dot has no room for the run: it stays near the colour.
        final low = await _probe(ring(.02, color));
        expect(_apart(low(0, 0), color), lessThan(24));
        expect(_apart(low(.02, 0), color), lessThan(24));
        // A full ring shows where it ends: deep over its own light start.
        final full = await _probe(ring(1, color));
        expect(full(.99, 0).computeLuminance(),
            lessThan(full(.08, 0).computeLuminance() - .1));
      });
    });

    testWidgets('${b.name}: a sleep stage stays near its own colour',
        (t) async {
      await t.runAsync(() async {
        final a = p.mark(C.blue), c = p.mark(C.teal);
        final dial = await _probe(StageRing(
            [RingArc(a, .5), RingArc(c, .3)], p.track,
            stroke: _stroke, background: p.card));
        expect(_apart(dial(.3, 0), a), lessThan(5));
        expect(_apart(dial(.68, 0), c), lessThan(5));
      });
    });
  }

  test('every start is a neighbour that reads as the same state', () {
    for (final b in Brightness.values) {
      final p = P(b == Brightness.dark);
      for (final of in [p.mark, p.on]) {
        double start(Color c) => _hue(ringShade(of(c), 0));
        // Green starts lime, short of yellow; blue, purple stay blue, violet.
        expect(start(C.green), inInclusiveRange(66, 90));
        expect(start(C.blue), inInclusiveRange(190, 210));
        expect(start(C.purple), inInclusiveRange(270, 300));
        // Amber never nears lime, and red turns away from amber.
        expect(start(C.orange), inInclusiveRange(20, 48));
        expect(start(C.red), inInclusiveRange(335, 352));
        expect(start(C.green) - start(C.orange), greaterThan(25));
      }
    }
  });

  test('a grey, a stage and a gauge zone keep their hue', () {
    for (final grey in [P(false).ink3, P(true).ink3]) {
      for (final x in [0.0, .3, .6, 1.0]) {
        expect(_turn(_hue(ringShade(grey, x)), _hue(grey)).abs(), lessThan(4));
      }
    }
    for (final c in [C.blue, C.teal, C.green, C.orange, C.red]) {
      for (final x in [0.0, .6, 1.0]) {
        final shade = ringShade(c, x, depth: .5, run: false);
        expect(_turn(_hue(shade), _hue(c)).abs(), lessThan(4));
      }
    }
  });

  testWidgets('Increase Contrast draws flat rings', (t) async {
    expect(Ring(.5, C.green, C.n200).glass, isTrue);
    semantics.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(highContrast: true);
    addTearDown(
        semantics.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final flat = Ring(.5, C.green, C.n200);
    expect(flat.glass, isFalse);
    expect(flat.shouldRepaint(Ring(.5, C.green, C.n200, glass: true)), isTrue);
    expect(StageRing(const [RingArc(C.blue, .5)], C.n200).glass, isFalse);
    expect(DashedRing(.5, C.green, C.n200).glass, isFalse);
    expect(MacroRing(.5, C.green, C.n200).glass, isFalse);
  });
}
