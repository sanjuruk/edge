import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'harness.dart';
void main() { setUpAll(() => setUpMap(db: Platform.environment['MAPDB'])); testWidgets('few', (t) async { await mount(t); await snap(t, 'few-today'); await finish(t); }); }
