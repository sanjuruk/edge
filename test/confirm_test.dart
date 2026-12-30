// "Are you sure?" looks like the phone it is on, and only a yes is a yes.
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

Future<List<bool>> _pump(WidgetTester t, {double scale = 1, String? body}) async {
  final said = <bool>[];
  await t.pumpWidget(MaterialApp(
    theme: buildTheme(Brightness.dark),
    builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!),
    home: Builder(
      builder: (c) => TextButton(
        onPressed: () async => said.add(await askFirst(c,
            title: 'Delete it?', body: body, yes: 'Delete', destructive: true)),
        child: const Text('ask'),
      ),
    ),
  ));
  await t.tap(find.text('ask'));
  await t.pumpAndSettle();
  return said;
}

void main() {
  testWidgets('an iOS alert on iPhone, a Material dialog on Android', (t) async {
    final said = await _pump(t);
    final ios = debugDefaultTargetPlatformOverride == TargetPlatform.iOS;
    expect(find.byType(CupertinoAlertDialog), ios ? findsOneWidget : findsNothing);
    expect(find.byType(Dialog), ios ? findsNothing : findsOneWidget);
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    expect(said, [true]);
  }, variant: const TargetPlatformVariant(
      {TargetPlatform.iOS, TargetPlatform.android}));

  testWidgets('Cancel and a tap outside both leave things alone', (t) async {
    final said = await _pump(t);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    await t.tap(find.text('ask'));
    await t.pumpAndSettle();
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
    expect(said, [false, false]);
  }, variant: const TargetPlatformVariant(
      {TargetPlatform.iOS, TargetPlatform.android}));

  testWidgets('a long question at the largest text fits a small phone',
      (t) async {
    t.view.physicalSize = const Size(320, 568);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await _pump(t, scale: 3.1, body: 'one\n\n${'a long line of words ' * 20}');
    expect(t.takeException(), isNull);
    await t.tap(find.text('Delete'), warnIfMissed: false);
  }, variant: const TargetPlatformVariant(
      {TargetPlatform.iOS, TargetPlatform.android}));
}
