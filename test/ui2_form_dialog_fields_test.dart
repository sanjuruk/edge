// Closing a dialog that holds a text field. The iPhone alert keeps building its
// content while it fades out, so a field's controller has to outlive the pop:
// disposed on the pop, the next frame throws "used after being disposed".

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/journal_fields.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

class _Repo extends LocalRepository {
  @override
  Future<List<JournalFieldSpec>> getJournalFields() async =>
      [kJournalFieldsByKey['weight_kg']!];
  @override
  Future<Map<String, JournalMetricValue>> getJournalMetrics(
          String date) async =>
      const {};
  @override
  Future<List<Map<String, dynamic>>> getJournal({String range = '30d'}) async =>
      const [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const name = 'ui2_form_dialog_fields_test.db';

  Future<void> wipe() async {
    await LocalDb.close();
    await databaseFactory.deleteDatabase(
        p.join(await databaseFactory.getDatabasesPath(), name));
  }

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    LocalDb.dbName = name;
    await wipe();
  });
  tearDownAll(wipe);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.reload();
  });

  // The database answers on the real event loop.
  Future<void> until(WidgetTester t, Finder f) async {
    for (final sw = Stopwatch()..start();
        sw.elapsed < const Duration(seconds: 20) && f.evaluate().isEmpty;) {
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(f, findsWidgets);
  }

  Future<void> show(WidgetTester t, TargetPlatform on, Widget screen,
      {LocalRepository? repo}) async {
    t.view.physicalSize = const Size(390 * 3, 2400 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final app = AppState.forTesting();
    addTearDown(app.dispose);
    if (repo != null) app.repo = repo;
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light).copyWith(platform: on),
      home: ChangeNotifierProvider<AppState>.value(
          value: app, child: Scaffold(body: screen)),
    ));
  }

  // Frame by frame through the way out, which is where it threw.
  Future<void> closes(WidgetTester t, String button) async {
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byType(FormDialog), findsOneWidget);
    await t.tap(find.descendant(
        of: find.byType(FormDialog), matching: find.text(button)));
    for (var i = 0; i < 40; i++) {
      await t.pump(const Duration(milliseconds: 16));
      expect(t.takeException(), isNull, reason: 'frame $i after $button');
    }
    expect(find.byType(FormDialog), findsNothing);
  }

  for (final on in [TargetPlatform.iOS, TargetPlatform.android]) {
    group(on.name, () {
      testWidgets('adding a medication', (t) async {
        await show(t, on, const WellnessScreen(tab: WellnessScreen.medsTab));
        final add = find.text('Add a medication');
        await until(t, add.hitTestable());
        await t.tap(add.last);
        await closes(t, 'Cancel');

        await t.tap(add.last);
        await t.pump(const Duration(milliseconds: 400));
        await t.enterText(find.byType(TextField), 'Vitamin D');
        // As tall as its one field, not as the screen (2400 here).
        expect(
            t.getBottomLeft(find.text('Add').last).dy -
                t.getTopLeft(find.byType(TextField)).dy,
            lessThan(200));
        // A finger on Add keeps the keyboard: when it went, the dialog moved
        // out from under the finger and nothing was added.
        final finger =
            await t.startGesture(t.getCenter(find.text('Add').last));
        await t.pump();
        expect(
            t
                .state<EditableTextState>(find.byType(EditableText))
                .widget
                .focusNode
                .hasFocus,
            isTrue);
        await finger.cancel();
        await t.pump();
        await closes(t, 'Add');
      });

      testWidgets('weight in the journal', (t) async {
        await show(t, on, const JournalCompose(date: '2026-09-01'),
            repo: _Repo());
        final enter = find.text('Enter');
        await until(t, enter.hitTestable());
        await t.tap(enter);
        await closes(t, 'Cancel');

        await t.tap(enter);
        await t.pump(const Duration(milliseconds: 400));
        await t.enterText(
            find.descendant(
                of: find.byType(FormDialog), matching: find.byType(TextField)),
            '70');
        await closes(t, 'Save');
      });
    });
  }

  // A controller made next to a dialog has to be handed to it.
  test('every dialog gets its controllers', () {
    final made = RegExp(r'^ +final \w+ = TextEditingController', multiLine: true);
    var seen = 0;
    for (final f in Directory('lib/ui2').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final src = f.readAsStringSync();
      for (final m in RegExp(r'showForm<').allMatches(src)) {
        // The function's own lines before the call.
        final from = src.lastIndexOf(RegExp(r'\n  }\n|\n}\n'), m.start);
        final before = src.substring(from < 0 ? 0 : from, m.start);
        if (!made.hasMatch(before)) continue;
        seen++;
        expect(src.substring(m.start, m.start + 120), contains('fields: ['),
            reason: f.path);
      }
    }
    expect(seen, greaterThan(5));
  });
}
