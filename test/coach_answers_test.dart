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

  Future<List<CoachItem>> ask(CoachEngine e) async {
    final items = <CoachItem>[];
    await e.send('Should I train tonight?',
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
          engine((n) => n == 1 ? fail() : Future.value(_say('Easy.'))));
      expect(sent, hasLength(2));
      expect(items.last.text, 'Easy.');
    });

    test('$name twice is reported', () async {
      await expectLater(ask(engine((_) => fail())), throwsA(anything));
      expect(sent, hasLength(2));
    });
  }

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
