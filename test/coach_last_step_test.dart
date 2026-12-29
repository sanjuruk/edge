// A question whose answer needs many reads still ends with an answer.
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
}
