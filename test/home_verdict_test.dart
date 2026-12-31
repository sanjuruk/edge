// The rings card opens with the recovery verdict, and only when there is a
// settled score behind it.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

HomeData _d({num? score = 72, String? state, Set<HomeRingKind> failed = const {}}) =>
    HomeData(
      readiness: Metric(value: score),
      sleepMin: const Metric(value: 439),
      recoveryState: state,
      failedRings: failed,
    );

Future<void> _show(WidgetTester t, HomeData d, {bool isToday = false, double scale = 1}) =>
    t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(width: 358, child: RingTrio(d: d, isToday: isToday)),
          ),
        ),
      ),
    ));

void main() {
  final word = find.byKey(const ValueKey('home-verdict'));

  test('no settled score, no verdict', () {
    expect(RingTrio.verdict(_d(), null), 'Good to go');
    expect(RingTrio.verdict(_d(score: null), null), isNull);
    expect(RingTrio.verdict(_d(state: 'provisional'), null), isNull);
    expect(RingTrio.verdict(_d(state: 'night_in_progress'), null), isNull);
    expect(RingTrio.verdict(_d(failed: {HomeRingKind.recovery}), null), isNull);
  });

  testWidgets('the verdict leads and is said once', (t) async {
    await _show(t, _d(), isToday: true);
    expect(word, findsOneWidget);
    expect(find.text('Good to go'), findsOneWidget);
    // The arc draws the scale, so it is not printed under the ring.
    expect(find.text('of 100'), findsNothing);
    expect(t.getTopLeft(word).dy, lessThan(t.getTopLeft(find.text('72')).dy));
  });

  testWidgets('no verdict: the card says why in its place, the rings stay', (t) async {
    await _show(t, _d(), isToday: true);
    final ring = t.getTopLeft(find.byType(Surface)).dy;
    final at = t.getTopLeft(find.text('Recovery').last);
    for (final (d, words) in [
      (_d(score: null), 'Recovery is not scored today'),
      (_d(state: 'provisional'), 'Last night is still being worked out.'),
      (_d(failed: {HomeRingKind.recovery}), 'This could not be read'),
    ]) {
      await _show(t, d, isToday: true);
      expect(word, findsNothing);
      expect(find.text(words), findsWidgets, reason: words);
      expect(t.getTopLeft(find.byType(Surface)).dy, ring);
      expect(t.getTopLeft(find.text('Recovery').last), at, reason: words);
    }
  });

  testWidgets('a low recovery is not repeated under its headline', (t) async {
    const row = ValueKey('home-why:recovery');
    await _show(t, _d(score: 12), isToday: true);
    expect(word, findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    expect(find.byKey(row), findsNothing);
    // A past day has the headline too, in words about a day that is over.
    await _show(t, _d(score: 12));
    expect(find.text('Low recovery'), findsOneWidget);
    expect(find.byKey(row), findsNothing);
  });

  testWidgets('a past day has a headline too, so its rings have the same place', (t) async {
    await _show(t, _d(), isToday: true);
    final rings = t.getTopLeft(find.text('Recovery'));
    await _show(t, _d());
    expect(word, findsOneWidget);
    expect(t.getTopLeft(find.text('Recovery')), rings);
  });

  testWidgets('a past day says how it was, not what to do', (t) async {
    for (final (score, said) in [(72, 'Good recovery'), (50, 'Steady'), (30, 'Low recovery')]) {
      await _show(t, _d(score: score));
      expect(find.text(said), findsOneWidget, reason: '$score');
      expect(find.text('Good to go'), findsNothing);
      expect(find.text('Take it easy'), findsNothing);
    }
  });

  testWidgets('a past day is not told to rest today', (t) async {
    await _show(t, _d(score: 12));
    expect(find.text('12'), findsOneWidget);
    expect(find.textContaining('Rest today'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('Rest today')), findsNothing);
    await _show(t, _d(score: 12), isToday: true);
    expect(find.text('Rest today'), findsOneWidget);
  });

  for (final scale in [1.0, 1.3]) {
    testWidgets('the longest duration stays inside its ring at $scale', (t) async {
      await _show(
          t, HomeData(sleepMin: const Metric(value: 659), readiness: const Metric(value: 100)),
          isToday: true, scale: scale);
      expect(t.takeException(), isNull);
      final text = t.getRect(find.text('10h 59m'));
      final ring = t.getRect(find
          .ancestor(of: find.text('10h 59m'), matching: find.byType(CustomPaint))
          .first);
      expect(text.width, lessThanOrEqualTo(ring.width * .75));
    });
  }
}
