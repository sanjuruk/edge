// Today and Activity name one strain target. On a rest day Today said "0–5"
// while Activity said "Past your aim of 2.5": the middle of the same range.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/live_guide_harness.dart';

class _Repo extends GuideFakeRepo {
  final double strain;
  _Repo(this.strain) : super(withPending: false);

  @override
  Future<Map<String, dynamic>> getToday() async => {
        ...await super.getToday(),
        'daily': {
          'strain': {'value': strain, 'confidence': .9, 'tier': 'HIGH'},
        },
        'coach': {
          'strain_target': {'value': 2.5, 'low': 0, 'high': 5},
        },
      };
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    LocalDb.dbName = inMemoryDatabasePath;
  });
  tearDownAll(LocalDb.close);

  for (final (strain, says) in [
    (3.1, 'Day strain · Today’s target: 0–5'),
    (5.0, 'Day strain · Today’s target: 0–5'),
    (7.4, 'Strain is above target · Today’s target: 0–5'),
  ]) {
    testWidgets('$strain against 0–5', (t) async {
      final app = await pumpLiveGuideApp(t,
          home: const WorkoutScreen(),
          size: const Size(390, 1600),
          repo: _Repo(strain));
      await settleLiveGuide(t, frames: 14);
      expect(find.text(says), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      app.dispose();
    });
  }
}
