import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/screens/sleep_live_tap.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    LocalDb.dbName = 'openstrap_live_sleep_widget_test.db';
    final dir = await databaseFactory.getDatabasesPath();
    await databaseFactory.deleteDatabase(p.join(dir, LocalDb.dbName));
  });

  tearDownAll(() async {
    await LocalDb.close();
    final dir = await databaseFactory.getDatabasesPath();
    await databaseFactory.deleteDatabase(p.join(dir, LocalDb.dbName));
  });

  testWidgets('going to bed swaps to I’m awake; a quick wake saves nothing',
      (t) async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.reload();
    final app = AppState.forTesting();
    addTearDown(app.dispose);
    var saved = 0;
    await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: app,
      child: MaterialApp(
        home: Scaffold(
          body: SleepLiveTap(onSaved: () => saved++, onTooLong: (_) {}),
        ),
      ),
    ));
    expect(find.text('Going to bed'), findsOneWidget);
    await t.tap(find.text('Going to bed'));
    await t.pump();
    expect(app.sleepLiveStart, isNotNull);
    expect(find.text('Going to bed'), findsNothing);
    expect(find.textContaining('In bed since'), findsOneWidget);

    await t.tap(find.text('I’m awake'));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pump();
    expect(saved, 0);
    expect(find.textContaining('under 10 minutes'), findsOneWidget);
    expect(app.sleepLiveStart, isNotNull);

    await t.tap(find.text('Cancel'));
    await t.pump();
    expect(app.sleepLiveStart, isNull);
    expect(find.text('Going to bed'), findsOneWidget);
  });

  testWidgets('it asks before replacing a different saved night', (t) async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.reload();
    // An hour in bed today, against a night saved for the same day but over
    // long before it.
    final now = DateTime.now();
    final wake = DateTime(now.year, now.month, now.day, 0, 1);
    final app = AppState.forTesting()
      ..repo = _NightRepo(wake.subtract(const Duration(hours: 8)), wake);
    addTearDown(app.dispose);
    var saved = 0;
    await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: app,
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: SleepLiveTap(onSaved: () => saved++, onTooLong: (_) {}),
        ),
      ),
    ));
    await app.startSleepLive(now.subtract(const Duration(minutes: 11)));
    await t.pump();
    await t.tap(find.text('I’m awake'));
    // A time budget, not a poll count: the database answers in real time.
    for (final sw = Stopwatch()..start();
        sw.elapsed.inSeconds < 10 && find.text('Replace').evaluate().isEmpty;) {
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.pumpAndSettle();
    expect(find.text('Replace the saved night?'), findsOneWidget);
    await t.tap(find.text('Keep the saved night'));
    await t.pumpAndSettle();
    expect(saved, 0);
    expect(app.sleepLiveStart, isNotNull, reason: 'Cancel is still there');
  }, skip: DateTime.now().hour == 0);
}

class _NightRepo extends LocalRepository {
  _NightRepo(this.onset, this.wake);
  final DateTime onset, wake;

  @override
  Future<Map<String, dynamic>> getDaySleep(String date) async => {
        'has_sleep': true,
        'onset_ts': onset.millisecondsSinceEpoch ~/ 1000,
        'wake_ts': wake.millisecondsSinceEpoch ~/ 1000,
      };
}
