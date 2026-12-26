import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:workmanager/workmanager.dart';

import 'cause_list.dart';
import 'common.dart';
import 'models.dart';
import 'online_case.dart';
import 'store.dart';
import 'team_call.dart';

/// After a hearing date has passed, the app refreshes the case by itself from the case's own page on the Punjab
/// case management site (dsj.punjab.gov.pk/casedetail/...), the address the site gave when the user found the case.
/// That page opens without a captcha. Runs on the phone (the site opens only from Pakistan), at most once a day per
/// case and a few cases per run. If the page does not open, asks for a captcha or reads differently, nothing changes:
/// the old data stays and the yellow strip on the case still offers the manual check.
class AutoCheck {
  static Future<void>? _current;
  static const _perRun = 8;

  /// One run at a time; a second call waits for the running one.
  static Future<void> run() => _current ??= _run().whenComplete(() => _current = null);

  static Future<void> _run() async {
    if (kIsWeb || !onlineCheckOn) return;
    var changed = false;
    try {
      final s = Store.I;
      final td = today();
      final todo = <(String, String, String, String, String, String)>[]; // kind, row id, case no, page address, my next date, title
      bool due(String next) => next.isEmpty || next.compareTo(td) < 0;
      bool isPage(String u) => u.startsWith('${dsjHome}casedetail/');
      for (final c in s.cases) {
        if (c.lawyerId == s.diaryOwnerId && !c.closed && isPage(c.portalId) && due(c.next)) todo.add(('case', c.id, c.caseNo, c.portalId, c.next, c.title));
      }
      for (final f in s.myFollows()) {
        final u = '${s.officials[f.officialCaseId]?['portal_id'] ?? ''}';
        if (isPage(u) && due(f.next)) todo.add(('follow', f.id, f.caseNo, u, f.next, f.title));
      }
      var done = 0;
      for (final (kind, id, caseNo, url, myNext, title) in todo) {
        if (done >= _perRun) break;
        final key = 'autocheck_$id';
        if (s.prefs.getString(key) == td) continue;
        await s.prefs.setString(key, td);
        done++;
        try {
          final res = await http.get(Uri.parse(url), headers: {'User-Agent': 'Mozilla/5.0 (Linux; Android) CaseDiary'}).timeout(const Duration(seconds: 20));
          if (res.statusCode != 200) continue;
          final d = parseCaseDetail(htmlPage(res.body, url));
          if (d == null || d.caseNo.isEmpty) continue;
          if (!caseNo.startsWith('?') && caseNo.replaceAll(RegExp(r'[^0-9]'), '') != d.caseNo) continue;
          final name = title.isEmpty ? d.caseNo : title;
          // absence, ex-parte or dismissal for non-prosecution in the official record: a red warning, once
          final warn = officialWarningIn(d);
          if (warn.isEmpty) await s.prefs.remove('officialwarn_$id');
          if (warn.isNotEmpty) {
            await s.prefs.setString('officialwarn_$id', warn);
            if (s.prefs.getString('officialwarn_told_$id') != warn) {
              await s.prefs.setString('officialwarn_told_$id', warn);
              await notify(id.hashCode & 0x3fffffff, urgent: true,
                  title: t('⚠️ سرکاری ریکارڈ میں انتباہ: $name', '⚠️ Warning in the official record: $name'), body: warn);
              await reportUrgent(kind: 'warning', caseKind: kind, caseId: id, title: name, caseNo: d.caseNo, court: d.judge, text: warn, next: d.next);
            }
          }
          if (d.next.isEmpty || d.next == myNext) continue; // no new date on the site yet
          final last = d.hearings.lastOrNull;
          await s.caseFromPortal(kind, id,
              caseNo: d.caseNo, next: d.next, stage: d.stage, proc: last?.proceedings ?? '', judge: d.judge, portalId: url,
              raw: 'auto ${d.titleEn} ${d.caseNo} next ${d.next} ${d.stage}');
          changed = true;
          final close = unusuallyClose(d);
          if (close) {
            await reportUrgent(kind: 'soon', caseKind: kind, caseId: id, title: name, caseNo: d.caseNo, court: d.judge, text: d.stage, next: d.next);
          }
          await notify((id.hashCode + 1) & 0x3fffffff, urgent: close,
              title: close
                  ? t('⏰ بہت قریب پیشی: ${dayName(d.next)} ${showDate(d.next)}', '⏰ Hearing very soon: ${dayName(d.next)} ${showDate(d.next)}')
                  : t('نئی پیشی: ${dayName(d.next)} ${showDate(d.next)}', 'New hearing: ${dayName(d.next)} ${showDate(d.next)}'),
              body: [
                name,
                if (d.stage.isNotEmpty) d.stage,
                if (myNext.isNotEmpty && myNext.compareTo(d.next) != 0)
                  t('آپ کے پاس پہلے ${showDate(myNext)} لکھی تھی', 'You had ${showDate(myNext)} written before'),
                if (close) t('پچھلی پیشیوں کے مقابلے میں یہ تاریخ بہت جلد ہے۔', 'This date is much sooner than the earlier gaps between hearings.'),
              ].join('\n'));
        } catch (_) {
          // keep the old data; the manual check stays available
        }
      }
      // High Court cases: repeat the person's own cause list searches, once a day per case
      for (final (_, id, title) in [
        for (final c in s.cases) if (c.lawyerId == s.diaryOwnerId && !c.closed) ('case', c.id, c.title),
        for (final f in s.myFollows()) ('follow', f.id, f.title),
      ]) {
        if (LhcWatch.of(id).isEmpty || s.prefs.getString('lhccheck_$id') == td) continue;
        final r = await LhcWatch.check(id);
        if (r == null) continue; // the site did not answer or read differently: try again on the next run
        await s.prefs.setString('lhccheck_$id', td);
        if (r.isEmpty) {
          await s.prefs.remove('lhcfound_$id');
          continue;
        }
        await s.prefs.setString('lhcfound_$id', r);
        if (s.prefs.getString('lhcseen_$id') == r) continue;
        await s.prefs.setString('lhcseen_$id', r);
        await notify((id.hashCode + 2) & 0x3fffffff, urgent: true,
            title: t('⚖️ ہائی کورٹ: کیس کاز لسٹ میں آ گیا', '⚖️ High Court: your case is in the cause list'),
            body: t('$title\nپیشی قریب ہے، تاریخ اور عدالت دیکھ لیں۔', '$title\nA hearing is near: check the date and court.'));
      }
    } catch (_) {}
    if (changed) await Store.I.refresh();
    await TeamWatch.run(); // team phones also watch the cases of people with the call service
  }
}

/// Words in the official proceedings that mean the party was absent or the case was dismissed / decided ex-parte.
const _warnWords = [
  'non-prosecution', 'non prosecution', 'nonprosecution', 'dismissed', 'absent', 'ex-parte', 'ex parte', 'exparte',
  'in default', 'عدم پیروی', 'غیر حاضر', 'یکطرفہ', 'یک طرفہ', 'خارج',
];

/// The newest official hearings (and the status) that show absence or dismissal, as a short text; '' when none.
String officialWarningIn(CauseListPick d) {
  final recent = d.hearings.reversed.take(3).toList();
  final hits = <String>[];
  for (final h in recent) {
    final x = '${h.stage} ${h.proceedings}';
    if (_warnWords.any((w) => x.toLowerCase().contains(w))) hits.add('${showDate(h.date)}: ${x.trim()}');
  }
  if (_warnWords.any((w) => d.status.toLowerCase().contains(w))) hits.insert(0, d.status);
  return hits.join('\n');
}

/// The same check over a case's own hearing list (hearings read from the site earlier).
String officialWarningInHistory(List<Hearing> history) {
  final recent = history.where((h) => h.source == 'online').toList()..sort((a, b) => a.date.compareTo(b.date));
  final d = CauseListPick('', '', '')..hearings = recent;
  return officialWarningIn(d);
}

/// True when the new date comes much sooner than the case's usual gap between hearings.
bool unusuallyClose(CauseListPick d) {
  final dates = [for (final h in d.hearings) DateTime.tryParse(h.date)].whereType<DateTime>().toList()..sort();
  final next = DateTime.tryParse(d.next);
  if (next == null || dates.length < 3) return false;
  final gaps = [for (var i = 1; i < dates.length; i++) dates[i].difference(dates[i - 1]).inDays]..sort();
  final usual = gaps[gaps.length ~/ 2];
  final gap = next.difference(dates.last).inDays;
  return gap <= 7 && gap * 2 < usual;
}

final _notes = FlutterLocalNotificationsPlugin();
bool _notesReady = false;

/// A phone notification at once; urgent ones use a loud, high-priority channel.
Future<void> notify(int id, {required String title, required String body, bool urgent = false}) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  try {
    if (!_notesReady) {
      await _notes.initialize(settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
      _notesReady = true;
    }
    await _notes.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: urgent
            ? const AndroidNotificationDetails('official_urgent', 'Urgent case alerts',
                channelDescription: 'Hearings fixed very soon, absence or dismissal in the official record',
                importance: Importance.max, priority: Priority.max, category: AndroidNotificationCategory.alarm,
                styleInformation: BigTextStyleInformation(''))
            : const AndroidNotificationDetails('official_dates', 'New hearing dates',
                channelDescription: 'New hearing dates found on the official site', importance: Importance.high, priority: Priority.high,
                styleInformation: BigTextStyleInformation('')),
      ),
    );
  } catch (_) {}
}

// ---------------- in the background, while the app is closed ----------------

const _task = 'official-check';

/// Runs on Android's WorkManager a few times a day (Android decides the exact time; it needs the internet).
@pragma('vm:entry-point')
void backgroundDispatcher() {
  Workmanager().executeTask((task, input) async {
    try {
      WidgetsFlutterBinding.ensureInitialized();
      await Store.I.load(); // signs in from the saved session and refreshes, which starts the check
      await AutoCheck.run();
    } catch (_) {}
    return true;
  });
}

/// Starts the background check (once; Android keeps it across restarts).
Future<void> startBackgroundCheck() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  try {
    await Workmanager().initialize(backgroundDispatcher);
    await Workmanager().registerPeriodicTask(_task, _task,
        frequency: const Duration(hours: 6),
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep);
  } catch (e) {
    debugPrint('background check off: $e');
  }
}

String _text(String html) => html
    .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' ')
    .replaceAll(RegExp(r'<[^>]+>'), ' ')
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&amp;', '&')
    .replaceAll('&#39;', "'")
    .replaceAll('&quot;', '"')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// The same shape the in-app page reader gives (tables of cell texts, headings), from plain HTML.
Map<String, dynamic> htmlPage(String html, String url) {
  final body = html.replaceAll(RegExp(r'<script[\s\S]*?</script>', caseSensitive: false), '');
  final tables = <List<List<String>>>[];
  for (final t in RegExp(r'<table[\s\S]*?</table>', caseSensitive: false).allMatches(body)) {
    final rows = <List<String>>[];
    for (final tr in RegExp(r'<tr[\s\S]*?</tr>', caseSensitive: false).allMatches(t[0]!)) {
      final cells = [for (final c in RegExp(r'<t[hd][^>]*>([\s\S]*?)</t[hd]>', caseSensitive: false).allMatches(tr[0]!)) _text(c[1]!)];
      if (cells.isNotEmpty) rows.add(cells);
    }
    if (rows.isNotEmpty) tables.add(rows);
  }
  final heads = [for (final h in RegExp(r'<h[1-5][^>]*>([\s\S]*?)</h[1-5]>', caseSensitive: false).allMatches(body)) _text(h[1]!)]
    ..removeWhere((x) => x.isEmpty);
  return {'url': url, 'tables': tables, 'heads': heads, 'text': _text(body)};
}

/// The warning saved by the last check, or found in the case's own online hearings.
String officialWarningFor(String id, List<Hearing> history) {
  final saved = Store.I.prefs.getString('officialwarn_$id') ?? '';
  return saved.isNotEmpty ? saved : officialWarningInHistory(history);
}
