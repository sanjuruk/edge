import '../support/live_guide_focus.dart'; import 'dart:async'; import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'; import 'package:openstrap_edge/ui2/guides/guide_hand.dart';
import 'package:openstrap_edge/ui2/skeleton/unit_paint.dart'; import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/db.dart'; import 'package:openstrap_edge/ui2/grammar.dart';
import 'package:openstrap_edge/ui2/guides/guide_catalogue.dart'; import 'package:openstrap_edge/ui2/guides/guide_dim.dart';
import 'package:openstrap_edge/ui2/guides/guide_navigation.dart'; import 'package:openstrap_edge/ui2/guides/guide_run.dart'; import 'package:openstrap_edge/ui2/screens/workout_screen.dart';
import 'package:openstrap_edge/ui2/guides/guide_step_card.dart'; import 'package:openstrap_edge/ui2/guides/live_guide_overlay.dart';
import '../support/guide_r2_manifest.dart'; import '../support/guide_r2_scenes.dart'; import '../support/live_guide_harness.dart';
LiveGuideOverlayState _overlay(WidgetTester t) => t.state(find.byType(LiveGuideOverlay)); void main() { setUpAll(() => r2OpenDb('guide_r3_routing.db')); tearDownAll(LocalDb.close);
  // WHY: the tree has to be used by the shipped steps, not only policy tests.
  // # catches: incomplete migration that silently falls back to anchor matching.
  test('A: every shipped step is attached to a declared navigation node', () { for (final entry in kGuideCatalogue) {
      for (final variant in entry.guide.variants) { for (final step in variant.steps) {
          expect(step.node, isNotNull, reason: '${entry.guide.id}/${step.id}'); expect(guideNavigationTree.containsKey(step.node), isTrue); } } } });
  // WHY: History is a page over Activity, so its back arrow is the way back to a step on Activity.
  // # catches: a correct policy disconnected from the overlay and progress rewinding.
  testWidgets('A: opening History mid-guide highlights the back arrow and the recovery button takes it', (t) async { final app = await pumpLiveGuideApp(t);
    try { await app.runner.start(r2Guide('start-workout'), band: null); await settleLiveGuide(t, frames: 18);
      expect(app.runner.activeRun!.currentStep!.id, 'start-card'); final bar = find.byType(NavBar);
      // The guide holds the page's own buttons, so this arrives the way a deep link does.
      app.navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: WorkoutScreen(history: true)))); await settleLiveGuide(t, frames: 24); expect(app.runner.activeRun!.state, isA<GuideOffPath>());
      final arrow = find.descendant(of: bar, matching: find.byType(Pressable)).first;
      expect(t.getRect(liveGuideFocus).contains(t.getCenter(arrow)), isTrue); expect(find.text('1 tap back'), findsOneWidget);
      // WHY: P1c / CLAIM(marker-repaint-isolation): the off-path hand still nudges, and a tick builds/paints only inside its own boundary.
      final handFinder = find.byType(GuideHandCursor); expect(handFinder, findsOneWidget); final boundaries = find.ancestor(of: handFinder, matching: find.byType(RepaintBoundary));
      expect(boundaries, findsWidgets, reason: 'the animated hand owns a repaint boundary');
      expect(find.descendant(of: boundaries.first, matching: find.byKey(LiveGuideOverlay.tapPillKey)), findsNothing,
        reason: 'the boundary isolates the hand even from its own static pill');
      final boundary = t.renderObject<RenderRepaintBoundary>(boundaries.first); final hand = _overlay(t).hand;
      await t.pump(const Duration(milliseconds: 16)); final paints = <RenderObject>[]; var overlayBuilds = 0, builds = 0;
      final oldPaint = debugOnProfilePaint; final oldBuild = debugOnRebuildDirtyWidget; debugOnProfilePaint = paints.add;
      debugOnRebuildDirtyWidget = (element, builtOnce) { builds++; if (element.widget is LiveGuideOverlay) overlayBuilds++; };
      addTearDown(() { debugOnProfilePaint = oldPaint; debugOnRebuildDirtyWidget = oldBuild; });
      final signatures = _overlay(t).signatureChecks; final phases = <Offset>{}; for (var i = 0; i < 60; i++) {
        await t.pump(const Duration(milliseconds: 16)); phases.add(hand.tip); } debugOnProfilePaint = oldPaint;
      debugOnRebuildDirtyWidget = oldBuild; expect(phases.length, greaterThan(1), reason: 'positive control: the off-path hand animates');
      expect(paints, isNotEmpty, reason: 'positive control: the hand painted'); expect(builds, 0, reason: 'render transforms must not rebuild widgets');
      expect(overlayBuilds, 0, reason: 'hand ticks never rebuild the overlay'); bool under(RenderObject object, RenderObject root) {
        RenderObject? ancestor = object; while (ancestor != null && !identical(ancestor, root)) { ancestor = ancestor.parent; }
        return ancestor != null; } final overlayRoot = t.renderObject(find.byType(LiveGuideOverlay)); final pageRoot = app.runner.routes.page!.renderObject!;
      // paintChild reports cached layer composition too. Count actual content paints, excluding repaint-boundary nodes whose existing layer is merely composited.
      bool inHover(RenderObject object) { for (RenderObject? parent = object; parent != null; parent = parent.parent) {
          if (parent is RenderGuideUnit && parent.hover != null) return true; } return false; }
      final ripple = t.renderObject(find.byKey(LiveGuideOverlay.rippleKey)); final outside = paints.where((object) => !object.isRepaintBoundary &&
        (under(object, overlayRoot) || under(object, pageRoot)) && !under(object, boundary) && !under(object, ripple) && !inHover(object)).toList();
      expect(outside, isEmpty, reason: 'a hand tick repainted screen content: ${outside.take(6).map((o) => o.debugCreator).join("; ")}');
      expect(overlayBuilds, 0); expect(_overlay(t).signatureChecks, signatures, reason: 'hand ticks never walk the page');
      // WHY: owner round 5 item 3 (supersedes review R4): off path with a CHROME route back (here the back arrow), every content card dims, the one next to the route back too.
      // # catches: a neighbour exemption kept for tab-like route-back controls.
      final page = app.runner.routes.page!; final looks = GuideDimScope.controllerOf(page)!.looks!;
      final cards = [for (final u in r2Units(page)) if (u.element.widget is Section || u.element.widget is Surface) u] ..sort((a, b) => a.rect.top.compareTo(b.rect.top));
      final below = cards.where((u) => u.rect.top >= t.getRect(bar).bottom - 1).toList();
      expect(below, isNotEmpty, reason: 'the page has cards under the bar'); for (final card in cards) {
        expect(looks.lookOf(card.element), GuideUnitLook.dim, reason: 'every content card dims, also the one next to the route back'); }
      await t.tap(find.byKey(GuideStepCard.backToGuideKey)); await settleLiveGuide(t, frames: 18);
      expect(GuideNavigation.location(app.runner.routes.page!), GuideNode.activityOverview);
      expect(app.runner.activeRun!.currentStep!.id, 'start-card'); } finally { app.runner.exit(); await t.pumpWidget(const SizedBox()); app.dispose(); await t.pump(); } });
  // WHY: owner review R2: the guide is on History and the user went back to Today. One press must
  // return to Activity, where the guide points at History again.
  // # catches: a walk that leaves the user on Today, or a guide that rewinds past its step.
  testWidgets('R2: one Back to the guide press from Today reaches Activity', (t) async { final app = await pumpLiveGuideApp(t);
    try { await app.runner.start(r2Guide('log-past-workout'), band: null); await settleLiveGuide(t, frames: 18);
      await t.tapAt(_overlay(t).targetRect!.center); await settleLiveGuide(t, frames: 24);
      expect(app.runner.activeRun!.currentStep!.id, 'log-past'); app.navigator.pop(); await settleLiveGuide(t, frames: 18); await t.tapAt(t.getRect(r2Tab(0)).center);
      await settleLiveGuide(t, frames: 18); expect(app.runner.activeRun!.state, isA<GuideOffPath>());
      await t.tap(find.byKey(GuideStepCard.backToGuideKey)); await settleLiveGuide(t, frames: 30);
      expect(GuideNavigation.location(app.runner.routes.page!), GuideNode.activityOverview);
      expect(app.runner.activeRun!.state, isA<GuideAtStep>(), reason: 'one press, not two'); } finally { app.runner.exit();
      await t.pumpWidget(const SizedBox()); app.dispose(); await t.pump(); } });
  // WHY: Day strain's page exists before its future supplies How these are set.
  // # catches: the loading page flashing an off-path instruction.
  testWidgets('A: real Day strain stays on path while its data future is pending', (t) async { final repo = _DelayedStrain();
    final app = await pumpLiveGuideApp(t, repo: repo); try { await app.runner.start(r2Guide('heart-rate-zones'), band: null);
      await settleLiveGuide(t, frames: 18); await t.tapAt(_overlay(t).targetRect!.center); await settleLiveGuide(t, frames: 18);
      expect(repo.pending.isCompleted, isFalse); expect(app.runner.activeRun!.state, isA<GuideAtStep>());
      expect(app.runner.activeRun!.currentStep!.id, 'open-zones'); expect(find.byKey(GuideStepCard.offPathKey), findsNothing); } finally {
      repo.pending.complete(await GuideFakeRepo().getDayStrain('2026-11-14')); await settleLiveGuide(t, frames: 4); app.runner.exit();
      await t.pumpWidget(const SizedBox()); app.dispose(); await t.pump(); } }); } class _DelayedStrain extends GuideFakeRepo {
  final pending = Completer<Map<String, dynamic>>(); @override Future<Map<String, dynamic>> getDayStrain(String date) => pending.future; }
