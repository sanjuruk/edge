import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

void main() {
  testWidgets('a button and a card say their words once', (t) async {
    final handle = t.ensureSemantics();
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(
        body: Column(children: [
          BigButton('Save', onTap: () {}),
          ActionCard('Quit tracker', 'Count the days', 'Start', Icons.add,
              C.green,
              onTap: () {}),
          StatusCard('Nothing scheduled', 'Add what you take.',
              fix: 'Add', onFix: () {}),
          PickPill('Sleep', picked: true, onTap: () {}),
        ]),
      ),
    ));
    void says(Type card, String words) {
      final node = t.getSemantics(find
          .descendant(of: find.byType(card), matching: find.byType(Pressable))
          .first);
      expect(node.label, words);
      expect(node.flagsCollection.isButton, isTrue);
    }

    says(BigButton, 'Save');
    says(ActionCard, 'Quit tracker\nCount the days\nStart');
    says(StatusCard, 'Nothing scheduled\nAdd what you take.\nAdd');
    says(PickPill, 'Sleep');
    expect(t.getSemantics(find.byType(PickPill)).flagsCollection.isSelected,
        Tristate.isTrue);
    handle.dispose();
  });
}
