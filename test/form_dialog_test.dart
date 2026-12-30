// A dialog with a field is an alert on iPhone and a Material dialog on Android.
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

Future<BuildContext> _pump(WidgetTester t, TargetPlatform on, Widget w) async {
  await t.pumpWidget(MaterialApp(
    theme: buildTheme(Brightness.light).copyWith(platform: on),
    home: Scaffold(body: w),
  ));
  return t.element(find.byWidget(w));
}

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('a dialog with a field is the phone\'s own · ${platform.name}',
        (t) async {
      final c = await _pump(t, platform, const SizedBox());
      final apple = platform == TargetPlatform.iOS;
      final ctl = TextEditingController();
      addTearDown(ctl.dispose);
      String? got;
      final asked = showForm<String>(
        c,
        builder: (d) => FormDialog(
          title: const Text('Name'),
          content: TextField(controller: ctl),
          actions: [
            FormAction(
                onPressed: () => Navigator.of(d).pop(),
                child: const Text('Cancel')),
            FormAction(
                onPressed: () => Navigator.of(d).pop(ctl.text),
                child: const Text('Save')),
          ],
        ),
      ).then((v) => got = v);
      await t.pumpAndSettle();
      expect(find.byType(CupertinoAlertDialog),
          apple ? findsOneWidget : findsNothing);
      expect(find.byType(AlertDialog), apple ? findsNothing : findsOneWidget);
      await t.enterText(find.byType(TextField), 'Left wrist');
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      await asked;
      expect(got, 'Left wrist');
    });
  }
}
