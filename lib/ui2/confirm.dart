// "Are you sure?", "What time?" and "Which day?", each asked the way the phone
// asks it.

import 'package:flutter/cupertino.dart'
    show
        CupertinoDatePicker,
        CupertinoDatePickerMode,
        CupertinoDialogAction,
        CupertinoTextThemeData,
        CupertinoTheme,
        CupertinoThemeData;
import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../state/clock_format.dart' show use24HourClock;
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
  final apple = onApple(c);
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
      color: destructive ? p.on(C.red) : p.on(C.blue), fontWeight: FontWeight.w600);
  final noStyle = F.body.copyWith(color: p.ink2);
  final ok = await showAdaptiveDialog<bool>(
    context: c,
    animationStyle: sheetMotion(c),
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

/// Asks for a time of day: a wheel in a sheet on iPhone, Material's clock on
/// Android. Null when the person backs out.
Future<TimeOfDay?> pickTime(
  BuildContext c, {
  required TimeOfDay initialTime,
  String? helpText,
}) {
  if (!onApple(c)) {
    return showTimePicker(
        context: c, initialTime: initialTime, helpText: helpText);
  }
  var at = initialTime;
  return _pickSheet(
    c,
    title: helpText,
    value: () => at,
    child: (s) => SizedBox(
      height: 200,
      child: CupertinoTheme(
        data: CupertinoThemeData(
          brightness: Theme.of(s).brightness,
          textTheme: CupertinoTextThemeData(
              dateTimePickerTextStyle: F.n24.copyWith(color: P.of(s).ink)),
        ),
        child: CupertinoDatePicker(
          mode: CupertinoDatePickerMode.time,
          use24hFormat: use24HourClock,
          // A day without a clock change, so no time is skipped.
          initialDateTime:
              DateTime(2000, 1, 15, initialTime.hour, initialTime.minute),
          onDateTimeChanged: (d) => at = TimeOfDay.fromDateTime(d),
        ),
      ),
    ),
  );
}

/// Asks for a day: a month in a sheet on iPhone, Material's dialog on Android.
/// Null when the person backs out. [theme] recolors either one.
Future<DateTime?> pickDate(
  BuildContext c, {
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  SelectableDayPredicate? selectableDayPredicate,
  String? helpText,
  ThemeData Function(ThemeData)? theme,
}) {
  Widget themed(BuildContext d, Widget child) => theme == null
      ? child
      : Theme(data: theme(Theme.of(d)), child: child);
  if (!onApple(c)) {
    return showDatePicker(
      context: c,
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: lastDate,
      selectableDayPredicate: selectableDayPredicate,
      helpText: helpText,
      builder: (d, child) => themed(d, child!),
    );
  }
  var at = DateUtils.dateOnly(initialDate);
  return _pickSheet(
    c,
    title: helpText,
    value: () => at,
    child: (s) => themed(
      s,
      CalendarDatePicker(
        initialDate: at,
        firstDate: firstDate,
        lastDate: lastDate,
        selectableDayPredicate: selectableDayPredicate,
        onDateChanged: (d) => at = d,
      ),
    ),
  );
}

/// Cancel, [title] and Done over a picker. Done gives back [value].
Future<T?> _pickSheet<T>(
  BuildContext c, {
  String? title,
  required T Function() value,
  required Widget Function(BuildContext) child,
}) {
  final p = P.of(c);
  final l = AppLocalizations.of(c);
  return showModalBottomSheet<T>(
    context: c,
    isScrollControlled: true,
    sheetAnimationStyle: sheetMotion(c),
    backgroundColor: p.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(R.xxl)),
    ),
    builder: (s) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(S.x3),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            TextButton(
              onPressed: () => Navigator.of(s).pop(),
              child: Text(l?.actionCancel ?? 'Cancel',
                  style: F.body.copyWith(color: p.ink2)),
            ),
            Expanded(
              child: Text(title ?? '',
                  textAlign: TextAlign.center,
                  style: F.cap.copyWith(color: p.ink2)),
            ),
            TextButton(
              onPressed: () => Navigator.of(s).pop(value()),
              child: Text(l?.actionDone ?? 'Done',
                  style: F.body
                      .copyWith(color: p.on(C.blue), fontWeight: FontWeight.w600)),
            ),
          ]),
          child(s),
        ]),
      ),
    ),
  );
}
