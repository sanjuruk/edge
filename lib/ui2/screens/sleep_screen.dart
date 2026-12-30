// Sleep, opened from the sleep ring on Today.
//
// The night itself, then what goes with it: tonight's plan, the body clock and
// the alarm. Every way into sleep (the ring, a notification, a widget, a
// chart's past day) opens this one screen.

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../l10n/app_localizations.dart';
import '../guides/help_entry.dart';
import 'circadian_detail.dart';
import '../ui2.dart';
import 'metric_detail.dart' show detailLinkRow;
import 'sleep_detail.dart';
import 'wellness_screen.dart';
import '../../state/vitals_only.dart';

class SleepScreen extends StatelessWidget {
  /// The night to open. Null is last night.
  final String? day;
  const SleepScreen({super.key, this.day});

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    // No-scores mode (Settings › Vitals only) drops the whole plan: a turn-in
    // target, the recovery score's drivers and tonight's need are all targets
    // or a score's breakdown. Rebuilt live when the setting flips.
    return ListenableBuilder(
      listenable: VitalsOnlyMode.instance,
      builder: (c, _) => SleepDetail(
      day: day,
      todayFooter: [
        if (!VitalsOnlyMode.instance.on)
          Section(
            l?.sleepTabPlanTitle ?? 'Your sleep plan',
            const WellnessScreen(sleepPlanOnly: true),
          ),
      ],
      footer: [
        const SizedBox(height: S.x5),
        detailLinkRow(
            c,
            LucideIcons.sunMoon,
            l?.healthBodyClockTitle ?? 'Body clock',
            l?.healthChronotypeJetlagRegularity ??
                'Natural bedtime, weekend shift and schedule consistency',
            () => Navigator.of(c).push(MaterialPageRoute<void>(
                builder: (_) => const CircadianDetail()))),
        const HelpEntry(topic: GuideTopic.sleep),
      ],
    ),
    );
  }
}
