import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'common.dart';
import 'models.dart';
import 'online_case.dart';
import 'places.dart';

/// Finding a case's official number when nobody has it (Punjab case management, dsj.punjab.gov.pk).
/// The court's cause list for one day opens in the app; the user solves the site's math question; the app reads the
/// list (Urdu: نمبر شمار، کیس نمبر، مرجوعہ تاریخ، عنوان، نوعیت, with stage rows between cases), ranks the rows by
/// institution date, case nature and parties' names, and the user picks their case. The app then opens that case's
/// own page on the site (the blue case number) and reads its number, institution date, category and proceeding
/// history. Nothing of other people's cases is stored: only the picked case goes back to the form.

/// What the user knows about the case.
class CauseListQuery {
  CauseListQuery({required this.district, required this.courtExtId, required this.courtLabel, required this.date,
      this.partyA = '', this.partyB = '', this.nature = '', this.firNo = '', this.instituted = ''});
  final String district, courtExtId, courtLabel, date, partyA, partyB, nature, firNo; // date YYYY-MM-DD
  final String instituted; // institution date the user typed, YYYY-MM-DD or ''
}

/// One case on the cause list.
class CauseRow {
  String serial = '', caseNo = '', link = '', instituted = '', title = '', nature = '', stage = '', raw = '';
  int score = 0;
}

/// What the app read about the picked case (from its own page when it opened, else from the list row).
class CauseListPick {
  CauseListPick(this.caseNo, this.year, this.raw);
  final String caseNo, year, raw;
  String instituted = '', nature = '', stage = '', next = '', status = '', titleEn = '', titleUr = '', judge = '', pageUrl = '';
  List<Hearing> hearings = []; // oldest first
}

/// "1234/2025", "1234 of 2025", "Civil Suit 1234-2025" ... -> ('1234', '2025'). Empty when no number is seen.
(String, String) splitCaseNo(String s) {
  final m = RegExp(r'(\d{1,7})\s*(?:/|of|-|\\)\s*((?:19|20)\d{2})\b', caseSensitive: false).firstMatch(s);
  if (m != null) return (m[1]!, m[2]!);
  final n = RegExp(r'\b(\d{1,12})\b').firstMatch(s);
  return (n?[1] ?? '', '');
}

String _iso(String s) {
  final d = datesIn(s);
  return d.isEmpty ? '' : d.first;
}

int _col(List<String> head, List<String> keys) {
  for (var i = 0; i < head.length; i++) {
    final h = head[i].toLowerCase();
    if (keys.any(h.contains)) return i;
  }
  return -1;
}

/// Reads a cause list page. Rows with a single cell between cases are the stage of the cases below them.
List<CauseRow> parseCauseList(Map<String, dynamic> page) {
  final out = <CauseRow>[];
  final tables = page['tables'] as List? ?? const [];
  final links = page['links'] as List? ?? const [];
  for (var ti = 0; ti < tables.length; ti++) {
    final rows = [for (final r in (tables[ti] as List)) [for (final c in (r as List)) '$c'.replaceAll(RegExp(r'\s+'), ' ').trim()]];
    final lk = ti < links.length ? [for (final l in (links[ti] as List)) '$l'] : <String>[];
    var hi = rows.indexWhere((r) => r.any((c) => c.contains('کیس نمبر') || c.toLowerCase().contains('case no')));
    if (hi < 0) continue;
    var head = rows[hi];
    var stage = '';
    for (var i = hi + 1; i < rows.length; i++) {
      final r = rows[i];
      final filled = r.where((c) => c.isNotEmpty).toList();
      if (filled.isEmpty) continue;
      if (r.any((c) => c.contains('کیس نمبر') || c.toLowerCase().contains('case no'))) {
        head = r; // a new section (for example the criminal list) repeats the header
        continue;
      }
      if (filled.length == 1 || r.length < head.length - 2) {
        final x = filled.join(' ');
        if (!x.contains('فہرست مقدمات')) stage = x;
        continue;
      }
      String at(int c) => c >= 0 && c < r.length ? r[c] : '';
      final row = CauseRow()
        ..serial = at(_col(head, ['نمبر شمار', 'sr']))
        ..caseNo = at(_col(head, ['کیس نمبر', 'case no']))
        ..instituted = _iso(at(_col(head, ['مرجوعہ', 'institut'])))
        ..title = at(_col(head, ['عنوان', 'title', 'parties']))
        ..nature = at(_col(head, ['نوعیت', 'nature', 'category']))
        ..stage = stage
        ..link = i < lk.length ? lk[i] : ''
        ..raw = [for (var c = 0; c < r.length; c++) if (r[c].isNotEmpty) r[c]].join(' · ');
      if (row.caseNo.isEmpty && row.title.isEmpty) continue;
      out.add(row);
    }
  }
  return out;
}

/// Reads a case's own page: title, number, institution date, category, status and the proceeding history.
CauseListPick? parseCaseDetail(Map<String, dynamic> page) {
  final tables = page['tables'] as List? ?? const [];
  String caseNo = '', inst = '', cat = '', status = '', judge = '';
  final hearings = <Hearing>[];
  for (final t in tables) {
    final rows = [for (final r in (t as List)) [for (final c in (r as List)) '$c'.replaceAll(RegExp(r'\s+'), ' ').trim()]];
    for (var i = 0; i < rows.length; i++) {
      final r = rows[i];
      final low = r.map((c) => c.toLowerCase()).toList();
      final ci = low.indexWhere((c) => c.startsWith('case no'));
      if (ci >= 0 && i + 1 < rows.length) {
        final v = rows[i + 1];
        String at(int c) => c >= 0 && c < v.length ? v[c] : '';
        caseNo = at(ci).replaceAll(RegExp(r'[^0-9]'), '');
        inst = _iso(at(low.indexWhere((c) => c.contains('institution'))));
        cat = at(low.indexWhere((c) => c.contains('category')));
        status = at(low.indexWhere((c) => c.contains('status')));
        continue;
      }
      final filled = r.where((c) => c.isNotEmpty).toList();
      if (filled.length == 1 && datesIn(filled.first).isEmpty && !filled.first.toLowerCase().contains('history')) {
        judge = filled.first; // the judge (with post and place) before their part of the history
        continue;
      }
      if (r.length >= 3 && RegExp(r'^\d+$').hasMatch(r[0])) {
        final d = _iso(r[1]);
        if (d.isNotEmpty) hearings.add(Hearing(date: d, stage: r[2], proceedings: r.length > 3 ? r[3] : '', judge: judge, source: 'online'));
      }
    }
  }
  if (caseNo.isEmpty && hearings.isEmpty) return null;
  hearings.sort((a, b) => a.date.compareTo(b.date));
  for (var i = 0; i + 1 < hearings.length; i++) {
    hearings[i].next = hearings[i + 1].date;
  }
  final today = DateTime.now().toIso8601String().substring(0, 10);
  final heads = [for (final h in (page['heads'] as List? ?? const [])) '$h'];
  final p = CauseListPick(caseNo, inst.length >= 4 ? inst.substring(0, 4) : '', '')
    ..instituted = inst
    ..nature = cat
    ..status = status
    ..titleEn = heads.where((h) => RegExp(r'\bvs\b', caseSensitive: false).hasMatch(h)).firstOrNull ?? ''
    ..titleUr = heads.where((h) => h.contains('بنام')).firstOrNull ?? ''
    ..pageUrl = '${page['url'] ?? ''}';
  final future = hearings.where((h) => h.date.compareTo(today) >= 0).toList();
  p.next = future.isEmpty ? '' : future.first.date;
  final latest = future.isNotEmpty ? future.first : hearings.lastOrNull;
  p.stage = latest?.stage ?? '';
  p.judge = latest?.judge ?? '';
  p.hearings = hearings.where((h) => h.date.compareTo(today) < 0).toList(); // hearings already held
  return p;
}

/// Common Pakistani names in English and Urdu, so names typed in one script can be found in the other.
const _names = {
  'muhammad': 'محمد', 'mohammad': 'محمد', 'muhammed': 'محمد', 'ahmad': 'احمد', 'ahmed': 'احمد', 'ali': 'علی', 'hassan': 'حسن',
  'hasan': 'حسن', 'hussain': 'حسین', 'husain': 'حسین', 'usman': 'عثمان', 'osman': 'عثمان', 'umar': 'عمر', 'umer': 'عمر',
  'omar': 'عمر', 'abu': 'ابو', 'bakar': 'بکر', 'nawaz': 'نواز', 'iqbal': 'اقبال', 'akbar': 'اکبر', 'asghar': 'اصغر', 'aslam': 'اسلم',
  'akram': 'اکرم', 'arshad': 'ارشد', 'irfan': 'عرفان', 'imran': 'عمران', 'kamran': 'کامران', 'khalid': 'خالد', 'saqib': 'ثاقب',
  'tariq': 'طارق', 'rashid': 'رشید', 'rasheed': 'رشید', 'hameed': 'حمید', 'hamid': 'حمید', 'majeed': 'مجید', 'saeed': 'سعید',
  'said': 'سعید', 'khan': 'خان', 'shah': 'شاہ', 'abdul': 'عبد', 'rehman': 'رحمان', 'rahman': 'رحمان', 'ghafoor': 'غفور',
  'ghulam': 'غلام', 'rasool': 'رسول', 'rasul': 'رسول', 'haider': 'حیدر', 'abbas': 'عباس', 'zafar': 'ظفر', 'yousaf': 'یوسف',
  'yousuf': 'یوسف', 'yusuf': 'یوسف', 'ibrahim': 'ابراہیم', 'ismail': 'اسماعیل', 'ishaq': 'اسحاق', 'ilyas': 'الیاس', 'younas': 'یونس',
  'yunus': 'یونس', 'bilal': 'بلال', 'faisal': 'فیصل', 'farhan': 'فرحان', 'fazal': 'فضل', 'khalil': 'خلیل', 'jamil': 'جمیل',
  'jameel': 'جمیل', 'shafiq': 'شفیق', 'rafiq': 'رفیق', 'sadiq': 'صادق', 'nazir': 'نذیر', 'bashir': 'بشیر', 'naseer': 'نصیر',
  'nasir': 'ناصر', 'zahid': 'زاہد', 'shahid': 'شاہد', 'sajid': 'ساجد', 'majid': 'ماجد', 'waheed': 'وحید', 'naveed': 'نوید',
  'javed': 'جاوید', 'pervaiz': 'پرویز', 'parvez': 'پرویز', 'hasnain': 'حسنین', 'zubair': 'زبیر', 'noor': 'نور', 'allah': 'اللہ',
  'ditta': 'دتہ', 'bibi': 'بی بی', 'fatima': 'فاطمہ', 'ayesha': 'عائشہ', 'zainab': 'زینب', 'maryam': 'مریم', 'sughra': 'صغریٰ',
  'kalsoom': 'کلثوم', 'nasreen': 'نسرین', 'parveen': 'پروین', 'shamim': 'شمیم', 'state': 'سرکار', 'sarkar': 'سرکار',
  'government': 'حکومت', 'punjab': 'پنجاب', 'wapda': 'واپڈا', 'bank': 'بینک',
};

/// The words of a name in both scripts where known.
List<String> nameWords(String s) => _nameWords(s);

List<String> _nameWords(String s) {
  final out = <String>[];
  for (final w in s.toLowerCase().split(RegExp(r'[\s,./()-]+'))) {
    if (w.length < 3 || {'the', 'and', 'vs', 'versus', 'بنام', 'others', 'etc', 'وغیرہ'}.contains(w)) continue;
    out.add(w);
    final u = _names[w];
    if (u != null) out.add(u);
  }
  return out;
}

/// Puts the rows most like the user's case first: institution date is the strongest sign, then nature and names.
void rankCauseList(List<CauseRow> rows, CauseListQuery q) {
  final names = {..._nameWords(q.partyA), ..._nameWords(q.partyB)}..removeWhere((w) => w == 'محمد' || w == 'muhammad');
  final nature = [for (final w in q.nature.split(RegExp(r'[\s,./()-]+'))) if (w.length >= 3) w];
  for (final r in rows) {
    var s = 0;
    if (q.instituted.isNotEmpty && r.instituted == q.instituted) s += 10;
    for (final w in names) {
      if (placeNorm(r.title).contains(placeNorm(w))) s += 3;
    }
    for (final w in nature) {
      if (wordsFound('${r.nature} ${r.title}', w) > 0) s += 1;
    }
    if (q.firNo.isNotEmpty && placeNorm(r.raw).contains(placeNorm(q.firNo))) s += 4;
    r.score = s;
  }
  rows.sort((a, b) => b.score.compareTo(a.score));
}

class CauseListPage extends StatefulWidget {
  const CauseListPage({super.key, required this.q});
  final CauseListQuery q;
  @override
  State<CauseListPage> createState() => _CauseListPageState();
}

class _CauseListPageState extends State<CauseListPage> {
  late final WebViewController web;
  List<CauseRow> rows = [];
  CauseRow? chosen; // the row the user picked; its own page is being opened
  String pageUrl = '', pageText = '';
  bool loading = true;
  late String day = widget.q.date; // the cause list day being looked at (the user can step day by day)

  /// Another working day (Sunday skipped); each new list needs the site's math question again.
  void _step(int dir) {
    var d = DateTime.parse(day).add(Duration(days: dir));
    if (d.weekday == DateTime.sunday) d = d.add(Duration(days: dir));
    setState(() {
      day = '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      rows = [];
      pageText = '';
      chosen = null;
    });
    web.loadRequest(Uri.parse(dsjHome));
  }

  /// Fills district, court and date of the cause list form on the site's home page, wherever its fields are.
  String get _prefill {
    final q = widget.q;
    final p = day.split('-'); // YYYY-MM-DD
    final dmy = p.length == 3 ? '${p[2]}-${p[1]}-${p[0]}' : day;
    return '''(function(){
  var names = ${jsonEncode(dsjDistrictNames(q.district))}, court = ${jsonEncode(q.courtExtId)};
  function pickDistrict(s) { if (!s) return; for (var i = 0; i < s.options.length; i++) {
    var o = s.options[i].text.toLowerCase().replace(/[^a-z]/g, '');
    if (o && names.indexOf(o) >= 0) { s.selectedIndex = i; s.dispatchEvent(new Event('change', {bubbles: true}));
      if (window.jQuery) { try { jQuery(s).trigger('change'); } catch (e) {} } return; } } }
  var d = document.getElementById('district_id') || document.getElementsByName('district_id')[0]
    || document.getElementsByName('district')[0] || document.getElementById('district');
  if (d && d.tagName === 'SELECT') pickDistrict(d);
  var tries = 0;
  (function setCourt(){
    var c = document.getElementsByName('clist_cid')[0] || document.getElementById('clist_cid');
    if (c && c.tagName === 'SELECT') { for (var i = 0; i < c.options.length; i++) {
      if (c.options[i].value === court) { c.selectedIndex = i; c.dispatchEvent(new Event('change', {bubbles: true}));
        if (window.jQuery) { try { jQuery(c).trigger('change'); } catch (e) {} } return; } } }
    if (++tries < 20) setTimeout(setCourt, 500);
  })();
  var t = document.getElementsByName('clist_dated')[0] || document.getElementById('clist_dated');
  if (t) { t.value = (t.type === 'date') ? ${jsonEncode(day)} : ${jsonEncode(dmy)}; t.dispatchEvent(new Event('input', {bubbles: true}));
    t.dispatchEvent(new Event('change', {bubbles: true})); }
  var cap = document.getElementsByName('confirmCaptchaCList')[0];
  if (cap) cap.scrollIntoView({block: 'center'});
})();''';
  }

  static const _read = '''(function(){
  var out = {url: location.href, text: (document.body ? document.body.innerText : '').slice(0, 40000), tables: [], links: [], heads: []};
  document.querySelectorAll('h1,h2,h3,h4,h5').forEach(function(h){ var x = (h.innerText || '').trim(); if (x) out.heads.push(x); });
  document.querySelectorAll('table').forEach(function(t){ var rows = [], links = [];
    t.querySelectorAll('tr').forEach(function(tr){ var cells = [], link = '';
      tr.querySelectorAll('th,td').forEach(function(c){ cells.push((c.innerText || '').trim());
        var a = c.querySelector('a[href]'); if (a && !link) link = a.href; });
      if (cells.length) { rows.push(cells); links.push(link); } });
    if (rows.length) { out.tables.push(rows.slice(0, 600)); out.links.push(links.slice(0, 600)); } });
  App.postMessage(JSON.stringify(out));
})();''';

  @override
  void initState() {
    super.initState();
    web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel('App', onMessageReceived: (m) => _got(m.message))
      ..setNavigationDelegate(NavigationDelegate(
        onPageStarted: (_) => mounted ? setState(() => loading = true) : null,
        onPageFinished: (url) async {
          if (!mounted) return;
          setState(() => loading = false);
          final home = Uri.parse(url).path.replaceAll('/', '').isEmpty;
          try {
            await web.runJavaScript(home ? _prefill : _read);
          } catch (_) {}
        },
        onNavigationRequest: (r) => r.url.startsWith(dsjHome) ? NavigationDecision.navigate : NavigationDecision.prevent,
      ))
      ..loadRequest(Uri.parse(dsjHome));
  }

  void _got(String msg) {
    Map<String, dynamic> page;
    try {
      page = Map<String, dynamic>.from(jsonDecode(msg));
    } catch (_) {
      return;
    }
    pageUrl = '${page['url'] ?? ''}';
    pageText = '${page['text'] ?? ''}';
    if (chosen != null) {
      final d = parseCaseDetail(page);
      if (d != null) return _done(d);
    }
    final list = parseCauseList(page);
    rankCauseList(list, widget.q);
    setState(() => rows = list);
  }

  /// The user picked a row: open the case's own page for the full details (same session, no new question).
  Future<void> pick(CauseRow r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(t('کیا یہی آپ کا کیس ہے؟', 'Is this your case?')),
        content: Text(r.raw),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('نہیں', 'No'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t('ہاں', 'Yes'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (r.link.startsWith(dsjHome)) {
      setState(() => chosen = r);
      await web.loadRequest(Uri.parse(r.link));
    } else {
      // no link to the case page: use what the list shows
      final (no, year) = splitCaseNo(r.caseNo);
      _done(CauseListPick(no, r.instituted.length >= 4 ? r.instituted.substring(0, 4) : year, r.raw)
        ..instituted = r.instituted
        ..nature = r.nature
        ..stage = r.stage
        ..next = day.compareTo(DateTime.now().toIso8601String().substring(0, 10)) >= 0 ? day : '');
    }
  }

  void _done(CauseListPick p) {
    if (!mounted) return;
    if (p.next.isEmpty && chosen != null && day.compareTo(DateTime.now().toIso8601String().substring(0, 10)) >= 0) {
      p.next = day;
    }
    if (p.stage.isEmpty) p.stage = chosen?.stage ?? '';
    Navigator.pop(context, p);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('کاز لسٹ سے کیس', 'Case from the cause list')), actions: [
          IconButton(tooltip: t('دوبارہ', 'Reload'), icon: const Icon(Icons.refresh), onPressed: () {
            chosen = null;
            web.loadRequest(Uri.parse(dsjHome));
          }),
        ]),
        body: Column(children: [
          Container(
            width: double.infinity,
            color: Colors.amber.shade100,
            padding: const EdgeInsets.all(8),
            child: Text(
                chosen != null
                    ? t('آپ کے کیس کا صفحہ کھل رہا ہے، ایپ اس کی تفصیل خود پڑھ لے گی۔', 'Your case\'s page is opening; the app reads its details itself.')
                    : t('ایپ نے ضلع، ${widget.q.courtLabel} اور ${showDate(day)} بھرنے کی کوشش کی ہے۔ کاز لسٹ والے حصے میں جو خالی ہو خود چنیں، حساب والا سوال حل کریں اور View دبائیں۔ لسٹ آتے ہی ایپ ملتے جلتے کیس نیچے دکھائے گی۔',
                        'The app tried to fill in the district, ${widget.q.courtLabel} and ${showDate(day)}. In the cause list part, pick anything left empty, solve the math question and press View. The app then shows the cases most like yours below.'),
                style: const TextStyle(fontSize: 13)),
          ),
          if (chosen == null)
            Row(children: [
              TextButton.icon(onPressed: () => _step(-1), icon: const Icon(Icons.chevron_left), label: Text(t('پچھلا دن', 'Day before'))),
              Expanded(child: Text('${dayName(day)} ${showDate(day)}', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold))),
              TextButton.icon(onPressed: () => _step(1), icon: const Icon(Icons.chevron_right), label: Text(t('اگلا دن', 'Day after'))),
            ]),
          if (loading) const LinearProgressIndicator(),
          Expanded(child: WebViewWidget(controller: web)),
          if (chosen == null && (rows.isNotEmpty || pageText.isNotEmpty && Uri.parse(pageUrl).path.replaceAll('/', '').isNotEmpty))
            Container(
              constraints: const BoxConstraints(maxHeight: 320),
              decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, boxShadow: const [BoxShadow(blurRadius: 6, color: Colors.black26)]),
              child: ListView(padding: const EdgeInsets.all(8), shrinkWrap: true, children: [
                Row(children: [
                  Expanded(
                      child: Text(
                          rows.isEmpty
                              ? t('اس صفحے پر کوئی کیس نہیں ملا۔ تاریخ یاد نہیں تو اوپر "اگلا دن" یا "پچھلا دن" دبائیں۔', 'No case on this page. If you are not sure of the date, press "Day after" or "Day before" above.')
                              : t('ملتے جلتے پہلے، کل ${rows.length} کیس', 'Most alike first, ${rows.length} cases'),
                          style: const TextStyle(fontWeight: FontWeight.bold))),
                  TextButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: '$pageUrl\n\n$pageText'));
                      if (context.mounted) toast(context, t('صفحے کی عبارت کاپی ہو گئی، ٹیم کو بھیج سکتے ہیں', 'Page text copied, you can send it to the team'));
                    },
                    icon: const Icon(Icons.copy, size: 16),
                    label: Text(t('ٹیم کے لیے کاپی', 'Copy for team')),
                  ),
                ]),
                for (final r in rows.take(60))
                  Card(
                    color: r.score >= 10 ? Colors.green.shade50 : null,
                    child: ListTile(
                      dense: true,
                      leading: r.score >= 3 ? Icon(Icons.star, color: r.score >= 10 ? Colors.green : Colors.amber) : null,
                      title: Text(r.title.isEmpty ? r.raw : r.title, style: const TextStyle(fontSize: 14)),
                      subtitle: Text([
                        if (r.caseNo.isNotEmpty) r.caseNo,
                        if (r.instituted.isNotEmpty) showDate(r.instituted),
                        if (r.nature.isNotEmpty) r.nature,
                        if (r.stage.isNotEmpty) r.stage,
                      ].join(' · '), style: const TextStyle(fontSize: 12)),
                      onTap: () => pick(r),
                    ),
                  ),
              ]),
            ),
        ]),
      );
}

/// Asks for one day the case was (or will be) on the court's list: the last or the next hearing.
Future<String?> pickCauseListDate(BuildContext context, String next) async {
  final now = DateTime.now();
  final init = DateTime.tryParse(next) ?? now;
  final d = await showDatePicker(
    context: context,
    initialDate: init.isAfter(now.add(const Duration(days: 60))) ? now : init,
    firstDate: now.subtract(const Duration(days: 730)),
    lastDate: now.add(const Duration(days: 60)),
    helpText: t('کسی ایک پیشی کی تاریخ (پچھلی یا اگلی)۔ یاد نہیں تو اندازے کی تاریخ چنیں، پھر دن بدل کر دیکھیں۔', 'One hearing date (last or next). Not sure? Pick a guess, then step day by day.'),
  );
  if (d == null) return null;
  return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

/// One field the official page gives, next to what the user had typed.
class FillItem {
  FillItem(this.label, this.found, this.mine);
  final String label, found, mine;
  bool get differs => mine.trim().isNotEmpty && placeNorm(mine) != placeNorm(found);
}

/// Shows what the app found. Returns null (cancel), 'all' (use the official values) or 'empty' (fill only empty fields).
Future<String?> confirmFill(BuildContext context, CauseListPick p, List<FillItem> items) => showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(t('سرکاری ویب سائٹ سے ملا', 'Found on the official site')),
        content: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            if (p.titleUr.isNotEmpty || p.titleEn.isNotEmpty)
              Text([p.titleUr, p.titleEn].where((x) => x.isNotEmpty).join('\n'), style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            for (final i in items.where((i) => i.found.isNotEmpty))
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${i.label}: ${i.found}'),
                  if (i.differs)
                    Text(t('آپ نے لکھا تھا: ${i.mine}', 'You had written: ${i.mine}'), style: TextStyle(color: Colors.orange.shade800, fontSize: 12)),
                ]),
              ),
            if (p.hearings.isNotEmpty)
              Text(t('پچھلی ${p.hearings.length} پیشیاں بھی تاریخ وار کیس میں لگ جائیں گی۔', 'The ${p.hearings.length} earlier hearings also go into the case history.'),
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: Text(t('واپس', 'Back'))),
          if (items.any((i) => i.differs && i.found.isNotEmpty))
            TextButton(onPressed: () => Navigator.pop(d, 'empty'), child: Text(t('صرف خالی خانے بھریں', 'Fill empty fields only'))),
          FilledButton(onPressed: () => Navigator.pop(d, 'all'), child: Text(t('سب بھر دیں', 'Fill all'))),
        ],
      ),
    );
