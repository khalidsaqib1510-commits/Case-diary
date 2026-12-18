import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'package:material_ui/material_ui.dart';

import 'common.dart';
import 'store.dart';

/// Team tool: read the official judge lists of the Punjab district judiciary websites
/// (`<district>.dc.lhc.gov.pk`, "Judicial Officers") and save them as rosters.
/// Runs on the phone, because these sites open only from inside Pakistan. Not on the web version.

const _hostGuesses = <String, List<String>>{
  'Dera Ghazi Khan': ['dgkhan', 'deraghazikhan'],
  'Rahim Yar Khan': ['rahimyarkhan', 'ryk', 'rykhan'],
  'Toba Tek Singh': ['tobateksingh', 'ttsingh'],
  'Mandi Bahauddin': ['mandibahauddin', 'mbdin'],
  'Nankana Sahib': ['nankanasahib', 'nankana'],
  'Taunsa': ['taunsa', 'tonsa'],
  'Bahawalnagar': ['bahawalnagar', 'bwn'],
};

/// New districts that have no judiciary website of their own yet: their judges are still listed
/// on the parent district's site, so that list is used for them too.
const _parentDistrict = <String, String>{
  'Jampur': 'Rajanpur',
  'Kot Addu': 'Muzaffargarh',
  'Murree': 'Rawalpindi',
  'Talagang': 'Chakwal',
  'Taunsa': 'Dera Ghazi Khan',
  'Wazirabad': 'Gujranwala',
};

List<String> _hosts(String district) {
  final slug = district.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
  return {...?_hostGuesses[district], slug}.toList();
}

/// Kind from the designation text on the official page.
String? _kindOf(String designation) {
  final d = designation.toLowerCase();
  if (d.contains('additional')) return 'addl_sessions';
  if (d.contains('sessions')) return 'sessions';
  if (d.contains('senior')) {
    if (d.contains('criminal')) return 'scj_criminal';
    if (d.contains('family')) return 'scj_family';
    if (d.contains('jsc') || d.contains('moc')) return 'scj_jsc';
    return 'scj_civil';
  }
  if (d.contains('civil judge') || d.contains('magistrate')) return 'civil';
  return null;
}

String _text(String html) => html
    .replaceAll(RegExp(r'<[^>]*>'), ' ')
    .replaceAll('&amp;', '&')
    .replaceAll('&nbsp;', ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// (name, designation) rows of the officers table.
List<(String, String)> _rows(String html) {
  final out = <(String, String)>[];
  for (final tr in RegExp(r'<tr[^>]*>((?:(?!<tr[\s>]).)*?)</tr>', dotAll: true, caseSensitive: false).allMatches(html)) {
    final cells = RegExp(r'<td[^>]*>(.*?)</td>', dotAll: true, caseSensitive: false)
        .allMatches(tr.group(1)!)
        .map((m) => _text(m.group(1)!))
        .toList();
    if (cells.length >= 3 && RegExp(r'^\d+$').hasMatch(cells[0]) && cells[1].isNotEmpty) out.add((cells[1], cells[2]));
  }
  return out;
}

class RosterImportPage extends StatefulWidget {
  const RosterImportPage({super.key});
  @override
  State<RosterImportPage> createState() => _RosterImportPageState();
}

class _RosterImportPageState extends State<RosterImportPage> {
  final log = <String>[];
  final failed = <String>[];
  bool running = false;
  final hostFor = <String, String>{};

  void _say(String s) => setState(() => log.insert(0, s));

  Future<String?> _get(String url) async {
    try {
      final r = await http.get(Uri.parse(url), headers: {'User-Agent': 'Mozilla/5.0'}).timeout(const Duration(seconds: 25));
      return r.statusCode == 200 ? r.body : null;
    } catch (_) {
      return null;
    }
  }

  /// Lists already read in this run, by host, so a parent site is not read twice.
  final _read = <String, Map<String, List<String>>>{};

  Future<Map<String, List<String>>?> _readHost(String h) async {
    if (_read.containsKey(h)) return _read[h];
    final base = 'https://$h.dc.lhc.gov.pk/PublicPages/JudicialOfficerDetail.aspx?DeSigId=';
    final first = await _get('${base}1');
    if (first == null || _rows(first).isEmpty) return null;
    final byKind = <String, List<String>>{};
    for (var id = 1; id <= 9; id++) {
      final html = id == 1 ? first : await _get('$base$id');
      if (html == null) continue;
      for (final (name, des) in _rows(html)) {
        final k = _kindOf(des);
        if (k != null) byKind.putIfAbsent(k, () => []).add(name);
      }
    }
    return _read[h] = byKind;
  }

  Future<bool> _district(String district) async {
    final hosts = hostFor.containsKey(district) ? [hostFor[district]!] : _hosts(district);
    var via = '';
    var tried = [...hosts];
    String? host;
    Map<String, List<String>>? byKind;
    for (final h in hosts) {
      byKind = await _readHost(h);
      if (byKind != null) {
        host = h;
        break;
      }
    }
    final parent = _parentDistrict[district];
    if (byKind == null && parent != null && !hostFor.containsKey(district)) {
      final ph = _hosts(parent);
      tried = [...tried, ...ph];
      for (final h in ph) {
        byKind = await _readHost(h);
        if (byKind != null) {
          host = h;
          via = parent;
          break;
        }
      }
    }
    if (byKind == null || host == null) {
      _say('✗ $district: ${t('سائٹ نہیں ملی', 'site not found')} (${tried.join(', ')})');
      return false;
    }
    for (final e in byKind.entries) {
      await Store.I.saveRoster('Punjab', district, e.key, e.value, 'https://$host.dc.lhc.gov.pk/PublicPages/JudicialOfficers.aspx');
    }
    final n = byKind.values.fold<int>(0, (a, b) => a + b.length);
    _say(via.isEmpty
        ? '✓ $district: $n ${t('جج', 'judges')} ($host)'
        : '✓ $district: ${t('اپنی سائٹ ابھی نہیں، $via کی فہرست لی ($n جج)', 'no own site yet, used the $via list ($n judges)')}');
    return true;
  }

  Future<void> _run(List<String> districts) async {
    setState(() {
      running = true;
      failed.clear();
      _read.clear();
    });
    for (final d in districts) {
      if (!mounted) return;
      if (!await _district(d)) failed.add(d);
    }
    await Store.I.judgeRosters(force: true);
    if (mounted) setState(() => running = false);
  }

  /// Short report of how the Punjab case management site is built (its forms, lists and the addresses its scripts
  /// call), shown on screen to copy or screenshot for the app team. Nothing to save or send as a file.
  String report = '';

  Future<void> _dumpPage() async {
    setState(() {
      running = true;
      report = '';
    });
    try {
      const base = 'https://dsj.punjab.gov.pk/';
      final out = StringBuffer();
      final seen = <String>{};
      final junk = RegExp(r'jquery|bootstrap|\.min\.js|select2|datepicker|moment|\.(png|jpe?g|gif|svg|ico|pdf|css|woff2?)(\?|$)', caseSensitive: false);
      List<String> links(String html, String from, String pattern) => RegExp(pattern, caseSensitive: false)
          .allMatches(html)
          .map((m) => Uri.parse(from).resolve(m.group(1)!.replaceAll('&amp;', '&')).toString())
          .where((u) => u.startsWith(base) && !junk.hasMatch(u))
          .toSet()
          .toList();
      const scriptSrc = r'''<script[^>]+src=["']([^"'#]+)["']''';
      const anchor = r'''<(?:a|iframe|frame)[^>]+(?:href|src)=["']([^"'#]+)["']''';
      String short(String x, [int n = 160]) => x.length > n ? '${x.substring(0, n)}…' : x;

      // addresses that scripts call: ajax urls, web methods, api paths
      void calls(String code) {
        final hits = <String>{};
        for (final m in RegExp(r'''(?:url\s*[:=]\s*|\$\.(?:get|post|getJSON|ajax)\(\s*|fetch\(\s*)["'`]([^"'`]{3,140})["'`]''', caseSensitive: false).allMatches(code)) {
          hits.add(m.group(1)!);
        }
        for (final m in RegExp(r'''["'`]([^"'`\s]{0,80}(?:\.asmx|\.ashx|\.aspx/|/api/|Get[A-Z][A-Za-z]+|Handler)[^"'`\s]{0,80})["'`]''').allMatches(code)) {
          hits.add(m.group(1)!);
        }
        for (final h in hits.take(25)) {
          out.writeln('  CALL $h');
        }
      }

      void describe(String url, String html) {
        out.writeln('PAGE $url (${(html.length / 1024).round()} KB)');
        for (final f in RegExp(r'<form[^>]*>', caseSensitive: false).allMatches(html).take(3)) {
          out.writeln('  FORM ${short(f.group(0)!)}');
        }
        if (html.contains('__VIEWSTATE')) out.writeln('  ASP.NET WebForms (__VIEWSTATE)');
        for (final sel in RegExp(r'<select([^>]*)>(.*?)</select>', dotAll: true, caseSensitive: false).allMatches(html).take(12)) {
          final opts = RegExp(r'''<option[^>]*?(?:value=["']([^"']*)["'])?[^>]*>(.*?)</option>''', dotAll: true, caseSensitive: false)
              .allMatches(sel.group(2)!)
              .map((o) => '${o.group(1) ?? ''}=${_text(o.group(2)!)}')
              .toList();
          out.writeln('  SELECT ${short(sel.group(1)!.trim(), 200)} [${opts.length}] ${short(opts.take(4).join(' | '), 200)}');
        }
        for (final inp in RegExp(r'''<input[^>]*name=["']([^"']+)["'][^>]*>''', caseSensitive: false).allMatches(html).take(20)) {
          if (!inp.group(1)!.startsWith('__')) out.writeln('  INPUT ${short(inp.group(0)!, 140)}');
        }
        final inline = RegExp(r'<script(?![^>]*src)[^>]*>(.*?)</script>', dotAll: true, caseSensitive: false).allMatches(html).map((m) => m.group(1)!).join('\n');
        calls(inline);
      }

      final pages = <String>[base];
      for (var n = 0; n < pages.length && n < 12; n++) {
        if (!seen.add(pages[n])) continue;
        _say('… ${pages[n]}');
        final html = await _get(pages[n]);
        if (html == null) {
          out.writeln('PAGE ${pages[n]} (not loaded)');
          continue;
        }
        describe(pages[n], html);
        for (final src in links(html, pages[n], scriptSrc).take(12)) {
          if (!seen.add(src)) continue;
          final code = await _get(src);
          out.writeln('  SCRIPT $src ${code == null ? '(not loaded)' : '(${(code.length / 1024).round()} KB)'}');
          if (code != null) calls(code);
        }
        for (final l in links(html, pages[n], anchor)) {
          if (RegExp(r'case|cause|court|search|cms|judge|status', caseSensitive: false).hasMatch(l) && !pages.contains(l) && pages.length < 12) {
            pages.add(l);
          }
        }
      }
      setState(() => report = out.toString());
      _say('✓ ${t('رپورٹ تیار ہے، نیچے دیکھیں', 'Report ready, see below')}');
    } catch (e) {
      _say('✗ $e');
    } finally {
      if (mounted) setState(() => running = false);
    }
  }

  Future<List<String>> _punjabDistricts() async {
    final courts = await Store.I.listCourts();
    return {
      for (final c in courts)
        if ('${c['province']}' == 'Punjab' && '${c['district']}'.isNotEmpty) '${c['district']}'
    }.toList()
      ..sort();
  }

  Future<void> _setHost(String district) async {
    final c = TextEditingController(text: _hosts(district).last);
    final ok = await showDialog<bool>(
      context: context,
      builder: (dc) => AlertDialog(
        title: Text(district),
        content: TextField(
            controller: c,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(labelText: t('سائٹ کا پہلا حصہ', 'First part of the site'), suffixText: '.dc.lhc.gov.pk')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc, false), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(dc, true), child: Text(t('دوبارہ کوشش', 'Try again'))),
        ],
      ),
    );
    if (ok != true) return;
    hostFor[district] = c.text.trim().toLowerCase();
    await _run([district]);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('ججوں کی سرکاری فہرستیں', 'Official judge lists'))),
        body: ListView(padding: const EdgeInsets.all(12), children: [
          Text(t(
              'یہ بٹن پنجاب کے ہر ضلع کی ہائی کورٹ والی ضلعی ویب سائٹ سے "Judicial Officers" کی فہرستیں پڑھ کر ایپ میں محفوظ کرتا ہے۔ یہ سائٹس صرف پاکستان کے اندر کھلتی ہیں، اس لیے یہ کام فون سے ہوتا ہے۔ انٹرنیٹ چلتا رہے اور یہ صفحہ کھلا رہے، 43 اضلاع میں کچھ منٹ لگیں گے۔ بعد میں تبادلوں کے لیے دوبارہ چلا سکتے ہیں۔',
              'This reads the "Judicial Officers" lists from every Punjab district judiciary website and saves them in the app. These sites open only inside Pakistan, so it runs on the phone. Keep the internet on and this page open; 43 districts take a few minutes. Run it again later to catch transfers.')),
          const SizedBox(height: 12),
          if (kIsWeb)
            Text(t('یہ کام صرف Android ایپ سے ہوتا ہے۔', 'This works only in the Android app.'))
          else
            FilledButton.icon(
              onPressed: running ? null : () async => _run(await _punjabDistricts()),
              icon: running ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.download),
              label: Text(running ? t('پڑھ رہا ہے...', 'Reading...') : t('پنجاب کی تمام فہرستیں پڑھیں', 'Read all Punjab lists')),
            ),
          if (!kIsWeb) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: running ? null : _dumpPage,
              icon: const Icon(Icons.code),
              label: Text(t('Punjab کیس مینجمنٹ صفحے کی رپورٹ بنائیں', 'Make a report of the Punjab case management page')),
            ),
            Text(t('یہ صفحہ پڑھ کر نیچے ایک چھوٹی رپورٹ دکھائے گا۔ "کاپی" دبا کر Claude کی چیٹ میں پیسٹ کر دیں، یا سکرین شاٹ بھیج دیں۔', 'This reads the page and shows a short report below. Press Copy and paste it in the Claude chat, or send screenshots.'),
                style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
            if (report.isNotEmpty) ...[
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: report));
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('رپورٹ کاپی ہو گئی، اب Claude کی چیٹ میں پیسٹ کریں', 'Report copied; paste it in the Claude chat'))));
                  }
                },
                icon: const Icon(Icons.copy),
                label: Text(t('رپورٹ کاپی کریں', 'Copy report')),
              ),
              Container(
                margin: const EdgeInsets.only(top: 6),
                padding: const EdgeInsets.all(8),
                color: Colors.grey.shade100,
                child: SelectableText(report, textDirection: TextDirection.ltr, style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
              ),
            ],
          ],
          if (!running && failed.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(t('یہ اضلاع نہیں ملے، دبا کر سائٹ کا نام درست کریں:', 'These districts were not found; tap to correct the site name:')),
            Wrap(spacing: 6, children: [for (final d in failed) ActionChip(label: Text(d), onPressed: () => _setHost(d))]),
          ],
          const Divider(),
          for (final l in log) Text(l),
        ]),
      );
}
