import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

void main() {
  testWidgets('a null onTap draws a disabled button', (t) async {
    Future<void> show(VoidCallback? onTap) => t.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Column(children: [
              BigButton('Next', onTap: onTap),
              ActionCard('Title', 'Meta', 'Go', Icons.add, C.green,
                  onTap: onTap),
            ]),
          ),
        ));
    // A waiting pill loses its glass but keeps its hue and a readable label.
    Decoration? pill() => t
        .widget<Container>(find.descendant(
            of: find.byType(BigButton), matching: find.byType(Container)))
        .decoration;
    Decoration? cta() => t
        .widget<Container>(find
            .ancestor(of: find.text('Go'), matching: find.byType(Container))
            .first)
        .decoration;

    await show(() {});
    final pressable = pill();
    final live = cta();

    await show(null);
    expect(pill(), isNot(pressable));
    expect(cta(), isNot(live));
  });
}
