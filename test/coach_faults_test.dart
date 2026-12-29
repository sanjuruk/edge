// What happens to a question when the provider fails.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:openstrap_edge/coach/coach_config.dart';
import 'package:openstrap_edge/coach/coach_engine.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/l10n/app_localizations_en.dart';
import 'package:openstrap_edge/ui2/screens/coach_text.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Repo extends LocalRepository {
  @override
  Future<Map<String, dynamic>> getToday() async => const {};
}

http.Response _say(String text) => http.Response(
      jsonEncode({
        'choices': [
          {
            'message': {'content': text}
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
