import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/ui2/screens/metric_detail.dart';
import 'package:openstrap_edge/ui2/screens/sleep_detail.dart';
import 'package:openstrap_edge/ui2/skeleton/async_section.dart';
import 'package:openstrap_edge/ui2/skeleton/load_memory.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A month of steps, held until [gate] opens.
class _Steps extends LocalRepository {
  final gate = Completer<void>();

  @override
  Future<Map<String, dynamic>> getToday() async {
    await gate.future;
    return const {};
  }

  @override
  Future<List<String>> availableDays() async {
    await gate.future;
    return [
      for (var i = 0; i < 31; i++)
        dayLabelOf(DateTime.now().subtract(Duration(days: i))),
    ];
  }

  @override
  Future<Map<String, dynamic>> getProfile() async => const {'step_goal': 8000};

  @override
  Future<Map<String, dynamic>> getChart(String metric,
      {int? from, int? to, Set<String> signals = const {}}) async {
    await gate.future;
    final now = DateTime.now();
    return {
      'points': [
        for (var i = 30; i >= 0; i--)
          {
            't': DateTime(now.year, now.month, now.day - i, 12)
                    .millisecondsSinceEpoch ~/
                1000,
            'v': 5000 + i % 5 * 500,
          },
      ],
    };
  }
}

void main() {
  const ink = Color(0xFFFF0000);
  final shot = GlobalKey();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PendingContent.resetMemoryForTesting();
  });

  Widget region({required bool pending, Object query = 'a', bool still = false,
          bool opening = true}) {
    final content = PendingContent(
        pending: pending,
        query: query,
        child: const Text('0000',
            style: TextStyle(color: ink, fontSize: 40)));
    return MaterialApp(
      theme: buildTheme(Brightness.light),
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: still),
        child: Scaffold(
          body: RepaintBoundary(
            key: shot,
            child: ColoredBox(
              color: Colors.white,
              child: opening ? QuietOpening(child: content) : content,
            ),
          ),
        ),
      ),
    );
  }

  /// How much of the region is red text, and how much is anything but white.
  Future<(int, int)> painted(WidgetTester t) async {
    final box = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final data = await t.runAsync(() async {
      final image = await box.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      return bytes!.buffer.asUint8List();
    });
    var red = 0, any = 0;
    for (var i = 0; i < data!.length; i += 4) {
      final (r, g, b) = (data[i], data[i + 1], data[i + 2]);
      if (r > 200 && g < 60 && b < 60) red++;
      if (r < 250 || g < 250 || b < 250) any++;
    }
    return (red, any);
  }

  // why: an instant read still held grey placeholders for about half a second.
  // catches: a placeholder, or the stand-in's own figures, on an opening page.
  for (final still in [false, true]) {
    testWidgets('an opening page waits with nothing drawn, reduced: $still',
        (t) async {
      await t.pumpWidget(region(pending: true, still: still));
      await t.pump(const Duration(milliseconds: 120));
      expect(await painted(t), (0, 0));

      await t.pumpWidget(region(pending: false, still: still));
      expect(find.bySemanticsLabel('Loading'), findsNothing);
      await t.pump();
      await t.pump(Motion.loadingFade);
      await t.pump();
      expect((await painted(t)).$1, greaterThan(0));
      await t.pumpAndSettle();
    });
  }

  testWidgets('a slow read draws placeholders, never the stand-in', (t) async {
    await t.pumpWidget(region(pending: true));
    await t.pump(Motion.loadingGrace);
    await t.pump(Motion.loadingFade);
    await t.pump();
    final (red, any) = await painted(t);
    expect(red, 0);
    expect(any, greaterThan(0));
    await t.pumpWidget(region(pending: false));
    await t.pumpAndSettle();
    expect((await painted(t)).$1, greaterThan(0));
  });

  testWidgets('another day, and a page that is not opening, mask at once',
      (t) async {
    await t.pumpWidget(region(pending: false));
    await t.pumpWidget(region(pending: true, query: 'b'));
    await t.pump();
    expect(await painted(t), isNot((0, 0)));
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(region(pending: true, opening: false));
    await t.pump();
    expect((await painted(t)).$2, greaterThan(0));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a chart waits without its key or its usual band', (t) async {
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: RepaintBoundary(
        key: shot,
        child: const ColoredBox(
          color: Colors.white,
          child: QuietOpening(
            child: PendingContent(
              pending: true,
              query: 'a',
              child: ChartFrame(
                title: 'Steps',
                unit: '',
                height: 120,
                yAxis: AxisSpec(min: 0, max: 100, ticks: 3, format: axisInt),
                band: UsualRange(40, 60),
                legend: [('Steps', ink)],
                child: SizedBox(),
              ),
            ),
          ),
        ),
      ),
    ));
    await t.pump(const Duration(milliseconds: 120));
    expect(await painted(t), (0, 0));
    await t.pumpWidget(const SizedBox());
  });

  // why: pages without a loader of their own (Journal, Nutrition, History)
  // still slid in grey, because each page had to ask for the quiet opening.
  // catches: a pushed page that masks at once, or a first page that waits.
  testWidgets('every pushed page opens quietly, the first one does not',
      (t) async {
    const waiting = PendingContent(
        pending: true,
        query: 'a',
        child: Text('0000', style: TextStyle(color: ink, fontSize: 40)));
    Widget body() => const ColoredBox(
        color: Colors.white, child: Align(child: waiting));
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(RepaintBoundary(
      key: shot,
      child: MaterialApp(
        navigatorKey: nav,
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        home: body(),
      ),
    ));
    await t.pump();
    expect((await painted(t)).$2, greaterThan(0));

    unawaited(nav.currentState!
        .push(MaterialPageRoute<void>(builder: (_) => body())));
    await t.pump();
    await t.pump(const Duration(milliseconds: 450));
    expect(await painted(t), (0, 0));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('an opening region keeps the height it had last time', (t) async {
    Widget at({required bool pending, required int rows}) => MaterialApp(
          theme: buildTheme(Brightness.light),
          home: QuietOpening(
            child: Column(children: [
              PendingContent(
                pending: pending,
                query: 'a',
                memoryId: 'rows',
                child: Column(children: [
                  for (var i = 0; i < rows; i++) const SizedBox(height: 40),
                ]),
              ),
              const Text('below'),
            ]),
          ),
        );
    await t.pumpWidget(at(pending: false, rows: 3));
    await t.pumpAndSettle();
    final y = t.getTopLeft(find.text('below')).dy;
    await t.pumpWidget(const SizedBox());

    await t.pumpWidget(at(pending: true, rows: 1));
    await t.pump();
    expect(t.getTopLeft(find.text('below')).dy, y);
    await t.pumpWidget(at(pending: false, rows: 3));
    await t.pump();
    expect(t.getTopLeft(find.text('below')).dy, y);
    await t.pumpAndSettle();
  });

  Widget page(LocalRepository repo, Widget child) {
    final app = AppState.forTesting()..repo = repo;
    addTearDown(app.dispose);
    return ChangeNotifierProvider<AppState>.value(
      value: app,
      child: MaterialApp(
          theme: buildTheme(Brightness.light), home: child, key: UniqueKey()),
    );
  }

  testWidgets('a metric page opens with its range tabs in place', (t) async {
    final first = _Steps()..gate.complete();
    await t.pumpWidget(page(first, const MetricDetail('steps')));
    await t.pumpAndSettle();
    final tabs = t.getTopLeft(find.byType(SubTabs));
    final arrows = [LucideIcons.arrowDownRight, LucideIcons.arrowUpRight];

    final second = _Steps();
    await t.pumpWidget(page(second, const MetricDetail('steps')));
    await t.pump();
    expect(t.getTopLeft(find.byType(SubTabs)), tabs);
    for (final arrow in arrows) {
      expect(find.byIcon(arrow), findsNothing);
    }
    second.gate.complete();
    await t.pumpAndSettle();
    expect(t.getTopLeft(find.byType(SubTabs)), tabs);
    expect(LoadMemory.local.rows('metric:ranges'), 3);
  });

  testWidgets('Sleep opens with its day row in place', (t) async {
    await t.pumpWidget(page(_Steps(), const SleepDetail()));
    await t.pump();
    expect(find.byType(DayNav), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
