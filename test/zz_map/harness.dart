import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/app.dart';
import 'package:openstrap_edge/coach/coach_config.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/data/local_repository_impl.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/state/clock_format.dart';
import 'package:openstrap_edge/state/locale_controller.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/state/units_controller.dart';
import 'package:openstrap_edge/sync/paired_device.dart';
import 'package:openstrap_edge/theme/theme_controller.dart';
import 'package:openstrap_edge/ui2/guides/guide_dim.dart';
import 'package:openstrap_edge/ui2/guides/guide_runner.dart';
import 'package:openstrap_edge/ui2/theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../support/bundled_fonts.dart';
import 'fixture.dart';

final outDir = Platform.environment['SHOTS'] ?? '/home/claude/map/shots';
final only = Platform.environment['ONLY'];
bool want(String n) => only == null || only!.split(',').any(n.startsWith);

class MapApp extends AppState {
  MapApp() : super.forTesting();
  bool fSync = false, fDerive = false;
  DateTime? fLast;
  bool tellNoTime = false;
  @override bool get syncingNow => fSync;
  @override bool get deriving => fDerive;
  @override bool get derivePending => false;
  @override DateTime? get lastRecordAt => fLast;
  @override DateTime? get lastDataAt => fLast;
  @override bool get bandRecordTimeUnknown => tellNoTime;
  void poke() => notifyListeners();
}

late SharedPreferences sp;
Future<void> setUpMap({String? db, Map<String, Object> prefs = const {}}) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit(); databaseFactory = databaseFactoryFfiNoIsolate;
  SharedPreferences.setMockInitialValues({'onboard.completed': true, ...prefs});
  await Prefs.ensureLoaded();
  LocalDb.dbName = db ?? inMemoryDatabasePath;
  final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  for (final ch in ['plugins.it_nomads.com/flutter_secure_storage', 'plugins.flutter.io/path_provider', 'dev.fluttercommunity.plus/package_info', 'dev.fluttercommunity.plus/connectivity', 'plugins.flutter.io/url_launcher']) {
    m.setMockMethodCallHandler(MethodChannel(ch), (c) async {
      if (ch.endsWith('path_provider')) return '/home/claude/map/tmp';
      if (ch.endsWith('package_info')) return {'appName': 'OpenStrap', 'packageName': 'x', 'version': '9.4.0', 'buildNumber': '1', 'buildSignature': ''};
      return null;
    });
  }
  Directory('/home/claude/map/tmp').createSync(recursive: true);
  await loadFonts();
  final mono = Directory('/usr/share/fonts').listSync(recursive: true).whereType<File>().where((f) => RegExp(r'(Mono-Regular|SansMono)\.ttf\$').hasMatch(f.path)).toList();
  if (mono.isNotEmpty) { final l = FontLoader('Menlo')..addFont(mono.first.readAsBytes().then(ByteData.sublistView)); await l.load(); }
}

final cap = GlobalKey();
final nav = GlobalKey<NavigatorState>();
class Obs extends NavigatorObserver {
  final stack = <Route<dynamic>>[];
  @override void didPush(Route r, Route? p) => stack.add(r);
  @override void didPop(Route r, Route? p) => stack.remove(r);
  @override void didRemove(Route r, Route? p) => stack.remove(r);
  @override void didReplace({Route? newRoute, Route? oldRoute}) { stack.remove(oldRoute); if (newRoute != null) stack.add(newRoute); }
}
var obs = Obs();
final classes = File('/home/claude/map/classes.txt').readAsLinesSync().toSet();
String screenOf(Route r) {
  if (r is! ModalRoute || r.subtreeContext == null) return '?';
  String? hit;
  void v(Element e) { if (hit != null) return; final n = e.widget.runtimeType.toString(); if (classes.contains(n) || (n.startsWith('_') && RegExp(r'(Sheet|Dialog|Screen|Editor)').hasMatch(n) && !n.startsWith('_BottomSheet') && !n.startsWith('_ModalBottom'))) { hit = n; return; } e.visitChildren(v); }
  (r.subtreeContext! as Element).visitChildren(v);
  return hit ?? '?';
}
String textsIn(Element root, [int max = 3]) {
  final out = <String>[];
  void v(Element e) { if (out.length >= max) return; final w = e.widget; if (w is RichText) { final s = w.text.toPlainText().trim(); if (s.isNotEmpty && !RegExp('[\uE000-\uF8FF]').hasMatch(s) && s.codeUnits.any((c) => c < 0x3000)) out.add(s); } e.visitChildren(v); }
  v(root); return out.join(' / ');
}

MapApp liveApp({bool paired = true, bool connected = true}) {
  final a = MapApp();
  a.user = {...profileMap};
  a.repo = LocalRepositoryImpl(getProfileMap: () => a.user, saveProfileFields: (p) async => a.user = {...?a.user, ...p});
  if (paired) {
    a.paired = PairedDevice('AA:BB:CC:00:00:01', '4C0000001', generation: 'gen4');
    a.device..address = 'AA:BB:CC:00:00:01'..generation = 'gen4'..strapName = 'WHOOP 4C0000001'
      ..connection = connected ? 'connected' : 'disconnected'..batteryPct = 78..charging = false;
    a.fLast = DateTime.now().subtract(const Duration(minutes: 4));
  }
  return a;
}

Future<void> settle(WidgetTester t, [int n = 14]) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await t.pump(const Duration(milliseconds: 160));
  }
}

Future<void> mount(WidgetTester t, {Widget? home, Widget? raw, AppState? app, CoachConfig? coach, double height = 844, bool dark = false, bool ios = true, int frames = 26, double textScale = 1}) async {
  debugDefaultTargetPlatformOverride = ios ? TargetPlatform.iOS : TargetPlatform.android;
  t.view.physicalSize = Size(390 * 2, height * 2); t.view.devicePixelRatio = 2;
  t.view.padding = const FakeViewPadding(top: 47 * 2, bottom: 34 * 2);
  t.view.viewPadding = const FakeViewPadding(top: 47 * 2, bottom: 34 * 2);
  final a = app ?? liveApp();
  Prefs.setInt(Prefs.shellTabV3, 0);
  final b = dark ? Brightness.dark : Brightness.light;
  final runner = GuideRunner(navigatorKey: nav);
  final old = FlutterError.onError;
  FlutterError.onError = (d) { final s = d.exceptionAsString(); if (s.contains('overflowed') || s.contains('MissingPlugin')) { print('NOTE ${s.split('\n').first}'); return; } old?.call(d); };
  addTearDown(() => FlutterError.onError = old);
  await t.pumpWidget(MultiProvider(key: UniqueKey(), providers: [
    ChangeNotifierProvider<AppState>.value(value: a),
    ChangeNotifierProvider<CoachConfig>.value(value: coach ?? CoachConfig()),
    ChangeNotifierProvider<LocaleController>(create: (_) => LocaleController.seed('en')),
    ChangeNotifierProvider<UnitsController>(create: (_) => UnitsController.seed(UnitSystem.metric)),
    ChangeNotifierProvider<ClockFormatController>(create: (_) => ClockFormatController.seed(ClockFormat.h24)),
    ChangeNotifierProvider<ThemeController>.value(value: ThemeController.seed(dark ? AppThemeChoice.dark : AppThemeChoice.light, b)),
    ChangeNotifierProvider<GuideRunner>.value(value: runner),
  ], child: GuideDimScope(controller: runner.dim, child: RepaintBoundary(key: cap, child: raw ?? MaterialApp(
    navigatorKey: nav, navigatorObservers: [runner.routes, obs = Obs()], debugShowCheckedModeBanner: false, theme: buildTheme(b),
    localizationsDelegates: AppLocalizations.localizationsDelegates, supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(textScale), alwaysUse24HourFormat: true), child: child!),
    home: home ?? const AppMainShell())))));
  await settle(t, frames);
}

Future<void> shoot(WidgetTester t, String name) async {
  final r = cap.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await t.runAsync(() async {
    final img = await r.toImage(pixelRatio: 2);
    final d = await img.toByteData(format: ui.ImageByteFormat.png);
    File('$outDir/$name.png')..createSync(recursive: true)..writeAsBytesSync(d!.buffer.asUint8List());
    img.dispose();
  });
}

/// Text on screen, so claims can be checked without looking at the picture.
void dumpText(WidgetTester t, String name) {
  final out = <String>[];
  for (final e in find.byType(RichText).evaluate()) {
    final s = (e.widget as RichText).text.toPlainText().trim();
    if (s.isNotEmpty && !RegExp(r'^[\uE000-\uF8FF]+$').hasMatch(s)) out.add(s);
  }
  File('$outDir/$name.txt').writeAsStringSync(out.join('\n'));
}
Future<void> snap(WidgetTester t, String name) async { await shoot(t, name); dumpText(t, name); }

Future<void> finish(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 100));
  debugDefaultTargetPlatformOverride = null;
}
