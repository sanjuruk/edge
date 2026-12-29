// The coach's saved chats: how they are grouped, what the sheet does, and the
// engine rules behind stop, try again and "resume or offer".

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:openstrap_edge/coach/coach_config.dart';
import 'package:openstrap_edge/coach/coach_engine.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/ui2/profile/profile.dart';
import 'package:openstrap_edge/ui2/screens/coach_chats.dart';
import 'package:openstrap_edge/ui2/screens/detail_load.dart';
import 'package:openstrap_edge/ui2/skeleton/async_section.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Repo extends LocalRepository {}

class _Documents extends PathProviderPlatform {
  _Documents(this.root);
  final String root;
  @override
  Future<String?> getApplicationDocumentsPath() async => root;
}

Future<Directory> _documents() async {
  final dir = await Directory.systemTemp.createTemp('coach-chats-');
  final before = PathProviderPlatform.instance;
  PathProviderPlatform.instance = _Documents(dir.path);
  addTearDown(() async {
    PathProviderPlatform.instance = before;
    await dir.delete(recursive: true);
  });
  return dir;
}

http.Response _text(String text) => http.Response(
    jsonEncode({
      'choices': [
        {
          'message': {'role': 'assistant', 'content': text}
        }
      ]
    }),
    200);

Future<CoachEngine> _engine(http.Client client) async {
  final config = CoachConfig();
  await config.save(
      api: CoachApi.chatCompletions,
      baseUrl: 'https://example.test/v1',
      model: 'm');
  addTearDown(config.dispose);
  final engine = CoachEngine(config: config, api: _Repo(), client: client);
  addTearDown(engine.dispose);
  return engine;
}

Future<void> _ask(CoachEngine e, String text) => e.send(text,
    onItem: (_) {}, onStatus: (_) {}, confirm: (_) async => false);

CoachSessionMeta _chat(String id, String title, DateTime at,
        [String preview = '']) =>
    CoachSessionMeta(id, title, at.millisecondsSinceEpoch, preview);

final _now = DateTime(2026, 3, 18, 9);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('chats sit under today, yesterday, the week, then their month', () {
    final groups = coachChatGroups([
      _chat('a', '', DateTime(2026, 3, 18, 0, 5)),
      _chat('b', '', DateTime(2026, 3, 17, 23, 55)),
      _chat('c', '', DateTime(2026, 3, 16)),
      _chat('d', '', DateTime(2026, 3, 11)),
      _chat('e', '', DateTime(2026, 3, 10)),
      _chat('f', '', DateTime(2025, 12, 31)),
    ], _now, null);
    expect([for (final (h, c) in groups) (h, c.map((s) => s.id).join())], [
      ('Today', 'a'),
      ('Yesterday', 'b'),
      ('Last 7 days', 'cd'),
      ('March', 'e'),
      ('December 2025', 'f'),
    ]);
  });

  group('sheet', () {
    late DetailLoad<List<CoachSessionMeta>> load;
    late List<String> did;

    Future<void> pump(WidgetTester t, List<CoachSessionMeta> chats,
        {bool locked = false}) async {
      did = [];
      load = DetailLoad<List<CoachSessionMeta>>('coach.sessions');
      addTearDown(load.dispose);
      final about = About.undated('coach.sessions', const ['me']);
      load.refresh(about, LoadCause.initial, () async => chats, (_) => about);
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: CoachChatsSheet(
            chats: load,
            onRetry: () {},
            locked: locked,
            current: 'c0',
            onNew: locked ? null : () => did.add('new'),
            onOpen: (id) => did.add('open $id'),
            onDelete: (id) async => did.add('delete $id'),
            onDeleteAll: () async => did.add('delete all'),
            onBriefing: () => did.add('briefing'),
          ),
        ),
      ));
      await t.pumpAndSettle();
    }

    List<CoachSessionMeta> many() => [
          for (var i = 0; i < 6; i++)
            _chat('c$i', 'Question $i', DateTime.now(),
                i == 4 ? 'about **magnesium**' : ''),
        ];

    testWidgets('a swipe asks first, and a no keeps the chat', (t) async {
      await pump(t, many().take(2).toList());
      await t.drag(find.text('Question 1'), const Offset(-600, 0));
      await t.pumpAndSettle();
      expect(find.text('Delete this chat?'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(did, isEmpty);
      expect(find.text('Question 1'), findsOneWidget);

      await t.drag(find.text('Question 1'), const Offset(-600, 0));
      await t.pumpAndSettle();
      await t.tap(find.text('Delete'));
      await t.pumpAndSettle();
      expect(did, ['delete c1']);
      expect(find.text('Question 1'), findsNothing);
      expect(find.text('Question 0'), findsOneWidget);
    });

    testWidgets('search reads the answers too, and says when nothing fits',
        (t) async {
      await pump(t, many());
      await t.enterText(find.byType(TextField), 'MAGNES');
      await t.pumpAndSettle();
      expect(find.text('Question 4'), findsOneWidget);
      expect(find.text('Question 1'), findsNothing);
      await t.enterText(find.byType(TextField), 'zzz');
      await t.pumpAndSettle();
      expect(find.text('No chat matches.'), findsOneWidget);
    });

    testWidgets('a screen reader says each thing once', (t) async {
      final sem = t.ensureSemantics();
      await pump(t, many());
      final en = lookupAppLocalizations(const Locale('en'));
      // One search field, named with text in it too.
      expect(find.bySemanticsLabel(en.coachSearchChats), findsOneWidget);
      await t.enterText(find.byType(TextField), 'question');
      await t.pump();
      expect(find.bySemanticsLabel(en.coachSearchChats), findsOneWidget);

      await t.pumpWidget(MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: SetRow(LucideIcons.search, 'Title', sub: 'Line', onTap: () {}),
        ),
      ));
      expect(t.getSemantics(find.byType(SetRow)).label, 'Title. Line');

      await t.pumpWidget(MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: PlanRow(LucideIcons.search, C.purple, 'Title', '12',
              sub: 'Line', onTap: () {}),
        ),
      ));
      expect(t.getSemantics(find.byType(PlanRow)).label, 'Title. 12. Line');

      await t.pumpWidget(MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: MetricRow('HRV', '64', unit: 'ms', onTap: () {}),
        ),
      ));
      expect(t.getSemantics(find.byType(MetricRow)).label, 'HRV, 64 ms');
      sem.dispose();
    });

    testWidgets('a short list has no search field', (t) async {
      await pump(t, many().take(5).toList());
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('Edit offers every chat, and all of them at once', (t) async {
      await pump(t, many().take(2).toList());
      expect(find.text('Delete all chats'), findsNothing);
      await t.tap(find.text('Edit'));
      await t.pumpAndSettle();
      expect(find.bySemanticsLabel(RegExp('^Delete Question')),
          findsNWidgets(2));
      await t.tap(find.text('Delete all chats'));
      await t.pumpAndSettle();
      await t.tap(find.text('Delete'));
      await t.pumpAndSettle();
      expect(did, ['delete all']);
      expect(find.textContaining('Nothing yet'), findsOneWidget);
    });

    testWidgets('a reply coming in locks everything but reading what was sent',
        (t) async {
      await pump(t, many().take(2).toList(), locked: true);
      expect(find.text('Edit'), findsNothing);
      expect(find.byType(Dismissible), findsNothing);
      await t.tap(find.text('Question 1'), warnIfMissed: false);
      await t.tap(find.byIcon(LucideIcons.squarePen), warnIfMissed: false);
      expect(did, isEmpty);
      await t.tap(find.text('Briefing, and what was sent'));
      expect(did, ['briefing']);
    });
  });

  group('engine', () {
    test('stop ends the turn, and the late reply is dropped', () async {
      final reply = Completer<http.Response>();
      final e = await _engine(MockClient((_) => reply.future));
      final turn = _ask(e, 'how did I sleep');
      await pumpEventQueue();
      e.stop();
      await turn.timeout(const Duration(seconds: 2));
      reply.complete(_text('too late'));
      await pumpEventQueue();
      expect([for (final i in e.transcript) i.text], ['how did I sleep']);
    });

    test('a failure after a stop goes nowhere', () async {
      final reply = Completer<http.Response>();
      final e = await _engine(MockClient((_) => reply.future));
      final turn = _ask(e, 'hi');
      await pumpEventQueue();
      e.stop();
      await turn;
      reply.completeError(const SocketException('gone'));
      await pumpEventQueue();
    });

    test('an unanswered question can be asked again without doubling it',
        () async {
      var fail = true;
      final e = await _engine(MockClient((_) async =>
          fail ? http.Response('{"error":{"message":"no"}}', 400) : _text('ok')));
      await expectLater(_ask(e, 'hi'), throwsA(anything));
      expect(e.takeBackUnanswered(), isTrue);
      fail = false;
      await _ask(e, 'hi');
      expect([for (final i in e.transcript) i.text], ['hi', 'ok']);
      expect(e.takeBackUnanswered(), isFalse);
    });

    test('a question that already ran a tool is not taken back', () async {
      final e = await _engine(MockClient((_) async => _text('ok')));
      e.transcript.add(CoachItem.user('log 500 ml'));
      e.debugHistory.addAll([
        {'role': 'user', 'content': 'log 500 ml'},
        {'role': 'assistant', 'content': '', 'tool_calls': const []},
        {'role': 'tool', 'tool_call_id': 'x', 'content': 'saved'},
      ]);
      expect(e.takeBackUnanswered(), isFalse);
      expect(e.debugHistory, hasLength(3));
    });

    test('an old chat is offered, a recent one is reopened', () async {
      await _documents();
      final a = await _engine(MockClient((_) async => _text('ok')));
      await _ask(a, 'how did I sleep');
      await a.persist();

      final b = await _engine(MockClient((_) async => _text('ok')));
      expect(await b.restore(within: const Duration(hours: 6)), isNull);
      expect(b.transcript, hasLength(2));

      final c = await _engine(MockClient((_) async => _text('ok')));
      final last = await c.restore(within: const Duration(milliseconds: -1));
      expect(last?.id, a.sessionId);
      expect(c.transcript, isEmpty);
    });

    test('deleting every chat leaves no file and no list', () async {
      final dir = await _documents();
      final e = await _engine(MockClient((_) async => _text('ok')));
      for (final q in ['one', 'two']) {
        e.newSession();
        await _ask(e, q);
        await e.persist();
      }
      expect(await e.listSessions(), hasLength(2));
      await e.deleteAllSessions();
      expect(await e.listSessions(), isEmpty);
      expect(
          dir.listSync().where((f) => f.path.contains('coach_s_')), isEmpty);
    });
  });
}
