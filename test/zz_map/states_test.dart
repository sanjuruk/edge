import 'dart:async';
import 'package:openstrap_edge/state/vitals_only.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/coach/coach_config.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/local_repository_impl.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:openstrap_edge/ui2/onboarding/pairing.dart';
import 'package:openstrap_edge/ui2/pairing/device_picker.dart';
import 'package:openstrap_edge/ui2/screens/coach.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/screens/sleep_screen.dart';
import 'package:openstrap_edge/app.dart';
import 'package:openstrap_edge/state/workout_controller.dart';
import 'package:openstrap_edge/ble/ble_state.dart';
import 'fixture.dart';
import 'harness.dart';
class Coach extends CoachConfig { @override bool get configured => true; }
/// Reads that never answer, or always fail.
class Stuck extends LocalRepositoryImpl {
  Stuck(this.fail) : super(getProfileMap: () => profileMap);
  final bool fail;
  Future<Map<String, dynamic>> _r() => fail ? Future.error(StateError('made-up read failure')) : Completer<Map<String, dynamic>>().future;
  @override Future<Map<String, dynamic>> getToday() => _r();
  @override Future<Map<String, dynamic>> getInsights() => _r();
  @override Future<Map<String, dynamic>> getDayHeart(String d) => _r();
  @override Future<Map<String, dynamic>> getDaySleep(String d) => _r();
  @override Future<Map<String, dynamic>> getDaySleepV2(String d) => _r();
  @override Future<Map<String, dynamic>> getDayStrain(String d) => _r();
  @override Future<Map<String, dynamic>> getWorkouts({String range = 'month'}) => _r();
  @override Future<Map<String, dynamic>> getChart(String m, {int? from, int? to, Set<String> signals = const {}}) => _r();
  @override Future<Map<String, dynamic>> getDayOverview(String d) => _r();
}
void main() {
  final kind = Platform.environment['KIND']!;
  setUpAll(() => setUpMap(db: Platform.environment['MAPDB']));
  Future<void> tab(WidgetTester t, String n) async { await t.tap(find.text(n).last); await settle(t, 24); }
  void st(String name, Future<void> Function(WidgetTester t) f) { if (want(name)) testWidgets(name, (t) async { await f(t); await finish(t); }); }
  if (kind == 'empty') {
    st('st-new-band', (t) async { await mount(t); await snap(t, 'st-new-band'); await tab(t, 'Activity'); await snap(t, 'st-new-activity'); await tab(t, 'Health'); await snap(t, 'st-new-health'); });
    st('st-no-band', (t) async { await mount(t, app: liveApp(paired: false)); await snap(t, 'st-no-band'); });
    st('st-first-sync', (t) async { final a = liveApp()..fSync = true; await mount(t, app: a); await snap(t, 'st-first-sync'); });
    st('st-first-crunch', (t) async { final a = liveApp()..fDerive = true; await mount(t, app: a); await snap(t, 'st-first-crunch'); });
    st('st-coach-nodata', (t) async { await mount(t, home: const CoachScreen(), coach: Coach()); await snap(t, 'st-coach-nodata'); });
    st('st-coach-off', (t) async { await mount(t, home: const CoachScreen()); await snap(t, 'st-coach-off'); });
    st('st-sleep-none', (t) async { await mount(t, home: const SleepScreen()); await snap(t, 'st-sleep-none'); });
    st('st-recovery-none', (t) async { await mount(t, home: const ReadinessDetail()); await snap(t, 'st-recovery-none'); });
    for (final ph in PairPhase.values) {
      st('st-pair-${ph.name}', (t) async { await mount(t, app: liveApp(paired: false), home: PairingView(phase: ph, blocker: ph == PairPhase.bluetoothBlocked ? BleBlocker.values.first : null, onPair: () {}, onSkip: () {})); await snap(t, 'st-pair-${ph.name}'); });
    }
    return;
  }
  st('st-syncing', (t) async { final a = liveApp()..fSync = true; await mount(t, app: a); await snap(t, 'st-syncing'); });
  st('st-updating', (t) async { final a = liveApp()..fDerive = true; await mount(t, app: a); await snap(t, 'st-updating'); });
  st('st-low-battery', (t) async { final a = liveApp(connected: false); a.device.batteryPct = 9; a.fLast = DateTime.now().subtract(const Duration(hours: 27)); await mount(t, app: a); await snap(t, 'st-low-battery'); });
  st('st-loading', (t) async { final a = liveApp(); a.repo = Stuck(false); await mount(t, app: a, frames: 6); await snap(t, 'st-loading'); await t.tap(find.text('Activity').last); await settle(t, 6); await snap(t, 'st-loading-activity'); });
  st('st-failed', (t) async { final a = liveApp(); a.repo = Stuck(true); await mount(t, app: a); await snap(t, 'st-failed'); await tab(t, 'Activity'); await snap(t, 'st-failed-activity'); await tab(t, 'Health'); await snap(t, 'st-failed-health'); });
  st('st-failed-metric', (t) async { final a = liveApp(); a.repo = Stuck(true); await mount(t, app: a, home: const MetricDetail('resting_hr')); await snap(t, 'st-failed-metric'); });
  st('st-past', (t) async { await mount(t); await t.tap(find.byIcon(LucideIcons.chevronLeft).first); await settle(t, 26); await snap(t, 'st-past'); });
  st('st-vitals-only', (t) async { VitalsOnlyMode.instance.set(true); await mount(t); await snap(t, 'st-vitals-only'); await finish(t); VitalsOnlyMode.instance.set(false); });
  st('st-live', (t) async { final a = liveApp(); a.activeWorkout = LiveWorkoutState(startTime: DateTime.now().subtract(const Duration(minutes: 12)), targetKcal: 0, workoutId: 'x', type: 'running'); await mount(t, app: a); await snap(t, 'st-live'); });
  st('st-dark', (t) async { await mount(t, dark: true); await snap(t, 'st-dark'); });
  st('st-android', (t) async { await mount(t, ios: false); await snap(t, 'st-android'); });
  st('st-big-text', (t) async { await mount(t, textScale: 2); await snap(t, 'st-big-text'); });
  st('st-start-failed', (t) async { final a = liveApp(paired: false)..initError = 'made-up start-up error'; await mount(t, app: a, raw: const OpenStrapApp()); await snap(t, 'st-start-failed'); });
}
