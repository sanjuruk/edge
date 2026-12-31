// The calendar behind the day at the top left: what can be picked, what its
// rings say, and that it fits every text size.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/ui2/screens/day_calendar.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

int _at(String day) =>
    DateTime.parse('$day 12:00:00').millisecondsSinceEpoch ~/ 1000;

class _Repo extends LocalRepository {
  final asked = <String>[];
  @override
  Future<Map<String, dynamic>> getChart(String metric,
      {int? from, int? to, Set<String> signals = const {}}) async {
    asked.add(metric);
    return {
      'points': [
        for (final (day, v) in switch (metric) {
          'recovery' => const [('2026-12-29', 80.0), ('2026-11-30', 20.0)],
          'strain' => const [('2026-12-29', 10.5), ('2026-12-28', 30.0)],
          'sleep' => const [('2026-12-29', 360.0), ('2026-12-28', 240.0)],
          'sleep_need_min' => const [('2026-12-29', 400.0)],
          _ => const <(String, double)>[],
        })
          {'t': _at(day), 'v': v},
      ],
    };
  }
}

const _days = ['2026-12-30', '2026-12-29', '2026-12-28', '2026-11-30'];

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  late String? picked;
  late _Repo repo;
  Future<void> open(WidgetTester t,
      {double scale = 1,
      String? day,
      List<String> days = _days,
      DateTime? now}) async {
    picked = null;
    repo = _Repo();
    t.view.physicalSize = const Size(320 * 3, 700 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!),
      home: Scaffold(
        body: Builder(
          builder: (c) => TextButton(
            child: const Text('open'),
            onPressed: () async => picked = await showModalBottomSheet<String>(
              context: c,
              isScrollControlled: true,
              builder: (_) => DayCalendar(
                days: days,
                day: day,
                now: now ?? DateTime(2026, 12, 30, 9),
                load: (s) => loadDayRings(repo, s),
              ),
            ),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  }

  testWidgets('a stored day opens; an empty and a future day do not', (t) async {
    final semantics = t.ensureSemantics();
    await open(t);
    expect(find.text('December 2026'), findsOneWidget);
    await t.tap(find.text('31'));
    await t.tap(find.text('27'));
    await t.pumpAndSettle();
    expect(find.byType(DayCalendar), findsOneWidget);
    expect(
        find.bySemanticsLabel(
            'Sunday, December 27, 2026. No data for this day'),
        findsOneWidget);
    expect(find.bySemanticsLabel('Thursday, December 31, 2026'), findsOneWidget);
    await t.tap(
        find.bySemanticsLabel('Tuesday, December 29, 2026. Recovery 80'));
    await t.pumpAndSettle();
    expect(picked, '2026-12-29');
    expect(find.byType(DayCalendar), findsNothing);
    semantics.dispose();
  });

  testWidgets('today can be picked with nothing stored yet', (t) async {
    picked = null;
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Builder(
        builder: (c) => TextButton(
          child: const Text('open'),
          onPressed: () async => picked = await showModalBottomSheet<String>(
            context: c,
            isScrollControlled: true,
            builder: (_) => DayCalendar(
                days: const ['2026-12-29'],
                day: '2026-12-29',
                now: DateTime(2026, 12, 30, 9)),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.tap(find.text('30'));
    await t.pumpAndSettle();
    expect(picked, '2026-12-30');
  });

  testWidgets('the months go from the oldest day to this month', (t) async {
    await open(t);
    final before = t.getRect(find.bySemanticsLabel('Previous month'));
    final height = t.getSize(find.byType(DayCalendar)).height;
    await t.tap(find.bySemanticsLabel('Next month'));
    await t.pumpAndSettle();
    expect(find.text('December 2026'), findsOneWidget, reason: 'the future');
    await t.tap(find.bySemanticsLabel('Previous month'));
    await t.pumpAndSettle();
    expect(find.text('November 2026'), findsOneWidget);
    expect(t.getRect(find.bySemanticsLabel('Previous month')), before);
    expect(t.getSize(find.byType(DayCalendar)).height, height);
    await t.tap(find.bySemanticsLabel('Previous month'));
    await t.pumpAndSettle();
    expect(find.text('November 2026'), findsOneWidget, reason: 'nothing older');
    await t.tap(find.text('30'));
    await t.pumpAndSettle();
    expect(picked, '2026-11-30');
  });

  testWidgets('January goes back to December of the year before', (t) async {
    await open(t,
        days: const ['2027-01-01', '2026-12-29', '2026-12-05'],
        now: DateTime(2027, 1, 1, 9));
    expect(find.text('January 2027'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Previous month'));
    await t.pumpAndSettle();
    expect(find.text('December 2026'), findsOneWidget);
    await t.tap(find.text('29'));
    await t.pumpAndSettle();
    expect(picked, '2026-12-29');
  });

  testWidgets('the rings switch, and each history is read once', (t) async {
    final semantics = t.ensureSemantics();
    await open(t, day: '2026-12-28');
    expect(repo.asked, ['recovery']);
    await t.tap(find.text('Strain'));
    await t.pumpAndSettle();
    expect(find.bySemanticsLabel('Tuesday, December 29, 2026. Strain 10.5'),
        findsOneWidget);
    await t.tap(find.text('Sleep'));
    await t.pumpAndSettle();
    expect(find.bySemanticsLabel('Tuesday, December 29, 2026. Sleep 6h 00m'),
        findsOneWidget);
    await t.tap(find.text('Recovery'));
    await t.tap(find.text('Strain'));
    await t.pumpAndSettle();
    expect(repo.asked, ['recovery', 'strain', 'sleep', 'sleep_need_min']);
    semantics.dispose();
  });

  test('strain closes at 21, and a night is measured by its own need', () async {
    final strain = await loadDayRings(_Repo(), DayScore.strain);
    expect(strain['2026-12-29']!.lap, .5);
    expect(strain['2026-12-28']!.lap, 1);
    final sleep = await loadDayRings(_Repo(), DayScore.sleep);
    expect(sleep['2026-12-29']!.lap, .9);
    // No need was known for that night: the 8 hours everybody starts with.
    expect(sleep['2026-12-28']!.lap, .5);
  });

  testWidgets('the rings lose their gradient with Increase Contrast, as on Today',
      (t) async {
    Iterable<Ring> rings() => t
        .widgetList<CustomPaint>(find.descendant(
            of: find.byType(DayCalendar), matching: find.byType(CustomPaint)))
        .map((w) => w.painter)
        .whereType<Ring>();
    await open(t);
    expect(rings(), isNotEmpty);
    expect(rings().every((r) => r.glass), isTrue);
    await t.tap(find.text('29'));
    await t.pumpAndSettle();
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(highContrast: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await open(t);
    expect(rings(), isNotEmpty);
    expect(rings().any((r) => r.glass), isFalse);
  });

  testWidgets('Vitals only: the nights, without a switch', (t) async {
    SharedPreferences.setMockInitialValues({Prefs.vitalsOnly: true});
    await Prefs.reload();
    addTearDown(() async {
      SharedPreferences.setMockInitialValues({});
      await Prefs.reload();
    });
    await open(t);
    expect(repo.asked, ['sleep', 'sleep_need_min']);
    expect(find.text('Recovery'), findsNothing);
    expect(find.text('Strain'), findsNothing);
  });

  for (final scale in [1.35, 2.0, 3.1]) {
    testWidgets('fits at text size $scale', (t) async {
      await open(t, scale: scale);
      expect(t.getRect(find.text('December 2026')).right, lessThanOrEqualTo(320));
      await t.ensureVisible(find.text('29'));
      await t.pumpAndSettle();
      await t.tap(find.text('29'));
      await t.pumpAndSettle();
      expect(picked, '2026-12-29');
    });
  }
}
