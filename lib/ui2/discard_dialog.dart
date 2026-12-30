import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import 'confirm.dart';

/// The question asked before a back gesture throws typed input away. True only
/// when the user chose to discard.
Future<bool> confirmDiscard(BuildContext c, String title) => askFirst(
      c,
      title: title,
      yes: AppLocalizations.of(c)?.activityDiscard ?? 'Discard',
      destructive: true,
    );
