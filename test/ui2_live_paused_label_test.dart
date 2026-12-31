// A paused weight session: the word "Paused" may not cover the big clock.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/ui2/activity/live.dart';
import 'package:openstrap_edge/ui2/activity/catalogue.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

Future<void> _open(WidgetTester t,
    {Size size = const Size(390, 844),
    double scale = 1,
    String locale = 'en',
    List<String> plan = const []}) async {
  t.view.physicalSize = size * 2;
  t.view.devicePixelRatio = 2;
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(LiveDraft.clear);
  final a = activityByName('weight_training')!;
  LiveDraft.begin(a, weightKg: 72.4);
  if (plan.isNotEmpty) LiveDraft.current!.put('exercise_plan', plan);
  await t.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildTheme(Brightness.light),
    locale: Locale(locale),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: liveFor(a, weightKg: 72.4),
  ));
  await t.pumpAndSettle();
}

Future<String> _pause(WidgetTester t, String locale) async {
  final l = lookupAppLocalizations(Locale(locale));
  await t.tap(find.bySemanticsLabel(l.activityLivePauseLabel).first);
  await t.pumpAndSettle();
  return l.activityLivePaused;
}

final _clock = find.textContaining(RegExp(r'^\d+:\d\d$'));

void main() {
  setUpAll(() async {
    for (final family in const ['Manrope', '.SF Pro Text']) {
      final loader = FontLoader(family);
      for (final f in Directory('assets/fonts/Manrope')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.ttf'))) {
        loader.addFont(f.readAsBytes().then((b) => ByteData.sublistView(b)));
      }
      await loader.load();
    }
  });

  for (final (size, scale, locale) in const [
    (Size(390, 844), 1.0, 'en'),
    (Size(360, 640), 1.3, 'de'),
    (Size(390, 844), 3.1, 'en'),
    (Size(320, 568), 2.0, 'ru'),
  ]) {
    testWidgets('no exercise yet: the word is clear of the clock '
        '($locale, ${size.width.round()} wide, text $scale)', (t) async {
      await _open(t, size: size, scale: scale, locale: locale);
      final word = find.text(await _pause(t, locale));
      expect(word, findsOneWidget);
      // Above it, not only beside its digits: the word used to sit in a filled
      // pill in the middle of the stage.
      expect(t.getRect(word).bottom, lessThanOrEqualTo(t.getRect(_clock).top));
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('with an exercise the word stays over the figure', (t) async {
    await _open(t, plan: ['bench_press']);
    final word = find.text(await _pause(t, 'en'));
    expect(word, findsOneWidget);
    expect(t.getRect(word).overlaps(t.getRect(_clock.first)), isFalse);
  });

  // A word wider than its line is broken in the middle: "Pause/d".
  void whole(WidgetTester t, String text) {
    final r = t.renderObject<RenderParagraph>(find.descendant(
        of: find.text(text).last, matching: find.byType(RichText)));
    expect(r.getMinIntrinsicWidth(double.infinity),
        lessThanOrEqualTo(r.size.width + .5),
        reason: text);
  }

  for (final (size, scale, locale) in const [
    (Size(390, 844), 3.1, 'en'),
    (Size(320, 568), 2.0, 'de'),
    (Size(320, 568), 3.1, 'ru'),
  ]) {
    testWidgets('paused, every word stays in one piece '
        '($locale, ${size.width.round()} wide, text $scale)', (t) async {
      final l = lookupAppLocalizations(Locale(locale));
      await _open(t, size: size, scale: scale, locale: locale);
      whole(t, await _pause(t, locale));
      whole(t, l.activityLiveResumeLabel);
      whole(t, l.activityLiveFinishSessionLabel);
      await t.tap(find.text(l.activityLiveFinishSessionLabel));
      await t.pumpAndSettle();
      whole(t, l.actionCancel);
      whole(t, l.activityLiveFinishSessionLabel);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('at the usual text size nothing is smaller', (t) async {
    await _open(t);
    await _pause(t, 'en');
    final r = t.renderObject<RenderParagraph>(find.descendant(
        of: find.text('Resume'), matching: find.byType(RichText)));
    expect(r.textScaler.scale(10), 10);
  });
}
