// "Are you sure?", asked the way the phone asks it.

import 'package:flutter/cupertino.dart' show CupertinoDialogAction;
import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import 'theme.dart';

/// Asks [title] and is true only on the explicit yes: a tap outside, Back and
/// [no] all leave things as they were. An iOS alert on iPhone, a Material
/// dialog on Android.
///
/// [destructive] is for what cannot be taken back; it turns the yes red.
/// [note] is a second, quieter line under [body].
Future<bool> askFirst(
  BuildContext c, {
  required String title,
  String? body,
  String? note,
  required String yes,
  String? no,
  bool destructive = false,
}) async {
  final p = P.of(c);
  final keep = no ?? AppLocalizations.of(c)?.actionCancel ?? 'Cancel';
  final platform = Theme.of(c).platform;
  final apple =
      platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;
  // An iOS alert centers its text, which breaks up a list of several lines.
  final align = body != null && body.contains('\n') ? TextAlign.start : null;
  final content = [
    if (body != null)
      Text(body, textAlign: align, style: F.body.copyWith(color: p.ink2)),
    if (note != null)
      Padding(
        padding: EdgeInsets.only(top: body == null ? 0 : S.x3),
        child: Text(note, textAlign: align, style: F.cap.copyWith(color: p.ink3)),
      ),
  ];
  final yesStyle = F.body.copyWith(
      color: destructive ? p.on(C.red) : p.tint, fontWeight: FontWeight.w600);
  final noStyle = F.body.copyWith(color: p.ink2);
  final ok = await showAdaptiveDialog<bool>(
    context: c,
    barrierDismissible: true,
    builder: (d) {
      Widget action(String label, bool answer, TextStyle style) => apple
          ? CupertinoDialogAction(
              onPressed: () => Navigator.of(d).pop(answer),
              textStyle: style,
              child: Text(label),
            )
          : TextButton(
              onPressed: () => Navigator.of(d).pop(answer),
              child: Text(label, style: style),
            );
      return AlertDialog.adaptive(
        backgroundColor: p.card,
        scrollable: !apple,
        title: Text(title, style: F.head.copyWith(color: p.ink)),
        content: content.isEmpty
            ? null
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: apple && align == null
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.start,
                children: content,
              ),
        actions: [action(keep, false, noStyle), action(yes, true, yesStyle)],
      );
    },
  );
  return ok ?? false;
}
