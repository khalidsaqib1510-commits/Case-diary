import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'common.dart';
import 'cause_list.dart';
import 'countries.dart';
import 'court_dir.dart';
import 'store.dart';

/// "Check online": the Punjab case management site opens inside the app. The person solves the site's own math
/// question and presses its Search button themselves; the app only fills in the district and number, then reads
/// the result page and shows the rows that look like this case. After the person confirms one, its date and
/// proceedings go to their case and to the shared official record (phase41). Nothing is solved automatically.
const dsjHome = 'https://dsj.punjab.gov.pk/';

/// Lahore High Court "Last Hearing Status" (all its benches). No captcha seen there (Irfan's phone, Dec 26 2026);
/// it can search by party name. Only the person's own case is looked up, one search at a time, by the person.
const lhcHome = 'https://data.lhc.gov.pk/case_management/last_hearing_status';
const lhcHost = 'https://data.lhc.gov.pk/';

bool isHighCourt(String courtType, String courtName) {
  final n = courtName.toLowerCase();
  return courtType == 'hc' || n.contains('high court') || n.contains('chief court') || courtName.contains('ہائی کورٹ') || n.contains('lhc');
}

/// An official court website where a person can look up their own case. The page opens inside the app; the person
/// searches themselves (and solves any captcha); the app only fills what it can and reads the result tables.
class Portal {
  const Portal(this.key, this.home, this.domain, this.ur, this.en);
  final String key, home, domain, ur, en;
  bool owns(String url) {
    final h = Uri.tryParse(url)?.host ?? '';
    return url.startsWith('https://') && (h == domain || h.endsWith('.$domain'));
  }
}

/// Addresses from the courts' own websites (checked Dec 2026). Pages whose result layout is unseen use the general
/// table reader and the "Copy for team" button.
const portals = <String, Portal>{
  'lhc': Portal('lhc', lhcHome, 'lhc.gov.pk', 'لاہور ہائی کورٹ', 'Lahore High Court'),
  'shc': Portal('shc', 'https://sindhhighcourt.gov.pk/causelist.php', 'sindhhighcourt.gov.pk', 'سندھ ہائی کورٹ', 'Sindh High Court'),
  'sindh_dc': Portal('sindh_dc', 'https://www.sindhhighcourt.gov.pk/cfmsdc_links_conn.php', 'sindhhighcourt.gov.pk', 'سندھ کی ضلعی عدالتیں', 'Sindh district courts'),
  'phc': Portal('phc', 'https://www.peshawarhighcourt.gov.pk/', 'peshawarhighcourt.gov.pk', 'پشاور ہائی کورٹ', 'Peshawar High Court'),
  'kp_dc': Portal('kp_dc', 'https://cfmisdcportal.peshawarhighcourt.gov.pk/public/case-search', 'peshawarhighcourt.gov.pk', 'خیبر پختونخوا کی ضلعی عدالتیں', 'KP district courts'),
  'bhc': Portal('bhc', 'https://portal.bhc.gov.pk/case-status/', 'bhc.gov.pk', 'بلوچستان ہائی کورٹ اور ضلعی عدالتیں', 'Balochistan High Court and district courts'),
  'ihc': Portal('ihc', 'https://mis.ihc.gov.pk/', 'ihc.gov.pk', 'اسلام آباد ہائی کورٹ', 'Islamabad High Court'),
  'isb_dc': Portal('isb_dc', 'https://mis.ihc.gov.pk/dcpanel/case', 'ihc.gov.pk', 'اسلام آباد کی ضلعی عدالتیں', 'Islamabad district courts'),
  'ajkhc': Portal('ajkhc', 'https://ajkhighcourt.gok.pk/', 'ajkhighcourt.gok.pk', 'آزاد کشمیر ہائی کورٹ', 'AJK High Court'),
  'gbcc': Portal('gbcc', 'https://gbcc.gov.pk/', 'gbcc.gov.pk', 'گلگت بلتستان چیف کورٹ', 'Gilgit-Baltistan Chief Court'),
  'sacgb': Portal('sacgb', 'https://sacgb.gov.pk/', 'sacgb.gov.pk', 'سپریم اپیلیٹ کورٹ گلگت بلتستان', 'Supreme Appellate Court GB'),
  'scp': Portal('scp', 'https://www.supremecourt.gov.pk/', 'supremecourt.gov.pk', 'سپریم کورٹ آف پاکستان', 'Supreme Court of Pakistan'),
};

/// Official sites outside Pakistan, for courts whose own entry in the country's court list has no address.
/// Each country keeps to its own sites; a case never opens another country's court site.
const countryPortals = <String, String>{
  'IN': 'https://services.ecourts.gov.in/ecourtindia_v6/',
  'NP': 'https://supremecourt.gov.np/',
  'MY': 'https://www.kehakiman.gov.my/',
  'SG': 'https://www.judiciary.gov.sg/hearing-list',
  'AE': 'https://www.moj.gov.ae/',
  'SA': 'https://najiz.sa/',
  'QA': 'https://www.sjc.gov.qa/',
  'KW': 'https://e.gov.kw/sites/kgoenglish/Pages/eServices/MOJ/SearchByCaseNo.aspx',
  'BH': 'https://www.bahrain.bh/wps/portal/en/BNP/HereInBahrain/CourtsAndCases',
  'OM': 'https://www.mjla.gov.om/',
};

/// The site behind a portal key: a Pakistani portal, or 'x:<address>' for another country's official court site.
Portal? portalByKey(String key) {
  if (!key.startsWith('x:')) return portals[key];
  final home = key.substring(2);
  final host = Uri.tryParse(home)?.host ?? '';
  if (!home.startsWith('https://') || host.isEmpty) return null;
  final parts = host.split('.');
  // allow the whole official domain (www.dc.gov.ae -> dc.gov.ae), never a bare public suffix
  final domain = parts.length > 3 && parts.first == 'www' ? parts.skip(1).join('.') : host.startsWith('www.') ? host.substring(4) : host;
  return Portal(key, home, domain, 'سرکاری عدالتی ویب سائٹ', 'official court website');
}

/// Which official site a case is looked up on: '' = Punjab district courts (dsj), null = no public search known.
/// Outside Pakistan: the court's own site from the country's court list, else the country's main court site.
String? portalFor({required String courtType, required String courtName, required String province, required String district, String? country}) {
  final cc = country ?? activeCountry.code;
  if (cc != 'PK') {
    final c = countryOf(cc);
    if (c.code != cc) return null;
    final own = c.courts.where((x) => x.key == courtType && x.url.startsWith('https://')).map((x) => x.url).firstOrNull;
    final url = own ?? countryPortals[cc];
    return url == null ? null : 'x:$url';
  }
  final n = '$courtName $district'.toLowerCase();
  bool has(List<String> w) => w.any((x) => n.contains(x) || '$courtName $district'.contains(x));
  if (courtType == 'sc' || has(['supreme court of pakistan', 'سپریم کورٹ آف پاکستان'])) return 'scp';
  if (has(['supreme appellate'])) return 'sacgb';
  if (has(['chief court'])) return 'gbcc';
  final guess = has(['sindh', 'karachi', 'سندھ']) ? 'sindh' : has(['peshawar', 'khyber', 'پشاور']) ? 'kp' : has(['balochistan', 'quetta', 'بلوچستان'])
          ? 'balochistan' : has(['islamabad', 'اسلام آباد']) ? 'isb' : has(['azad', 'ajk', 'muzaffarabad', 'کشمیر']) ? 'ajk'
          : has(['gilgit', 'گلگت', 'skardu', 'سکردو']) ? 'gb' : '';
  // a lawyer's case says 'punjab' by default: a place name of another region wins over that default
  final p = province.isEmpty || province == 'punjab' && guess.isNotEmpty ? (guess.isEmpty ? 'punjab' : guess) : province;
  final hc = isHighCourt(courtType, courtName) || courtType == 'hc';
  return switch (p) {
    'punjab' => hc ? 'lhc' : '',
    'sindh' => hc ? 'shc' : 'sindh_dc',
    'kp' => hc ? 'phc' : 'kp_dc',
    'balochistan' => 'bhc',
    'isb' => hc ? 'ihc' : 'isb_dc',
    'ajk' => hc ? 'ajkhc' : null,
    'gb' => hc ? 'gbcc' : null,
    _ => null,
  };
}

/// The LHC seat for a court name or district: Principal Seat (Lahore) or a bench city.
String lhcBench(String courtName, String district) {
  final s = '$courtName $district'.toLowerCase();
  for (final b in const {'multan': ['multan', 'ملتان'], 'bahawalpur': ['bahawalpur', 'بہاولپور'], 'rawalpindi': ['rawalpindi', 'راولپنڈی'],
    'dera ghazi': ['ghazi', 'd.g', 'dg khan', 'ڈیرہ غازی'], 'sargodha': ['sargodha', 'سرگودھا'], 'gujranwala': ['gujranwala', 'گوجرانوالہ'],
    'faisalabad': ['faisalabad', 'فیصل آباد']}.entries) {
    if (b.value.any((w) => s.contains(w) || '$courtName $district'.contains(w))) return b.key;
  }
  return 'principal';
}

/// District names on the case management site that differ from the app's (lower case, letters only).
const _dsjAliases = <String, List<String>>{
  'Dera Ghazi Khan': ['dgkhan', 'deraghazikhan'],
  'Mandi Bahauddin': ['mbdin', 'mandibahauddin'],
  'Rahim Yar Khan': ['rykhan', 'rahimyarkhan'],
  'Toba Tek Singh': ['ttsingh', 'tobateksingh'],
};

class OnlineCaseQuery {
  OnlineCaseQuery({required this.kind, required this.rowId, this.district = '', this.caseNo = '', this.caseYear = '',
      this.firNo = '', this.firYear = '', this.title = '', this.nature = '', this.judge = '', this.portalUrl = '', this.portal = ''});
  final String portal; // key in [portals]; '' = Punjab district courts (dsj)
  final String kind, rowId, district, caseNo, caseYear, firNo, firYear, title, nature, judge;
  final String portalUrl; // the official page this case was found on last time: tried first
}

/// One row of the result page, read into the fields the app needs.
class PortalHit {
  PortalHit(this.cells, this.raw);
  final Map<String, String> cells; // column title (or key) -> value
  final String raw;
  String caseNo = '', title = '', next = '', stage = '', proc = '', judge = '';
  int score = 0;
}

String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\u0600-\u06ff]'), '');

const _months = {'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6, 'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12};

/// Every date written in a text, as YYYY-MM-DD (DD-MM-YYYY, DD/MM/YYYY, DD.MM.YYYY, 02-Jan-2027, 2027-01-02).
List<String> datesIn(String s) {
  final out = <String>[];
  String two(int n) => n.toString().padLeft(2, '0');
  void add(int y, int m, int d) {
    if (y < 100) y += 2000;
    if (m < 1 || m > 12 || d < 1 || d > 31 || y < 1990 || y > 2100) return;
    out.add('$y-${two(m)}-${two(d)}');
  }

  for (final m in RegExp(r'\b(\d{4})-(\d{1,2})-(\d{1,2})\b').allMatches(s)) {
    add(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  }
  for (final m in RegExp(r'\b(\d{1,2})[-/.](\d{1,2})[-/.](\d{4}|\d{2})\b').allMatches(s)) {
    add(int.parse(m[3]!), int.parse(m[2]!), int.parse(m[1]!));
  }
  for (final m in RegExp(r'\b(\d{1,2})[-\s/]([A-Za-z]{3})[A-Za-z]*[-\s/,]+(\d{4})\b').allMatches(s)) {
    final mo = _months[m[2]!.toLowerCase()];
    if (mo != null) add(int.parse(m[3]!), mo, int.parse(m[1]!));
  }
  return out;
}

String _pick(Map<String, String> cells, List<String> keys) {
  for (final e in cells.entries) {
    final k = e.key.toLowerCase();
    if (keys.any(k.contains) && e.value.trim().isNotEmpty) return e.value.trim();
  }
  return '';
}

void _fill(PortalHit h) {
  final c = h.cells;
  h.caseNo = _pick(c, ['case no', 'case number', 'case #', 'case_no', 'caseno', 'case']);
  h.title = _pick(c, ['title', 'parties', 'party']);
  h.stage = _pick(c, ['purpose', 'stage', 'status', 'nature']);
  h.proc = _pick(c, ['proceeding', 'order', 'remarks', 'short order', 'last']);
  h.judge = _pick(c, ['judge', 'presiding', 'court']);
  final nextText = _pick(c, ['next date', 'next hearing', 'next', 'date of hearing', 'hearing date', 'adjourn']);
  final today = DateTime.now().toIso8601String().substring(0, 10);
  final d = datesIn(nextText);
  if (d.isNotEmpty) {
    h.next = d.first;
  } else {
    final all = datesIn(h.raw)..sort();
    h.next = all.where((x) => x.compareTo(today) >= 0).firstOrNull ?? '';
  }
}

/// Reads the tables of a result page into hits. A two-column table is one case's details (key: value).
List<PortalHit> readHits(Map<String, dynamic> page) {
  final hits = <PortalHit>[];
  for (final t in (page['tables'] as List? ?? const [])) {
    final rows = [for (final r in (t as List)) [for (final c in (r as List)) '$c'.replaceAll(RegExp(r'\s+'), ' ').trim()]];
    if (rows.isEmpty) continue;
    if (rows.every((r) => r.length == 2) && rows.length >= 3) {
      final cells = {for (final r in rows) r[0]: r[1]};
      hits.add(PortalHit(cells, rows.map((r) => '${r[0]}: ${r[1]}').join('\n'))..let(_fill));
      continue;
    }
    final head = rows.first;
    for (final r in rows.skip(1)) {
      if (r.every((x) => x.isEmpty)) continue;
      final cells = {for (var i = 0; i < r.length; i++) (i < head.length && head[i].isNotEmpty ? head[i] : 'col${i + 1}'): r[i]};
      hits.add(PortalHit(cells, [for (final e in cells.entries) '${e.key}: ${e.value}'].join('\n'))..let(_fill));
    }
  }
  if (hits.isEmpty) {
    final text = '${page['text'] ?? ''}';
    if (datesIn(text).isNotEmpty) {
      final cells = <String, String>{};
      for (final line in text.split('\n')) {
        final i = line.indexOf(':');
        if (i > 0 && i < 40) cells[line.substring(0, i).trim()] = line.substring(i + 1).trim();
      }
      hits.add(PortalHit(cells, text.length > 1500 ? text.substring(0, 1500) : text)..let(_fill));
    }
  }
  return hits;
}

extension<T> on T {
  T let(void Function(T) f) {
    f(this);
    return this;
  }
}

void rank(List<PortalHit> hits, OnlineCaseQuery q) {
  final no = _norm(q.caseNo);
  final words = [
    for (final w in '${q.title} ${q.nature} ${q.judge}'.toLowerCase().split(RegExp(r'[\s,./()-]+')))
      if (w.length >= 3 && !{'the', 'and', 'vs', 'versus', 'بنام'}.contains(w)) w
  ];
  for (final h in hits) {
    final raw = h.raw.toLowerCase();
    var s = 0;
    if (no.isNotEmpty && _norm(h.caseNo.isEmpty ? h.raw : h.caseNo).contains(no)) s += 6;
    if (q.caseYear.isNotEmpty && raw.contains(q.caseYear)) s += 2;
    if (q.firNo.isNotEmpty && _norm(h.raw).contains(_norm(q.firNo))) s += 3;
    for (final w in words) {
      if (raw.contains(w)) s += 1;
    }
    if (h.next.isNotEmpty) s += 1;
    h.score = s;
  }
  hits.sort((a, b) => b.score.compareTo(a.score));
}

class OnlineCasePage extends StatefulWidget {
  const OnlineCasePage({super.key, required this.q});
  final OnlineCaseQuery q;
  @override
  State<OnlineCasePage> createState() => _OnlineCasePageState();
}

class _OnlineCasePageState extends State<OnlineCasePage> {
  late final WebViewController web;
  List<PortalHit> hits = [];
  String pageUrl = '', pageText = '';
  bool loading = true, slow = false;
  Timer? _slowTimer;

  void _started() {
    _slowTimer?.cancel();
    _slowTimer = Timer(const Duration(seconds: 40), () {
      if (mounted && loading) setState(() => slow = true);
    });
  }

  @override
  void dispose() {
    _slowTimer?.cancel();
    super.dispose();
  }

  bool get _none => widget.q.portal == 'none'; // no public online search known for this court's region
  Portal? get _site => portalByKey(widget.q.portal) ?? (widget.q.portalUrl.startsWith(lhcHost) ? portals['lhc'] : null);
  bool get _lhc => _site?.key == 'lhc';
  bool get _other => _site != null && !_lhc; // another official site: general fill and reader
  String get _home => _site?.home ?? dsjHome;

  /// Other official sites: fill any box whose name says case number / year, nothing else.
  String get _genericPrefill {
    final q = widget.q;
    final no = q.caseNo.startsWith('?') ? '' : q.caseNo;
    return '''(function(){
  function setv(words, v) { if (!v) return; var el = Array.prototype.find.call(document.querySelectorAll('input'), function(e){
    var k = ((e.name || '') + ' ' + (e.id || '') + ' ' + (e.placeholder || '')).toLowerCase();
    return (e.type === 'text' || e.type === 'number' || e.type === '') && words.some(function(w){ return k.indexOf(w) >= 0; }) && !e.value; });
    if (el) { el.value = v; el.dispatchEvent(new Event('input', {bubbles: true})); } }
  setv(['case_no', 'caseno', 'case no', 'casenumber', 'case_number'], ${jsonEncode(no.replaceAll(RegExp(r'/\d{4}$'), ''))});
  setv(['year'], ${jsonEncode(q.caseYear)});
})();''';
  }

  /// First party's name, in English letters only (the LHC site is in English).
  String get _party {
    final t = widget.q.title.split(RegExp(r'\s+(vs\.?|v\.?|versus|بنام)\s+', caseSensitive: false)).first.trim();
    return RegExp(r'^[A-Za-z .\-]{3,}$').hasMatch(t) ? t : '';
  }

  String get _lhcPrefill {
    final q = widget.q;
    final no = q.caseNo.startsWith('?') ? '' : q.caseNo;
    return '''(function(){
  var bench = ${jsonEncode(lhcBench(q.judge, q.district))};
  document.querySelectorAll('select').forEach(function(s){
    var opts = Array.prototype.map.call(s.options, function(o){ return o.text.toLowerCase(); });
    if (!opts.some(function(o){ return o.indexOf('principal') >= 0 || o.indexOf('bench') >= 0; })) return;
    for (var i = 0; i < opts.length; i++) { if (opts[i].indexOf(bench) >= 0) { if (s.selectedIndex !== i) { s.selectedIndex = i;
      s.dispatchEvent(new Event('change', {bubbles: true})); if (window.jQuery) { try { jQuery(s).trigger('change'); } catch (e) {} } } break; } }
  });
  var inputs = Array.prototype.filter.call(document.querySelectorAll('input'), function(e){
    return (e.type === 'text' || e.type === '' || e.type === 'search') && e.offsetParent !== null; });
  function find(words, idx) { for (var i = 0; i < inputs.length; i++) { var k = ((inputs[i].name || '') + ' ' + (inputs[i].id || '')).toLowerCase();
    if (words.some(function(w){ return k.indexOf(w) >= 0; })) return inputs[i]; } return inputs[idx]; }
  function setv(e, v) { if (e && v && !e.value) { e.value = v; e.dispatchEvent(new Event('input', {bubbles: true})); } }
  var no = ${jsonEncode(no)}, party = ${jsonEncode(_party)};
  setv(find(['case'], 0), no);
  if (!no) setv(find(['part'], 2), party);
})();''';
  }

  List<String> get _names {
    var d = widget.q.district.trim();
    d = newDistrictParent[d] ?? d; // the site lists the newer districts under the older one
    return {_norm(d).replaceAll(RegExp(r'[0-9]'), ''), ...?_dsjAliases[d]}.toList();
  }

  String get _prefill {
    final q = widget.q;
    String js(String s) => jsonEncode(s);
    return '''(function(){
  var names = ${jsonEncode(_names)};
  var s = document.getElementById('district_id');
  if (s) { for (var i = 0; i < s.options.length; i++) {
    var o = s.options[i].text.toLowerCase().replace(/[^a-z]/g, '');
    if (o && names.indexOf(o) >= 0) { s.selectedIndex = i; s.dispatchEvent(new Event('change', {bubbles: true}));
      if (window.jQuery) { try { jQuery(s).trigger('change'); } catch (e) {} } break; } } }
  function setv(n, v) { var e = document.getElementsByName(n)[0] || document.getElementById(n);
    if (e && v) { e.value = v; e.dispatchEvent(new Event('input', {bubbles: true})); } }
  setv('case_no', ${js(q.caseNo.startsWith('?') ? '' : q.caseNo)}); setv('fir_no', ${js(q.firNo)}); setv('fir_year', ${js(q.firYear)});
  // the site needs an FIR number once a police station is chosen: keep the station empty for a case number search
  var noFir = ${js(q.firNo)} === '';
  var ps = 0;
  (function clearStation(){
    var p = document.getElementById('policestation_id') || document.getElementsByName('policestation_id')[0];
    if (noFir && p && p.tagName === 'SELECT' && p.options.length > 1) {
      for (var i = 0; i < p.options.length; i++) { var v = p.options[i].value;
        if (v === '' || v === '0') { p.selectedIndex = i; p.dispatchEvent(new Event('change', {bubbles: true}));
          if (window.jQuery) { try { jQuery(p).trigger('change'); } catch (e) {} } break; } }
      var f = document.getElementsByName('fir_no')[0]; if (f) { f.classList.remove('is-invalid'); }
    }
    if (++ps < 12) setTimeout(clearStation, 500);
  })();
  var c = document.getElementsByName('confirmCaptcha')[0];
  if (c) { c.scrollIntoView({block: 'center'}); }
})();''';
  }

  /// On an LHC cause list form: when the person presses Submit, tell the app what was searched (address, method and
  /// the form's fields), so the app can repeat this same search for this case once a day.
  static const _lhcHook = '''(function(){
  if (location.pathname.indexOf('cause') < 0) return;
  document.querySelectorAll('form').forEach(function(f){
    if (f.__cd) return; f.__cd = 1;
    f.addEventListener('submit', function(){
      var fields = [];
      try { new FormData(f).forEach(function(v, k){ if (typeof v === 'string') fields.push([k, v]); }); } catch (e) {}
      var hasCase = fields.some(function(p){ return /case|part/i.test(p[0]) && p[1].trim(); });
      if (hasCase) App.postMessage(JSON.stringify({recipe: {action: f.action || location.href, method: (f.method || 'get').toLowerCase(), fields: fields, page: location.pathname}}));
    }, true);
  });
})();''';

  /// A cause list search that went by GET: its address alone repeats it.
  void _maybeKeepGet(String url) {
    final u = Uri.tryParse(url);
    if (u == null || !u.path.contains('cause') || u.query.isEmpty) return;
    if (!u.queryParameters.entries.any((e) => RegExp('case|part', caseSensitive: false).hasMatch(e.key) && e.value.trim().isNotEmpty)) return;
    _keep({'action': url, 'method': 'get', 'fields': <List<String>>[], 'page': u.path});
  }

  Future<void> _keep(Map<String, dynamic> r) async {
    if (widget.q.rowId.isEmpty || widget.q.kind == 'watch') return;
    final added = await LhcWatch.keep(widget.q.rowId, r);
    if (added && mounted) {
      setState(() => lhcNote = t('ایپ یہی تلاش اس کیس کے لیے روزانہ خود دہرائے گی، اور جیسے ہی کیس فہرست میں آئے گا آپ کو اطلاع دے گی۔',
          'The app will repeat this same search for this case every day and tell you as soon as the case appears in the list.'));
    }
  }

  static const _read = '''(function(){
  var out = {url: location.href, text: (document.body ? document.body.innerText : '').slice(0, 20000), tables: []};
  document.querySelectorAll('table').forEach(function(t){ var rows = [];
    t.querySelectorAll('tr').forEach(function(tr){ var cells = [];
      tr.querySelectorAll('th,td').forEach(function(c){ cells.push((c.innerText || '').trim()); });
      if (cells.length) rows.push(cells); });
    if (rows.length) out.tables.push(rows.slice(0, 200)); });
  App.postMessage(JSON.stringify(out));
})();''';

  @override
  void initState() {
    super.initState();
    web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel('App', onMessageReceived: (m) => _got(m.message))
      ..setNavigationDelegate(NavigationDelegate(
        onPageStarted: (_) {
          if (!mounted) return;
          setState(() => (loading = true, slow = false));
          _started();
        },
        onPageFinished: (url) async {
          if (!mounted) return;
          _slowTimer?.cancel();
          setState(() => (loading = false, slow = false));
          final home = Uri.parse(url).path.replaceAll('/', '').isEmpty;
          try {
            if (_other) {
              await web.runJavaScript(_genericPrefill);
              await web.runJavaScript(_read);
            } else if (_lhc) {
              // the result may come on the same address as the form: fill the form, and read whatever table is there
              await web.runJavaScript(_lhcPrefill);
              await web.runJavaScript(_lhcHook);
              await web.runJavaScript(_read);
              _maybeKeepGet(url);
            } else {
              await web.runJavaScript(home ? _prefill : _read);
            }
          } catch (_) {}
        },
        // stay on the official site
        onNavigationRequest: (r) => (_site != null ? _site!.owns(r.url) : r.url.startsWith(dsjHome)) ? NavigationDecision.navigate : NavigationDecision.prevent,
      ))
      ..loadRequest(Uri.parse(_none ? 'about:blank' : _site != null ? (_site!.owns(widget.q.portalUrl) ? widget.q.portalUrl : _home)
          : widget.q.portalUrl.startsWith(dsjHome) ? widget.q.portalUrl : _home));
  }

  void _got(String msg) {
    try {
      final page = Map<String, dynamic>.from(jsonDecode(msg));
      if (page['recipe'] is Map) {
        _keep(Map<String, dynamic>.from(page['recipe']));
        return;
      }
      var h = readHits(page);
      // a case's own page (casedetail): read its number, stage, latest order and next date exactly
      final d = parseCaseDetail(page);
      if (d != null && d.caseNo.isNotEmpty) detail = d;
      if (d != null && d.caseNo.isNotEmpty) {
        final last = d.hearings.lastOrNull;
        final raw = [
          if (d.titleUr.isNotEmpty) d.titleUr,
          if (d.titleEn.isNotEmpty) d.titleEn,
          'Case No.: ${d.caseNo}',
          if (d.status.isNotEmpty) 'Status: ${d.status}',
          if (d.next.isNotEmpty) 'Next: ${showDate(d.next)} ${d.stage}',
          if (last != null) 'Last: ${showDate(last.date)} ${last.stage} ${last.proceedings}',
        ].join('\n');
        h = [
          PortalHit({'case no': d.caseNo}, raw)
            ..caseNo = d.caseNo
            ..next = d.next
            ..stage = d.stage
            ..proc = last?.proceedings ?? ''
            ..judge = d.judge
            ..score = 100
        ];
      } else {
        rank(h, widget.q);
      }
      // an LHC cause list that has no row for this search: say so plainly, never "no hearing"
      String note = '';
      final text = '${page['text'] ?? ''}';
      if (_lhc && RegExp(r'Total Cases\s*\(\s*0\s*\)').hasMatch(text)) {
        final bench = lhcBench(widget.q.judge, widget.q.district);
        final m = RegExp('${bench == 'principal' ? 'Principal Seat' : bench}\\s*-\\s*([0-9-]+ [0-9:]+)', caseSensitive: false).firstMatch(text);
        note = t('یہ کیس اس فہرست میں نہیں ملا${m == null ? '' : ' (فہرست ${m[1]} کو اپڈیٹ ہوئی)'}۔ اس کا مطلب یہ نہیں کہ کوئی پیشی نہیں، صرف یہ کہ اس وقت کی فہرست میں نہیں۔ آپ کا کیس جیسا تھا ویسا ہی ہے۔',
            'This case is not in this list${m == null ? '' : ' (list updated ${m[1]})'}. That does not mean there is no hearing, only that it is not in the list right now. Your case is unchanged.');
        h = [];
      }
      setState(() {
        lhcNote = note;
        hits = h;
        pageUrl = '${page['url'] ?? ''}';
        pageText = '${page['text'] ?? ''}';
      });
    } catch (_) {}
  }

  String lhcNote = '';
  CauseListPick? detail; // the case's own official page, when one is open

  Future<void> use(PortalHit h) async {
    if (widget.q.kind == 'watch') {
      // the team's watch list: hand back the whole official page (title, dates, every hearing)
      if (detail == null) {
        return toast(context, t('سائٹ پر کیس نمبر (نیلا) دبا کر کیس کا اپنا صفحہ کھولیں، پھر چنیں۔', 'Tap the (blue) case number on the site to open the case\'s own page, then pick it.'));
      }
      Navigator.pop(context, detail);
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(t('کیا یہی آپ کا کیس ہے؟', 'Is this your case?')),
        content: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(h.raw, style: const TextStyle(fontSize: 12)),
            const Divider(),
            Text('${t('اگلی تاریخ', 'Next date')}: ${h.next.isEmpty ? t('نہیں ملی', 'not found') : '${dayName(h.next)} ${showDate(h.next)}'}',
                style: const TextStyle(fontWeight: FontWeight.bold)),
            if (h.stage.isNotEmpty) Text('${t('مرحلہ', 'Stage')}: ${h.stage}'),
            if (h.proc.isNotEmpty) Text('${t('کاروائی', 'Proceedings')}: ${h.proc}'),
            if (h.judge.isNotEmpty) Text('${t('جج / عدالت', 'Judge / court')}: ${h.judge}'),
            const SizedBox(height: 8),
            Text(
                t('ہاں دبانے پر یہ تاریخ اور کاروائی آپ کے کیس میں لگ جائے گی، اور اگر کیس مشترکہ سرکاری ریکارڈ سے جڑا ہے تو سب جڑے لوگوں کو بھی پہنچے گی۔',
                    'Yes puts this date and proceedings on your case and, when it is linked, on the shared official record for everyone.'),
                style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('نہیں', 'No'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t('ہاں، یہی میرا کیس ہے', 'Yes, this is my case'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final r = await Store.I.caseFromPortal(widget.q.kind, widget.q.rowId,
          caseNo: h.caseNo.isEmpty ? h.raw : h.caseNo, next: h.next, stage: h.stage, proc: h.proc, judge: h.judge,
          portalId: pageUrl, raw: h.raw);
      if (!mounted) return;
      toast(
          context,
          switch (r) {
            'shared' => t('آپ کا کیس اور مشترکہ سرکاری ریکارڈ دونوں اپڈیٹ ہو گئے', 'Your case and the shared official record are updated'),
            'conflict' => t('آپ کا کیس اپڈیٹ ہو گیا۔ مشترکہ ریکارڈ کی تاریخ ٹیم تصدیق کے بعد بدلے گی۔',
                'Your case is updated. The team will confirm the date before the shared record changes.'),
            _ => t('آپ کا کیس اپڈیٹ ہو گیا', 'Your case is updated'),
          });
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      final m = '$e';
      toast(
          context,
          m.contains('does not match')
              ? t('سرکاری صفحے پر کیس نمبر آپ کے کیس سے نہیں ملتا', 'The case number on the official page does not match your case')
              : m.contains('daily online check limit')
                  ? t('آج کی آن لائن چیک کی حد پوری ہو گئی', 'Today\'s online check limit is reached')
                  : m.contains('case_from_portal') || m.contains('PGRST202')
                      ? t('server پر phase41-online-check.sql چلانا باقی ہے', 'Run phase41-online-check.sql on the server first')
                      : m);
    }
  }

  @override
  Widget build(BuildContext context) => _none
      ? Scaffold(
          appBar: AppBar(title: Text(t('آن لائن چیک', 'Check online'))),
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
                t('اس علاقے کی ضلعی عدالتوں کی کوئی سرکاری آن لائن تلاش ابھی ہمیں نہیں ملی۔ اگلی تاریخ اپنے وکیل یا عدالت سے پوچھ کر کیس میں خود لکھیں، ایپ اسی پر الارم لگائے گی۔ سرکاری تلاش شروع ہوتے ہی یہاں آ جائے گی۔',
                    'We have not found an official online search for the district courts of this area yet. Ask your lawyer or the court for the next date and write it in the case; the app sets the alarm on it. The official search will come here once it exists.'),
                style: const TextStyle(fontSize: 15)),
          ))
      : Scaffold(
        appBar: AppBar(
            title: Text(_site != null ? '${t('آن لائن چیک', 'Check online')} (${t(_site!.ur, _site!.en)})' : t('آن لائن چیک (پنجاب کیس مینجمنٹ)', 'Check online (Punjab case management)')),
            actions: [
              if (_site != null)
                IconButton(tooltip: t('صفحہ پڑھیں', 'Read this page'), icon: const Icon(Icons.manage_search), onPressed: () => web.runJavaScript(_read)),
              IconButton(tooltip: t('دوبارہ', 'Reload'), icon: const Icon(Icons.refresh), onPressed: () => web.loadRequest(Uri.parse(_home))),
            ]),
        body: Column(children: [
          Container(
            width: double.infinity,
            color: Colors.amber.shade100,
            padding: const EdgeInsets.all(8),
            child: Text(
                _other
                    ? t('یہ عدالت کی اپنی سرکاری ویب سائٹ ہے۔ اس میں اپنا کیس خود تلاش کریں، captcha ہو تو خود حل کریں۔ نتیجہ آنے پر ایپ نیچے آپ کا کیس دکھانے کی کوشش کرے گی، نہ دکھے تو اوپر "صفحہ پڑھیں" دبائیں یا "ٹیم کے لیے کاپی" سے ہمیں بھیجیں۔ صرف اپنا کیس تلاش کریں۔',
                        'This is the court\'s own official website. Search your case there yourself, and solve any captcha yourself. When the result comes the app tries to show your case below; if not, press "Read this page" above, or send it to us with "Copy for team". Search only your own case.')
                    : _lhc
                    ? t('ایپ بینچ اور کیس نمبر (یا پہلے فریق کا نام) بھر دیتی ہے، آپ Submit دبائیں۔ روزانہ نظر کے لیے صفحے میں Case Management سے Regular Cause List کھولیں اور وہاں اپنا کیس تلاش کریں، ایپ وہی تلاش روزانہ دہرائے گی۔ صرف اپنا کیس تلاش کریں۔',
                        'The app fills in the bench and the case number (or the first party\'s name); you press Submit. For the daily watch, open Case Management then Regular Cause List on the page and search your case there; the app repeats that search daily. Search only your own case.')
                    : widget.q.portalUrl.startsWith(dsjHome)
                    ? t('ایپ اس کیس کا محفوظ صفحہ کھول رہی ہے، اس پر captcha نہیں آتا۔ اگر یہ صفحہ نہ کھلے تو اوپر دوبارہ والا بٹن دبا کر عام تلاش کریں، آپ کا پرانا ڈیٹا ویسے ہی رہے گا۔',
                        'The app is opening this case\'s saved page, which needs no captcha. If it does not open, press reload above for the normal search; your saved data stays as it is.')
                    : t('ضلع اور کیس نمبر ایپ نے بھر دیے ہیں۔ نیچے صفحے میں حساب والا سوال خود حل کریں اور Search دبائیں۔ نتیجہ آتے ہی ایپ آپ کا کیس نیچے دکھائے گی۔',
                        'The app filled in the district and case number. Solve the math question on the page yourself and press Search. The app shows your case below when the result comes.'),
                style: const TextStyle(fontSize: 13)),
          ),
          if (loading) const LinearProgressIndicator(),
          if (lhcNote.isNotEmpty)
            Container(width: double.infinity, color: Colors.blue.shade50, padding: const EdgeInsets.all(8), child: Text(lhcNote, style: const TextStyle(fontSize: 13))),
          if (slow)
            Container(
              width: double.infinity,
              color: Colors.red.shade50,
              padding: const EdgeInsets.all(8),
              child: Row(children: [
                Expanded(
                    child: Text(
                        t('عدالت کی ویب سائٹ جواب نہیں دے رہی۔ آپ کا کیس جیسا تھا ویسا ہی ہے، کچھ نہیں بدلا۔ تھوڑی دیر بعد، یا دن کے وقت دوبارہ کوشش کریں۔',
                            'The court\'s website is not responding. Your case is unchanged. Please try again a little later, or in the daytime.'),
                        style: TextStyle(fontSize: 13, color: Colors.red.shade900))),
                TextButton(
                    onPressed: () {
                      web.loadRequest(Uri.parse(_home));
                    },
                    child: Text(t('دوبارہ', 'Retry'))),
              ]),
            ),
          Expanded(child: WebViewWidget(controller: web)),
          if (hits.isNotEmpty || _other && pageText.isNotEmpty || _site == null && pageText.isNotEmpty && Uri.parse(pageUrl).path.replaceAll('/', '').isNotEmpty)
            Container(
              constraints: const BoxConstraints(maxHeight: 260),
              decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, boxShadow: const [BoxShadow(blurRadius: 6, color: Colors.black26)]),
              child: ListView(padding: const EdgeInsets.all(8), shrinkWrap: true, children: [
                Row(children: [
                  Expanded(
                      child: Text(hits.isEmpty ? t('اس صفحے پر کوئی کیس نہیں پڑھا جا سکا', 'No case could be read on this page') : t('ملتے جلتے کیس (${hits.length})', 'Possible matches (${hits.length})'),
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
                for (final h in hits.take(10))
                  Card(
                    child: ListTile(
                      dense: true,
                      title: Text(h.title.isNotEmpty ? h.title : h.raw.split('\n').take(2).join('  '), maxLines: 2, overflow: TextOverflow.ellipsis),
                      subtitle: Text([
                        if (h.caseNo.isNotEmpty) h.caseNo,
                        if (h.next.isNotEmpty) '${t('اگلی تاریخ', 'Next')}: ${showDate(h.next)}',
                        if (h.stage.isNotEmpty) h.stage,
                      ].join('  ·  ')),
                      trailing: FilledButton.tonal(onPressed: () => use(h), child: Text(t('یہی ہے', 'This one'))),
                    ),
                  ),
                if (hits.isEmpty)
                  Text(t('اگر نتیجہ کسی کیس کے لنک میں ہے تو صفحے میں اس پر دبائیں، ایپ اگلا صفحہ بھی پڑھے گی۔',
                      'If the result is behind a link, tap it on the page; the app reads the next page too.'),
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
              ]),
            ),
        ]),
      );
}

/// Whether "Check online" can be offered here (Android app; Punjab district courts only for now).
bool get onlineCheckOn => !kIsWeb && serverMode;

/// Team page: shared records where online checks by different people disagree. The team picks the right date.
class OfficialConflictsPage extends StatefulWidget {
  const OfficialConflictsPage({super.key});
  @override
  State<OfficialConflictsPage> createState() => _OfficialConflictsPageState();
}

class _OfficialConflictsPageState extends State<OfficialConflictsPage> {
  late Future<List<Map<String, dynamic>>> rows = Store.I.officialConflicts();

  Future<void> set(String id, String next, String stage, String proc) async {
    try {
      await Store.I.officialSet(id, next, stage: stage, proc: proc);
      if (mounted) toast(context, t('تاریخ لگ گئی', 'Date set'));
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
    setState(() => rows = Store.I.officialConflicts());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('آن لائن چیک میں اختلاف', 'Online check conflicts'))),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: rows,
          builder: (context, snap) {
            if (snap.hasError) {
              final m = '${snap.error}';
              return Empty(m.contains('official_conflicts') || m.contains('PGRST202')
                  ? t('server پر phase41-online-check.sql چلانا باقی ہے', 'Run phase41-online-check.sql on the server first')
                  : m);
            }
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final list = snap.data!;
            if (list.isEmpty) return Empty(t('کوئی اختلاف نہیں۔', 'No conflicts.'));
            return ListView(padding: const EdgeInsets.all(12), children: [
              Text(t('ان کیسوں میں دو لوگوں کے آن لائن چیک نے مختلف تاریخ بتائی۔ سرکاری سائٹ پر خود دیکھ کر درست تاریخ چنیں۔',
                  'Two people\'s online checks gave different dates for these cases. Look on the official site and pick the right one.')),
              for (final o in list)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${o['title']}  ·  ${o['case_no']}/${o['case_year']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                      Text('${o['court_name']} ${o['district']}'),
                      Text('${t('ابھی کی مشترکہ تاریخ', 'Shared date now')}: ${showDate('${o['next_date']}')}'),
                      for (final c in (o['checks'] as List? ?? const []))
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text('${showDate('${c['next']}')}  ${c['stage'] ?? ''}'),
                          subtitle: Text('${c['raw'] ?? ''}', maxLines: 3, overflow: TextOverflow.ellipsis),
                          trailing: TextButton(
                              onPressed: '${c['next']}'.isEmpty ? null : () => set('${o['id']}', '${c['next']}', '${c['stage'] ?? ''}', '${c['proc'] ?? ''}'),
                              child: Text(t('یہ درست ہے', 'This is right'))),
                        ),
                    ]),
                  ),
                ),
            ]);
          },
        ),
      );
}

/// How a district may be written on the case management site (lower case, letters only).
List<String> dsjDistrictNames(String district) {
  var d = district.trim();
  d = newDistrictParent[d] ?? d;
  return {_norm(d).replaceAll(RegExp(r'[0-9]'), ''), ...?_dsjAliases[d]}.toList();
}


/// The daily High Court cause list watch. A High Court case shows in the LHC cause lists only once a hearing is fixed,
/// about a week ahead. When the person searches a cause list for their own case in the app, the app keeps that one
/// search (prefs lhcwatch_<row>) and repeats it on the phone once a day (AutoCheck), then tells them when the list
/// has the case. Only the person's own searches are repeated; nothing else on the site is read.
class LhcWatch {
  static String _key(String row) => 'lhcwatch_$row';

  static List<Map<String, dynamic>> of(String row) {
    try {
      return [for (final x in jsonDecode(Store.I.prefs.getString(_key(row)) ?? '[]') as List) Map<String, dynamic>.from(x)];
    } catch (_) {
      return [];
    }
  }

  /// Keeps a search (one per cause list page). True when it is new or changed.
  static Future<bool> keep(String row, Map<String, dynamic> r) async {
    final action = '${r['action'] ?? ''}';
    if (!action.startsWith(lhcHost)) return false;
    final list = of(row);
    final page = '${r['page'] ?? ''}';
    final old = list.where((x) => x['page'] == page).firstOrNull;
    final neu = {'action': action, 'method': '${r['method'] ?? 'get'}', 'fields': r['fields'] ?? [], 'page': page};
    if (old != null && jsonEncode(old) == jsonEncode(neu)) return false;
    list.removeWhere((x) => x['page'] == page);
    list.add(neu);
    await Store.I.prefs.setString(_key(row), jsonEncode(list.take(3).toList()));
    return true;
  }

  static Future<void> stop(String row) async {
    for (final k in [_key(row), 'lhcfound_$row', 'lhcseen_$row', 'lhccheck_$row']) {
      await Store.I.prefs.remove(k);
    }
  }

  /// Runs this row's searches; returns the list text when the case is in a list, '' when not, null when unsure.
  static Future<String?> check(String row) async {
    String? result = '';
    for (final r in of(row)) {
      try {
        final fields = [for (final p in (r['fields'] as List? ?? const [])) MapEntry('${(p as List)[0]}', '${p[1]}')];
        final uri = Uri.parse('${r['action']}');
        const head = {'User-Agent': 'Mozilla/5.0 (Linux; Android) CaseDiary'};
        final res = r['method'] == 'post'
            ? await http.post(uri, headers: {...head, 'Content-Type': 'application/x-www-form-urlencoded'},
                body: fields.map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}').join('&'))
                .timeout(const Duration(seconds: 30))
            : await http.get(fields.isEmpty ? uri : uri.replace(queryParameters: {...uri.queryParameters, for (final e in fields) e.key: e.value}),
                headers: head).timeout(const Duration(seconds: 30));
        if (res.statusCode != 200) {
          result = null;
          continue;
        }
        final text = res.body.replaceAll(RegExp(r'<(script|style)[^>]*>[\s\S]*?</\1>', caseSensitive: false), ' ')
            .replaceAll(RegExp(r'<[^>]+>'), ' ').replaceAll('&nbsp;', ' ').replaceAll(RegExp(r'\s+'), ' ');
        final m = RegExp(r'Total Cases\s*\(\s*(\d+)\s*\)').firstMatch(text);
        if (m == null) {
          result = null; // the page did not read as a cause list: say nothing either way
          continue;
        }
        if (int.parse(m[1]!) > 0) {
          final title = r['page'].toString().contains('urgent') ? 'Urgent' : r['page'].toString().contains('supp') ? 'Supplementary' : 'Regular';
          final i = text.indexOf(m[0]!);
          return '$title cause list: ${text.substring(i, (i + 600).clamp(0, text.length))}';
        }
      } catch (_) {
        result = null;
      }
    }
    return result;
  }
}

/// On a High Court case page: the daily cause list watch and what it last found.
class LhcWatchCard extends StatefulWidget {
  const LhcWatchCard({super.key, required this.row});
  final String row;
  @override
  State<LhcWatchCard> createState() => _LhcWatchCardState();
}

class _LhcWatchCardState extends State<LhcWatchCard> {
  @override
  Widget build(BuildContext context) {
    final p = Store.I.prefs;
    final w = LhcWatch.of(widget.row);
    if (w.isEmpty) return const SizedBox.shrink();
    final found = p.getString('lhcfound_${widget.row}') ?? '';
    final checked = p.getString('lhccheck_${widget.row}') ?? '';
    return Card(
      color: found.isEmpty ? null : Colors.green.shade50,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t('ہائی کورٹ کاز لسٹ پر روزانہ نظر', 'Daily High Court cause list watch'), style: const TextStyle(fontWeight: FontWeight.bold, color: brand)),
          const SizedBox(height: 4),
          Text(found.isEmpty
              ? t('ابھی کیس کسی فہرست میں نہیں ملا${checked.isEmpty ? '' : '، آخری بار ${showDate(checked)} کو دیکھا'}۔ پیشی لگنے پر کیس تقریباً ایک ہفتہ پہلے فہرست میں آتا ہے۔',
                  'The case is not in a list yet${checked.isEmpty ? '' : ', last looked ${showDate(checked)}'}. A case shows in the list about a week before its hearing.')
              : '${t('کیس کاز لسٹ میں آ گیا ہے، پیشی قریب ہے۔ تاریخ اور عدالت سائٹ پر دیکھیں۔', 'The case is in the cause list: a hearing is near. See the date and court on the site.')}\n$found',
              style: const TextStyle(fontSize: 13)),
          Text(t('یہ فون سے ہوتا ہے۔ اگر فون بند رہے یا ایپ کئی دن نہ کھلے تو دیر ہو سکتی ہے، اس لیے ہفتے میں ایک بار خود بھی دیکھ لیں۔',
              'This runs on your phone. If the phone is off or the app is not opened for days it can be late, so also look yourself once a week.'),
              style: TextStyle(fontSize: 11, color: Colors.grey.shade700)),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
                onPressed: () async {
                  await LhcWatch.stop(widget.row);
                  if (mounted) setState(() {});
                },
                child: Text(t('نظر رکھنا بند کریں', 'Stop watching'))),
          ),
        ]),
      ),
    );
  }
}
