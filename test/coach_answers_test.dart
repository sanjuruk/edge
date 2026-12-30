// How one question runs: what the model is told about the moment, what happens
// when it keeps reading, and what happens when the provider fails.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:openstrap_edge/coach/coach_config.dart';
import 'package:openstrap_edge/coach/coach_engine.dart';
import 'package:openstrap_edge/coach/coach_prompt.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/l10n/app_localizations_en.dart';
import 'package:openstrap_edge/l10n/date_text.dart';
import 'package:openstrap_edge/ui2/screens/coach_text.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Repo extends LocalRepository {
  @override
  Future<Map<String, dynamic>> getToday() async => const {};
}

http.Response _say(String? text, {bool tool = false}) => http.Response(
      jsonEncode({
        'choices': [
          {
            'message': {
              'content': text,
              if (tool)
                'tool_calls': [
                  {
                    'id': 'c',
                    'type': 'function',
                    'function': {'name': 'get_today', 'arguments': '{}'},
                  }
                ],
            }
          }
        ]
      }),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late CoachConfig config;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    CoachEngine.retryAfter = Duration.zero;
    config = CoachConfig();
    await config.save(
        api: CoachApi.chatCompletions,
        baseUrl: 'http://localhost:1/v1',
        model: 'm');
  });
  tearDown(() => CoachEngine.retryAfter = const Duration(seconds: 2));

  final sent = <Map<String, dynamic>>[];
  setUp(sent.clear);

  CoachEngine engine(Future<http.Response> Function(int n) reply) =>
      CoachEngine(
        config: config,
        api: _Repo(),
        languageCode: 'en',
        client: MockClient((r) {
          sent.add(jsonDecode(r.body) as Map<String, dynamic>);
          return reply(sent.length);
        }),
      );

  Future<List<CoachItem>> ask(CoachEngine e,
      [String question = 'Should I train tonight?']) async {
    final items = <CoachItem>[];
    await e.send(question,
        onItem: items.add, onStatus: (_) {}, confirm: (_) async => false);
    return items;
  }

  String system(Map<String, dynamic> body) =>
      ((body['messages'] as List).first as Map)['content'] as String;

  test('the model is told the weekday and the time', () {
    final p = coachSystemPrompt('2026-12-28',
        asked: DateTime(2026, 12, 28, 7, 5));
    expect(p, endsWith('It is Monday, 07:05 local time.'));
  });

  test('every step of a question carries the same prompt', () async {
    await ask(engine((n) async => _say(n < 3 ? null : 'Rest.', tool: n < 3)));
    expect(sent, hasLength(3));
    expect(sent.map(system).toSet(), hasLength(1));
    expect(system(sent.first), contains('local time.'));
  });

  test('a model that keeps reading is made to answer on its last step',
      () async {
    final items = await ask(engine((_) async =>
        sent.last['tool_choice'] == 'none'
            ? _say('An easy session fits.')
            : _say(null, tool: true)));
    expect(sent, hasLength(10));
    expect(sent.take(9).every((b) => b['tool_choice'] == 'auto'), isTrue);
    expect(system(sent.last), endsWith(kCoachAnswerNow));
    expect(items.last.text, 'An easy session fits.');
  });

  test('a model that still will not answer ends the turn', () async {
    final items = await ask(engine((_) async => _say(null, tool: true)));
    expect(sent, hasLength(10));
    expect(items.last.kind, CoachItemKind.assistant);
    expect(items.last.text, contains('narrowing the question'));
  });

  for (final (name, fail) in [
    ('a busy provider', () async => http.Response('{}', 429)),
    ('a failing provider', () async => http.Response('{}', 503)),
    ('a dropped connection',
        () async => throw const SocketException('gone')),
  ]) {
    test('$name is tried once more', () async {
      final items = await ask(
          engine((n) => n == 1
              ? fail()
              : Future.value(_say('Easy.'))));
      expect(sent, hasLength(2));
      expect(items.last.text, 'Easy.');
    });

    test('$name twice is reported', () async {
      await expectLater(ask(engine((_) => fail())), throwsA(anything));
      expect(sent, hasLength(2));
    });
  }

  test('figures that nothing supplied are sent back once', () async {
    final items = await ask(engine((n) async => switch (n) {
          1 => _say('You slept 7 hours and 45 minutes.'),
          2 => _say(null, tool: true),
          _ => _say('You slept well.'),
        }));
    expect(sent, hasLength(3));
    expect((sent[1]['messages'] as List).last,
        {'role': 'user', 'content': kCoachReadFirst});
    // Neither the made-up answer nor the nudge stays in the chat.
    expect(jsonEncode(sent[2]), isNot(contains('45 minutes')));
    expect(jsonEncode(sent[2]), isNot(contains(kCoachReadFirst)));
    expect(items.where((i) => i.kind == CoachItemKind.assistant).map((i) => i.text),
        ['You slept well.']);
    expect(items.last.unread, isFalse);
  });

  test('figures the model still did not read are marked, and stay marked',
      () async {
    final items =
        await ask(engine((_) async => _say('Your HRV was **64 ms**.')));
    expect(sent, hasLength(2));
    expect(items.last.unread, isTrue);
    expect(CoachItem.fromJson(items.last.toJson()).unread, isTrue);
  });

  test('today\'s day number is not a reading, today\'s date is not a claim',
      () async {
    final now = DateTime.now();
    // Single digits are never checked, so early in a month this is 64.
    final n = now.day < 10 ? 64 : now.day;
    final made = await ask(engine((_) async => _say('Your HRV was $n ms.')));
    expect(sent, hasLength(2));
    expect(made.last.unread, isTrue);
    sent.clear();
    final dated = await ask(engine((_) async =>
        _say('It is ${localizedDate(now, 'en')}. Nothing is planned.')));
    expect(sent, hasLength(1));
    expect(dated.last.unread, isFalse);
  });

  test('a date is found however it is written, a figure is left', () {
    final d = DateTime(2026, 12, 30);
    String left(String s, [String code = 'en']) =>
        CoachEngine.withoutDate(s, d, code).replaceAll('2026', '');
    final digit = RegExp(r'\d');
    for (final s in ['2026-12-30', '12/30', '30/12/2026', 'December 30th',
        'Dec. 30', '30th of December', 'the 30th', 'DECEMBER 30, 2026']) {
      expect(left(s), isNot(contains(digit)), reason: s);
    }
    for (final code in ['de', 'en', 'es', 'fr', 'hi', 'it', 'pt', 'ru', 'th',
        'zh']) {
      for (final p in [null, 'd MMMM', 'd MMM']) {
        final s = localizedDate(d, code, pattern: p);
        // Chinese writes the month as a number, never "30 十二月".
        if (code == 'zh' && p != null) continue;
        expect(left(s, code), isNot(contains(digit)), reason: '$code $s');
      }
    }
    expect(left('El 30 de diciembre', 'es'), isNot(contains(digit)));
    expect(left('Am 30.12.', 'de'), isNot(contains(digit)));
    for (final s in ['HRV 30 ms', '7 hours and 30 minutes', '30 m walk',
        '12.30 km', '130/80', '30 decent steps']) {
      expect(left(s), s);
    }
  });

  test('an answer in words is the model\'s to give without reading', () async {
    for (final q in ['What is HRV?', 'Hi', 'I feel tired']) {
      sent.clear();
      final items = await ask(
          engine((_) async => _say('It is the variation between beats.')), q);
      expect(sent, hasLength(1), reason: q);
      expect(items.last.unread, isFalse);
    }
  });

  test('a figure made up earlier in the chat does not vouch for itself',
      () async {
    final e = engine((_) async => _say('Your HRV was 64 ms.'));
    await ask(e);
    final items = await ask(e, 'Are you sure?');
    expect(sent, hasLength(4));
    expect(items.last.unread, isTrue);
  });

  test('a figure read earlier in the chat is not read again', () async {
    final e = engine((n) async =>
        n == 1 ? _say(null, tool: true) : _say('Your HRV was 64 ms.'));
    await ask(e);
    final items = await ask(e, 'Say that again?');
    expect(sent, hasLength(3));
    expect(items.last.unread, isFalse);
  });

  test('a reading said another way is still that reading', () async {
    final e = engine((n) async => _say(n == 1
        ? 'HRV 62, asleep 7 hours and 30 minutes, deep 1h 20m.'
        : 'Your resting heart rate was 51.'));
    final same = await ask(e, 'HRV 62.34 ms, asleep 450 min, deep 4800 s?');
    expect(sent, hasLength(1));
    expect(same.last.unread, isFalse);
    final other = await ask(e, 'And my heart?');
    expect(other.last.unread, isTrue);
  });

  test('an empty second answer leaves the first one standing', () async {
    final items = await ask(engine(
        (n) async => _say(n == 1 ? 'Your HRV was 64 ms.' : '')));
    expect(items.last.text, 'Your HRV was 64 ms.');
    expect(items.last.unread, isTrue);
  });

  test('nothing is drawn before anything was read', () async {
    final items = await ask(engine((n) async => _say(n == 1
        ? '```json\n{"name": "plot_chart", "arguments": {"type": "bar", '
            '"x_labels": ["Mon"], "series": [{"name": "HRV", "values": [64]}]}}\n```'
        : 'I need to read it first.')));
    expect((sent[1]['messages'] as List).last['content'],
        contains('nothing was drawn'));
    expect(items.any((i) => i.kind == CoachItemKind.chart), isFalse);
  });

  test('later in a chat, words alone are not sent back', () async {
    final e = engine((n) async =>
        n == 1 ? _say(null, tool: true) : _say(n == 2 ? 'Rest.' : 'Anytime.'));
    await ask(e);
    final items = await ask(e);
    expect(sent, hasLength(3));
    expect(items.last.text, 'Anytime.');
    expect(items.last.unread, isFalse);
  });

  test('a call written out as the answer runs, and is not shown', () async {
    final items = await ask(engine((n) async => _say(n == 1
        ? '```json\n{"name": "get_today", "arguments": {}}\n```'
        : 'Rest.')));
    expect(sent, hasLength(2));
    expect((sent[1]['messages'] as List).last['role'], 'tool');
    expect(items.last.text, 'Rest.');
    expect(items, hasLength(2));
  });

  test('only a whole answer of known calls counts as one', () {
    const one = '{"name": "get_today", "arguments": {}}';
    const two = '{"name": "run_sql", "arguments": {"sql": "SELECT 1"}}';
    List<Object?> names(String s) => [
          for (final c in CoachEngine.toolCallsInText(s))
            (c['function'] as Map)['name'],
        ];
    expect(names(one), ['get_today']);
    expect(names('<tool_call>\n$one\n</tool_call>\n<tool_call>\n$two\n</tool_call>'),
        ['get_today', 'run_sql']);
    expect(names('$one\n$two'), ['get_today', 'run_sql']);
    expect(names('Here you go: $one'), isEmpty);
    expect(names('{"name": "rm", "arguments": {}}'), isEmpty);
    expect(names('{"type": "bar", "series": []}'), isEmpty);
    expect(names('Rest today.'), isEmpty);
    // With words around it: a fenced read runs, a fenced write does not.
    expect(names('Let me look first.\n\n```json\n$one\n```\nOne moment.'),
        ['get_today']);
    expect(names('Let me look first.\n\n$one'), ['get_today']);
    expect(names('{"name": "get_today"}'), ['get_today']);
    expect(names('Let me look.\n```sql\nSELECT hrv FROM v_daily\n```'), ['run_sql']);
    expect(names('```sql\nDELETE FROM v_daily\n```'), isEmpty);
    expect(names('Let me look.\n<tool_call>$two</tool_call>'), ['run_sql']);
    expect(names('Done:\n```json\n{"name": "log_journal", "arguments": {}}\n```'),
        isEmpty);
  });

  test('a refused key is not tried again', () async {
    await expectLater(ask(engine((_) async => http.Response('{}', 401))),
        throwsA(isA<CoachException>()));
    expect(sent, hasLength(1));
  });

  test('Stop while waiting to try again sends nothing more', () async {
    CoachEngine.retryAfter = const Duration(milliseconds: 40);
    late CoachEngine e;
    e = engine((_) async {
      scheduleMicrotask(e.stop);
      return http.Response('{}', 503);
    });
    await ask(e);
    await Future<void>.delayed(const Duration(milliseconds: 90));
    expect(sent, hasLength(1));
  });

  test('a failure says what to do about it', () async {
    final l = AppLocalizationsEn();
    String say(Object e, [CoachConfig? c]) => coachFaultText(l, e, c ?? config);
    final cloud = CoachConfig();
    await cloud.save(
        api: CoachApi.chatCompletions,
        baseUrl: 'https://api.example.com/v1',
        model: 'm');
    expect(say(const SocketException('x')), contains('localhost'));
    expect(say(http.ClientException('x'), cloud), startsWith('No connection.'));
    expect(say(TimeoutException('x')), contains('too long'));
    final busy = say(CoachException('Provider error (429): Quota used up.',
        status: 429));
    expect(busy, contains('reached its limit'));
    expect(busy, endsWith('Quota used up.'));
    expect(busy, isNot(contains('429')));
    expect(say(CoachException('Provider error (401): Bad key.', status: 401)),
        contains('did not accept your key'));
    expect(say(CoachException('Start a new chat.')), 'Start a new chat.');
  });
}
