import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/app.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'harness.dart';
import 'pages.dart';
final out = <Map<String, Object?>>[];
bool isTap(Widget w) => (w is Pressable && w.onTap != null) || (w is InkWell && w.onTap != null) || (w is ButtonStyleButton && w.enabled) || (w is IconButton && w.onPressed != null);
void main() {
  setUpAll(() => setUpMap(db: Platform.environment['MAPDB']));
  final part = int.parse(Platform.environment['PART'] ?? '0'), of = int.parse(Platform.environment['OF'] ?? '1');
  tearDownAll(() => File('/home/claude/map/crawl-$part.json').writeAsStringSync(jsonEncode(out)));
  final starts = <String, (Widget, int)>{'tab-today': (const AppMainShell(), 0), 'tab-activity': (const AppMainShell(), 1), 'tab-health': (const AppMainShell(), 2), for (final e in pages.entries) e.key: (Builder(builder: (_) => e.value()), -1)};
  var n = -1;
  for (final s in starts.entries) {
    n++;
    if (n % of != part || !want(s.key) || s.key == 'repair') continue;
    testWidgets(s.key, (t) async {
      Future<void> open() async {
        await mount(t, home: s.value.$1, height: 3600, frames: 14, coach: s.key == 'coach' ? Coach() : null);
        if (s.value.$2 > 0) { await t.tap(find.text(s.value.$2 == 1 ? 'Activity' : 'Health').last); await settle(t, 16); }
      }
      await open();
      final seen = <String>{};
      List<(String, Rect)> spots() {
        final r = <(String, Rect)>[];
        for (final e in find.byWidgetPredicate(isTap).hitTestable().evaluate()) {
          final b = e.renderObject; if (b is! RenderBox || !b.hasSize) continue;
          final w = e.widget; var l = textsIn(e); if (w is Pressable && (w.semanticLabel ?? '').isNotEmpty) l = l.isEmpty ? '[${w.semanticLabel}]' : l;
          if (w is IconButton && l.isEmpty) l = '[${w.tooltip ?? 'icon'}]';
          r.add((l, b.localToGlobal(Offset.zero) & b.size));
        }
        return r;
      }
      final all = spots();
      for (final sp in all) {
        if (!seen.add(sp.$1) || seen.length > 34) continue;
        if (RegExp(r'^\[?(Back|Close)').hasMatch(sp.$1)) continue;
        // still there?
        var now = spots().where((x) => x.$1 == sp.$1).toList();
        if (now.isEmpty) { await finish(t); await open(); now = spots().where((x) => x.$1 == sp.$1).toList(); }
        if (now.isEmpty) { out.add({'from': s.key, 'tap': sp.$1, 'to': 'gone after an earlier tap'}); continue; }
        final before = obs.stack.length, me = obs;
        String to = 'same screen';
        try {
          await t.tapAt(now.first.$2.center); await settle(t, 5);
          if (identical(me, obs) && obs.stack.length > before) {
            final r = obs.stack.last; to = '${r is ModalBottomSheetRoute ? 'sheet' : r is DialogRoute ? 'dialog' : r is PopupRoute ? 'popup' : 'screen'}:${screenOf(r)}:${r is ModalRoute && r.subtreeContext != null ? textsIn(r.subtreeContext! as Element, 2) : ''}';
          } else if (obs.stack.length < before) { to = 'closes'; }
        } catch (e) { to = 'error ${e.toString().split('\n').first}'; }
        final ex = t.takeException(); if (ex != null) to += ' !! ${ex.toString().split('\n').first}';
        out.add({'from': s.key, 'tap': sp.$1, 'to': to});
        for (var k = 0; k < 4 && obs.stack.length > before; k++) { nav.currentState!.pop(); await settle(t, 3); }
        if (obs.stack.length != before || s.value.$2 >= 0 && find.text('Today').evaluate().isEmpty) { await finish(t); await open(); }
      }
      await finish(t);
    }, timeout: const Timeout(Duration(minutes: 6)));
  }
}
