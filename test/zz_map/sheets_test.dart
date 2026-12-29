import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:openstrap_edge/app.dart';
import 'package:openstrap_edge/ui2/screens/coach.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/profile/alarm.dart';
import 'package:openstrap_edge/ui2/activity/picker.dart';
import 'package:openstrap_edge/ui2/screens/sleep_screen.dart';
import 'harness.dart';
import 'pages.dart';
void main() {
  setUpAll(() => setUpMap(db: Platform.environment['MAPDB']));
  void st(String name, Future<void> Function(WidgetTester t) f) { if (want(name)) testWidgets(name, (t) async { await f(t); await finish(t); }); }
  Future<void> tapText(WidgetTester t, String s, {int n = 14, bool last = false}) async { final f = find.text(s); for (var k = 0; k < 14 && f.evaluate().isEmpty; k++) { await t.drag(find.byType(Scrollable).first, const Offset(0, -260)); await settle(t, 2); } final g = last ? f.last : f.first; await t.ensureVisible(g); await t.pump(); await t.tap(g); await settle(t, n); }
  void chats() {
    final d = '/home/claude/map/tmp'; final now = DateTime.now().millisecondsSinceEpoch;
    void chat(int k, String title, List<Map<String, Object?>> tr) {
      final id = '${now - k * 86400000}';
      File('$d/coach_s_local_$id.json').writeAsStringSync(jsonEncode({'rev': id, 'title': title, 'createdAt': now - k * 86400000, 'updatedAt': now - k * 86400000, 'history': [for (final m in tr) if (m['kind'] == 'user' || m['kind'] == 'assistant') {'role': m['kind'], 'content': m['text']}], 'transcript': tr}));
    }
    for (final f in Directory(d).listSync()) { if (f.path.contains('coach_')) f.deleteSync(); }
    chat(0, 'How recovered am I today?', [
      {'kind': 'user', 'text': 'How recovered am I today, and why?'},
      {'kind': 'assistant', 'text': '**You are a little below your usual.** Resting heart rate has run about 2 bpm high for four nights, and you have gone to bed later.\n\nKeep today easy and aim for bed by 23:00.'},
    ]);
    chat(1, 'Sleep this week', [{'kind': 'user', 'text': 'How has my sleep been this week?'}, {'kind': 'assistant', 'text': 'You averaged about 6 h 50 min.', 'unread': true}]);
    chat(3, 'Should I train hard?', [{'kind': 'user', 'text': 'Should I train hard today?'}, {'kind': 'error', 'text': 'No connection. Check your internet and try again.'}]);
  }
  st('sh-log', (t) async { await mount(t); await tapText(t, 'Log'); await snap(t, 'sh-log'); });
  st('sh-day', (t) async { await mount(t); await t.tap(find.byIcon(LucideIcons.chevronDown).first); await settle(t); await snap(t, 'sh-day'); });
  st('sh-food', (t) async { await mount(t, home: const NutritionScreen(page: true)); await t.tap(find.byIcon(LucideIcons.circlePlus).first); await settle(t); await snap(t, 'sh-food'); });
  st('sh-alarm', (t) async { await mount(t, home: const AlarmScreen()); await t.tap(find.byIcon(LucideIcons.plus).first); await settle(t); await snap(t, 'sh-alarm'); });
  st('sh-weights', (t) async { await mount(t, home: const ReadinessDetail(), height: 844); await tapText(t, 'Weights'); await snap(t, 'sh-weights'); });
  st('sh-sleep-times', (t) async { await mount(t, home: const SleepScreen(), height: 844); await tapText(t, 'Set the times myself'); await snap(t, 'sh-sleep-times'); });
  st('summary-run', (t) async { await mount(t, height: 2800); await t.tap(find.text('Activity').last); await settle(t, 24); await tapText(t, 'Running', n: 24); await snap(t, 'summary-run'); });
  st('summary-lift', (t) async { await mount(t, height: 2800); await t.tap(find.text('Activity').last); await settle(t, 24); await tapText(t, 'Weight training', n: 24); await snap(t, 'summary-lift'); });
  st('coach-open', (t) async { chats(); await mount(t, home: const CoachScreen(), coach: Coach()); await snap(t, 'coach-open'); await t.tap(find.byIcon(LucideIcons.history).first); await settle(t, 40); await snap(t, 'coach-chats');
    await tapText(t, 'Should I train hard?', n: 20); await snap(t, 'coach-error'); });
  st('coach-answer', (t) async { chats(); await mount(t, home: const CoachScreen(), coach: Coach()); await t.tap(find.byIcon(LucideIcons.history).first); await settle(t, 40); await tapText(t, 'How recovered am I today?', n: 20, last: true); await snap(t, 'coach-answer'); });
  st('coach-unread', (t) async { chats(); await mount(t, home: const CoachScreen(), coach: Coach()); await t.tap(find.byIcon(LucideIcons.history).first); await settle(t, 40); await tapText(t, 'Sleep this week', n: 20, last: true); await snap(t, 'coach-unread'); });
  st('health-all', (t) async { await mount(t, height: 3400); await t.tap(find.text('Health').last); await settle(t, 24); await snap(t, 'health-full'); await tapText(t, 'All measures', n: 24); await snap(t, 'health-all'); await tapText(t, 'Labs', n: 24); await snap(t, 'health-labs'); });
  st('today-full', (t) async { await mount(t, height: 2600); await snap(t, 'today-full'); await t.tap(find.text('Activity').last); await settle(t, 24); await snap(t, 'activity-full'); });
}
