// streak_badge.dart: a streak award, its shape inside one of the app's rings.
//
// The ring fills toward the next award; the shape says which one is held. The
// same badge is on the Activity tile, Today's line, the streak page, the
// celebration and the share picture.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../charts.dart' show Ring;
import '../ring_bar.dart' show ringShade;
import '../skeleton/guide_plot.dart' show PlaceholderMark;
import '../theme.dart';
import 'award_tier.dart';

/// How an award is drawn: earned, the next one to earn, or further away.
enum BadgeLook { earned, next, locked }

class StreakBadge extends StatelessWidget {
  final AwardTier tier;
  final double size;
  final BadgeLook look;

  /// How much of the ring is filled, 0 to 1.
  final double progress;

  /// Today's mark at the corner: ticked, still open, or none when null.
  final bool? today;

  const StreakBadge(
    this.tier, {
    super.key,
    required this.size,
    this.look = BadgeLook.earned,
    this.progress = 1,
    this.today,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final dot = math.max(12.0, size * .34);
    final done = today ?? false;
    return SizedBox.square(
      dimension: size,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(
          child: CustomPaint(
            painter: StreakBadgePainter(tier, p, look: look, progress: progress),
          ),
        ),
        if (today != null)
          PositionedDirectional(
            end: -dot * .22,
            bottom: -dot * .22,
            child: Container(
              width: dot,
              height: dot,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: done ? p.mark(C.green) : p.card,
                border: Border.all(
                    color: done ? p.card : p.ink3, width: dot * .1),
              ),
              child: done
                  ? Icon(LucideIcons.check, size: dot * .62, color: p.card)
                  : null,
            ),
          ),
      ]),
    );
  }
}

class StreakBadgePainter extends CustomPainter implements PlaceholderMark {
  final AwardTier tier;
  final P p;
  final BadgeLook look;
  final double progress;

  /// The celebration: how far [BadgeLook.next] has turned into the earned
  /// award, and the size of the shape while it does.
  final double lit, pop;

  const StreakBadgePainter(this.tier, this.p,
      {required this.look, required this.progress, this.lit = 0, this.pop = 1});

  Color get color => p.mark(awardColor(tier));

  Ring _ring(Size s, double fill) => Ring(
        fill.clamp(0.0, 1.0),
        color,
        p.track,
        stroke: math.max(2.4, s.width * 5 / 64),
        solid: true,
        background: p.card,
      );

  /// While the streak loads: the empty ring.
  @override
  void paintMark(Canvas canvas, Size size) => _ring(size, 0).paint(canvas, size);

  @override
  void paint(Canvas canvas, Size size) {
    _ring(size, look == BadgeLook.locked ? 0 : progress).paint(canvas, size);
    final w = size.width;
    canvas.save();
    canvas.translate(w / 2, w / 2);
    // The shapes are drawn in a box of 24.
    canvas.scale(w * .56 / 24 * pop);
    canvas.translate(-12, -12);
    final path = _shapes[tier]!;
    void outline(Color c, double width) => canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeJoin = StrokeJoin.round
          ..color = c);
    if (look == BadgeLook.locked) {
      canvas.drawPath(path, Paint()..color = p.track);
      outline(p.ink3.withValues(alpha: .5), .8);
    }
    if (look == BadgeLook.next && lit < 1) {
      canvas.drawPath(path, Paint()..color = color.withValues(alpha: .18));
      outline(color, 1.5);
    }
    final a = look == BadgeLook.earned ? 1.0 : lit;
    if (a > 0) {
      canvas.drawPath(
          path,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                for (final x in const [.1, .6, 1.0])
                  ringShade(color, x).withValues(alpha: a),
              ],
            ).createShader(const Rect.fromLTWH(2, 2, 20, 20)));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(StreakBadgePainter o) =>
      o.tier != tier ||
      o.p.dark != p.dark ||
      o.look != look ||
      o.progress != progress ||
      o.lit != lit ||
      o.pop != pop;
}

Color awardColor(AwardTier t) => switch (t) {
      AwardTier.spark => C.yellow,
      AwardTier.fire => C.orange,
      AwardTier.thunder => C.purple,
      AwardTier.comet => C.blue,
      AwardTier.phoenix => C.red,
    };

final _shapes = {
  AwardTier.spark: Path()
    ..moveTo(12, 2.2)
    ..cubicTo(13, 7.6, 15.7, 10.8, 21.6, 12)
    ..cubicTo(15.7, 13.2, 13, 16.4, 12, 21.8)
    ..cubicTo(11, 16.4, 8.3, 13.2, 2.4, 12)
    ..cubicTo(8.3, 10.8, 11, 7.6, 12, 2.2)
    ..close(),
  AwardTier.fire: Path()
    ..moveTo(12.4, 1.8)
    ..cubicTo(12.9, 5.5, 15.2, 7.3, 17, 9.4)
    ..cubicTo(18.5, 11.1, 19.4, 12.8, 19.4, 15)
    ..cubicTo(19.4, 19.09, 16.09, 22.4, 12, 22.4)
    ..cubicTo(7.91, 22.4, 4.6, 19.09, 4.6, 15)
    ..cubicTo(4.6, 12.7, 5.6, 10.8, 7, 9.3)
    ..cubicTo(7.2, 10.9, 7.8, 12, 8.9, 12.6)
    ..cubicTo(8.5, 8.3, 9.7, 4.7, 12.4, 1.8)
    ..close(),
  AwardTier.thunder: Path()
    ..moveTo(13.6, 2)
    ..lineTo(4.8, 13.1)
    ..cubicTo(4.3, 13.7, 4.8, 14.5, 5.5, 14.5)
    ..lineTo(10.1, 14.5)
    ..lineTo(9, 21.4)
    ..cubicTo(8.9, 22.3, 9.9, 22.7, 10.5, 22)
    ..lineTo(19.2, 10.8)
    ..cubicTo(19.7, 10.2, 19.2, 9.4, 18.5, 9.4)
    ..lineTo(13.8, 9.4)
    ..lineTo(15.1, 2.6)
    ..cubicTo(15.3, 1.7, 14.2, 1.3, 13.6, 2)
    ..close(),
  AwardTier.comet: Path()
    ..moveTo(3.7, 12.4)
    ..cubicTo(7, 7.9, 13, 4.3, 21.6, 2.4)
    ..cubicTo(18, 5.4, 16.1, 7.6, 15, 9.8)
    ..lineTo(20.9, 8.1)
    ..cubicTo(17.1, 11, 15.3, 13.7, 14.6, 17.1)
    ..cubicTo(14.16, 19.58, 12.24, 21.54, 9.77, 22.03)
    ..cubicTo(7.29, 22.52, 4.78, 21.43, 3.43, 19.3)
    ..cubicTo(2.09, 17.16, 2.19, 14.42, 3.7, 12.4)
    ..close(),
  AwardTier.phoenix: Path()
    ..moveTo(12, 4.2)
    ..cubicTo(13.1, 4.2, 14, 5.1, 14, 6.2)
    ..cubicTo(14, 7, 13.6, 7.6, 13.6, 8.4)
    ..cubicTo(17, 8.1, 20.2, 6.7, 22.8, 4.2)
    ..cubicTo(22.7, 6.3, 22.2, 8.1, 21.3, 9.6)
    ..lineTo(22.3, 9.7)
    ..cubicTo(21.5, 11.6, 20.3, 13.1, 18.7, 14.1)
    ..lineTo(19.6, 14.5)
    ..cubicTo(18.3, 15.5, 16.7, 16, 15, 16.1)
    ..cubicTo(14.9, 18.1, 13.9, 20, 12, 21.8)
    ..cubicTo(10.1, 20, 9.1, 18.1, 9, 16.1)
    ..cubicTo(7.3, 16, 5.7, 15.5, 4.4, 14.5)
    ..lineTo(5.3, 14.1)
    ..cubicTo(3.7, 13.1, 2.5, 11.6, 1.7, 9.7)
    ..lineTo(2.7, 9.6)
    ..cubicTo(1.8, 8.1, 1.3, 6.3, 1.2, 4.2)
    ..cubicTo(3.8, 6.7, 7, 8.1, 10.4, 8.4)
    ..cubicTo(10.4, 7.6, 10, 7, 10, 6.2)
    ..cubicTo(10, 5.1, 10.9, 4.2, 12, 4.2)
    ..close(),
};
