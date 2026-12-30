import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/widgets.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

import 'app_localizations.dart';

bool _dateDataLoaded = false;

/// The dates of [code] as the phone's region writes them: the app's English on
/// a British phone says "Tue, 29 Dec", not "Tue, Dec 29". Only while the phone
/// speaks the app's language: a region says nothing about another one.
String regionalDateLocale(String code, Locale phone) {
  if (!_dateDataLoaded) {
    // The bundled local initializer installs symbols and patterns synchronously,
    // then returns an already-completed Future; it performs no I/O.
    unawaited(initializeDateFormatting());
    _dateDataLoaded = true;
  }
  final full = '${code}_${phone.countryCode}';
  if (phone.languageCode == code && DateFormat.localeExists(full)) return full;
  return DateFormat.localeExists(code) ? code : 'en';
}

/// Also works in standalone share cards without the app's localization loader.
String localizedDate(
  DateTime date,
  String code, {
  bool weekday = false,
  String? pattern,
  bool short = false,
}) {
  final locale = regionalDateLocale(code, PlatformDispatcher.instance.locale);
  if (pattern != null) return DateFormat(pattern, locale).format(date);
  if (short) return DateFormat.MMMd(locale).format(date);
  if (weekday) {
    final result = DateFormat.MMMEd(locale).format(date);
    return '${result[0].toUpperCase()}${result.substring(1)}';
  }
  return DateFormat.yMMMd(locale).format(date);
}

String displayDate(BuildContext context, DateTime date) => localizedDate(
  date,
  AppLocalizations.of(context)?.localeName ??
      Localizations.localeOf(context).languageCode,
);

String displayDay(String? day, AppLocalizations? l, {bool weekday = false}) {
  final date = day == null ? null : DateTime.tryParse(day);
  return date == null
      ? day ?? ''
      : localizedDate(date, l?.localeName ?? 'en', weekday: weekday);
}
