// The band's battery on Today: a small battery that fills and colors with its
// level, and the percent beside it.

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../l10n/app_localizations.dart';
import '../skeleton/guide_plot.dart' show GuideDecoration;
import '../ui2.dart';
import 'home_screen.dart' show lowBattery;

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
    final p = P.of(c);
    final style = F.cap.copyWith(color: p.ink3);
    final battery = this.battery;
    // Its line is kept while the band has not said, so nothing below moves.
    if (battery == null) return ExcludeSemantics(child: Text(' ', style: style));
    final (pct, charging) = battery;
    return Semantics(
      label: '${AppLocalizations.of(c)?.devicesBattery ?? 'Battery'} '
          '${pct.round()}%',
      excludeSemantics: true,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: pct.clamp(0, 100)),
        duration: motion(c, Motion.reveal),
        curve: Curves.easeOut,
        builder: (_, level, _) => Row(mainAxisSize: MainAxisSize.min, children: [
          CustomPaint(
            size: const Size(26, 13),
            painter: _Battery(level / 100, batteryColor(p, level)),
          ),
          const SizedBox(width: 6),
          // The mid colors are too pale to read as text, so the number stays
          // grey until the battery is low.
          Text('${pct.round()}%',
              style: lowBattery(pct, charging)
                  ? style.copyWith(color: p.on(C.red))
                  : style),
          if (charging) ...[
            const SizedBox(width: 2),
            Icon(LucideIcons.zap, size: 12, color: p.ink3),
          ],
        ]),
      ),
    );
  }
}

class _Battery extends CustomPainter implements GuideDecoration {
  final double level;
  final Color color;
  const _Battery(this.level, this.color);

  @override
  void paint(Canvas k, Size s) {
    final body = Rect.fromLTWH(0, 0, s.width - 3, s.height);
    k.drawRRect(
        RRect.fromRectAndRadius(body.deflate(.6), const Radius.circular(3.4)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = color);
    k.drawRRect(
        RRect.fromRectAndCorners(
            Rect.fromLTWH(s.width - 2, s.height / 2 - 2, 2, 4),
            topRight: const Radius.circular(1.5),
            bottomRight: const Radius.circular(1.5)),
        Paint()..color = color);
    final room = body.deflate(2.2);
    // A sliver at least: an empty outline would read as no reading.
    final width = (room.width * level).clamp(2.0, room.width);
    k.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(room.left, room.top, width, room.height),
            const Radius.circular(1.6)),
        Paint()..color = color);
  }

  @override
  bool shouldRepaint(_Battery o) =>
      o.level != level || o.color != color;
}
