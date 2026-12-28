// The way into a session: what to press, how many activities are behind it, and
// the ones picked most often. An ordinary card in the page's own column.

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../l10n/app_localizations.dart';
import '../ui2.dart';

class StartCard extends StatelessWidget {
  const StartCard({
    super.key,
    required this.label,
    required this.count,
    required this.noun,
    required this.asset,
    required this.accent,
    this.sub,
    this.quick = const [],
    this.onTap,
  });

  /// What the tap does: "Start a session".
  final String label;

  /// How many things are behind the tap, and what to call them. A number the
  /// screen can stand behind: the count of what the picker offers.
  final int count;
  final String noun;

  /// Basename under `assets/images/`, e.g. `mascot_workout.png`. The 2.0x and
  /// 3.0x buckets are picked up by Flutter automatically.
  final String asset;

  final Color accent;

  /// The line under the label; "Pick one and go" when null.
  final String? sub;

  /// Shortcuts past the picker, in one row under the button.
  final List<Widget> quick;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final subText = sub ?? (l?.startCardDefaultSub ?? 'Pick one and go');
    return Surface(
      pad: const EdgeInsets.all(S.x3),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Pressable(
          onTap: onTap,
          semanticLabel: label.toLowerCase(),
          child: GuideBox(
            card: true,
            child: Row(children: [
              const SizedBox(width: S.x1),
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                    color: p.fill(accent), shape: BoxShape.circle),
                child: Icon(LucideIcons.play, size: 20, color: p.inkOnFill),
              ),
              const SizedBox(width: S.x3),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: F.head.copyWith(color: p.ink)),
                      Text('$count $noun',
                          style: F.cap.copyWith(color: p.ink2)),
                      Text(subText, style: F.cap.copyWith(color: p.ink3)),
                    ]),
              ),
              // Decoration only, and the first thing to go when large text
              // needs the width.
              if (!bigText(c))
                ExcludeSemantics(
                  child: Image.asset('assets/images/$asset',
                      height: 76, filterQuality: FilterQuality.medium),
                ),
            ]),
          ),
        ),
        if (quick.isNotEmpty) ...[
          const SizedBox(height: S.x3),
          Row(children: [
            for (final (i, w) in quick.indexed) ...[
              if (i > 0) const SizedBox(width: S.x2),
              Expanded(child: w),
            ],
          ]),
        ],
      ]),
    );
  }
}
