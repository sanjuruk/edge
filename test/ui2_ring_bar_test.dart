// A ring keeps its raw reading and paints one visible lap. Past 100% it opens
// at 12 o'clock and a plus marks the excess; at 100% it is closed; just under,
// a border keeps the end off the start.
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

const _track = Color(0xFF808080), _card = Color(0xFFFF00FF);
const _green = Color(0xFF22C55E), _blue = Color(0xFF0000FF);

Future<Uint8List> _raster(CustomPainter p, [int px = 200]) async {
  final rec = ui.PictureRecorder();
  p.paint(Canvas(rec), Size(px.toDouble(), px.toDouble()));
  final img = await rec.endRecording().toImage(px, px);
  return (await img.toByteData())!.buffer.asUint8List();
}

/// The pixel [lap] clockwise from 12 o'clock at [radius].
Color _at(Uint8List d, double lap, double radius, [int px = 200]) {
  final x = (px / 2 + radius * sin(2 * pi * lap)).floor().clamp(0, px - 1);
  final y = (px / 2 - radius * cos(2 * pi * lap)).floor().clamp(0, px - 1);
  final i = (y * px + x) * 4;
  return Color.fromARGB(d[i + 3], d[i], d[i + 1], d[i + 2]);
}

Ring _ring(double v,
        {double t = 1,
        double plus = 1,
        double stroke = 20,
        bool glass = false}) =>
    Ring(v, _green, _track,
        stroke: stroke, t: t, plus: plus, solid: true, background: _card, glass: glass);

void main() {
  testWidgets('empty and invalid readings draw the track alone', (t) async {
    await t.runAsync(() async {
      final empty = await _raster(_ring(0));
      expect(_at(empty, .3, 90), _track);
      for (final v in [-1.0, double.nan, double.infinity]) {
        expect(await _raster(_ring(v)), empty, reason: '$v');
      }
      expect(await _raster(_ring(1.5, t: 0)), empty);
      expect(
          await _raster(StageRing(const [], _track,
              stroke: 20, background: _card, glass: false)),
          empty);
    });
  });

  testWidgets('past 100% one lap opens on a plus, however far past',
      (t) async {
    await t.runAsync(() async {
      for (final (px, stroke) in [(20, 3.0), (56, 7.0), (200, 20.0)]) {
        final r0 = (px - stroke) / 2, pull = ringPull(stroke, r0);
        final over = await _raster(_ring(1.01, stroke: stroke), px);
        for (final v in [1.5, 3.0, 10.0, 200.0]) {
          expect(await _raster(_ring(v, stroke: stroke), px), over,
              reason: '$v at $px');
        }
        // One lap: the bar all the way round, nothing inside it.
        for (final lap in [.2, .4, .6, .8]) {
          expect(_at(over, lap, r0, px), _green);
          expect(_at(over, lap, r0 - stroke, px).a, 0);
        }
        // The gap: a plus at 12 o'clock, in the pale ink of a dark surface,
        // clear of both round ends.
        expect(_at(over, 0, r0, px).computeLuminance(), greaterThan(.6),
            reason: 'the plus at $px');
        expect(pull * 2 * pi * r0, greaterThan(1.5 * stroke));
      }
      // Track between the plus and each end.
      final big = await _raster(_ring(1.4));
      final clear = .85 * 20 / (2 * pi * 90);
      expect(_at(big, clear, 90), _track);
      expect(_at(big, 1 - clear, 90), _track);
    });
  });

  testWidgets('100% is closed; just under, a border keeps the ends apart',
      (t) async {
    await t.runAsync(() async {
      final full = await _raster(_ring(1));
      for (final lap in [0.0, .01, .25, .5, .75, .99]) {
        expect(_at(full, lap, 90), _green, reason: '$lap');
      }
      // Stages that sum to a hair around one lap are a complete night.
      final sum = await _raster(StageRing(
          const [RingArc(_green, .7), RingArc(_green, .2), RingArc(_green, .1)],
          _track,
          stroke: 20, background: _card, glass: false));
      expect(_at(sum, 0, 90), _green);
      final near = await _raster(_ring(.97));
      final border = .97 + (10 + 2.4) / (2 * pi * 90);
      expect(_at(near, border, 90), _card);
      expect(_at(near, .25, 90), _green);
    });
  });

  testWidgets('past 100% every stage keeps its share', (t) async {
    await t.runAsync(() async {
      final d = await _raster(StageRing(
          const [RingArc(_blue, 1), RingArc(_green, 1)], _track,
          stroke: 20, background: _card, glass: false));
      expect(_at(d, .25, 90), _blue);
      expect(_at(d, .45, 90), _blue);
      expect(_at(d, .6, 90), _green);
      expect(_at(d, .8, 90), _green);
    });
  });

  testWidgets('filling in passes 100% from a closed ring', (t) async {
    await t.runAsync(() async {
      expect(await _raster(_ring(1.5, t: .5)), await _raster(_ring(.75)));
      expect(await _raster(_ring(1.5, t: 2)), await _raster(_ring(1.5)));
      // The gap opens in its own time, whatever the value is.
      final just = await _raster(_ring(2, plus: 0));
      expect(_at(just, .02, 90), _green);
      expect(_at(just, .98, 90), _green);
      final half = await _raster(_ring(2, plus: .5));
      expect(_at(half, .045, 90), _green);
      expect(_at(await _raster(_ring(2)), .03, 90), _track);
    });
  });

  testWidgets('a ring that is not a finished reading fades in along its length',
      (t) async {
    await t.runAsync(() async {
      for (final background in [_card, null]) {
        final d = await _raster(Ring(.66, _green, const Color(0x00000000),
            stroke: 20, background: background));
        // Fainter at the start: more of the surface shows through.
        double through(double lap) => background == null
            ? 1 - _at(d, lap, 90).a
            : _at(d, lap, 90).r;
        expect(through(.05), greaterThan(through(.6) + .1));
        // The start cap overlaps the band without a denser patch.
        expect((through(.005) - through(.04)).abs(), lessThan(.06));
      }
    });
  });

  testWidgets('the polished bar runs light to deep up to the plus', (t) async {
    await t.runAsync(() async {
      final d = await _raster(_ring(1.4, glass: true));
      final run = [
        for (final lap in [.1, .3, .5, .7, .9])
          _at(d, lap, 90).computeLuminance()
      ];
      for (var i = 1; i < run.length; i++) {
        expect(run[i], lessThan(run[i - 1]));
      }
    });
  });

  test('the painters keep the raw value and repaint on every input', () {
    expect(_ring(1.5).v, 1.5);
    final base = Ring(.5, _green, _track);
    expect(Ring(.5, _green, _track).shouldRepaint(base), isFalse);
    for (final r in [
      Ring(.6, _green, _track),
      Ring(.5, _blue, _track),
      Ring(.5, _green, _card),
      Ring(.5, _green, _track, t: .5),
      Ring(.5, _green, _track, solid: true),
      Ring(.5, _green, _track, stroke: 4),
      Ring(.5, _green, _track, background: _card),
      Ring(.5, _green, _track, plus: .5),
      Ring(.5, _green, _track, ink: _card),
    ]) {
      expect(r.shouldRepaint(base), isTrue);
    }
  });

  test('a ring of stages repaints when its plus or ink changes', () {
    const arcs = [RingArc(_blue, .3), RingArc(_green, .4)];
    final base = StageRing(arcs, _track);
    expect(StageRing(arcs, _track).shouldRepaint(base), isFalse);
    expect(StageRing(arcs, _track, plus: .5).shouldRepaint(base), isTrue);
    expect(StageRing(arcs, _track, ink: _card).shouldRepaint(base), isTrue);
  });

  test('a huge excess costs no more drawing than a small one', () {
    int draws(double v) {
      final canvas = _Draws();
      _ring(v, stroke: 3).paint(canvas, const Size(20, 20));
      return canvas.draws;
    }

    expect(draws(1.01), greaterThan(0));
    for (final v in [1.5, 3.0, 10.0, 200.0]) {
      expect(draws(v), draws(1.01), reason: '$v');
    }
  });
}

class _Draws implements Canvas {
  var draws = 0;
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName.toString().contains('draw')) draws++;
    return null;
  }
}
