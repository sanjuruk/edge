import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/models/activity_suggestion.dart';
import 'package:openstrap_edge/ui2/screens/detected_activities.dart';
import 'package:openstrap_edge/ui2/screens/journal_compose.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/activity/strength_progress.dart';
import 'package:openstrap_edge/ui2/guides/help_screen.dart';
import 'package:openstrap_edge/ui2/profile/devices.dart';
import 'package:openstrap_edge/ui2/profile/firmware_flash_screen.dart';
import 'harness.dart';
import 'pages.dart';
void main() {
  setUpAll(() => setUpMap(db: Platform.environment['MAPDB']));
  void st(String name, Future<void> Function(WidgetTester t) f) { if (want(name)) testWidgets(name, (t) async { await f(t); await finish(t); }); }
  Future<void> tap(WidgetTester t, String s, {int n = 24}) async { final f = find.text(s); for (var k = 0; k < 24 && f.evaluate().isEmpty; k++) { await t.drag(find.byType(Scrollable).first, const Offset(0, -260)); await settle(t, 2); } await t.ensureVisible(f.first); await settle(t, 3); await t.tap(f.first, warnIfMissed: false); await settle(t, n); }
  st('observations', (t) async { await mount(t, height: 1600); await t.tap(find.text('Health').last); await settle(t, 24); await tap(t, 'See all'); await snap(t, 'observations'); });
  st('streak', (t) async { await mount(t, height: 2000); await t.tap(find.text('Activity').last); await settle(t, 24); await tap(t, 'day streak'); await snap(t, 'streak'); });
  st('device-detail', (t) async { await mount(t, home: const MyDevices(), height: 2400); await t.tap(find.text('WHOOP 4C0000001').last); await settle(t, 24); await snap(t, 'device-detail'); });
  st('exercise', (t) async { await mount(t, home: const StrengthProgressScreen(), height: 2000); await tap(t, 'Bench press'); await snap(t, 'exercise'); });
  st('weight-trend', (t) async { await mount(t, home: const JournalCompose(), height: 2000); await tap(t, 'See the trend'); await snap(t, 'weight-trend'); });
  st('guide', (t) async { await mount(t, home: const HelpScreen(), height: 1600); await tap(t, 'Where to fix your sleep times'); await snap(t, 'guide'); });
  st('firmware', (t) async { await mount(t, home: const FirmwareFlashScreen(), height: 1400); await snap(t, 'firmware'); });
  st('detected', (t) async {
    int at(int d, int h, int m) { final n = DateTime.now(); return DateTime(n.year, n.month, n.day - d, h, m).millisecondsSinceEpoch ~/ 1000; }
    await mount(t, height: 1400, home: DetectedActivitiesScreen(preloaded: [
      ActivitySuggestion(id: 'a', kind: ActivityKind.workout, startTs: at(1, 17, 10), endTs: at(1, 17, 52), revision: 0, details: const {'sport': 'cycling', 'avg_bpm': 128, 'peak_bpm': 151}),
      ActivitySuggestion(id: 'b', kind: ActivityKind.nap, startTs: at(2, 14, 5), endTs: at(2, 14, 40), revision: 0, details: const {})]));
    await snap(t, 'detected'); });
  for (final e in {'live-swim': 'Swimming', 'live-yoga': 'Yoga', 'live-match': 'Tennis', 'live-hiit': 'HIIT'}.entries) {
    st(e.key, (t) async { await mount(t, home: Builder(builder: (_) => pagesLive(e.value))); await snap(t, e.key); });
  }
}
