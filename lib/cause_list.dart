import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'common.dart';
import 'online_case.dart';
import 'places.dart';

/// Finding a case's official number when nobody has it: the court's cause list for one day (Punjab case management)
/// is opened in the app, the user solves the site's math question, and the app reads the list, ranks the rows by
/// the parties' names, the case nature and the FIR, and the user picks their case. Its number and year go back to the form.

/// What the user knows about the case.
class CauseListQuery {
  CauseListQuery({required this.district, required this.courtExtId, required this.courtLabel, required this.date,
      this.partyA = '', this.partyB = '', this.nature = '', this.firNo = ''});
  final String district, courtExtId, courtLabel, date, partyA, partyB, nature, firNo; // date YYYY-MM-DD
}

/// The case number and year the user picked.
class CauseListPick {
  CauseListPick(this.caseNo, this.year, this.raw);
  final String caseNo, year, raw;
}

/// "1234/2025", "1234 of 2025", "Civil Suit 1234-2025" ... -> ('1234', '2025'). Empty when no number is seen.
(String, String) splitCaseNo(String s) {
  final m = RegExp(r'(\d{1,7})\s*(?:/|of|-|\\)\s*((?:19|20)\d{2})\b', caseSensitive: false).firstMatch(s);
  if (m != null) return (m[1]!, m[2]!);
  final n = RegExp(r'\b(\d{1,7})\b').firstMatch(s);
  return (n?[1] ?? '', '');
}

/// Puts the rows most like the user's case first. Names typed in Urdu cannot match English names on the site,
/// so English spellings of the parties help most.
void rankCauseList(List<PortalHit> hits, CauseListQuery q) {
  final words = [
    for (final w in '${q.partyA} ${q.partyB} ${q.nature}'.split(RegExp(r'[\s,./()-]+')))
      if (w.length >= 3 && !{'the', 'and', 'vs', 'versus', 'بنام', 'muhammad', 'محمد'}.contains(w.toLowerCase())) w
  ];
  for (final h in hits) {
    var s = 0;
    for (final w in words) {
      if (wordsFound(h.raw, w) > 0) s += 2;
    }
    if (q.firNo.isNotEmpty && placeNorm(h.raw).contains(placeNorm(q.firNo))) s += 4;
    final (no, _) = splitCaseNo(h.caseNo.isEmpty ? h.raw : h.caseNo);
    if (no.isNotEmpty) s += 1;
    h.score = s;
  }
  hits.sort((a, b) => b.score.compareTo(a.score));
}

class CauseListPage extends StatefulWidget {
  const CauseListPage({super.key, required this.q});
  final CauseListQuery q;
  @override
  State<CauseListPage> createState() => _CauseListPageState();
}

class _CauseListPageState extends State<CauseListPage> {
  late final WebViewController web;
  List<PortalHit> hits = [];
  String pageUrl = '', pageText = '';
  bool loading = true;

  /// Fills district, court and date of the cause list form on the site's home page, wherever its fields are.
  String get _prefill {
    final q = widget.q;
    final p = q.date.split('-'); // YYYY-MM-DD
    final dmy = p.length == 3 ? '${p[2]}-${p[1]}-${p[0]}' : q.date;
    return '''(function(){
  var names = ${jsonEncode(dsjDistrictNames(q.district))}, court = ${jsonEncode(q.courtExtId)};
  function pickDistrict(s) { if (!s) return; for (var i = 0; i < s.options.length; i++) {
    var o = s.options[i].text.toLowerCase().replace(/[^a-z]/g, '');
    if (o && names.indexOf(o) >= 0) { s.selectedIndex = i; s.dispatchEvent(new Event('change', {bubbles: true}));
      if (window.jQuery) { try { jQuery(s).trigger('change'); } catch (e) {} } return; } } }
  var d = document.getElementsByName('district')[0] || document.getElementById('district');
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
  if (t) { t.value = (t.type === 'date') ? ${jsonEncode(q.date)} : ${jsonEncode(dmy)}; t.dispatchEvent(new Event('input', {bubbles: true}));
    t.dispatchEvent(new Event('change', {bubbles: true})); }
  var cap = document.getElementsByName('confirmCaptchaCList')[0];
  if (cap) cap.scrollIntoView({block: 'center'});
})();''';
  }

  static const _read = '''(function(){
  var out = {url: location.href, text: (document.body ? document.body.innerText : '').slice(0, 40000), tables: []};
  document.querySelectorAll('table').forEach(function(t){ var rows = [];
    t.querySelectorAll('tr').forEach(function(tr){ var cells = [];
      tr.querySelectorAll('th,td').forEach(function(c){ cells.push((c.innerText || '').trim()); });
      if (cells.length) rows.push(cells); });
    if (rows.length) out.tables.push(rows.slice(0, 600)); });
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
    try {
      final page = Map<String, dynamic>.from(jsonDecode(msg));
      final h = readHits(page);
      rankCauseList(h, widget.q);
      setState(() {
        hits = h;
        pageUrl = '${page['url'] ?? ''}';
        pageText = '${page['text'] ?? ''}';
      });
    } catch (_) {}
  }

  Future<void> use(PortalHit h) async {
    var (no, year) = splitCaseNo(h.caseNo.isEmpty ? h.raw : h.caseNo);
    final noC = TextEditingController(text: no), yearC = TextEditingController(text: year);
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(t('کیا یہی آپ کا کیس ہے؟', 'Is this your case?')),
        content: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(h.raw, style: const TextStyle(fontSize: 12)),
            const Divider(),
            Text(t('ایپ نے یہ نمبر پڑھا ہے۔ غلط ہو تو یہیں ٹھیک کر دیں۔', 'The app read this number. Correct it here if it is wrong.'),
                style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
            Row(children: [
              Expanded(child: TextField(controller: noC, decoration: InputDecoration(labelText: t('کیس نمبر', 'Case number')))),
              const SizedBox(width: 8),
              SizedBox(width: 90, child: TextField(controller: yearC, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: t('سال', 'Year')))),
            ]),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('نہیں', 'No'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t('ہاں، یہی نمبر لگائیں', 'Yes, use this number'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    no = enDigits(noC.text.trim());
    year = enDigits(yearC.text.trim());
    if (no.isEmpty) return toast(context, t('کیس نمبر لکھیں', 'Enter the case number'));
    Navigator.pop(context, CauseListPick(no, year, h.raw));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('کاز لسٹ سے کیس نمبر', 'Case number from the cause list')), actions: [
          IconButton(tooltip: t('دوبارہ', 'Reload'), icon: const Icon(Icons.refresh), onPressed: () => web.loadRequest(Uri.parse(dsjHome))),
        ]),
        body: Column(children: [
          Container(
            width: double.infinity,
            color: Colors.amber.shade100,
            padding: const EdgeInsets.all(8),
            child: Text(
                t('ایپ نے ${widget.q.courtLabel} اور ${showDate(widget.q.date)} کی تاریخ بھرنے کی کوشش کی ہے۔ صفحے پر Cause List والا حصہ دیکھیں، جو خالی ہو وہ خود چنیں، حساب والا سوال حل کریں اور تلاش دبائیں۔ لسٹ آتے ہی ایپ آپ کے کیس سے ملتے جلتے کیس نیچے دکھائے گی۔',
                    'The app tried to fill in ${widget.q.courtLabel} and the date ${showDate(widget.q.date)}. On the page, use the Cause List part: pick anything left empty, solve the math question and press search. When the list comes, the app shows the cases most like yours below.'),
                style: const TextStyle(fontSize: 13)),
          ),
          if (loading) const LinearProgressIndicator(),
          Expanded(child: WebViewWidget(controller: web)),
          if (hits.isNotEmpty || pageText.isNotEmpty && Uri.parse(pageUrl).path.replaceAll('/', '').isNotEmpty)
            Container(
              constraints: const BoxConstraints(maxHeight: 300),
              decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, boxShadow: const [BoxShadow(blurRadius: 6, color: Colors.black26)]),
              child: ListView(padding: const EdgeInsets.all(8), shrinkWrap: true, children: [
                Row(children: [
                  Expanded(
                      child: Text(
                          hits.isEmpty
                              ? t('اس صفحے پر کوئی کیس نہیں پڑھا جا سکا', 'No case could be read on this page')
                              : t('ملتے جلتے پہلے، کل ${hits.length} کیس', 'Most alike first, ${hits.length} cases'),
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
                if (hits.isNotEmpty)
                  Text(t('فریقین کے نام انگریزی میں لکھے ہوں تو ملان زیادہ درست ہوتا ہے۔', 'Matching is best when the parties\' names are also written in English.'),
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
                for (final h in hits.take(40))
                  Card(
                    child: ListTile(
                      dense: true,
                      title: Text(h.raw.replaceAll('\n', '  ·  '), maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                      trailing: h.score > 1 ? const Icon(Icons.star, color: Colors.amber) : null,
                      onTap: () => use(h),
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
    helpText: t('کسی ایک پیشی کی تاریخ (پچھلی یا اگلی)', 'The date of one hearing (last or next)'),
  );
  if (d == null) return null;
  return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}
