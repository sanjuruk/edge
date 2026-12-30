// A sheet that is open when the phone goes from light to dark follows it: a
// ground fixed at opening left dark titles on a dark sheet.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

void main() {
  for (final page in [true, false]) {
    testWidgets('an open ${page ? 'page' : 'card'} sheet follows the theme',
        (t) async {
      final mode = ValueNotifier(ThemeMode.dark);
      addTearDown(mode.dispose);
      late BuildContext home;
      await t.pumpWidget(ValueListenableBuilder(
          valueListenable: mode,
          builder: (_, m, _) => MaterialApp(
              theme: buildTheme(Brightness.light),
              darkTheme: buildTheme(Brightness.dark),
              themeMode: m,
              home: Builder(builder: (c) {
                home = c;
                return const SizedBox();
              }))));
      Widget body(BuildContext _) => const SizedBox(height: 100);
      page
          ? showPageSheet<void>(home, builder: body)
          : showModalBottomSheet<void>(context: home, builder: body);
      await t.pumpAndSettle();
      Color ground() => t
          .widget<Material>(find
              .descendant(
                  of: find.byType(BottomSheet), matching: find.byType(Material))
              .first)
          .color!;
      Color want(bool dark) => page ? P(dark).bg : P(dark).card;
      expect(ground(), want(true));
      mode.value = ThemeMode.light;
      await t.pumpAndSettle();
      expect(ground(), want(false));
    });
  }
}
