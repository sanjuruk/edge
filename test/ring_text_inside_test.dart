// What stands in a ring stays inside its circle, not only inside its square:
// at large text "Good to go" crossed the Recovery ring on both sides, and in
// French it did so at the usual size. Measured with the app's own fonts.

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/ui2/activity/day_strain.dart';
import 'package:openstrap_edge/stress/breath_phases.dart' show BreathPhaseKind;
import 'package:openstrap_edge/ui2/activity/catalogue.dart';
import 'package:openstrap_edge/ui2/activity/live.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/skeleton/shown.dart' show Figure;
import 'package:openstrap_edge/ui2/ui2.dart';

import 'support/bundled_fonts.dart';

const _scales = [1.0, 1.15, 1.3, 1.6, 2.0, 3.1];

/// Android 14 and later: small type grows by the whole setting, large type by
/// less, and the largest not at all.
class _Android extends TextScaler {
  final double factor;
  const _Android(this.factor);
  @override
  double scale(double size) =>
      size * (1 + (factor - 1) * (1 - ((size - 12) / 48).clamp(0, 1)));
  @override
  double get textScaleFactor => factor;
}

Future<void> _show(WidgetTester t, Widget w, double scale,
    [Locale locale = const Locale('en'),
    double width = 390,
    TextScaler? scaler]) async {
  t.view.physicalSize = Size(width, 1600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    key: UniqueKey(),
    locale: locale,
    theme: buildTheme(Brightness.light),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(
            textScaler: scaler ?? TextScaler.linear(scale),
            disableAnimations: true),
        child: child!),
    home: w,
  ));
  await t.pump(const Duration(seconds: 1));
}

/// The far corner of [text] from the middle of [ring].
double _reach(Rect text, Rect ring) => [
      text.topLeft,
      text.topRight,
      text.bottomLeft,
      text.bottomRight
    ].map((o) => (o - ring.center).distance).reduce(max);

void main() {
  setUpAll(loadFonts);

  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('Recovery in $locale: the number in the ring, the word under it',
        (t) async {
      for (final scale in _scales) {
        // One, two and three digits, and each of the four words.
        for (final score in [7, 30, 50, 100]) {
          await _show(
              t,
              ReadinessDetail(
                  data: ReadinessData(
                      readiness: Metric(value: score, confidence: .9))),
              scale,
              locale);
          final why = '$score at $scale';
          final l = AppLocalizations.of(
              t.element(find.byType(ReadinessDetail)));
          final ring = t.getRect(find.byType(RingDial).first);
          final number = t.getRect(find
              .descendant(
                  of: find.byType(RingFigure), matching: find.byType(Text))
              .first);
          expect(_reach(number, ring), lessThan(75 - 14), reason: why);
          final word = t.getRect(find.text(readinessBand(score, l).label).first);
          expect(word.top, greaterThanOrEqualTo(ring.bottom), reason: why);
          expect(word.left, greaterThanOrEqualTo(0), reason: why);
          expect(word.right, lessThanOrEqualTo(390), reason: why);
        }
      }
    });

    testWidgets('Breathing in $locale: the word is inside the ring or under it',
        (t) async {
      for (final scale in _scales) {
        await _show(t, const Scaffold(), scale, locale);
        final l = AppLocalizations.of(t.element(find.byType(Scaffold)));
        for (final kind in BreathPhaseKind.values) {
          final word = breathPhaseKindLabel(kind, l);
          await _show(
              t,
              Scaffold(
                  body: Align(
                      alignment: Alignment.topCenter,
                      child: BreathCircle(t: 0, label: word))),
              scale,
              locale);
          final text = t.getRect(find.text(word));
          final ring = Rect.fromLTWH(75, 0, 240, 240);
          if (text.top < ring.bottom) {
            // The ring at its smallest, breathed out.
            expect(_reach(text, ring), lessThan((120 - 8) * .55),
                reason: '$word at $scale');
          }
        }
      }
    });
  }

  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('Today in $locale: each number is inside its ring', (t) async {
      for (final width in [320.0, 360.0, 390.0]) {
        for (final scaler in [
          // Larger text puts the numbers beside the rings.
          for (final scale in [1.0, 1.15, 1.3]) ...[
            TextScaler.linear(scale),
            _Android(scale),
          ],
        ]) {
          for (final sleep in [435, 659]) {
            await _show(
                t,
                Scaffold(
                    body: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: S.x4),
                        child: RingTrio(
                            isToday: true,
                            d: HomeData(
                                readiness: const Metric(value: 100),
                                strain: const Metric(value: 13.4),
                                sleepMin: Metric(value: sleep))))),
                1,
                locale,
                width,
                scaler);
            final rings = find.byType(RingDial);
            expect(rings, findsNWidgets(3));
            for (var i = 0; i < 3; i++) {
              final ring = t.getRect(rings.at(i));
              final number = t.getRect(find.descendant(
                  of: rings.at(i), matching: find.byType(Text)));
              expect(_reach(number, ring), lessThan(ring.width / 2 - 8),
                  reason: 'ring $i, $sleep min, $width wide, $scaler');
            }
          }
        }
      }
    });
  }

  testWidgets('Day strain: the number in the ring, "of 21" under it', (t) async {
    for (final scale in _scales) {
      for (final strain in [0.4, 9.4, 13.1, 20.9]) {
        await _show(
            t, DayStrainDetail(data: DayStrainData(strain: strain)), scale);
        final ring = Rect.fromCircle(
            center: t.getCenter(find.byType(RingFigure)), radius: 75);
        final number = t.getRect(find.descendant(
            of: find.byType(RingFigure), matching: find.byType(Text)));
        expect(_reach(number, ring), lessThan(75 - 14),
            reason: '$strain at $scale');
        expect(t.getRect(find.text('of 21')).top,
            greaterThanOrEqualTo(ring.bottom),
            reason: '$strain at $scale');
      }
    }
  });

  testWidgets('the smaller rings: a coach gauge and the step goal', (t) async {
    for (final scale in _scales) {
      for (final (size, stroke, style, texts) in [
        (84.0, 8.0, F.n24, ['7', '42', '100', '62.5', '12000']),
        (56.0, 7.0, F.over, ['4%', '86%', '100%', '999%']),
      ]) {
        for (final text in texts) {
          await _show(
              t,
              Center(
                  child: RingFigure(
                      size: size,
                      stroke: stroke,
                      child: Figure(text, style: style))),
              scale);
          expect(
              _reach(t.getRect(find.byType(Text)),
                  t.getRect(find.byType(RingFigure))),
              lessThan(size / 2 - stroke),
              reason: '$text at $scale');
        }
      }
    }
  });

  testWidgets('Yoga: the pose and the hold time stand under the ring',
      (t) async {
    for (final scale in _scales) {
      await _show(t, liveFor(activityByName('yoga')!), scale);
      final ring = t.getRect(find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is BreathRing));
      for (final text in [find.text('Mountain'), find.textContaining('Hold')]) {
        expect(t.getRect(text).top, greaterThanOrEqualTo(ring.bottom),
            reason: '$text at $scale');
      }
      // Its clocks run for as long as it is on screen.
      await t.pumpWidget(const SizedBox());
    }
  });
}
