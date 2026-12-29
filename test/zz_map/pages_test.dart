import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'harness.dart';
import 'pages.dart';
void main() {
  setUpAll(() => setUpMap(db: Platform.environment['MAPDB']));
  final p = Platform.environment['PFX'] ?? '';
  for (final e in pages.entries) {
    if (!want(e.key)) continue;
    testWidgets(e.key, (t) async {
      final short = const {'live-run', 'live-strength', 'breathe', 'focus', 'stopwatch', 'coach', 'welcome', 'add-device', 'about-you'}.contains(e.key);
      await mount(t, home: Builder(builder: (_) => e.value()), height: short ? 844 : 2800, frames: 16, coach: e.key.startsWith('coach') && e.key != 'coach-setup' ? Coach() : null);
      await snap(t, '$p${e.key}');
      await finish(t);
    });
  }
}
