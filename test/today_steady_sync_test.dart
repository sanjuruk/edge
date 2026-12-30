// Nothing on Today moves when a sync or a scoring pass starts or ends: the
// rings keep their place, and the last figures stay until new ones are in.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/screens/sleep_screen.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:provider/provider.dart';
import 'package:openstrap_edge/state/app_state.dart';

import 'support/loading_tabs_repo.dart';

class _App extends LoadingTabsApp {
  bool _syncing = false, _deriving = false, source = true;
  Completer<void> sync = Completer();
  @override
  bool get isPaired => source;
  @override
  bool get hasSource => source;
  @override
  bool get syncingNow => _syncing;
  @override
  bool get deriving => _deriving;
  @override
  DateTime? get lastRecordAt => DateTime.now();
  @override
  Future<void> syncNow() => sync.future;
  void set({bool syncing = false, bool deriving = false}) {
    _syncing = syncing;
    _deriving = deriving;
    notifyListeners();
  }
}

/// A morning the phone holds nothing for yet.
class _Bare extends LoadingTabsRepo {
  _Bare({this.steps = false});
  final bool steps;
  bool scored = false;
  @override
  Map<String, dynamic> today([int readiness = 73]) => scored
      ? super.today(readiness)
      : {
          'status': {'today_day': loadingToday},
          'daily': <String, dynamic>{
            if (steps)
              'steps': {'value': 640, 'confidence': .8, 'tier': 'ESTIMATE'},
          },
        };
  @override
  Future<Map<String, dynamic>> getDaySleepV2(String date) async =>
      scored ? night() : {'has_sleep': false};
}

final _rings = find.byKey(const ValueKey('home-rings'));
// The first ring itself: the card's headline must not grow above it either.
final _ring = find.descendant(of: _rings, matching: find.text('Recovery'));
Offset _place(WidgetTester t) => t.getTopLeft(_ring.last);

void main() {
  testWidgets('scores on screen: a sync and a pass are a word in the header',
      (t) async {
    final app = _App();
    await mountLoadingTab(t, LoadingTabsRepo(), const HomeScreen(hour: 9),
        providedApp: app);
    final before = _place(t);
    app.set(syncing: true);
    await t.pump();
    expect(find.text('Syncing'), findsOneWidget);
    expect(_place(t), before);
    app.set(deriving: true);
    await t.pump();
    expect(find.text('Updating'), findsOneWidget);
    expect(find.textContaining('Crunching'), findsNothing);
    expect(find.text('73'), findsOneWidget);
    expect(_place(t), before);
    app.set();
    await t.pump();
    expect(find.text('Updating'), findsNothing);
    expect(_place(t), before);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a morning not scored yet: the rings wait in their place',
      (t) async {
    final app = _App();
    final repo = _Bare();
    await mountLoadingTab(t, repo, const HomeScreen(hour: 9), providedApp: app);
    await t.pump(const Duration(seconds: 1));
    final before = _place(t);
    final below = t.getTopLeft(find.text('Log'));
    expect(find.textContaining('Good morning'), findsOneWidget);
    app.set(syncing: true);
    await t.pump();
    expect(find.text('Syncing with your band'), findsOneWidget);
    expect(_place(t), before);
    expect(t.getTopLeft(find.text('Log')), below);
    app.set(deriving: true);
    await t.pump();
    expect(_place(t), before);
    expect(t.getTopLeft(find.text('Log')), below);
    // The scores land.
    repo.scored = true;
    app.set();
    app.bumpInsights();
    await loadingFrames(t);
    await t.pump(const Duration(seconds: 1));
    expect(find.text('73'), findsOneWidget);
    expect(_place(t), before);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('steps are in and the night is not: the rings still wait',
      (t) async {
    final app = _App();
    final repo = _Bare(steps: true);
    await mountLoadingTab(t, repo, const HomeScreen(hour: 9), providedApp: app);
    await t.pump(const Duration(seconds: 1));
    final before = _place(t);
    expect(find.text('Recovery is not scored today'), findsOneWidget);
    expect(t.widget<RingTrio>(_rings).onOpen, isNotNull,
        reason: 'the Sleep ring is the way to the night');
    app.set(syncing: true);
    await t.pump();
    expect(_place(t), before);
    repo.scored = true;
    app.set();
    app.bumpInsights();
    await loadingFrames(t);
    await t.pump(const Duration(seconds: 1));
    expect(find.text('73'), findsOneWidget);
    expect(_place(t), before);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a pull hands over to the header and hides no figure', (t) async {
    final app = _App();
    final repo = LoadingTabsRepo();
    await mountLoadingTab(t, repo, const HomeScreen(hour: 9), providedApp: app);
    final before = _place(t);
    var let = false;
    unawaited(t
        .widget<RefreshIndicator>(find.byType(RefreshIndicator))
        .onRefresh()
        .then((_) => let = true));
    await t.pump();
    expect(let, isTrue, reason: 'the pull does not wait for the sync');
    expect(find.text('Connecting'), findsOneWidget);
    expect(_place(t), before);
    // Out of reach: the sync fails, and what did land is read again.
    final reads = repo.reads.length;
    app.sync.completeError(StateError('out of reach'));
    await loadingFrames(t);
    expect(repo.reads.length, greaterThan(reads));
    expect(find.text('73'), findsOneWidget);
    await t.pump(const Duration(seconds: 21));
    expect(find.text('Connecting'), findsNothing);
    expect(_place(t), before);
    await t.pumpWidget(const SizedBox());
  });

  // Where every piece of text on the page is, top to bottom.
  List<(String, Offset)> layout(WidgetTester t) => [
        for (final e in find.byType(Text).evaluate())
          if (e.widget case Text(:final data?))
            (data, t.getTopLeft(find.byWidget(e.widget).first)),
      ];

  for (final (name, screen) in <(String, Widget)>[
    ('Activity', const WorkoutScreen()),
    ('Health', const HealthScreen()),
    ('Sleep', const SleepScreen()),
  ]) {
    testWidgets('$name does not move when a sync starts, saves or ends',
        (t) async {
      final app = _App();
      await mountLoadingTab(t, LoadingTabsRepo(), screen, providedApp: app);
      await t.pump(const Duration(seconds: 1));
      final before = layout(t);
      expect(before, isNotEmpty);
      app.set(syncing: true);
      await t.pump();
      expect(layout(t), before, reason: 'syncing');
      app.bumpInsights();
      await t.pump();
      await t.pump(const Duration(milliseconds: 60));
      expect(layout(t), before, reason: 'a save while syncing');
      app.set(deriving: true);
      await loadingFrames(t);
      expect(layout(t), before, reason: 'updating');
      app.set();
      await t.pump(const Duration(seconds: 1));
      expect(layout(t), before, reason: 'done');
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets('with nothing paired the page asks for a band, not for patience',
      (t) async {
    await mountLoadingTab(t, _Bare(), const HomeScreen(hour: 9),
        providedApp: _App()..source = false);
    await t.pump(const Duration(seconds: 1));
    expect(_rings, findsNothing);
    expect(find.text('No band is paired'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  for (final (locale, scale) in [
    ('en', 1.0), ('en', 1.6), ('en', 3.1), //
    ('de', 1.0), ('de', 1.6), ('ru', 1.6),
  ]) {
    testWidgets('the header keeps its height: $locale at $scale', (t) async {
      t.view.physicalSize = const Size(320, 3000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final app = _App()..repo = LoadingTabsRepo();
      addTearDown(app.dispose);
      await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
        value: app,
        child: MaterialApp(
          locale: Locale(locale),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(Brightness.light),
          home: MediaQuery(
            data: MediaQueryData(
                size: const Size(320, 3000),
                textScaler: TextScaler.linear(scale)),
            child: const Scaffold(body: HomeScreen(hour: 9)),
          ),
        ),
      ));
      await loadingFrames(t);
      await t.pump(const Duration(seconds: 1));
      final before = t.getTopLeft(_rings);
      app.set(syncing: true);
      await t.pump();
      expect(t.getTopLeft(_rings), before, reason: 'syncing');
      app.set(deriving: true);
      await t.pump();
      expect(t.getTopLeft(_rings), before, reason: 'updating');
      await t.pumpWidget(const SizedBox());
    });
  }
}
