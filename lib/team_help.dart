import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auto_check.dart';
import 'case_record.dart';
import 'cause_list.dart';
import 'common.dart';
import 'local_files.dart';
import 'models.dart';
import 'online_case.dart';
import 'store.dart';

// The team's watch list (cases of people who need help, from the official site only) and help requests
// (a person shares their own case and chosen papers with the team, by consent, and can withdraw).

SupabaseClient get _db => Supabase.instance.client;

const _phase = 'phase47-team-watch-help.sql';

/// The official page, as saved for the watch list.
Map<String, dynamic> watchedRow(CauseListPick d, {String district = '', String helpId = ''}) => {
      'portal_id': d.pageUrl, 'district': district, 'court': d.judge, 'case_no': d.caseNo, 'case_year': d.year,
      'category': d.nature, 'title': d.titleUr.isNotEmpty ? d.titleUr : d.titleEn, 'status': d.status, 'stage': d.stage,
      'next_date': d.next, 'instituted': d.instituted, 'history': [for (final h in d.hearings) h.toJson()],
      'warning': officialWarningIn(d), 'checked': true, if (helpId.isNotEmpty) 'help_id': helpId,
    };

CaseRec watchedAsCase(Map<String, dynamic> w) => CaseRec(
      id: '${w['id']}', lawyerId: '', title: '${w['title']}', caseNo: '${w['case_no']}', caseYear: '${w['case_year']}',
      caseCategory: '${w['category']}', district: '${w['district']}', courtName: '${w['court']}', next: '${w['next_date']}',
      stage: '${w['stage']}', institutionDate: '${w['instituted']}',
      history: [for (final h in (w['history'] as List? ?? [])) Hearing.fromJson(Map<String, dynamic>.from(h as Map))],
    );

/// Daily refresh of the watched cases from their saved official pages (run by TeamWatch on team phones).
Future<int> refreshWatched(Future<CauseListPick?> Function(String url) read, int budget) async {
  var n = 0;
  try {
    final list = await _db.rpc('watched_list') as List;
    final td = today();
    for (final x in list) {
      if (n >= budget) break;
      final w = Map<String, dynamic>.from(x as Map);
      final url = '${w['portal_id']}';
      if (!url.startsWith('${dsjHome}casedetail/')) continue;
      if ('${w['checked_at'] ?? ''}'.startsWith(td)) continue;
      n++;
      final d = await read(url);
      if (d == null || d.caseNo.isEmpty || (('${w['case_no']}').isNotEmpty && d.caseNo != '${w['case_no']}')) continue;
      await _db.rpc('watched_save', params: {'p': {...watchedRow(d), 'id': w['id']}});
    }
  } catch (_) {}
  return n;
}

/// Team page: watched cases and help requests.
class WatchedCasesPage extends StatefulWidget {
  const WatchedCasesPage({super.key});
  @override
  State<WatchedCasesPage> createState() => _WatchedCasesPageState();
}

class _WatchedCasesPageState extends State<WatchedCasesPage> {
  late Future<List<Map<String, dynamic>>> watched = _list('watched_list');
  late Future<List<Map<String, dynamic>>> help = _list('team_help_list');

  Future<List<Map<String, dynamic>>> _list(String fn) async =>
      [for (final x in await _db.rpc(fn) as List) Map<String, dynamic>.from(x as Map)];

  void _reload() => setState(() {
        watched = _list('watched_list');
        help = _list('team_help_list');
      });

  /// Find a case on the official site (the team member solves the math question) and add it.
  Future<void> _add({String district = '', String caseNo = '', String portal = '', String helpId = ''}) async {
    if (portal.isEmpty && caseNo.isEmpty) {
      final d = TextEditingController(text: district), n = TextEditingController(text: caseNo);
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(t('سرکاری سائٹ سے کیس شامل کریں', 'Add a case from the official site')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: d, decoration: InputDecoration(labelText: t('ضلع (پنجاب)', 'District (Punjab)'))),
            TextField(controller: n, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: t('کیس نمبر', 'Case number'))),
            const SizedBox(height: 8),
            Text(t('سائٹ پر حساب والا سوال حل کریں، پھر کیس کا نیلا نمبر دبا کر اس کا صفحہ کھولیں اور چنیں۔',
                'Solve the math question on the site, then tap the blue case number to open its page, and pick it.'),
                style: const TextStyle(fontSize: 12)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('واپس', 'Back'))),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('سائٹ کھولیں', 'Open the site'))),
          ],
        ),
      );
      if (ok != true) return;
      district = d.text.trim();
      caseNo = enDigitsText(n.text.trim());
    }
    if (!mounted) return;
    final r = await Navigator.push<dynamic>(context, MaterialPageRoute(builder: (_) => OnlineCasePage(
        q: OnlineCaseQuery(kind: 'watch', rowId: '', district: district, caseNo: caseNo, portalUrl: portal))));
    if (r is! CauseListPick || !mounted) return;
    try {
      await _db.rpc('watched_save', params: {'p': watchedRow(r, district: district, helpId: helpId)});
      if (helpId.isNotEmpty) await _db.rpc('team_help_status', params: {'p_id': helpId, 'p_status': 'watching'});
      if (mounted) toast(context, t('نگرانی کی فہرست میں شامل ہو گیا', 'Added to the watch list'));
      _reload();
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: Text(t('نگرانی والے کیس', 'Watched cases')),
            actions: [IconButton(onPressed: _reload, icon: const Icon(Icons.refresh))],
            bottom: TabBar(tabs: [
              Tab(text: t('نگرانی کی فہرست', 'Watch list')),
              Tab(text: t('مدد کی درخواستیں', 'Help requests')),
            ]),
          ),
          floatingActionButton: FloatingActionButton.extended(
              onPressed: () => _add(), icon: const Icon(Icons.add), label: Text(t('کیس شامل کریں', 'Add case'))),
          body: TabBarView(children: [
            FutureBuilder<List<Map<String, dynamic>>>(
              future: watched,
              builder: (context, s) {
                if (s.hasError) return Empty(t('server پر $_phase چلائیں', 'Run $_phase on the server first'));
                if (!s.hasData) return const Center(child: CircularProgressIndicator());
                if (s.data!.isEmpty) {
                  return Empty(t('ابھی کوئی کیس نہیں۔ صرف سرکاری سائٹ پر عوامی طور پر موجود ریکارڈ یہاں آتا ہے۔',
                      'No case yet. Only what the official site shows publicly comes here.'));
                }
                return ListView(padding: const EdgeInsets.fromLTRB(8, 8, 8, 90), children: [
                  for (final w in s.data!)
                    Card(
                      color: '${w['warning']}'.isNotEmpty ? Colors.red.shade50 : null,
                      child: ListTile(
                        title: Text('${w['title']}'.isEmpty ? '${w['case_no']}' : '${w['title']}'),
                        subtitle: Text([
                          '${w['case_no']}${'${w['case_year']}'.isEmpty ? '' : ' / ${w['case_year']}'}',
                          '${w['court']}',
                          if ('${w['next_date']}'.isNotEmpty) '${t('اگلی پیشی', 'Next')} ${showDate('${w['next_date']}')} ${w['stage']}',
                          if ('${w['warning']}'.isNotEmpty) '⚠️ ${w['warning']}',
                        ].where((x) => x.trim().isNotEmpty).join('\n')),
                        isThreeLine: true,
                        onTap: () async {
                          await Navigator.push(context, MaterialPageRoute(builder: (_) => WatchedCasePage(w: w)));
                          _reload();
                        },
                      ),
                    ),
                ]);
              },
            ),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: help,
              builder: (context, s) {
                if (s.hasError) return Empty(t('server پر $_phase چلائیں', 'Run $_phase on the server first'));
                if (!s.hasData) return const Center(child: CircularProgressIndicator());
                if (s.data!.isEmpty) return Empty(t('ابھی کوئی درخواست نہیں۔', 'No request yet.'));
                return ListView(padding: const EdgeInsets.fromLTRB(8, 8, 8, 90), children: [
                  for (final h in s.data!)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${h['title']}'.isEmpty ? '${h['case_no']}' : '${h['title']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                          Text('${h['name']}  ·  ${h['phone']}'),
                          Text([h['case_no'], h['court']].where((x) => '$x'.isNotEmpty).join('  ·  ')),
                          if ('${h['message']}'.isNotEmpty) Text('${h['message']}'),
                          Text('${t('رضامندی', 'Consent')} ${showDate('${h['consent_at']}'.split('T').first)}  ·  ${h['status']}',
                              style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
                          for (final f in (h['files'] as List? ?? []))
                            TextButton.icon(
                              icon: const Icon(Icons.attach_file, size: 18),
                              label: Text('${(f as Map)['name']}${'${f['hearing'] ?? ''}'.isEmpty ? '' : '  (${showDate('${f['hearing']}')})'}'),
                              onPressed: () => _openShared('${f['path']}', '${f['name']}'),
                            ),
                          Wrap(spacing: 6, children: [
                            TextButton.icon(onPressed: () => callNumber('${h['phone']}'), icon: const Icon(Icons.call), label: Text(t('کال', 'Call'))),
                            TextButton.icon(
                              onPressed: () => _add(caseNo: '${h['case_no']}', portal: '${h['portal_id']}', helpId: '${h['id']}'),
                              icon: const Icon(Icons.visibility),
                              label: Text(t('نگرانی میں ڈالیں', 'Put on watch list')),
                            ),
                            if (h['status'] != 'closed')
                              TextButton(
                                onPressed: () async {
                                  await _db.rpc('team_help_status', params: {'p_id': h['id'], 'p_status': 'closed'});
                                  _reload();
                                },
                                child: Text(t('بند کریں', 'Close')),
                              ),
                          ]),
                        ]),
                      ),
                    ),
                ]);
              },
            ),
          ]),
        ),
      );

  Future<void> _openShared(String path, String name) async {
    try {
      final bytes = await _db.storage.from('team-help').download(path);
      if (!mounted) return;
      final ext = path.split('.').last.toLowerCase();
      await saveOrSend(context, '$name.$ext', bytes, ext == 'pdf' ? 'application/pdf' : 'image/jpeg');
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }
}

String enDigitsText(String s) => s.replaceAllMapped(RegExp('[۰-۹٠-٩]'), (m) {
      final c = m[0]!.codeUnitAt(0);
      return '${c >= 0x06F0 ? c - 0x06F0 : c - 0x0660}';
    });

/// One watched case: the official record, a team note, refresh, PDF, remove.
class WatchedCasePage extends StatefulWidget {
  const WatchedCasePage({super.key, required this.w});
  final Map<String, dynamic> w;
  @override
  State<WatchedCasePage> createState() => _WatchedCasePageState();
}

class _WatchedCasePageState extends State<WatchedCasePage> {
  late Map<String, dynamic> w = widget.w;
  late final note = TextEditingController(text: '${w['note'] ?? ''}');

  Future<void> _refresh() async {
    final r = await Navigator.push<dynamic>(context, MaterialPageRoute(builder: (_) => OnlineCasePage(
        q: OnlineCaseQuery(kind: 'watch', rowId: '', district: '${w['district']}', caseNo: '${w['case_no']}', portalUrl: '${w['portal_id']}'))));
    if (r is! CauseListPick || !mounted) return;
    try {
      await _db.rpc('watched_save', params: {'p': {...watchedRow(r), 'id': w['id']}});
      final list = await _db.rpc('watched_list') as List;
      final fresh = list.map((x) => Map<String, dynamic>.from(x as Map)).where((x) => x['id'] == w['id']).firstOrNull;
      if (fresh != null && mounted) setState(() => w = fresh);
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = watchedAsCase(w);
    return Scaffold(
      appBar: AppBar(title: Text(c.title.isEmpty ? c.caseNo : c.title), actions: [
        IconButton(
          tooltip: t('فہرست سے ہٹائیں', 'Remove from the list'),
          icon: const Icon(Icons.delete_outline),
          onPressed: () async {
            await _db.rpc('watched_remove', params: {'p_id': w['id']});
            if (context.mounted) Navigator.pop(context);
          },
        ),
      ]),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        if ('${w['warning']}'.isNotEmpty)
          Card(
              color: Colors.red.shade50,
              child: Padding(padding: const EdgeInsets.all(12), child: Text('⚠️ ${w['warning']}', style: TextStyle(color: Colors.red.shade900)))),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${t('کیس نمبر', 'Case No.')} ${[c.caseCategory, c.caseNo, c.caseYear].where((x) => x.isNotEmpty).join(' / ')}'),
              Text('${t('عدالت', 'Court')} ${c.courtName}'),
              if ('${w['status']}'.isNotEmpty) Text('${t('حالت', 'Status')} ${w['status']}'),
              if (c.institutionDate.isNotEmpty) Text('${t('دائری کی تاریخ', 'Instituted')} ${showDate(c.institutionDate)}'),
              if (c.next.isNotEmpty) Text('${t('اگلی پیشی', 'Next hearing')} ${dayName(c.next)} ${showDate(c.next)}  ·  ${c.stage}',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              Text('${t('آخری بار دیکھا', 'Last checked')} ${showDate('${w['checked_at'] ?? ''}'.split('T').first)}',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
            ]),
          ),
        ),
        TextField(
          controller: note,
          maxLines: 3,
          decoration: InputDecoration(labelText: t('ٹیم کا نوٹ', 'Team note')),
          onEditingComplete: () => _db.rpc('watched_note', params: {'p_id': w['id'], 'p_note': note.text}),
          onTapOutside: (_) => _db.rpc('watched_note', params: {'p_id': w['id'], 'p_note': note.text}),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.tonalIcon(onPressed: _refresh, icon: const Icon(Icons.travel_explore), label: Text(t('سائٹ سے تازہ کریں', 'Refresh from the site'))),
          FilledButton.tonalIcon(
            onPressed: () async {
              try {
                final bytes = Uint8List.fromList(await casePdf(c));
                if (context.mounted) await saveOrSend(context, '${c.caseNo} ${t('سرکاری ریکارڈ', 'official record')}.pdf', bytes, 'application/pdf');
              } catch (e) {
                if (context.mounted) toast(context, '$e');
              }
            },
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: Text(t('سرکاری ریکارڈ PDF', 'Official record PDF')),
          ),
        ]),
        Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 6),
          child: Text('${t('پیشیاں', 'Hearings')} (${c.history.length})', style: const TextStyle(fontWeight: FontWeight.bold, color: brand)),
        ),
        for (final h in c.history.reversed)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${dayName(h.date)} ${showDate(h.date)}  ·  ${h.stage}', style: const TextStyle(fontWeight: FontWeight.bold)),
                if (h.proceedings.isNotEmpty) Text(h.proceedings),
                if (h.judge.isNotEmpty) Text(h.judge, style: TextStyle(color: Colors.grey.shade700)),
                if (h.next.isNotEmpty) Text('${t('اگلی تاریخ', 'Next date')} ${showDate(h.next)}', style: TextStyle(color: Colors.grey.shade700)),
              ]),
            ),
          ),
      ]),
    );
  }
}

/// On a person's own case: share it with the team for help (clear consent), or withdraw.
class HelpShareTile extends StatefulWidget {
  const HelpShareTile({super.key, required this.f});
  final Follow f;
  @override
  State<HelpShareTile> createState() => _HelpShareTileState();
}

class _HelpShareTileState extends State<HelpShareTile> {
  Map<String, dynamic>? mine;
  bool busy = false, loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await _db.rpc('my_help_shares') as List;
      final m = r.map((x) => Map<String, dynamic>.from(x as Map)).where((x) => x['follow_id'] == widget.f.id).firstOrNull;
      if (mounted) setState(() => (mine = m, loaded = true));
    } catch (_) {
      if (mounted) setState(() => loaded = false);
    }
  }

  Future<void> _share() async {
    final f = widget.f;
    final papers = LocalFiles.supported ? await LocalFiles.I.ofCase(f.id) : <Map<String, dynamic>>[];
    final pick = {for (final p in papers) p['id']: false};
    final msg = TextEditingController();
    var agree = false;
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: Text(t('ٹیم سے مدد مانگیں', 'Ask the team for help')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t('آپ کے کیس کا نام، نمبر، عدالت، آپ کا نام اور نمبر، اور جو کاغذات آپ نیچے چنیں، ہماری ٹیم کو دکھائی دیں گے تاکہ ٹیم آپ کے کیس پر نظر رکھ سکے۔ آپ جب چاہیں واپس لے سکتے ہیں، تب ٹیم کے پاس سے یہ کاغذات مٹ جائیں گے۔',
                  'The team will see your case name, number and court, your name and number, and the papers you pick below, so it can keep an eye on your case. You can withdraw any time, and the shared papers are then deleted.'),
                  style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 8),
              TextField(controller: msg, maxLines: 3, decoration: InputDecoration(labelText: t('ٹیم کے لیے پیغام', 'Message for the team'))),
              if (papers.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(t('کون سے کاغذات بھیجیں؟', 'Which papers to share?'), style: const TextStyle(fontWeight: FontWeight.bold)),
                for (final p in papers)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    value: pick[p['id']],
                    title: Text('${p['name']}'),
                    onChanged: (v) => set(() => pick[p['id']] = v == true),
                  ),
              ],
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: agree,
                title: Text(t('میں اپنی مرضی سے یہ ٹیم کو دکھانے کی اجازت دیتا ہوں', 'I agree to share this with the team')),
                onChanged: (v) => set(() => agree = v == true),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('واپس', 'Back'))),
            FilledButton(onPressed: agree ? () => Navigator.pop(d, true) : null, child: Text(t('بھیجیں', 'Share'))),
          ],
        ),
      ),
    );
    if (ok != true) return;
    setState(() => busy = true);
    final uploaded = <Map<String, dynamic>>[];
    try {
      final uid = Store.I.me!.id;
      for (final p in papers.where((p) => pick[p['id']] == true)) {
        final ext = '${p['file']}'.split('.').last.toLowerCase();
        final path = '$uid/${f.id}/${p['id']}.$ext';
        final bytes = await LocalFiles.I.readBytes(p);
        await _db.storage.from('team-help').uploadBinary(path, bytes,
            fileOptions: FileOptions(upsert: true, contentType: ext == 'pdf' ? 'application/pdf' : (ext == 'png' ? 'image/png' : 'image/jpeg')));
        uploaded.add({'path': path, 'name': p['name'], 'hearing': p['hearing'] ?? ''});
      }
      await _db.rpc('help_share_save', params: {
        'p_follow': f.id, 'p_title': f.title, 'p_case_no': f.shownNo, 'p_court': '${f.courtName} ${f.district}'.trim(),
        'p_portal': '${Store.I.officials[f.officialCaseId]?['portal_id'] ?? ''}', 'p_message': msg.text, 'p_files': uploaded,
      });
      if (mounted) toast(context, t('ٹیم کو بھیج دیا گیا', 'Shared with the team'));
      await _load();
    } catch (e) {
      if (uploaded.isNotEmpty) {
        try {
          await _db.storage.from('team-help').remove([for (final u in uploaded) '${u['path']}']);
        } catch (_) {}
      }
      if (mounted) toast(context, '$e'.contains('help_share') || '$e'.contains('team-help') ? t('server پر $_phase چلانا باقی ہے', 'Run $_phase on the server first') : '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _withdraw() async {
    final m = mine;
    if (m == null) return;
    setState(() => busy = true);
    try {
      final paths = [for (final x in (m['files'] as List? ?? [])) '${(x as Map)['path']}'];
      if (paths.isNotEmpty) await _db.storage.from('team-help').remove(paths);
      await _db.rpc('help_share_withdraw', params: {'p_id': m['id']});
      if (mounted) toast(context, t('واپس لے لیا، ٹیم کے پاس سے کاغذات مٹ گئے', 'Withdrawn; the shared papers are deleted'));
      await _load();
    } catch (e) {
      if (mounted) toast(context, '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!serverMode || !loaded) return const SizedBox.shrink();
    final m = mine;
    return Card(
      child: ListTile(
        leading: Icon(m == null ? Icons.volunteer_activism_outlined : Icons.verified_user, color: brand),
        title: Text(m == null ? t('ٹیم سے مدد مانگیں', 'Ask the team for help') : t('یہ کیس ٹیم کے ساتھ شیئر ہے', 'This case is shared with the team')),
        subtitle: Text(m == null
            ? t('آپ کی اجازت سے ٹیم آپ کے کیس پر نظر رکھے گی', 'With your consent the team keeps an eye on your case')
            : t('${(m['files'] as List? ?? []).length} کاغذات شیئر ہیں۔ جب چاہیں واپس لے لیں۔', '${(m['files'] as List? ?? []).length} papers shared. Withdraw any time.')),
        trailing: busy
            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
            : (m == null
                ? FilledButton(onPressed: _share, child: Text(t('شیئر', 'Share')))
                : OutlinedButton(onPressed: _withdraw, child: Text(t('واپس لیں', 'Withdraw')))),
      ),
    );
  }
}
