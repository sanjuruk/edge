// The few controls that take each phone's own shape.
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:openstrap_edge/ui2/profile/profile.dart' show OnOffSwitch;
import 'package:openstrap_edge/ui2/ui2.dart';

Future<BuildContext> _pump(WidgetTester t, TargetPlatform on, Widget w) async {
  await t.pumpWidget(MaterialApp(
    theme: buildTheme(Brightness.light).copyWith(platform: on),
    home: Scaffold(body: w),
  ));
  return t.element(find.byWidget(w));
}

void main() {
  testWidgets('back is a chevron on iPhone and an arrow on Android', (t) async {
    await _pump(t, TargetPlatform.iOS, const NavBar('Steps'));
    expect(find.byIcon(LucideIcons.chevronLeft), findsOneWidget);
    await _pump(t, TargetPlatform.android, const NavBar('Steps'));
    await t.pumpAndSettle();
    expect(find.byIcon(LucideIcons.arrowLeft), findsOneWidget);
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('a time is asked and returned · ${platform.name}', (t) async {
      final c = await _pump(t, platform, const SizedBox());
      const start = TimeOfDay(hour: 22, minute: 30);
      final apple = platform == TargetPlatform.iOS;

      TimeOfDay? got;
      final asked = pickTime(c, initialTime: start).then((v) => got = v);
      await t.pumpAndSettle();
      expect(find.byType(CupertinoDatePicker),
          apple ? findsOneWidget : findsNothing);
      expect(find.byType(TimePickerDialog),
          apple ? findsNothing : findsOneWidget);
      if (apple) {
        t
            .widget<CupertinoDatePicker>(find.byType(CupertinoDatePicker))
            .onDateTimeChanged(DateTime(2000, 1, 15, 23, 5));
      }
      await t.tap(find.text(apple ? 'Done' : 'OK'));
      await t.pumpAndSettle();
      await asked;
      expect(got, apple ? const TimeOfDay(hour: 23, minute: 5) : start);

      var backedOut = false;
      pickTime(c, initialTime: start).then((v) => backedOut = v == null);
      await t.pumpAndSettle();
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(backedOut, isTrue);
    });

    testWidgets('a day is asked and returned · ${platform.name}', (t) async {
      final c = await _pump(t, platform, const SizedBox());
      final apple = platform == TargetPlatform.iOS;
      DateTime? got;
      final asked = pickDate(c,
          initialDate: DateTime(2026, 5, 12, 9, 30),
          firstDate: DateTime(2026, 5, 1),
          lastDate: DateTime(2026, 5, 20),
          selectableDayPredicate: (d) => d.day != 7).then((v) => got = v);
      await t.pumpAndSettle();
      expect(find.byType(DatePickerDialog),
          apple ? findsNothing : findsOneWidget);
      expect(find.byType(CalendarDatePicker), findsOneWidget);
      await t.tap(find.text('5'));
      await t.pump();
      await t.tap(find.text('7')); // not on offer
      await t.pump();
      await t.tap(find.text(apple ? 'Done' : 'OK'));
      await t.pumpAndSettle();
      await asked;
      expect(got, DateTime(2026, 5, 5));
    });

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

    testWidgets('the switch leaves the tap to its row · ${platform.name}',
        (t) async {
      var taps = 0;
      await _pump(
          t,
          platform,
          GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => taps++,
              child: const Center(child: OnOffSwitch(on: true))));
      await t.tapAt(t.getCenter(find.byType(Switch)));
      expect(taps, 1);
    });
  }

  testWidgets('a switch is announced as one that can be used', (t) async {
    final h = t.ensureSemantics();
    await _pump(t, TargetPlatform.iOS, const OnOffSwitch(on: true));
    expect(
        t.getSemantics(find.byType(OnOffSwitch)),
        isSemantics(
            hasToggledState: true,
            isToggled: true,
            hasEnabledState: true,
            isEnabled: true));
    h.dispose();
  });

  for (final b in Brightness.values) {
    test('today is drawn in the app\'s green when selected · ${b.name}', () {
      final p = P(b == Brightness.dark);
      final scheme = buildTheme(b).colorScheme;
      expect(scheme.primary, p.fill(C.green));
      expect(scheme.onPrimary, p.inkOnFill);
    });
  }
}
