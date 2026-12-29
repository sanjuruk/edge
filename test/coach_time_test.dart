// "Should I train tonight?" needs the time, not only the date.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:openstrap_edge/coach/coach_config.dart';
import 'package:openstrap_edge/coach/coach_engine.dart';
import 'package:openstrap_edge/coach/coach_prompt.dart';
import 'package:openstrap_edge/data/local_repository.dart';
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
    config = CoachConfig();
    await config.save(
        api: CoachApi.chatCompletions,
        baseUrl: 'http://localhost:1/v1',
        model: 'm');
  });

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
}
