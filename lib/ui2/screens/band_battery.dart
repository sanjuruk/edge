// The band's battery on Today: a battery that fills and colors with its level,
// with the percent inside it, as in the iPhone's status bar.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../skeleton/guide_plot.dart' show GuideDecoration;
import '../ui2.dart';

/// The rings' own colors: the Recovery ring's green and the lime it starts at,
/// then gold, orange and red. Red from [NotificationPrefs.batteryPctDefault]
/// down, and every step between them runs into the next.
Color batteryColor(P p, double pct) {
  final green = p.mark(C.green);
  final stops = [
    (15.0, p.mark(C.red)),
    (30.0, p.mark(C.orange)),
    (50.0, p.mark(C.yellow)),
    (70.0, ringShade(green, .2)),
    (100.0, green),
  ];
  for (var i = 1; i < stops.length; i++) {
    final (from, low) = stops[i - 1];
    final (to, high) = stops[i];
    if (pct <= to) {
      return Color.lerp(low, high, ((pct - from) / (to - from)).clamp(0, 1))!;
    }
  }
  return green;
}

class BandBattery extends StatelessWidget {
  /// The percent, and whether it is charging. Null while the band has not said.
  final (double, bool)? battery;
  const BandBattery(this.battery, {super.key});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c), l = AppLocalizations.of(c);
    final k = MediaQuery.textScalerOf(c).scale(_type) / _type;
    final battery = this.battery;
    // Its place is kept while the band has not said, so nothing moves.
    if (battery == null) return SizedBox(width: S.tap, height: _height * k);
    final (pct, charging) = battery;
    final said = '${pct.round()}';
    final size = Size((charging ? 40 : 33) * k, _height * k);
    final drawn = TweenAnimationBuilder<double>(
      tween: Tween(end: pct.clamp(0, 100)),
      duration: motion(c, Motion.reveal),
      curve: Curves.easeOut,
      builder: (_, level, _) => CustomPaint(
        size: size,
        painter: _Battery(level / 100, batteryColor(p, level), said, charging, k),
      ),
    );
    return Semantics(
      label: [
        l?.devicesBandBattery(pct.round()) ?? 'Band battery $said%',
        if (charging) l?.devicesCharging ?? 'Charging',
      ].join('. '),
      excludeSemantics: true,
      // As wide as the profile button above it, so that they share a center.
      // Large text gives it a line of its own, where it starts at the left.
      child: bigText(c)
          ? Align(
              alignment: AlignmentDirectional.centerStart,
              heightFactor: 1,
              child: drawn)
          : SizedBox(
              width: math.max(S.tap, size.width),
              child: Center(heightFactor: 1, child: drawn)),
    );
  }
}

/// The number's type size and the battery's height, at the usual text size.
const double _type = 12, _height = 17;

class _Battery extends CustomPainter implements GuideDecoration {
  final double level;
  final Color color;
  final String text;
  final bool charging;

  /// The reader's text size: the battery grows with its number.
  final double k;
  const _Battery(this.level, this.color, this.text, this.charging, this.k);

  /// Dark on every level, in both themes. The room that is empty is a pale
  /// tint of the same color, so the number reads on either side of the edge.
  static const _ink = P(false);

  @override
  void paint(Canvas v, Size s) {
    final body = Rect.fromLTWH(0, 0, s.width - 3 * k, s.height);
    final empty = Paint()..color = Color.lerp(color, _ink.card, .6)!;
    final full = Paint()..color = color;
    v.drawRRect(
        RRect.fromRectAndCorners(
            Rect.fromLTWH(s.width - 2 * k, s.height / 2 - 2.8 * k, 2 * k, 5.6 * k),
            topRight: Radius.circular(1.8 * k),
            bottomRight: Radius.circular(1.8 * k)),
        level > .99 ? full : empty);
    final shape = RRect.fromRectAndRadius(body, Radius.circular(5.2 * k));
    v.drawRRect(shape, empty);
    v.save();
    // A sliver at least: no color at all would read as no reading.
    v.clipRect(Rect.fromLTWH(0, 0, body.width * level.clamp(.06, 1), s.height));
    v.drawRRect(shape, full);
    v.restore();

    final number = _number();
    final x = (body.width - number.width - (charging ? 8 * k : 0)) / 2;
    // Centered on the figures, which are .72 of the type size tall.
    number.paint(
        v,
        Offset(
            x,
            s.height / 2 +
                .36 * _type * k -
                number.computeDistanceToActualBaseline(TextBaseline.alphabetic)));
    if (charging) {
      final at = Offset(x + number.width + 1.2 * k, s.height / 2 - 5 * k);
      v.drawPath(
          Path()
            ..addPolygon([for (final o in _bolt) at + o * k], true),
          Paint()..color = _ink.ink);
    }
    number.dispose();
  }

  TextPainter _number() => TextPainter(
        text: TextSpan(
            text: text,
            style: F.over.copyWith(
                color: _ink.ink,
                height: 1,
                fontWeight: FontWeight.w800,
                letterSpacing: text.length > 2 ? -.3 : 0)),
        textScaler: TextScaler.linear(k * _type / F.over.fontSize!),
        textDirection: TextDirection.ltr,
      )..layout();

  /// How wide the number and the bolt are, and the room they have.
  @visibleForTesting
  (double, double) fit(Size s) {
    final number = _number();
    final width = number.width + (charging ? 8 * k : 0);
    number.dispose();
    return (width, s.width - 3 * k);
  }

  static const _bolt = [
    Offset(4.4, 0),
    Offset(0, 5.7),
    Offset(2.9, 5.7),
    Offset(2.2, 10),
    Offset(6.8, 4.1),
    Offset(3.8, 4.1),
  ];

  @override
  bool shouldRepaint(_Battery o) =>
      o.level != level ||
      o.color != color ||
      o.text != text ||
      o.charging != charging ||
      o.k != k;
}
