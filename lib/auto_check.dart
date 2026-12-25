import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'cause_list.dart';
import 'online_case.dart';
import 'store.dart';

/// After a hearing date has passed, the app refreshes the case by itself from the case's own page on the Punjab
/// case management site (dsj.punjab.gov.pk/casedetail/...), the address the site gave when the user found the case.
/// That page opens without a captcha. Runs on the phone (the site opens only from Pakistan), at most once a day per
/// case and a few cases per run. If the page does not open, asks for a captcha or reads differently, nothing changes:
/// the old data stays and the yellow strip on the case still offers the manual check.
class AutoCheck {
  static bool _running = false;
  static const _perRun = 8;

  static Future<void> run() async {
    if (kIsWeb || _running || !onlineCheckOn) return;
    _running = true;
    var changed = false;
    try {
      final s = Store.I;
      final td = today();
      final todo = <(String, String, String, String)>[]; // kind, row id, case no, page address
      bool due(String next) => next.isEmpty || next.compareTo(td) < 0;
      bool isPage(String u) => u.startsWith('${dsjHome}casedetail/');
      for (final c in s.cases) {
        if (c.lawyerId == s.diaryOwnerId && !c.closed && isPage(c.portalId) && due(c.next)) todo.add(('case', c.id, c.caseNo, c.portalId));
      }
      for (final f in s.myFollows()) {
        final u = '${s.officials[f.officialCaseId]?['portal_id'] ?? ''}';
        if (isPage(u) && due(f.next)) todo.add(('follow', f.id, f.caseNo, u));
      }
      var done = 0;
      for (final (kind, id, caseNo, url) in todo) {
        if (done >= _perRun) break;
        final key = 'autocheck_$id';
        if (s.prefs.getString(key) == td) continue;
        await s.prefs.setString(key, td);
        done++;
        try {
          final res = await http.get(Uri.parse(url), headers: {'User-Agent': 'Mozilla/5.0 (Linux; Android) CaseDiary'}).timeout(const Duration(seconds: 20));
          if (res.statusCode != 200) continue;
          final d = parseCaseDetail(htmlPage(res.body, url));
          if (d == null || d.caseNo.isEmpty || d.next.isEmpty) continue; // no new date on the site yet
          if (!caseNo.startsWith('?') && caseNo.replaceAll(RegExp(r'[^0-9]'), '') != d.caseNo) continue;
          final last = d.hearings.lastOrNull;
          await s.caseFromPortal(kind, id,
              caseNo: d.caseNo, next: d.next, stage: d.stage, proc: last?.proceedings ?? '', judge: d.judge, portalId: url,
              raw: 'auto ${d.titleEn} ${d.caseNo} next ${d.next} ${d.stage}');
          changed = true;
        } catch (_) {
          // keep the old data; the manual check stays available
        }
      }
    } finally {
      _running = false;
    }
    if (changed) await Store.I.refresh();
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
