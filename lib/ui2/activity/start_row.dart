import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../l10n/app_localizations.dart';
import '../grammar.dart';
import '../theme.dart';
import 'catalogue.dart';

/// Three activities to start with one tap, and "More" for the full list: four
/// beside each other, two by two where the names would not fit, and one under
/// the other at large text.
class StartRow extends StatelessWidget {
  final List<Activity> activities;
  final ValueChanged<Activity> onPick;
  final VoidCallback onMore;

  const StartRow(this.activities,
      {super.key, required this.onPick, required this.onMore});

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    final tiles = [
      for (final a in activities)
        _StartTile(a.icon, a.color, a.displayName(c), () => onPick(a)),
      _StartTile(LucideIcons.ellipsis, C.n500, l?.workoutStartMore ?? 'More',
          onMore),
    ];
    if (bigText(c)) {
      return Column(children: [
        for (final (i, t) in tiles.indexed) ...[
          if (i > 0) const SizedBox(height: S.x2),
          t,
        ],
      ]);
    }
    Widget row(List<Widget> tiles) => Row(children: [
          for (final (i, t) in tiles.indexed) ...[
            if (i > 0) const SizedBox(width: S.x2),
            Expanded(child: t),
          ],
        ]);
    return LayoutBuilder(builder: (c, box) {
      // Below this a common name such as "Weight training" loses its size.
      final one = (box.maxWidth - 3 * S.x2) / 4;
      if (one >= MediaQuery.textScalerOf(c).scale(74)) return row(tiles);
      return Column(children: [
        row(tiles.sublist(0, 2)),
        const SizedBox(height: S.x2),
        row(tiles.sublist(2)),
      ]);
    });
  }
}

class _StartTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String name;
  final VoidCallback onTap;

  const _StartTile(this.icon, this.color, this.name, this.onTap);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final start = AppLocalizations.of(c)?.workoutStartSessionLabel ??
        'Start a session';
    final mark = Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(color: p.wash(color), shape: BoxShape.circle),
      child: Icon(icon, size: 20, color: p.on(color)),
    );
    final big = bigText(c);
    return Surface(
      onTap: onTap,
      semanticLabel: '$start: $name',
      pad: big
          ? const EdgeInsets.all(S.x3)
          : const EdgeInsets.symmetric(vertical: S.x3, horizontal: 2),
      child: ExcludeSemantics(
        child: big
            ? Row(children: [
                mark,
                const SizedBox(width: S.x3),
                Expanded(
                    child: Text(name, style: F.body.copyWith(color: p.ink))),
              ])
            : Column(mainAxisSize: MainAxisSize.min, children: [
                mark,
                const SizedBox(height: S.x2),
                _TileName(name),
              ]),
      ),
    );
  }
}

/// A name in a box of one height for every name. It takes the largest size at
/// which all of it fits with no word broken in the middle.
class _TileName extends StatelessWidget {
  final String name;
  const _TileName(this.name);

  @override
  Widget build(BuildContext c) {
    final scaler = MediaQuery.textScalerOf(c);
    final full = DefaultTextStyle.of(c).style.merge(F.cap.copyWith(
        color: P.of(c).ink, fontWeight: FontWeight.w500, height: 1.2));
    final size = full.fontSize!;
    // Two lines at full size, three at the smaller ones.
    final height = scaler.scale(size) * 1.2 * 2.5;
    return SizedBox(
      height: height.ceilToDouble(),
      child: LayoutBuilder(builder: (c, box) {
        final t = TextPainter(
            textDirection: Directionality.of(c),
            textAlign: TextAlign.center,
            textScaler: scaler);
        var style = full;
        for (var k = 1.0; k > .64; k -= .05) {
          style = full.apply(fontSizeFactor: k);
          t
            ..text = TextSpan(text: name, style: style)
            ..layout();
          final longestWord = t.minIntrinsicWidth;
          t.layout(maxWidth: box.maxWidth);
          if (longestWord <= box.maxWidth && t.height <= height) break;
        }
        t.dispose();
        return Center(
          child: Text(name,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: style),
        );
      }),
    );
  }
}
