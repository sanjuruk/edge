// The light on a ring sits on top of its colour. It must not change what the
// ring says: the hue, where the arc ends, or that an empty ring is empty.
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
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

double _hue(Color c) => HSLColor.fromColor(c).hue;

void main() {
  final semantics = TestWidgetsFlutterBinding.ensureInitialized();

  for (final b in Brightness.values) {
    final p = P(b == Brightness.dark);
    testWidgets('${b.name}: the light keeps the hue and the end of the arc',
        (t) async {
      await t.runAsync(() async {
        for (final accent in [C.green, C.purple, C.blue]) {
          final color = p.mark(accent);
          Ring ring(double v, {bool? glass}) => Ring(v, color, p.track,
              stroke: _stroke, solid: true, background: p.card, glass: glass);
          final lit = await _probe(ring(.5)), flat = await _probe(ring(.5, glass: false));
          for (final lap in [.05, .15, .25, .35, .45]) {
            // A streak of light, in the ring's own hue.
            expect(lit(lap, .2).computeLuminance(),
                greaterThan(flat(lap, .2).computeLuminance()));
            expect(_hue(lit(lap, .2)), closeTo(_hue(color), 6));
            // Between the streak and the shade the colour is untouched.
            expect(_hue(lit(lap, -.12)), closeTo(_hue(color), 2));
            expect((lit(lap, -.12).computeLuminance() - color.computeLuminance()).abs(),
                lessThan(.03));
          }
          // Past the end, the track is the track.
          for (final lap in [.6, .75, .9]) {
            expect(lit(lap, .2), flat(lap, .2));
          }
          final empty = await _probe(ring(0));
          for (final lap in [.0, .25, .5]) {
            expect(empty(lap, .2), flat(.75, .2));
          }
        }
      });
    });
  }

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
