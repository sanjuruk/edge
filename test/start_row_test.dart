// The three activities and "More" on the Activity tab: which ones they are,
// that every name fits in every language, and what a tap opens.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/state/units_controller.dart';
import 'package:openstrap_edge/ui2/activity/catalogue.dart';
import 'package:openstrap_edge/ui2/activity/favorites.dart';
import 'package:openstrap_edge/ui2/activity/picker.dart';
import 'package:openstrap_edge/ui2/activity/setup.dart';
import 'package:openstrap_edge/ui2/activity/start_row.dart';
import 'package:openstrap_edge/ui2/screens/workout_screen.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/bundled_fonts.dart';
import 'support/live_guide_harness.dart' show GuideFakeRepo;

class _HeldRepo extends GuideFakeRepo {
  final held = Completer<Map<String, dynamic>>();
  @override
  Future<Map<String, dynamic>> getProfile() => held.future;
}

Activity _a(String key) => activityByName(key)!;
List<String> _keys(List<Activity> l) => [for (final a in l) a.typeKey];

Widget _app(AppState app) => MultiProvider(
      providers: [
        ChangeNotifierProvider<AppState>.value(value: app),
        ChangeNotifierProvider<UnitsController>(
            create: (_) => UnitsController.seed(UnitSystem.metric)),
      ],
      child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: const Scaffold(body: WorkoutScreen())),
    );

void main() {
  setUpAll(() async {
    await loadFonts();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    await LocalDb.close();
    LocalDb.dbName = 'start_row_test.db';
    await databaseFactory.deleteDatabase(
        p.join(await databaseFactory.getDatabasesPath(), LocalDb.dbName));
    await LocalDb.instance;
  });
  tearDownAll(LocalDb.close);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.reload();
  });

  test('starred, then most done, then defaults; three, none twice', () {
    expect(_keys(startActivities()), _keys(quickStart.take(3).toList()));
    expect(
        _keys(startActivities(
            starred: [_a('yoga')], mostUsed: [_a('hiking'), _a('yoga')])),
        ['yoga', 'hiking', quickStart.first.typeKey]);
    expect(
        _keys(startActivities(
            starred: [_a('yoga'), _a('rowing'), _a('hiking'), _a('walking')],
            mostUsed: [_a('running')])),
        ['yoga', 'rowing', 'hiking']);
  });

  // The bundled font has no Hindi, Thai or Chinese letters to measure.
  for (final locale in AppLocalizations.supportedLocales
      .where((l) => !{'hi', 'th', 'zh'}.contains(l.languageCode))) {
    testWidgets('${locale.languageCode}: every name fits, no word is split',
        (t) async {
      addTearDown(t.view.reset);
      t.view.devicePixelRatio = 1;
      final bad = <String>{};
      for (final (width, scale) in [(320.0, 1.0), (390.0, 1.0), (390.0, 1.3), (320.0, 3.1)]) {
        t.view.physicalSize = Size(width, 2000);
        double? height;
        for (var i = 0; i < allActivities.length; i += 3) {
          await t.pumpWidget(MaterialApp(
            locale: locale,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: buildTheme(Brightness.light),
            builder: (c, child) => MediaQuery(
                data: MediaQuery.of(c)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!),
            home: Scaffold(
              body: Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: const EdgeInsets.all(S.x4),
                  child: StartRow(allActivities.skip(i).take(3).toList(),
                      onPick: (_) {}, onMore: () {}),
                ),
              ),
            ),
          ));
          await t.pump();
          final row = find.byType(StartRow);
          if (scale < 2 && allActivities.length - i >= 3) {
            final h = t.getSize(row).height;
            expect(h, height ??= h, reason: 'the row never changes height');
          }
          for (final r in t.renderObjectList<RenderParagraph>(
              find.descendant(of: row, matching: find.byType(RichText)))) {
            final text = r.text.toPlainText();
            if (r.didExceedMaxLines) bad.add('"$text" is cut at $width, $scale');
            var at = 0;
            for (final word in text.split(' ')) {
              final tops = {
                for (final b in r.getBoxesForSelection(TextSelection(
                    baseOffset: at, extentOffset: at + word.length)))
                  b.top.round()
              };
              if (scale < 2 && !word.contains('-') && tops.length > 1) {
                bad.add('"$word" is split at $width, $scale');
              }
              at += word.length + 1;
            }
          }
        }
      }
      expect(bad, isEmpty);
    });
  }

  testWidgets('a tile opens its setup, More opens the full list', (t) async {
    t.view.physicalSize = const Size(390, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final app = AppState.forTesting()..repo = GuideFakeRepo();
    addTearDown(app.dispose);
    await t.pumpWidget(_app(app));
    await t.pumpAndSettle();
    final first = quickStart.first;
    final semantics = t.ensureSemantics();
    expect(find.semantics.byLabel('Start a session: ${first.name}'),
        findsOne);
    expect(find.semantics.byLabel('Start a session: More'), findsOne);
    semantics.dispose();

    await t.tap(find.descendant(
        of: find.byType(StartRow), matching: find.text(first.name)));
    await t.pumpAndSettle();
    expect(t.widget<ActivitySetup>(find.byType(ActivitySetup)).a.typeKey,
        first.typeKey);
    await t.pageBack().catchError((_) async =>
        Navigator.of(t.element(find.byType(ActivitySetup))).pop());
    await t.pumpAndSettle();

    await t.tap(find.text('More'));
    await t.pumpAndSettle();
    expect(find.byType(ActivityPicker), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('starring one puts it first at once', (t) async {
    t.view.physicalSize = const Size(390, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final app = AppState.forTesting()..repo = GuideFakeRepo();
    addTearDown(app.dispose);
    await t.pumpWidget(_app(app));
    await t.pumpAndSettle();
    await t.runAsync(() => FavoriteActivities.instance.toggle(_a('yoga')));
    await t.pumpAndSettle();
    expect(_keys(t.widget<StartRow>(find.byType(StartRow)).activities).first,
        'yoga');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('while the tab loads, the row holds its place',
      (t) async {
    t.view.physicalSize = const Size(390, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final repo = _HeldRepo();
    final app = AppState.forTesting()..repo = repo;
    addTearDown(app.dispose);
    await t.pumpWidget(_app(app));
    await t.pump(const Duration(milliseconds: 400));
    final waiting = t.getRect(find.byType(StartRow));
    final name = find.descendant(
        of: find.byType(StartRow), matching: find.text(quickStart.first.name));
    expect(name.hitTestable(), findsNothing,
        reason: 'the defaults are not shown as this person\'s activities');
    repo.held.complete({'weight_kg': 70.0});
    await t.pumpAndSettle();
    expect(name.hitTestable(), findsOneWidget);
    expect(t.getRect(find.byType(StartRow)), waiting);
    await t.pumpWidget(const SizedBox());
  });
}
