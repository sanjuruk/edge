import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/home_screen.dart' show tabPad;
import 'package:openstrap_edge/ui2/ui2.dart';

/// What Flutter sends to and hears from the phone's own tab bar. The bar's look
/// is the system's and can only be checked on a simulator or a phone.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const probe = MethodChannel(GlassBar.viewType);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  /// The bar as the phone last heard it, and the channel to press it with.
  late Map<Object?, Object?> bar;
  late MethodChannel view;

  void fakePhone() {
    messenger.setMockMethodCallHandler(SystemChannels.platform_views,
        (call) async {
      if (call.method != 'create') return null;
      final args = call.arguments as Map;
      final id = args['id'] as int;
      final params = args['params'] as Uint8List;
      bar = const StandardMessageCodec()
          .decodeMessage(ByteData.sublistView(params)) as Map;
      view = MethodChannel('${GlassBar.viewType}/$id');
      messenger.setMockMethodCallHandler(view, (call) async {
        if (call.method == 'update') bar = call.arguments as Map;
        return null;
      });
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform_views, null));
  }

  Future<void> send(MethodCall call) => messenger.handlePlatformMessage(
      view.name, const StandardMethodCodec().encodeMethodCall(call), (_) {});
  Future<void> press(int i) => send(MethodCall('select', i));

  Widget app({
    bool glass = true,
    Map<ShellDomain, String> waiting = const {},
    Widget? banner,
    Brightness brightness = Brightness.light,
    void Function(ShellDomain)? ask,
  }) =>
      MaterialApp(
        theme: buildTheme(brightness),
        home: AppShell(
          glass: glass,
          waiting: waiting,
          banner: banner,
          ask: ask == null ? null : (label: 'Ask the coach', onTap: ask),
          builder: (_, d) => Text('page ${d.name}'),
        ),
      );

  List<Object?> labels() =>
      [for (final i in bar['items'] as List) (i as Map)['label']];

  testWidgets('the glass bar carries the three tabs and a press switches',
      (t) async {
    fakePhone();
    await t.pumpWidget(app());
    await t.pumpAndSettle();
    expect(labels(), ['Today', 'Activity', 'Health']);
    expect(bar['selected'], 0);
    await press(2);
    await t.pumpAndSettle();
    expect(find.text('page health'), findsOneWidget);
    expect(bar['selected'], 2, reason: 'the phone hears where Edge went');
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('Back tells the glass bar which tab is on', (t) async {
    fakePhone();
    await t.pumpWidget(app());
    await t.pumpAndSettle();
    await press(1);
    await t.pumpAndSettle();
    expect(bar['selected'], 1);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('page today'), findsOneWidget);
    expect(bar['selected'], 0);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('a waiting question and the theme reach the glass bar',
      (t) async {
    fakePhone();
    await t.pumpWidget(app());
    await t.pumpAndSettle();
    expect(bar['dark'], isFalse);
    await t.pumpWidget(app(
        waiting: {ShellDomain.activity: '1 to review'},
        brightness: Brightness.dark));
    await t.pumpAndSettle();
    expect(((bar['items'] as List)[1] as Map)['waiting'], '1 to review');
    expect(((bar['items'] as List)[0] as Map)['waiting'], isNull);
    expect(bar['dark'], isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('a running workout sits above the glass bar', (t) async {
    fakePhone();
    await t.pumpWidget(app(
        banner: const SizedBox(height: 56, child: Text('Running 12:00'))));
    await t.pumpAndSettle();
    final banner = t.getRect(find.text('Running 12:00'));
    final glass = t.getRect(find.byType(GlassTabBar));
    expect(banner.bottom, lessThanOrEqualTo(glass.top));
    expect(glass.bottom, 600);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('a tab scrolled to its end clears the glass bar', (t) async {
    fakePhone();
    t.view.padding = const FakeViewPadding(bottom: 34 * 3);
    t.view.viewPadding = const FakeViewPadding(bottom: 34 * 3);
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: AppShell(
        glass: true,
        builder: (_, d) => Builder(
          builder: (c) => ListView(padding: tabPad(c), children: const [
            SizedBox(height: 2000),
            Text('the last line'),
          ]),
        ),
      ),
    ));
    await t.pumpAndSettle();
    await t.drag(find.byType(ListView), const Offset(0, -3000));
    await t.pumpAndSettle();
    expect(t.getRect(find.text('the last line')).bottom,
        lessThanOrEqualTo(t.getRect(find.byType(GlassTabBar)).top));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('without glass the shell draws its own bar and no platform view',
      (t) async {
    await t.pumpWidget(app(glass: false));
    expect(find.byType(GlassTabBar), findsNothing);
    await t.tap(find.text('Activity'));
    await t.pumpAndSettle();
    expect(find.text('page activity'), findsOneWidget);
  }, variant: TargetPlatformVariant.all());

  testWidgets('the round button says which tab it was pressed on', (t) async {
    fakePhone();
    final asked = <ShellDomain>[];
    await t.pumpWidget(app(ask: asked.add));
    await t.pumpAndSettle();
    expect(bar['ask'], 'Ask the coach');
    await send(const MethodCall('ask'));
    await press(1);
    await t.pumpAndSettle();
    await send(const MethodCall('ask'));
    expect(asked, [ShellDomain.today, ShellDomain.activity]);
    expect(find.text('page activity'), findsOneWidget,
        reason: 'the button is not a tab');
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('the drawn bar has the same button, in one place on every tab',
      (t) async {
    final sem = t.ensureSemantics();
    for (final scale in [1.0, 3.2]) {
      t.view.physicalSize = const Size(320 * 3, 640 * 3);
      t.view.devicePixelRatio = 3;
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);
      final asked = <ShellDomain>[];
      await t.pumpWidget(app(glass: false, ask: asked.add));
      final button = find.bySemanticsLabel('Ask the coach');
      final at = t.getRect(button);
      expect(at.shortestSide, greaterThanOrEqualTo(48));
      for (final d in ['Today', 'Activity', 'Health']) {
        await t.tap(find.text(d));
        await t.pumpAndSettle();
        expect(t.getRect(button), at);
        await t.tap(button);
      }
      expect(asked, ShellDomain.values);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    }
    sem.dispose();
  }, variant: TargetPlatformVariant.all());

  testWidgets('Android never asks for the glass bar', (t) async {
    var asked = 0;
    messenger.setMockMethodCallHandler(probe, (_) async {
      asked++;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(probe, null));
    await GlassBar.probe();
    expect(asked, 0);
    expect(GlassBar.available, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
