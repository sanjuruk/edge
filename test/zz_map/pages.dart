import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ai/briefing.dart';
import 'package:openstrap_edge/coach/coach_config.dart';
import 'package:openstrap_edge/ui2/activity/catalogue.dart';
import 'package:openstrap_edge/ui2/activity/day_strain.dart';
import 'package:openstrap_edge/ui2/activity/live.dart';
import 'package:openstrap_edge/ui2/activity/picker.dart';
import 'package:openstrap_edge/ui2/activity/setup.dart';
import 'package:openstrap_edge/ui2/activity/stopwatch.dart';
import 'package:openstrap_edge/ui2/activity/strength_progress.dart';
import 'package:openstrap_edge/ui2/activity/zones.dart';
import 'package:openstrap_edge/ui2/guides/help_screen.dart';
import 'package:openstrap_edge/ui2/onboarding/profile_setup.dart';
import 'package:openstrap_edge/ui2/onboarding/welcome.dart';
import 'package:openstrap_edge/ui2/pairing/device_picker.dart';
import 'package:openstrap_edge/ui2/profile/alarm.dart';
import 'package:openstrap_edge/ui2/profile/band_notifications.dart';
import 'package:openstrap_edge/ui2/profile/connected_apps.dart';
import 'package:openstrap_edge/ui2/profile/data.dart';
import 'package:openstrap_edge/ui2/profile/devices.dart';
import 'package:openstrap_edge/ui2/profile/gestures.dart';
import 'package:openstrap_edge/ui2/profile/health_store.dart';
import 'package:openstrap_edge/ui2/profile/phone_import.dart';
import 'package:openstrap_edge/ui2/profile/profile.dart';
import 'package:openstrap_edge/ui2/profile/report_issue.dart';
import 'package:openstrap_edge/ui2/profile/settings.dart';
import 'package:openstrap_edge/ui2/profile/step_calibration.dart';
import 'package:openstrap_edge/ui2/profile/voice_cues_screen.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/screens/advanced.dart';
import 'package:openstrap_edge/ui2/screens/ai_briefing.dart';
import 'package:openstrap_edge/ui2/screens/air_nights.dart';
import 'package:openstrap_edge/ui2/screens/beats.dart';
import 'package:openstrap_edge/ui2/screens/blood_pressure.dart';
import 'package:openstrap_edge/ui2/screens/coach.dart';
import 'package:openstrap_edge/ui2/screens/compare_days.dart';
import 'package:openstrap_edge/ui2/screens/custom_chart.dart';
import 'package:openstrap_edge/ui2/screens/ecg.dart';
import 'package:openstrap_edge/ui2/screens/findings_log.dart';
import 'package:openstrap_edge/ui2/screens/focus_timer.dart';
import 'package:openstrap_edge/ui2/screens/log_workout.dart';
import 'package:openstrap_edge/ui2/screens/naps.dart';
import 'package:openstrap_edge/ui2/screens/quit_tracker.dart';
import 'package:openstrap_edge/ui2/screens/sleep_screen.dart';
class Coach extends CoachConfig { @override bool get configured => true; }
Activity act(String n) => activityByName(n)!;
final pages = <String, Widget Function()>{
    'recovery': () => const ReadinessDetail(), 'strain': () => const DayStrainDetail(), 'sleep': () => const SleepScreen(),
    'zones': () => const ZonesDetail(), 'history': () => const WorkoutScreen(history: true),
    'metric-rhr': () => const MetricDetail('resting_hr'), 'metric-hrv': () => const MetricDetail('hrv'), 'metric-steps': () => const MetricDetail('steps'),
    'metric-calories': () => const MetricDetail('calories'), 'metric-trimp': () => const MetricDetail('trimp'),
    'picker': () => const ActivityPicker(weightKg: 72), 'setup': () => ActivitySetup(act('Running'), weightKg: 72),
    'log-workout': () => const LogWorkout(), 'detected': () => WorkoutSuggestionScreen(),
    'timeline': () => const DayTimelineScreen(), 'day-steps': () => const DayStepsDetail(), 'nerd': () => const Investigate('readiness'),
    'nerd-sleep': () => const Investigate('sleep'),
    'advanced': () => const AdvancedScreen(), 'beats': () => const Beats(), 'body-clock': () => const CircadianDetail(), 'naps': () => const NapsScreen(),
    'air': () => const AirNightsScreen(), 'bp': () => const BloodPressureScreen(), 'ecg': () => const EcgHomeScreen(),
    'coach': () => const CoachScreen(), 'coach-setup': () => const CoachSetup(), 'briefing': () => const AiBriefingScreen(period: BriefingPeriod.morning),
    'journal': () => const JournalCompose(), 'journal-findings': () => const JournalFindings(), 'nutrition': () => const NutritionScreen(page: true),
    'meds': () => const WellnessScreen(), 'habits': () => const WellnessScreen(tab: WellnessScreen.habitsTab), 'cycle': () => const WellnessScreen(tab: WellnessScreen.cycleTab),
    'breathe': () => const CalmBreathing(), 'focus': () => const FocusTimerScreen(), 'stopwatch': () => const StopwatchScreen(), 'quit': () => const QuitTracker(),
    'what-changed': () => const WhatChangedScreen(), 'compare': () => const CompareDays(), 'custom-chart': () => const CustomChartScreen(), 'observations': () => const FindingsLog([]),
    'profile': () => const ProfileHome(), 'devices': () => const MyDevices(), 'signal-priority': () => const SignalPriorityScreen(), 'edit-profile': () => const EditProfile(), 'connections': () => const ConnectedApps(),
    'set-band': () => const MoreSettings(section: SettingsSection.band), 'set-app': () => const MoreSettings(section: SettingsSection.app),
    'set-analytics': () => const MoreSettings(section: SettingsSection.analytics), 'set-data': () => const MoreSettings(section: SettingsSection.data),
    'set-privacy': () => const MoreSettings(section: SettingsSection.privacy), 'set-advanced': () => const MoreSettings(section: SettingsSection.advanced),
    'health-store': () => const HealthStoreScreen(), 'alarm': () => const AlarmScreen(), 'notifications': () => const NotificationSettings(),
    'data-export': () => const DataScreen(section: DataSection.export), 'data-backup': () => const DataScreen(section: DataSection.backup), 'data-import': () => const DataScreen(section: DataSection.import), 'data-storage': () => const DataScreen(section: DataSection.storage),
    'phone-import': () => const PhoneImport(), 'automation': () => const AutomationSettings(), 'gestures': () => const BandGestures(), 'band-notifs': () => const BandNotifications(),
    'voice': () => const VoiceCuesScreen(), 'step-cal': () => const StepCalibrationScreen(), 'repair': () => const RePair(), 'report': () => const ReportIssueScreen(), 'help': () => const HelpScreen(),
    'strength': () => const StrengthProgressScreen(), 'welcome': () => const WelcomeScreen(), 'add-device': () => DevicePickerScreen(onSkip: () {}), 'about-you': () => const ProfileSetupScreen(),
    'live-run': () => liveFor(act('Running'), weightKg: 72), 'live-strength': () => liveFor(act('Weight training'), weightKg: 72),
  };
Widget pagesLive(String n) => liveFor(activityByName(n) ?? allActivities.firstWhere((a) => a.name.toLowerCase().contains(n.toLowerCase())), weightKg: 72);
