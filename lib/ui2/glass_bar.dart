// The iPhone's own tab bar, under the app's own rules.
//
// Flutter has no Liquid Glass, so on iOS 26 and later the bar is a real
// UITabBar in a platform view (ios/Runner/GlassTabBar.swift): the sliding
// highlight, dragging across the tabs and the answers to Reduce Transparency,
// Reduce Motion and large text come from the system. Everywhere else
// [GlassBar.available] is false and the shell draws its solid bar.

import 'dart:async';

import 'package:collection/collection.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

abstract final class GlassBar {
  static const viewType = 'edge/tab_bar';

  /// Whether this phone draws the glass bar. False until [probe] has answered.
  static bool get available => _available;
  static bool _available = false;

  /// Asks the phone once, before the first frame. Any failure means the solid bar.
  static Future<void> probe() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return;
    try {
      _available =
          await const MethodChannel(viewType).invokeMethod<bool>('isAvailable') ??
              false;
    } catch (_) {
      _available = false;
    }
  }
}

/// One tab of [GlassTabBar]. [symbol] is an SF Symbol that has a filled form.
class GlassTab {
  final String symbol;
  final String label;

  /// What a screen reader says for the dot, or null for no dot.
  final String? waiting;
  const GlassTab(this.symbol, this.label, {this.waiting});

  Map<String, Object?> get _args =>
      {'symbol': symbol, 'label': label, 'waiting': waiting};
}

/// The button beside the tabs that opens the coach, the same on every tab.
typedef ShellAsk = ({String label, VoidCallback onTap});

class GlassTabBar extends StatefulWidget {
  final List<GlassTab> tabs;
  final int selected;
  final ValueChanged<int> onTap;

  /// The round button beside the tabs, or null for none.
  final ShellAsk? ask;
  const GlassTabBar(
      {super.key,
      required this.tabs,
      required this.selected,
      required this.onTap,
      this.ask});

  /// The system bar's height above the home indicator.
  static const double height = 49;

  /// Room above the glass for the edge it paints outside itself, so a sheet
  /// covers all of it. The same number as in GlassTabBar.swift.
  static const double rim = 2;

  @override
  State<GlassTabBar> createState() => _GlassTabBarState();
}

class _GlassTabBarState extends State<GlassTabBar> {
  MethodChannel? _channel;
  Map<String, Object?> _sent = const {};

  Map<String, Object?> _args(BuildContext c) {
    final p = P.of(c);
    return {
      'items': [for (final t in widget.tabs) t._args],
      'selected': widget.selected,
      'dark': p.dark,
      'tint': p.ink.toARGB32(),
      'dot': p.fill(C.red).toARGB32(),
      'ask': widget.ask?.label,
    };
  }

  void _created(int id) {
    final channel = _channel = MethodChannel('${GlassBar.viewType}/$id');
    channel.setMethodCallHandler((call) async {
      if (!mounted) return;
      switch (call.method) {
        case 'select':
          widget.onTap(call.arguments as int);
        case 'ask':
          widget.ask?.onTap();
      }
    });
    // What changed while the view was being made.
    _push();
  }

  void _push() {
    final channel = _channel;
    if (channel == null) return;
    final args = _args(context);
    if (const DeepCollectionEquality().equals(args, _sent)) return;
    _sent = args;
    unawaited(channel.invokeMethod<void>('update', args));
  }

  @override
  void didUpdateWidget(GlassTabBar old) {
    super.didUpdateWidget(old);
    _push();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _push();
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => SizedBox(
        height: GlassTabBar.rim +
            GlassTabBar.height +
            MediaQuery.viewPaddingOf(c).bottom,
        child: UiKitView(
          viewType: GlassBar.viewType,
          creationParams: _args(c),
          creationParamsCodec: const StandardMessageCodec(),
          onPlatformViewCreated: _created,
          // The bar owns its touches, so a slow drag across it moves the
          // highlight rather than scrolling the page underneath.
          gestureRecognizers: {
            Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
          },
        ),
      );
}
