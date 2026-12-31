// Asking: the field is ready at once, whatever the database is doing, and the
// keyboard does not cover the answer being read.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/coach/coach_config.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/ui2/screens/coach.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Documents extends PathProviderPlatform {
  _Documents(this.root);
  final String root;
  @override
  Future<String?> getApplicationDocumentsPath() async => root;
}

class _Config extends CoachConfig {
  @override
  bool get configured => true;
}

class _Repo extends LocalRepository {
  final days = Completer<List<String>>();
  @override
  Future<List<String>> availableDays() => days.future;
}

void main() {
  late Directory root;
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    LocalDb.dbName = 'coach_ask_test.db';
  });
  tearDownAll(LocalDb.close);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    final before = PathProviderPlatform.instance;
    root = Directory.systemTemp.createTempSync('coach_ask');
    PathProviderPlatform.instance = _Documents(root.path);
    addTearDown(() {
      PathProviderPlatform.instance = before;
      root.deleteSync(recursive: true);
    });
  });

  Future<_Repo> open(WidgetTester t, Finder ready) async {
    t.view.physicalSize = const Size(375, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.runAsync(() => LocalDb.instance);
    final repo = _Repo();
    await t.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider(
            create: (_) => AppState.forTesting()..repo = repo),
        ChangeNotifierProvider<CoachConfig>(create: (_) => _Config()),
      ],
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        home: const CoachScreen(from: ShellDomain.today),
      ),
    ));
    for (var i = 0; i < 200 && ready.evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump(const Duration(milliseconds: 20));
    }
    expect(ready, findsOneWidget);
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    return repo;
  }

  bool typing(WidgetTester t) =>
      t.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus;

  testWidgets('the field and three questions do not wait for the days',
      (t) async {
    final repo = await open(t, find.byType(TextField));
    expect(repo.days.isCompleted, isFalse);
    expect(typing(t), isTrue);
    for (final q in [
      'How recovered am I today, and why?',
      'How has my sleep been this week?',
      'Should I train hard today?',
    ]) {
      expect(find.text(q), findsOneWidget);
    }
    // No scored day: that is said instead, and the keyboard makes room for it.
    repo.days.complete([]);
    await t.pump();
    await t.pump();
    expect(find.text('No data to read yet'), findsOneWidget);
    expect(typing(t), isFalse);
  });

  testWidgets('words already being typed are not interrupted', (t) async {
    final repo = await open(t, find.byType(TextField));
    await t.enterText(find.byType(TextField), 'Did I');
    repo.days.complete([]);
    await t.pump();
    await t.pump();
    expect(typing(t), isTrue);
    expect(find.text('Did I'), findsOneWidget);
  });

  testWidgets('the keyboard leaves the end of the answer in sight', (t) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    File('${root.path}/coach_s_local_1.json').writeAsStringSync(jsonEncode({
      'id': '1',
      'title': 'Long one',
      'createdAt': now,
      'updatedAt': now,
      'history': <Object>[],
      'transcript': [
        {'kind': 'user', 'text': 'Tell me everything'},
        {
          'kind': 'assistant',
          'text': [for (var i = 0; i < 60; i++) 'Line $i of the answer.'].join('\n\n'),
        },
      ],
    }));
    await open(t, find.byType(CoachAnswerText));
    final list = find.byType(Scrollable).first;
    ScrollPosition at() => t.state<ScrollableState>(list).position;
    expect(at().extentAfter, lessThan(1));

    Future<void> keyboard(double h) async {
      for (final part in [.3, .7, 1.0]) {
        t.view.viewInsets = FakeViewPadding(bottom: h * part);
        await t.pump();
        await t.pump();
      }
    }

    await keyboard(300);
    expect(at().extentAfter, lessThan(1));
    t.view.viewInsets = FakeViewPadding.zero;
    await t.pump();
    at().jumpTo(200);
    await t.pump();
    await keyboard(300);
    expect(at().pixels, 200, reason: 'reading further up is left alone');
  });
}
