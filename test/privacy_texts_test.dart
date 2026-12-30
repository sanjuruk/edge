// These texts say what leaves the phone, and when. Shorter wording once dropped
// some of it, so each fact is held here.
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/l10n/app_localizations_en.dart';

void main() {
  final l = AppLocalizationsEn();
  final facts = <String, List<String>>{
    l.reportDatabaseWarning: ['other health data', 'only if this is on', 'server deletes it after 14 days'],
    l.reportFullDatabaseWarning: ['whole health record', 'share yourself', 'never sent to our server'],
    l.reportEncryptedLine: ['title', 'description', 'install ID', 'share yourself is not encrypted'],
    l.reportIncludedNote: ['90 days', '30 days', '14 days'],
    l.dataExportLeftOut: ['Passwords', 'pairing keys', 'app lock', 'coach chats', 'stay on this phone'],
    l.dataExportFormatDbSub: ['Anyone with the file can read it'],
    l.coachLocalDataNote: ['questions and data', 'your own computer', 'cloud model'],
    l.coachCloudSentNote: ['questions', 'notes', 'sent to this endpoint'],
    l.coachChatgptDataNote: ['sent to OpenAI', 'model training'],
    l.aiBriefingJournalReasonsBody: ['yesterday’s entry', 'model’s host', 'Off'],
    l.aiBriefingNoModelBody: ['Nothing has been sent'],
    l.settingsCycleTrackingRowSubHealth: ['keeps your entries'],
  };
  for (final MapEntry(key: text, value: parts) in facts.entries) {
    test(text, () {
      for (final part in parts) {
        expect(text, contains(part));
      }
    });
  }
}
