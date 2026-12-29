import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'harness.dart';
void main() {
  setUpAll(() => setUpMap(db: Platform.environment['MAPDB']));
  final p = Platform.environment['PFX'] ?? '';
  testWidgets('tabs', (t) async {
    await mount(t);
    await snap(t, '${p}today');
    for (final n in ['Activity', 'Health']) {
      await t.tap(find.text(n).last); await settle(t, 26); await snap(t, '$p${n.toLowerCase()}');
    }
    await finish(t);
  });
}
