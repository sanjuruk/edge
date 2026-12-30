// "Are you sure?", "What time?", "Which day?" and dialogs with fields, each the
// way the phone asks.

import 'package:flutter/cupertino.dart'
    show
        CupertinoAlertDialog,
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

/// Opens a [FormDialog] the way the phone opens its own alerts.
///
/// Pass every controller the dialog's fields use as [fields]. The future ends
/// on the tap, but the dialog still builds its fields while it fades out, so
/// they are disposed here, once it is gone, and never by the caller.
Future<T?> showForm<T>(
  BuildContext c, {
  required WidgetBuilder builder,
  List<ChangeNotifier> fields = const [],
  bool barrierDismissible = true,
}) =>
    showAdaptiveDialog<T>(
      context: c,
      animationStyle: sheetMotion(c),
      barrierDismissible: barrierDismissible,
      builder: (_) => _FormFields(fields, builder),
    );

/// Disposes [fields] when the dialog leaves the tree.
class _FormFields extends StatefulWidget {
  const _FormFields(this.fields, this.builder);
  final List<ChangeNotifier> fields;
  final WidgetBuilder builder;

  @override
  State<_FormFields> createState() => _FormFieldsState();
}

class _FormFieldsState extends State<_FormFields> {
  @override
  void dispose() {
    for (final f in widget.fields) {
      f.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => widget.builder(c);
}

/// A dialog that holds fields: the phone's own alert around the same content.
/// Its [actions] are [FormAction]s.
class FormDialog extends StatelessWidget {
  const FormDialog({
    super.key,
    this.title,
    required this.content,
    this.actions = const [],
    this.scrollable = false,
  });

  final Widget? title;
  final Widget content;
  final List<Widget> actions;

  /// Android only; an iPhone alert always scrolls.
  final bool scrollable;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    if (!onApple(c)) {
      return AlertDialog(
        backgroundColor: p.card,
        scrollable: scrollable,
        titleTextStyle: F.head.copyWith(color: p.ink),
        title: title,
        content: content,
        actions: actions,
      );
    }
    final t = Theme.of(c);
    return CupertinoAlertDialog(
      title: title == null
          ? null
          : DefaultTextStyle.merge(
              style: F.head.copyWith(color: p.ink), child: title!),
      // The fields are Material's and need one above them.
      content: Theme(
        data: t.copyWith(
          inputDecorationTheme: t.inputDecorationTheme.copyWith(
            isDense: true,
            filled: true,
            fillColor: p.ink.withValues(alpha: 0.07),
            border: const OutlineInputBorder(
                borderRadius: R.rSm, borderSide: BorderSide.none),
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Padding(
            padding: const EdgeInsets.only(top: S.x3),
            child: DefaultTextStyle.merge(
                style: F.body.copyWith(color: p.ink2), child: content),
          ),
        ),
      ),
      actions: actions,
    );
  }
}

/// A button of a [FormDialog].
class FormAction extends StatelessWidget {
  const FormAction({super.key, required this.onPressed, required this.child});

  final VoidCallback? onPressed;
  final Widget child;

  @override
  Widget build(BuildContext c) => onApple(c)
      ? CupertinoDialogAction(
          onPressed: onPressed,
          textStyle: F.body.copyWith(color: P.of(c).on(C.blue)),
          child: child,
        )
      : TextButton(
          style: TextButton.styleFrom(foregroundColor: P.of(c).on(C.blue)),
          onPressed: onPressed,
          child: child,
        );
}
