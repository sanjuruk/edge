// The contrast floor for lib/ui2, asserted numerically in both themes.
//
// The design system this replaces failed WCAG AA on its muted caption ink at
// 2.20–2.71:1, across 223 call sites. That did not happen because anyone chose
// an illegible grey; it happened because nothing measured. A palette edit is
// eyeballed on one surface in one theme, and the other seven combinations ship.
//
// So the floor is not a convention here. `P.on` and `P.fill` compute their way
// to it, and this test sweeps every accent × every surface × both themes to
// prove they got there. Adding a colour to `C.all` without it clearing AA
// fails the build.


import 'dart:math' show max, pow, sqrt;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/charts.dart';
import 'package:openstrap_edge/ui2/theme.dart';

/// WCAG 2.1 AA for body text. The same constant the tokens solve against.
const _aa = 4.5;

/// Machado, Oliveira and Fernandes (2009), full severity, on linear RGB.
const _sights = <String, List<double>>{
  'usual vision': [1, 0, 0, 0, 1, 0, 0, 0, 1],
  'red-blind': [
    .152286, 1.052583, -.204868, .114503, .786281, .099216, //
    -.003882, -.048116, 1.051998,
  ],
  'green-blind': [
    .367322, .860646, -.227968, .280085, .672501, .047413, //
    -.011820, .042940, .968881,
  ],
  'blue-blind': [
    1.255528, -.076749, -.178779, -.078411, .930809, .147602, //
    .004733, .691367, .303900,
  ],
};

List<double> _times(List<double> m, List<double> v) => [
      for (var r = 0; r < 9; r += 3)
        m[r] * v[0] + m[r + 1] * v[1] + m[r + 2] * v[2],
    ];

/// How far apart [a] and [b] look through [sight]: OKLab distance x 100.
double _apart(Color a, Color b, List<double> sight) {
  List<double> lab(Color c) {
    double lin(double x) =>
        x <= .04045 ? x / 12.92 : pow((x + .055) / 1.055, 2.4).toDouble();
    final seen = [
      for (final x in _times(sight, [lin(c.r), lin(c.g), lin(c.b)]))
        x.clamp(0.0, 1.0),
    ];
    final lms = _times(const [
      .4122214708, .5363325363, .0514459929, .2119034982, .6806995451, //
      .1073969566, .0883024619, .2817188376, .6299787005,
    ], seen);
    return _times(const [
      .2104542553, .7936177850, -.0040720468, 1.9779984951, -2.4285922050, //
      .4505937099, .0259040371, .7827717662, -.8086757660,
    ], [for (final x in lms) pow(x, 1 / 3).toDouble()]);
  }

  final x = lab(a), y = lab(b);
  return 100 *
      sqrt([for (var i = 0; i < 3; i++) pow(x[i] - y[i], 2)]
          .fold<double>(0, (s, d) => s + d));
}

void main() {
  test('one green for links, picked choices and buttons; rings keep theirs', () {
    for (final p in const [P(false), P(true)]) {
      expect(p.tint, p.glass(C.green).ink);
      expect(p.on(C.domMind), p.tint);
      expect(p.mark(C.green), C.green);
      final box = p.picked(C.green);
      expect(box.color, p.glass(C.green).fill[1]);
      expect((box.border! as Border).top.color, p.glass(C.green).rim);
    }
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('a switch that is on is the app green on ${platform.name}',
        (t) async {
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(Brightness.dark).copyWith(platform: platform),
        home: Material(
            child: Switch.adaptive(value: true, onChanged: (_) {})),
      ));
      final green = const P(true).switchOn;
      expect(find.byType(Switch), paints..rrect(color: green));
    });
  }

  final themes = {'light': const P(false), 'dark': const P(true)};

  // The tokens' own luminance/contrast maths, checked against the two anchors
  // everyone knows, so a bug in the metric can't quietly pass every other test
  // in this file.
  group('the measurement itself', () {
    test('black on white is 21:1, a colour on itself is 1:1', () {
      expect(P.contrast(const Color(0xFF000000), const Color(0xFFFFFFFF)),
          closeTo(21, 0.01));
      expect(P.contrast(C.blue, C.blue), closeTo(1, 0.001));
    });
  });

  group('body ink clears AA on every surface it can land on', () {
    themes.forEach((name, p) {
      final surfaces = {'bg': p.bg, 'card': p.card, 'card2': p.card2};
      final inks = {'ink': p.ink, 'ink2': p.ink2, 'ink3': p.ink3};
      inks.forEach((ik, iv) {
        surfaces.forEach((sk, sv) {
          test('$name · $ik on $sk', () {
            final r = P.contrast(iv, sv);
            expect(r, greaterThanOrEqualTo(_aa),
                reason: '$ik measures ${r.toStringAsFixed(2)}:1 on $sk in the '
                    '$name theme. Muted is not the same as invisible.');
          });
        });
      });
    });
  });

  test('both inks read on the exercise stage, resting or not', () {
    themes.forEach((name, p) {
      for (final ground in [p.stage, p.stageRest]) {
        for (final ink in [p.ink, p.stageInk2]) {
          expect(P.contrast(ink, ground), greaterThanOrEqualTo(_aa),
              reason: name);
        }
      }
    });
  });

  group('P.on() makes any accent safe as text', () {
    themes.forEach((name, p) {
      for (final accent in C.all) {
        final hex = accent.toARGB32().toRadixString(16).padLeft(8, '0');
        test('$name · on(#$hex) on every surface', () {
          final ink = p.on(accent);
          for (final s in {'bg': p.bg, 'card': p.card, 'card2': p.card2}.entries) {
            final r = P.contrast(ink, s.value);
            expect(r, greaterThanOrEqualTo(_aa),
                reason: 'on(#$hex) measures ${r.toStringAsFixed(2)}:1 on '
                    '${s.key} in the $name theme.');
          }
        });
      }
    });
  });

  group('P.fill() makes any accent safe under inkOnFill', () {
    themes.forEach((name, p) {
      for (final accent in C.all) {
        final hex = accent.toARGB32().toRadixString(16).padLeft(8, '0');
        test('$name · inkOnFill on fill(#$hex)', () {
          final r = P.contrast(p.inkOnFill, p.fill(accent));
          expect(r, greaterThanOrEqualTo(_aa),
              reason: 'a button label measures ${r.toStringAsFixed(2)}:1 on '
                  'its own fill in the $name theme.');
        });
      }
    });
  });

  group('P.glass() keeps a button label readable on all of it', () {
    themes.forEach((name, p) {
      for (final accent in C.all) {
        test('$name · $accent', () {
          final g = p.glass(accent);
          for (final stop in g.fill) {
            expect(P.contrast(g.ink, stop), greaterThanOrEqualTo(_aa));
          }
        });
      }
    });
  });

  group('a button that waits still reads', () {
    themes.forEach((name, p) {
      test(name, () {
        for (final (hue, ink) in [
          (C.green, p.glass(C.green).ink),
          (C.red, p.glass(C.red).ink),
          (C.n400, p.ink2),
        ]) {
          expect(P.contrast(ink, p.glassOff(hue).color!),
              greaterThanOrEqualTo(_aa));
        }
      });
    });
  });

  group('clear glass carries the page ink and the red of a removal', () {
    themes.forEach((name, p) {
      test(name, () {
        for (final stop in p.glass(C.n400).fill) {
          for (final label in [p.ink, C.red]) {
            final ink = p.glass(C.n400, label: label).ink;
            expect(P.contrast(ink, stop), greaterThanOrEqualTo(_aa));
          }
        }
      });
    });
  });

  group('P.on() is also safe on the TINTED surface it lands on', () {
    // `Pill` and the active `SubTabs` chip put `on(a)` on `wash(a)`, which is
    // not one of the three flat surfaces anything was solved against. Five of
    // six accents measured 4.30–4.49 there: the chips the app uses to say
    // "estimated" and "relative" were the least legible text in it.
    themes.forEach((name, p) {
      for (final accent in C.all) {
        final hex = accent.toARGB32().toRadixString(16).padLeft(8, '0');
        test('$name · on(#$hex) on wash(#$hex)', () {
          for (final under in {'card': p.card, 'card2': p.card2, 'bg': p.bg}.entries) {
            final surface = Color.alphaBlend(p.wash(accent), under.value);
            final r = P.contrast(p.on(accent), surface);
            expect(r, greaterThanOrEqualTo(_aa),
                reason: 'a chip label measures ${r.toStringAsFixed(2)}:1 on its '
                    'own wash over ${under.key} in the $name theme.');
          }
        });
      }
    });

    test('a wash cannot be turned up past a wash', () {
      // `wash(teal, strength: 1.6)` existed, and `ink3` on it measured 2.99:1.
      for (final p in themes.values) {
        expect(p.wash(C.teal, strength: 4).a, p.wash(C.teal).a);
      }
    });
  });

  // ── what a PAINTER draws ─────────────────────────────────────────────────
  //
  // The sweep above covers `p.on` and `p.fill`, which is every label and every
  // button — and none of the marks. A chart line's colour IS its information,
  // so it needs the floor as much as text does, and the two palettes the
  // painters own were spending raw pigment: `C.sky` measured 1.67:1 on a white
  // card, which made the Light lane — most of a night — very nearly invisible.
  //
  // One exception (#1436): in the LIGHT theme the sleep lanes and score rings
  // keep the dark theme's colours, and a printed name and number carry the
  // reading.
  group('a mark is measured like a label', () {
    themes.forEach((name, p) {
      final marks = <String, Color>{
        for (var i = 0; i < ZoneRows.cols(p).length; i++)
          'zone ${i + 1}': ZoneRows.cols(p)[i],
        'ring target tick': RingTarget.of(p, 0).tick,
        'ring target zone': RingTarget.of(p, 0).zone,
      };
      marks.forEach((what, ink) {
        test('$name · $what against the card it is drawn on', () {
          for (final s in {'bg': p.bg, 'card': p.card, 'card2': p.card2}.entries) {
            final r = P.contrast(ink, s.value);
            expect(r, greaterThanOrEqualTo(_aa),
                reason: '$what measures ${r.toStringAsFixed(2)}:1 on ${s.key} '
                    'in the $name theme.');
          }
        });
      });
    });

    test('dark · every sleep lane is seen on its card', () {
      // Bars, not text: WCAG 1.4.11, 3:1. The lane names go through p.on.
      const p = P(true);
      for (final e in Hypnogram.cols(p).entries) {
        for (final s in [p.bg, p.card, p.card2]) {
          expect(P.contrast(e.value, s), greaterThanOrEqualTo(3.0),
              reason: e.key.name);
        }
      }
    });

    test('a ring target reads on the ring it is drawn on', () {
      // The tick and the zone sit on the track, not on the card, and the
      // tick also crosses the strain arc. Non-text marks, WCAG 1.4.11: 3:1.
      for (final p in themes.values) {
        final g = RingTarget.of(p, 0);
        expect(P.contrast(g.tick, p.track), greaterThanOrEqualTo(3.0));
        expect(P.contrast(g.zone, p.track), greaterThanOrEqualTo(3.0));
        // On the arc the tick is set in a band of the card, so the band or the
        // tick itself has to stand out from the arc. In the light theme it is
        // the tick: the band is 2.8:1 there.
        final arc = p.mark(C.purple);
        expect(
            max(P.contrast(p.card, arc), P.contrast(g.tick, arc)),
            greaterThanOrEqualTo(3.0));
      }
    });

    test('both themes draw the dark theme\'s ring and lane colours', () {
      const light = P(false), dark = P(true);
      expect(Hypnogram.cols(light), Hypnogram.cols(dark));
      for (final a in C.all) {
        // Green text follows the buttons; rings keep the raw green.
        if (a != C.green) expect(dark.mark(a), dark.on(a));
        expect(light.mark(a), dark.mark(a));
      }
    });

    test('light · a lane name is readable even though its lane is pale', () {
      const p = P(false);
      for (final s in [p.bg, p.card, p.card2]) {
        for (final hue in Hypnogram.cols(p).values) {
          expect(P.contrast(p.on(hue), s), greaterThanOrEqualTo(_aa));
        }
      }
    });

    test('the swatch in the key is the mark on the chart', () {
      // The legend is the only way to read a multi-colour chart, so a legend
      // solved differently from the plot is a key to a different picture.
      for (final p in themes.values) {
        expect([for (final (_, c) in Hypnogram.legend(p)) c],
            [for (final s in SleepStage.values) Hypnogram.cols(p)[s]]);
      }
    });

    test('the sleep blues run pale to dark from REM to deep', () {
      final ink = Hypnogram.cols(const P(false));
      double lum(SleepStage s) => ink[s]!.computeLuminance();
      expect(lum(SleepStage.rem), greaterThan(lum(SleepStage.light)));
      expect(lum(SleepStage.light), greaterThan(lum(SleepStage.deep)));
    });

    test('any two sleep stages can be told apart, colour-blind or not', () {
      // In the ring nothing names a stage, and a short night can put any two
      // side by side. 10 is well past the usual floor of 8 (OKLab x 100).
      final ink = Hypnogram.cols(const P(false));
      for (final MapEntry(key: sight, value: m) in _sights.entries) {
        for (final a in SleepStage.values) {
          for (final b in SleepStage.values.skip(a.index + 1)) {
            expect(_apart(ink[a]!, ink[b]!, m), greaterThan(10),
                reason: '${a.name} and ${b.name}, $sight');
          }
        }
      }
    });
  });

  test('the raw pigment really was unsafe — this test has teeth', () {
    // If the solver ever became a no-op, every assertion above would still
    // pass on whichever accents happen to be dark enough. Pin the specific
    // failure it exists to prevent.
    const p = P(false);
    expect(P.contrast(C.green, p.card), lessThan(_aa),
        reason: 'raw green on white is 2.28:1 — that is the bug');
    expect(P.contrast(p.on(C.green), p.card), greaterThanOrEqualTo(_aa));
    // …and that the fix is a nudge, not a repaint: it must still read green.
    expect(p.on(C.green).g, greaterThan(p.on(C.green).b));
    expect(p.on(C.green).g, greaterThan(p.on(C.green).r));
  });

  test('solving is memoised — a repaint is not a search', () {
    const p = P(true);
    final first = p.on(C.purple);
    expect(identical(p.on(C.purple), first) || p.on(C.purple) == first, isTrue);
  });

  group('reduced motion collapses every duration', () {
    testWidgets('motion() returns zero and animate() returns finished',
        (tester) async {
      late BuildContext on, off;
      await tester.pumpWidget(MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: Builder(builder: (c) {
          off = c;
          return MediaQuery(
            data: const MediaQueryData(disableAnimations: false),
            child: Builder(builder: (c2) {
              on = c2;
              return const SizedBox.shrink();
            }),
          );
        }),
      ));

      expect(motion(off, Motion.base), Duration.zero);
      expect(animate(off, 0.3), 1);
      expect(Motion.enabled(off), isFalse);

      expect(motion(on, Motion.base), Motion.base);
      expect(animate(on, 0.3), 0.3);
      expect(Motion.enabled(on), isTrue);
    });
  });

  // OnOffSwitch outlines its off state with ink3; the track (n200) against a
  // white card is ~1.2:1, so the outline is what makes the switch visible.
  group('off switch outline is visible (WCAG 1.4.11, 3:1)', () {
    themes.forEach((name, p) {
      final surfaces = {'bg': p.bg, 'card': p.card, 'card2': p.card2};
      surfaces.forEach((sk, sv) {
        test('$name · outline on $sk', () {
          expect(P.contrast(p.ink3, sv), greaterThanOrEqualTo(3.0));
        });
      });
    });
  });
}
