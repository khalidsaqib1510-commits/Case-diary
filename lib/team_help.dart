import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auto_check.dart';
import 'case_record.dart';
import 'cause_list.dart';
import 'common.dart';
import 'local_files.dart';
import 'models.dart';
import 'lawyer.dart' show pickOfficialCourt;
import 'online_case.dart';
import 'places.dart';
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
              onPressed: () async {
                final how = await showModalBottomSheet<String>(
                  context: context,
                  builder: (c) => SafeArea(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      ListTile(
                        leading: const Icon(Icons.newspaper),
                        title: Text(t('خبر سے کیس ڈھونڈیں (فریقین کے نام، عدالت، تاریخ)', 'Find a case from a news story (names, court, date)')),
                        onTap: () => Navigator.pop(c, 'find'),
                      ),
                      ListTile(
                        leading: const Icon(Icons.pin_outlined),
                        title: Text(t('کیس نمبر معلوم ہے', 'I know the case number')),
                        onTap: () => Navigator.pop(c, 'no'),
                      ),
                    ]),
                  ),
                );
                if (!context.mounted) return;
                if (how == 'no') await _add();
                if (how == 'find') {
                  await Navigator.push(context, MaterialPageRoute(builder: (_) => const FindCasePage()));
                  _reload();
                }
              },
              icon: const Icon(Icons.add),
              label: Text(t('کیس شامل کریں', 'Add case'))),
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
                          '${stepLabel('${w['step'] ?? 'papers'}')}${'${w['lawyer_name'] ?? ''}'.isEmpty ? '' : '  ·  ${w['lawyer_name']}'}',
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

  Future<void> _reloadRow() async {
    try {
      final list = await _db.rpc('watched_list') as List;
      final fresh = list.map((x) => Map<String, dynamic>.from(x as Map)).where((x) => x['id'] == w['id']).firstOrNull;
      if (fresh != null && mounted) setState(() => w = fresh);
    } catch (_) {}
  }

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
        _Steps(w: w, changed: _reloadRow),
        _Papers(w: w, changed: _reloadRow),
        _FreeLawyer(w: w, changed: _reloadRow),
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
/// The same tile on a lawyer's own case (c set): the lawyer chooses, per case, to share its court papers.
class HelpShareTile extends StatefulWidget {
  const HelpShareTile({super.key, this.f, this.c});
  final Follow? f;
  final CaseRec? c;
  @override
  State<HelpShareTile> createState() => _HelpShareTileState();
}

class _HelpShareTileState extends State<HelpShareTile> {
  Map<String, dynamic>? mine, asked;
  bool busy = false, loaded = false;
  bool get lawyer => widget.c != null;
  String get caseId => widget.c?.id ?? widget.f!.id;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await _db.rpc('my_help_shares') as List;
      final m = r.map((x) => Map<String, dynamic>.from(x as Map))
          .where((x) => (lawyer ? x['case_id'] : x['follow_id']) == caseId).firstOrNull;
      Map<String, dynamic>? q;
      if (lawyer) {
        try {
          final rq = await _db.rpc('my_paper_requests') as List;
          q = rq.map((x) => Map<String, dynamic>.from(x as Map)).where((x) => x['case_id'] == caseId).firstOrNull;
        } catch (_) {}
      }
      if (mounted) setState(() => (mine = m, asked = q, loaded = true));
    } catch (_) {
      if (mounted) setState(() => loaded = false);
    }
  }

  Future<void> _share() async {
    final papers = LocalFiles.supported ? [...await LocalFiles.I.ofCase(caseId)] : <Map<String, dynamic>>[];
    if (lawyer && papers.isEmpty) {
      return toast(context, t('اس کیس میں ابھی کوئی کاغذ نہیں۔ پہلے پیشی پر کاغذ لگائیں، پھر شیئر کریں۔',
          'This case has no papers yet. Attach papers to a hearing first, then share.'));
    }
    final pick = {for (final p in papers) p['id']: false};
    final msg = TextEditingController();
    var agree = false;
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: Text(lawyer ? t('اس کیس کے عدالتی کاغذات ٹیم کو دکھائیں', 'Show this case\'s court papers to the team') : t('ٹیم سے میرا کیس چیک کروائیں', 'Have the team check my case')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (asked != null && '${asked!['note']}'.isNotEmpty)
                Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('${t('ٹیم کا پیغام', 'From the team')} ${asked!['note']}')),
              if (lawyer)
                Text(t('صرف وہ کاغذات جو آپ نیچے چنیں (حکم نامے، درخواستیں، بیانات وغیرہ) ٹیم کے server پر جائیں گے اور ٹیم انہیں پڑھ سکے گی، ساتھ اس کیس کا نام، نمبر، عدالت اور آپ کا نام اور نمبر۔ آپ کے ذاتی نوٹ، کلائنٹ کے نام اور نمبر اور جو کاغذ نہ چنا جائے وہ آپ کے فون پر ہی رہیں گے۔ آپ جب چاہیں واپس لے سکتے ہیں، تب ٹیم کے پاس سے یہ کاغذات مٹ جائیں گے۔',
                    'Only the papers you tick below (orders, petitions, statements and so on) go to the team\'s server, and the team will be able to read them, with this case\'s name, number and court and your name and number. Your private notes, client names and numbers, and any paper you do not tick stay on your phone. You can withdraw any time, and the shared papers are then deleted.'),
                    style: const TextStyle(fontSize: 13))
              else
              Text(t('آپ کا کیس ٹیم کی نگرانی کی فہرست میں چلا جائے گا۔ کیس کا نام، نمبر، عدالت، آپ کا نام اور نمبر، اور جو کاغذات آپ نیچے چنیں یا ان کی تصویر لیں، ٹیم پڑھ سکے گی تاکہ عدالتی کاروائی جانچ سکے۔ آپ کے وکیل یا کسی اور کو اس کی اطلاع نہیں جائے گی۔ آپ جب چاہیں واپس لے سکتے ہیں، تب ٹیم کے پاس سے یہ کاغذات مٹ جائیں گے۔',
                  'Your case goes on the team\'s watch list. The team will be able to read your case name, number and court, your name and number, and the papers you pick or photograph below, to check the court proceedings. Your lawyer and others are not told. You can withdraw any time, and the shared papers are then deleted.'),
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
                    subtitle: '${p['hearing'] ?? ''}'.isEmpty ? null : Text(showDate('${p['hearing']}')),
                    onChanged: (v) => set(() => pick[p['id']] = v == true),
                  ),
              ],
              if (!lawyer && LocalFiles.supported)
                Wrap(spacing: 6, children: [
                  for (final src in [ImageSource.camera, ImageSource.gallery])
                    TextButton.icon(
                      icon: Icon(src == ImageSource.camera ? Icons.photo_camera_outlined : Icons.photo_library_outlined),
                      label: Text(src == ImageSource.camera ? t('کاغذ کی تصویر لیں', 'Photo of a paper') : t('گیلری سے', 'From gallery')),
                      onPressed: () async {
                        final x = await ImagePicker().pickImage(source: src, imageQuality: 70, maxWidth: 2000);
                        if (x == null) return;
                        final e = await LocalFiles.I.add(caseId, await x.readAsBytes(), '${t('عدالتی کاغذ', 'Court paper')} ${papers.length + 1}', 'jpg', kind: 'photo');
                        docsVersion.value++;
                        set(() {
                          papers.add(e);
                          pick[e['id']] = true;
                        });
                      },
                    ),
                ]),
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
            FilledButton(onPressed: agree && (!lawyer || pick.values.any((v) => v)) ? () => Navigator.pop(d, true) : null, child: Text(t('بھیجیں', 'Share'))),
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
        final path = '$uid/$caseId/${p['id']}.$ext';
        final bytes = await LocalFiles.I.readBytes(p);
        await _db.storage.from('team-help').uploadBinary(path, bytes,
            fileOptions: FileOptions(upsert: true, contentType: ext == 'pdf' ? 'application/pdf' : (ext == 'png' ? 'image/png' : 'image/jpeg')));
        uploaded.add({'path': path, 'name': p['name'], 'hearing': p['hearing'] ?? ''});
      }
      final c = widget.c, f = widget.f;
      if (c != null) {
        // only the case's own heading goes along: never client names or numbers, never notes
        await _db.rpc('help_share_case_save', params: {
          'p_case': c.id, 'p_title': c.title, 'p_case_no': [c.caseNo, c.caseYear].where((x) => x.isNotEmpty).join('/'),
          'p_court': '${c.courtName} ${c.district}'.trim(),
          'p_portal': c.portalId.isNotEmpty ? c.portalId : '${Store.I.officials[c.officialCaseId]?['portal_id'] ?? ''}',
          'p_message': msg.text, 'p_files': uploaded,
        });
      } else {
        await _db.rpc('help_share_save', params: {
          'p_follow': f!.id, 'p_title': f.title, 'p_case_no': f.shownNo, 'p_court': '${f.courtName} ${f.district}'.trim(),
          'p_portal': '${Store.I.officials[f.officialCaseId]?['portal_id'] ?? ''}', 'p_message': msg.text, 'p_files': uploaded,
        });
      }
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
    if (lawyer && m == null && asked != null) {
      return Card(
        color: Colors.amber.shade50,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t('ایپ ٹیم نے اس کیس کے عدالتی کاغذات دیکھنے کی درخواست کی ہے', 'The app team asks to see this case\'s court papers'),
                style: const TextStyle(fontWeight: FontWeight.bold)),
            if ('${asked!['note']}'.isNotEmpty) Text('${asked!['note']}'),
            Text(t('یہ آپ کی مرضی ہے۔ آپ خود چنیں گے کہ کون سے کاغذ جائیں۔', 'It is your choice. You pick which papers go.'),
                style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
            Wrap(spacing: 8, children: [
              FilledButton(onPressed: busy ? null : _share, child: Text(t('کاغذات چنیں', 'Pick papers'))),
              OutlinedButton(
                onPressed: busy
                    ? null
                    : () async {
                        await _db.rpc('paper_request_decline', params: {'p_id': asked!['id']});
                        await _load();
                      },
                child: Text(t('انکار', 'Decline')),
              ),
            ]),
          ]),
        ),
      );
    }
    return Card(
      child: ListTile(
        leading: Icon(m == null ? Icons.volunteer_activism_outlined : Icons.verified_user, color: brand),
        title: Text(m == null
            ? (lawyer ? t('عدالتی کاغذات ٹیم کو دکھائیں', 'Show court papers to the team') : t('ٹیم سے میرا کیس چیک کروائیں', 'Have the team check my case'))
            : t('یہ کیس ٹیم کے ساتھ شیئر ہے', 'This case is shared with the team')),
        subtitle: Text(m == null
            ? (lawyer
                ? t('بند ہے۔ صرف آپ کے چنے ہوئے کاغذات جائیں گے، نوٹ اور کلائنٹ کی معلومات نہیں۔', 'Off. Only the papers you pick go, never notes or client details.')
                : t('آپ کی اجازت سے ٹیم آپ کے کیس کی کاروائی پر نظر رکھے گی۔ وکیل کو اطلاع نہیں جاتی۔', 'With your consent the team watches your case\'s proceedings. Your lawyer is not told.'))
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


const watchSteps = ['papers', 'checking', 'problem', 'lawyer', 'closed'];

String stepLabel(String s) => switch (s) {
      'checking' => t('جانچ ہو رہی ہے', 'Being checked'),
      'problem' => t('غلطی ملی', 'Problem found'),
      'lawyer' => t('وکیل مقرر', 'Lawyer assigned'),
      'closed' => t('بند', 'Closed'),
      _ => t('کاغذات کا انتظار', 'Papers awaited'),
    };

class _Steps extends StatelessWidget {
  const _Steps({required this.w, required this.changed});
  final Map<String, dynamic> w;
  final Future<void> Function() changed;

  @override
  Widget build(BuildContext context) {
    final now = '${w['step'] ?? 'papers'}';
    final log = [for (final x in (w['step_log'] as List? ?? [])) Map<String, dynamic>.from(x as Map)];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t('مرحلہ', 'Step'), style: const TextStyle(fontWeight: FontWeight.bold, color: brand)),
          Wrap(spacing: 6, runSpacing: 4, children: [
            for (final s in watchSteps)
              ChoiceChip(
                label: Text(stepLabel(s)),
                selected: s == now,
                onSelected: s == now
                    ? null
                    : (_) async {
                        final n = TextEditingController();
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (d) => AlertDialog(
                            title: Text(stepLabel(s)),
                            content: TextField(controller: n, maxLines: 3, decoration: InputDecoration(labelText: t('مختصر نوٹ (اختیاری)', 'Short note (optional)'))),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('واپس', 'Back'))),
                              FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t('ٹھیک', 'OK'))),
                            ],
                          ),
                        );
                        if (ok != true) return;
                        try {
                          await _db.rpc('watched_set_step', params: {'p_id': w['id'], 'p_step': s, 'p_note': n.text});
                          await changed();
                        } catch (e) {
                          if (context.mounted) toast(context, '$e'.contains('watched_set_step') ? t('server پر phase49 چلانا باقی ہے', 'Run phase49 on the server first') : '$e');
                        }
                      },
              ),
          ]),
          for (final x in log.reversed.take(8))
            Text('${showDate('${x['at']}'.split('T').first)}  ${stepLabel('${x['step']}')}${'${x['note']}'.isEmpty ? '' : '  ·  ${x['note']}'}',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
        ]),
      ),
    );
  }
}

/// Papers on a watched case: ones the team got (with where from), and ones the party shared by consent.
class _Papers extends StatefulWidget {
  const _Papers({required this.w, required this.changed});
  final Map<String, dynamic> w;
  final Future<void> Function() changed;
  @override
  State<_Papers> createState() => _PapersState();
}

class _PapersState extends State<_Papers> {
  List<Map<String, dynamic>> party = [];
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _party();
  }

  Future<void> _party() async {
    final hid = '${widget.w['help_id'] ?? ''}';
    if (hid.isEmpty) return;
    try {
      final r = await _db.rpc('team_help_list') as List;
      final h = r.map((x) => Map<String, dynamic>.from(x as Map)).where((x) => x['id'] == hid).firstOrNull;
      if (h != null && mounted) {
        setState(() => party = [for (final f in (h['files'] as List? ?? [])) {...Map<String, dynamic>.from(f as Map), 'source': '${t('فریق نے خود بھیجا', 'Sent by the party')} (${h['name']})'}]);
      }
    } catch (_) {}
  }

  Future<void> _open(String path, String name) async {
    try {
      final bytes = await _db.storage.from('team-help').download(path);
      if (!mounted) return;
      final ext = path.split('.').last.toLowerCase();
      await saveOrSend(context, '$name.$ext', bytes, ext == 'pdf' ? 'application/pdf' : 'image/jpeg');
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  Future<void> _add() async {
    final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png']);
    if (r.isEmpty || !mounted) return;
    final file = r.first;
    final name = TextEditingController(text: file.name.replaceAll(RegExp(r'\.[^.]+$'), ''));
    final src = TextEditingController(text: t('عدالت سے مصدقہ نقل', 'Certified copy from the court'));
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(t('کاغذ شامل کریں', 'Add a paper')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: InputDecoration(labelText: t('کاغذ کا نام', 'Name of the paper'))),
          TextField(controller: src, decoration: InputDecoration(labelText: t('یہ کہاں سے آیا', 'Where it came from'))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t('شامل کریں', 'Add'))),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => busy = true);
    try {
      final ext = (file.extension ?? 'pdf').toLowerCase();
      final path = 'team/${widget.w['id']}/${DateTime.now().millisecondsSinceEpoch}.$ext';
      await _db.storage.from('team-help').uploadBinary(path, await file.readAsBytes(),
          fileOptions: FileOptions(contentType: ext == 'pdf' ? 'application/pdf' : (ext == 'png' ? 'image/png' : 'image/jpeg')));
      await _db.rpc('watched_add_paper', params: {'p_id': widget.w['id'], 'p_path': path, 'p_name': name.text, 'p_source': src.text});
      await widget.changed();
    } catch (e) {
      if (mounted) toast(context, '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final team = [for (final x in (widget.w['papers'] as List? ?? [])) Map<String, dynamic>.from(x as Map)];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('${t('کاغذات', 'Papers')} (${team.length + party.length})', style: const TextStyle(fontWeight: FontWeight.bold, color: brand))),
            busy
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : TextButton.icon(onPressed: _add, icon: const Icon(Icons.upload_file), label: Text(t('شامل کریں', 'Add'))),
          ]),
          if (team.isEmpty && party.isEmpty)
            Text(t('ابھی کوئی کاغذ نہیں۔ فریق خود بھیج سکتا ہے، یا عدالت سے مصدقہ نقل لے کر یہاں لگائیں۔',
                'No paper yet. The party can send their own, or add a certified copy from the court here.'),
                style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
          for (final x in [...party, ...team])
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: const Icon(Icons.description_outlined),
              title: Text('${x['name']}'),
              subtitle: Text('${x['source'] ?? ''}${'${x['added_at'] ?? ''}'.isEmpty ? '' : '  ·  ${showDate('${x['added_at']}'.split('T').first)}'}'),
              onTap: () => _open('${x['path']}', '${x['name']}'),
              trailing: '${x['path']}'.startsWith('team/')
                  ? IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () async {
                        try {
                          await _db.storage.from('team-help').remove(['${x['path']}']);
                        } catch (_) {}
                        await _db.rpc('watched_remove_paper', params: {'p_id': widget.w['id'], 'p_path': x['path']});
                        await widget.changed();
                      },
                    )
                  : null,
            ),
        ]),
      ),
    );
  }
}

/// A lawyer who takes free cases, picked by the team for this case.
class _FreeLawyer extends StatelessWidget {
  const _FreeLawyer({required this.w, required this.changed});
  final Map<String, dynamic> w;
  final Future<void> Function() changed;

  Future<void> _pick(BuildContext context) async {
    var q = '${w['district'] ?? ''}';
    final qc = TextEditingController(text: q);
    Future<List> load() async => await _db.rpc('team_free_lawyers', params: {'p_q': q}) as List;
    var future = load();
    final picked = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: Text(t('مفت کیس لینے والے وکیل', 'Lawyers who take free cases')),
          content: SizedBox(
            width: 520,
            height: 440,
            child: Column(children: [
              TextField(
                controller: qc,
                decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: t('شہر، بار یا نام', 'City, bar or name')),
                onSubmitted: (v) => set(() {
                  q = v.trim();
                  future = load();
                }),
              ),
              Expanded(
                child: FutureBuilder<List>(
                  future: future,
                  builder: (c, s) {
                    if (s.hasError) return Center(child: Text(t('server پر phase49 چلائیں', 'Run phase49 on the server first')));
                    if (!s.hasData) return const Center(child: CircularProgressIndicator());
                    if (s.data!.isEmpty) {
                      return Center(child: Text(t('کوئی وکیل نہیں ملا۔ وکیل اپنی سیٹنگ میں "مفت کیس لیتا ہوں" آن کر سکتے ہیں۔',
                          'No lawyer found. Lawyers can turn on "I take free cases" in their settings.')));
                    }
                    return ListView(children: [
                      for (final x in s.data!)
                        ListTile(
                          title: Text('${(x as Map)['name']}'),
                          subtitle: Text([x['city'], x['bar'], '${t('زیر کار', 'Now on')} ${x['on_cases']}']
                              .where((v) => '$v'.trim().isNotEmpty).join('  ·  ')),
                          onTap: () => Navigator.pop(d, Map<String, dynamic>.from(x)),
                        ),
                    ]);
                  },
                ),
              ),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(d), child: Text(t('واپس', 'Back')))],
        ),
      ),
    );
    if (picked == null) return;
    try {
      await _db.rpc('watched_assign_lawyer', params: {'p_id': w['id'], 'p_lawyer': picked['id']});
      await changed();
    } catch (e) {
      if (context.mounted) toast(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = '${w['lawyer_name'] ?? ''}';
    return Card(
      child: ListTile(
        leading: const Icon(Icons.gavel, color: brand),
        title: Text(name.isEmpty ? t('وکیل مقرر نہیں', 'No lawyer assigned') : name),
        subtitle: Text(name.isEmpty
            ? t('ان وکیلوں میں سے چنیں جو مفت کیس لیتے ہیں', 'Pick from lawyers who take free cases')
            : '${w['lawyer_phone'] ?? ''}'),
        trailing: Wrap(children: [
          if (name.isNotEmpty) IconButton(onPressed: () => callNumber('${w['lawyer_phone']}'), icon: const Icon(Icons.call)),
          TextButton(onPressed: () => _pick(context), child: Text(name.isEmpty ? t('چنیں', 'Pick') : t('بدلیں', 'Change'))),
        ]),
      ),
    );
  }
}

/// Find a case from what a news story gives: party names, district or court, a rough date.
/// First the official records already in the app; then the official site's cause list of one court and day
/// (the site has no search by names, so it needs the court and one date the case was fixed).
class FindCasePage extends StatefulWidget {
  const FindCasePage({super.key});
  @override
  State<FindCasePage> createState() => _FindCasePageState();
}

class _FindCasePageState extends State<FindCasePage> {
  final a = TextEditingController(), b = TextEditingController(), district = TextEditingController(), nature = TextEditingController();
  Map<String, dynamic>? court;
  String date = '';
  List<Map<String, dynamic>>? hits;
  bool busy = false;

  List<String> get words => {...nameWords(a.text), ...nameWords(b.text)}.where((w) => w != 'محمد' && w != 'muhammad').toList();

  Future<void> _searchApp() async {
    if (words.isEmpty && district.text.trim().isEmpty && court == null) {
      return toast(context, t('کم از کم ایک فریق کا نام یا ضلع لکھیں', 'Type at least one party name or the district'));
    }
    setState(() => busy = true);
    try {
      final r = await _db.rpc('team_find_official', params: {
        'p_district': district.text.trim(), 'p_court': court == null ? '' : '${court!['label']}'.split(',').first, 'p_words': words,
      }) as List;
      final list = [for (final x in r) Map<String, dynamic>.from(x as Map)];
      for (final x in list) {
        var s = 0;
        for (final w in words) {
          if (placeNorm('${x['title']}').contains(placeNorm(w))) s += 3;
        }
        if (nature.text.trim().isNotEmpty && wordsFound('${x['case_nature']} ${x['title']}', nature.text.trim()) > 0) s += 1;
        x['score'] = s;
      }
      list.sort((p, q) => (q['score'] as int).compareTo(p['score'] as int));
      setState(() => hits = list);
    } catch (e) {
      if (mounted) toast(context, '$e'.contains('team_find_official') ? t('server پر phase49 چلانا باقی ہے', 'Run phase49 on the server first') : '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _watch(Map<String, dynamic> o) async {
    try {
      await _db.rpc('watched_from_official', params: {'p_official': o['id']});
      if (mounted) toast(context, t('نگرانی کی فہرست میں شامل ہو گیا', 'Added to the watch list'));
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  Future<void> _searchSite() async {
    if (court == null || '${court!['ext_id'] ?? ''}'.isEmpty) {
      return toast(context, t('سرکاری سائٹ پر ناموں سے تلاش نہیں ہوتی۔ پہلے عدالت چنیں، پھر وہ ایک دن جب کیس لگا ہو۔',
          'The official site cannot search by names. Pick the court first, then one day the case was fixed.'));
    }
    final picked = date.isNotEmpty ? date : await pickCauseListDate(context, '');
    if (picked == null || !mounted) return;
    final r = await Navigator.push<CauseListPick>(context, MaterialPageRoute(builder: (_) => CauseListPage(
        q: CauseListQuery(district: '${court!['district'] ?? district.text}', courtExtId: '${court!['ext_id']}', courtLabel: '${court!['label']}',
            date: picked, partyA: a.text, partyB: b.text, nature: nature.text))));
    if (r == null || !mounted) return;
    try {
      await _db.rpc('watched_save', params: {'p': watchedRow(r, district: '${court!['district'] ?? district.text}')});
      if (mounted) toast(context, t('نگرانی کی فہرست میں شامل ہو گیا', 'Added to the watch list'));
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('خبر سے کیس ڈھونڈیں', 'Find a case from the news'))),
        body: ListView(padding: const EdgeInsets.all(12), children: [
          TextField(controller: a, decoration: InputDecoration(labelText: t('ایک فریق کا نام', 'One party\'s name'))),
          TextField(controller: b, decoration: InputDecoration(labelText: t('دوسرے فریق کا نام (اگر معلوم ہو)', 'Other party\'s name (if known)'))),
          TextField(controller: district, decoration: InputDecoration(labelText: t('ضلع یا تحصیل', 'District or tehsil'))),
          TextField(controller: nature, decoration: InputDecoration(labelText: t('کیس کی قسم (اگر معلوم ہو)', 'Kind of case (if known)'))),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.account_balance),
            label: Text(court == null ? t('عدالت چنیں (اگر معلوم ہو)', 'Pick the court (if known)') : '${court!['label']}'),
            onPressed: () async {
              final c = await pickOfficialCourt(context, district.text);
              if (c != null) setState(() => court = c);
            },
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.event),
            label: Text(date.isEmpty ? t('کوئی ایک دن جب کیس لگا (اگر معلوم ہو)', 'One day the case was fixed (if known)') : showDate(date)),
            onPressed: () async {
              final d = await pickCauseListDate(context, '');
              if (d != null) setState(() => date = d);
            },
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: busy ? null : _searchApp,
            icon: const Icon(Icons.search),
            label: Text(t('ایپ میں موجود سرکاری ریکارڈ میں ڈھونڈیں', 'Search official records already in the app')),
          ),
          const SizedBox(height: 6),
          FilledButton.tonalIcon(
            onPressed: _searchSite,
            icon: const Icon(Icons.travel_explore),
            label: Text(t('سرکاری سائٹ پر ڈھونڈیں (عدالت اور دن ضروری)', 'Search the official site (court and day needed)')),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
                t('سرکاری سائٹ پر صرف کیس نمبر یا کسی عدالت کی ایک دن کی فہرست سے کیس ملتا ہے، ناموں سے نہیں۔ خبر میں عدالت اور کوئی پیشی کی تاریخ ہو تو سائٹ والا بٹن، ورنہ پہلا بٹن۔',
                    'The official site finds a case only by its number or from one court\'s list of one day, not by names. Use the site button when the news gives the court and a hearing date, else the first button.'),
                style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
          ),
          if (busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
          if (hits != null && hits!.isEmpty)
            Padding(padding: const EdgeInsets.all(16), child: Text(t('ایپ کے ریکارڈ میں نہیں ملا۔ سرکاری سائٹ والا بٹن آزمائیں۔', 'Not in the app\'s records. Try the official site button.'))),
          for (final o in hits ?? const <Map<String, dynamic>>[])
            Card(
              child: ListTile(
                title: Text('${o['title']}'.isEmpty ? '${o['case_no']}' : '${o['title']}'),
                subtitle: Text([
                  [o['case_nature'], o['case_no'], o['case_year']].where((x) => '$x'.isNotEmpty).join(' / '),
                  '${o['judge']}'.isNotEmpty ? '${o['judge']}' : '${o['court_name']}',
                  if ('${o['next_date']}'.isNotEmpty) '${t('اگلی پیشی', 'Next')} ${showDate('${o['next_date']}')}',
                ].where((x) => x.trim().isNotEmpty).join('\n')),
                isThreeLine: true,
                trailing: FilledButton(onPressed: () => _watch(o), child: Text(t('نگرانی', 'Watch'))),
              ),
            ),
        ]),
      );
}

/// Lawyer setting: willing to take free cases the team brings (their own choice).
class FreeCasesTile extends StatefulWidget {
  const FreeCasesTile({super.key});
  @override
  State<FreeCasesTile> createState() => _FreeCasesTileState();
}

class _FreeCasesTileState extends State<FreeCasesTile> {
  bool? on;

  @override
  void initState() {
    super.initState();
    _db.rpc('my_free_cases').then((v) {
      if (mounted) setState(() => on = v == true);
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    if (on == null) return const SizedBox.shrink();
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      secondary: const Icon(Icons.volunteer_activism_outlined),
      title: Text(t('میں ضرورت مند لوگوں کے مفت کیس لیتا ہوں', 'I take free cases for people in need')),
      subtitle: Text(t('آن کریں تو ایپ ٹیم کسی کیس کے لیے آپ سے رابطہ کر سکتی ہے۔ ماننا یا نہ ماننا آپ کی مرضی ہے۔',
          'If on, the app team may contact you about a case. Taking it is your choice.')),
      value: on!,
      onChanged: (v) async {
        setState(() => on = v);
        try {
          await _db.rpc('set_free_cases', params: {'p_on': v});
        } catch (e) {
          if (context.mounted) toast(context, '$e');
          setState(() => on = !v);
        }
      },
    );
  }
}
