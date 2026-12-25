import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auto_check.dart';
import 'cause_list.dart';
import 'common.dart';
import 'lawyer.dart' show DateField;
import 'store.dart';
import 'team_help.dart';

SupabaseClient get _db => Supabase.instance.client;

/// Sends an urgent official fact to the team's call list. The server keeps it only when the team has switched the
/// call service on for this person and the person agreed to be called. Errors are ignored (no network, old SQL).
Future<void> reportUrgent({required String kind, required String caseKind, required String caseId, required String title,
    required String caseNo, String court = '', String text = '', String next = ''}) async {
  if (!serverMode) return;
  try {
    await _db.rpc('report_urgent', params: {
      'p_kind': kind, 'p_case_kind': caseKind, 'p_case_id': caseId, 'p_title': title, 'p_case_no': caseNo,
      'p_court': court, 'p_text': text, 'p_next': next,
    });
  } catch (_) {}
}

/// Account page: the person agrees (or not) that the team may phone them in an emergency on a case.
class TeamCallTile extends StatefulWidget {
  const TeamCallTile({super.key});
  @override
  State<TeamCallTile> createState() => _TeamCallTileState();
}

class _TeamCallTileState extends State<TeamCallTile> {
  Map<String, dynamic>? me;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await _db.rpc('my_call_service');
      if (mounted) setState(() => me = Map<String, dynamic>.from(r as Map));
    } catch (_) {}
  }

  Future<void> _set(bool ok) async {
    final phone2 = TextEditingController(text: me?['phone2'] ?? '');
    if (ok) {
      final go = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(t('ایمرجنسی میں ٹیم کال', 'Team call in an emergency')),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t(
                'اگر سرکاری ریکارڈ میں آپ کے کیس میں غیر حاضری، یکطرفہ کاروائی یا خارج ہونا لکھا آئے، یا پیشی اچانک بہت قریب لگ جائے، تو ہماری ٹیم آپ کو فون کر کے بتائے گی۔ اس کے لیے ٹیم روزانہ آپ کے کیسوں کا محفوظ سرکاری صفحہ بھی دیکھے گی، تاکہ آپ کا فون بند ہو تب بھی پتہ چل سکے۔ یہ سروس ٹیم آن کرتی ہے۔ ہم صرف سرکاری ریکارڈ کی بات بتاتے ہیں۔',
                'If the official record of your case shows absence, an ex-parte order or dismissal, or a hearing is suddenly very close, our team will phone you. For this the team will also look at the saved official page of your cases every day, so it is found even when your phone is off. The team switches this service on. We only tell you what the official record says.')),
            const SizedBox(height: 10),
            TextField(
                controller: phone2,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(labelText: t('دوسرا نمبر (اختیاری)', 'Second number (optional)'), hintText: '03001234567')),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('نہیں', 'No'))),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('ہاں، کال کریں', 'Yes, call me'))),
          ],
        ),
      );
      if (go != true) return;
    }
    try {
      await _db.rpc('set_call_consent', params: {'p_ok': ok, 'p_phone2': phone2.text});
      await _load();
    } catch (e) {
      if (mounted) toast(context, t('محفوظ نہیں ہوا', 'Not saved'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = me;
    if (m == null) return const SizedBox.shrink();
    final on = m['service_on'] == true;
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      secondary: const Icon(Icons.support_agent),
      title: Text(t('ایمرجنسی میں ٹیم مجھے فون کرے', 'Team may phone me in an emergency')),
      subtitle: Text(on
          ? t('آپ کے لیے ٹیم کال سروس آن ہے', 'The team call service is on for you')
          : t('یہ سروس ٹیم آن کرتی ہے۔ رضامندی ابھی دے دیں تو آن ہوتے ہی کام کرے گی۔', 'The team switches this service on. Agree now and it works as soon as it is on.')),
      value: m['consent'] == true,
      onChanged: _set,
    );
  }
}

/// Team: switch the call service on or off for one person (from their account sheet).
Future<void> editCallService(BuildContext context, String userId, String name) async {
  Map<String, dynamic> cur;
  try {
    cur = Map<String, dynamic>.from(await _db.rpc('team_call_service_get', params: {'p_user': userId}) as Map);
  } catch (e) {
    if (context.mounted) toast(context, t('phase43-team-calls.sql چلائیں', 'Run phase43-team-calls.sql first'));
    return;
  }
  if (!context.mounted) return;
  var on = cur['service_on'] == true;
  var until = (cur['until'] ?? '').toString();
  final note = TextEditingController(text: cur['note'] ?? '');
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text(t('ٹیم کال سروس: $name', 'Team call service: $name')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          SwitchListTile(
              contentPadding: EdgeInsets.zero, title: Text(t('سروس آن', 'Service on')), value: on, onChanged: (v) => set(() => on = v)),
          Text(cur['consent'] == true
              ? t('اس شخص نے کال کی رضامندی دی ہے', 'This person has agreed to be called')
              : t('اس شخص نے ابھی کال کی رضامندی نہیں دی، اس لیے فہرست میں نہیں آئے گا', 'This person has not agreed to calls yet, so nothing will be listed'),
              style: TextStyle(color: cur['consent'] == true ? Colors.green.shade800 : Colors.orange.shade900)),
          const SizedBox(height: 8),
          DateField(label: t('کب تک (خالی = بغیر حد)', 'Until (empty = no end)'), value: until, onChanged: (v) => set(() => until = v)),
          TextField(controller: note, decoration: InputDecoration(labelText: t('نوٹ (مثلاً فیس کی رسید)', 'Note (e.g. fee receipt)'))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('محفوظ کریں', 'Save'))),
        ],
      ),
    ),
  );
  if (ok != true) return;
  try {
    await _db.rpc('team_call_service_set',
        params: {'p_user': userId, 'p_on': on, 'p_until': until.isEmpty ? null : until, 'p_note': note.text});
    if (context.mounted) toast(context, t('محفوظ ہو گیا', 'Saved'));
  } catch (e) {
    if (context.mounted) toast(context, '$e');
  }
}

/// Team: urgent cases to phone, with a call button and "called" / "no answer" marks.
class UrgentCallsPage extends StatefulWidget {
  const UrgentCallsPage({super.key});
  @override
  State<UrgentCallsPage> createState() => _UrgentCallsPageState();
}

class _UrgentCallsPageState extends State<UrgentCallsPage> {
  bool open = true;
  late Future<List<Map<String, dynamic>>> rows = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final r = await _db.rpc('team_urgent_list', params: {'p_open': open});
    return [for (final x in r as List) Map<String, dynamic>.from(x as Map)];
  }

  void _reload() => setState(() => rows = _load());

  Future<void> _mark(Map<String, dynamic> r, String status) async {
    final note = TextEditingController(text: r['call_note'] ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(status == 'called' ? t('کال ہو گئی', 'Called') : status == 'no_answer' ? t('جواب نہیں ملا', 'No answer') : t('بند کریں', 'Close')),
        content: TextField(controller: note, maxLines: 3, decoration: InputDecoration(labelText: t('مختصر نوٹ', 'Short note'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('محفوظ کریں', 'Save'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _db.rpc('team_urgent_mark', params: {'p_id': r['id'], 'p_status': status, 'p_note': note.text});
      _reload();
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('فوری کیس: کال کی فہرست', 'Urgent cases to call')), actions: [
        IconButton(
            tooltip: t('سروس والوں کے کیس ابھی دیکھیں', 'Check service cases now'),
            onPressed: () async {
              toast(context, t('سرکاری صفحے دیکھے جا رہے ہیں…', 'Reading the official pages…'));
              final n = await TeamWatch.run(force: true);
              if (!context.mounted) return;
              toast(context, t('$n کیس دیکھے گئے', '$n cases checked'));
              _reload();
            },
            icon: const Icon(Icons.travel_explore)),
        IconButton(onPressed: _reload, icon: const Icon(Icons.refresh)),
      ]),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: true, label: Text(t('کال باقی', 'To call'))),
              ButtonSegment(value: false, label: Text(t('ہو چکی', 'Done'))),
            ],
            selected: {open},
            onSelectionChanged: (s) {
              open = s.first;
              _reload();
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
              t('کال پر صرف سرکاری ریکارڈ کی بات بتائیں۔ وکیل کے بارے میں کوئی رائے نہ دیں، فیصلہ کلائنٹ خود کرے۔',
                  'On the call, tell only what the official record says. Give no opinion about the lawyer; the client decides.'),
              style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
        ),
        Expanded(
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: rows,
            builder: (context, s) {
              if (s.hasError) return Center(child: Text(t('phase43-team-calls.sql چلائیں', 'Run phase43-team-calls.sql first')));
              if (!s.hasData) return const Center(child: CircularProgressIndicator());
              final list = s.data!;
              if (list.isEmpty) return Center(child: Text(t('کوئی کیس نہیں', 'No cases')));
              return ListView(padding: const EdgeInsets.all(8), children: [
                for (final r in list)
                  Card(
                    color: r['kind'] == 'warning' ? Colors.red.shade50 : Colors.orange.shade50,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(r['kind'] == 'warning' ? t('⚠️ سرکاری ریکارڈ میں انتباہ', '⚠️ Warning in the official record') : t('⏰ پیشی بہت قریب', '⏰ Hearing very soon'),
                            style: const TextStyle(fontWeight: FontWeight.bold)),
                        Text('${r['name']}  ·  ${r['phone']}${(r['phone2'] ?? '').toString().isEmpty ? '' : '  ·  ${r['phone2']}'}'),
                        Text([r['case_title'], r['case_no'], r['court']].where((x) => (x ?? '').toString().isNotEmpty).join('  ·  ')),
                        if ((r['official_text'] ?? '').toString().isNotEmpty) Text(r['official_text']),
                        if ((r['next_date'] ?? '').toString().isNotEmpty) Text('${t('اگلی پیشی', 'Next hearing')} ${dayName(r['next_date'])} ${showDate(r['next_date'])}'),
                        Text('${t('موصول', 'Received')} ${showDate((r['created_at'] ?? '').toString().split('T').first)}'
                            '${(r['tries'] ?? 0) > 0 ? '  ·  ${t('کوششیں', 'Tries')} ${r['tries']}' : ''}'
                            '${(r['called_by_name'] ?? '').toString().isEmpty ? '' : '  ·  ${r['called_by_name']}'}'
                            '${(r['call_note'] ?? '').toString().isEmpty ? '' : '\n${r['call_note']}'}',
                            style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
                        Wrap(spacing: 4, children: [
                          TextButton.icon(onPressed: () => callNumber(r['phone']), icon: const Icon(Icons.call), label: Text(t('کال', 'Call'))),
                          if ((r['phone2'] ?? '').toString().isNotEmpty)
                            TextButton.icon(onPressed: () => callNumber(r['phone2']), icon: const Icon(Icons.call), label: Text(t('دوسرا نمبر', 'Second number'))),
                          if (open) ...[
                            TextButton(onPressed: () => _mark(r, 'called'), child: Text(t('کال ہو گئی', 'Called'))),
                            TextButton(onPressed: () => _mark(r, 'no_answer'), child: Text(t('جواب نہیں', 'No answer'))),
                            TextButton(onPressed: () => _mark(r, 'closed'), child: Text(t('بند', 'Close'))),
                          ] else
                            TextButton(onPressed: () => _mark(r, 'open'), child: Text(t('دوبارہ کھولیں', 'Reopen'))),
                        ]),
                      ]),
                    ),
                  ),
              ]);
            },
          ),
        ),
      ]),
    );
  }
}

/// Team phone: once a day, open the saved official page of each open case of people with the call service on (and
/// consent), and list any warning or very close new date for a call. Light on the site: one page per case per day,
/// a few seconds apart. Returns how many pages were read.
class TeamWatch {
  static Future<int>? _current;
  static const _perRun = 40;

  static bool get allowed => serverMode && !kIsWeb && (Store.I.can('public') || Store.I.can('lawyers'));

  static Future<int> run({bool force = false}) => _current ??= _run(force).whenComplete(() => _current = null);

  static Future<int> _run(bool force) async {
    if (!allowed) return 0;
    var read = 0;
    try {
      final prefs = Store.I.prefs;
      final td = today();
      final list = await _db.rpc('team_watch_list') as List;
      for (final x in list) {
        if (read >= _perRun) break;
        final r = Map<String, dynamic>.from(x as Map);
        final key = 'teamwatch_${r['row_id']}';
        if (!force && prefs.getString(key) == td) continue;
        await prefs.setString(key, td);
        if (read > 0) await Future.delayed(const Duration(seconds: 3));
        read++;
        try {
          final url = '${r['url']}';
          final res = await http.get(Uri.parse(url), headers: {'User-Agent': 'Mozilla/5.0 (Linux; Android) CaseDiary'})
              .timeout(const Duration(seconds: 20));
          if (res.statusCode != 200) continue;
          final d = parseCaseDetail(htmlPage(res.body, url));
          if (d == null || d.caseNo.isEmpty) continue;
          final no = '${r['case_no']}';
          if (!no.startsWith('?') && no.replaceAll(RegExp(r'[^0-9]'), '') != d.caseNo) continue;
          final title = '${r['title']}'.isEmpty ? d.caseNo : '${r['title']}';
          final court = '${r['court']}'.isEmpty ? d.judge : '${r['court']}';
          Future<void> send(String kind, String text) => _db.rpc('team_report_urgent', params: {
                'p_user': r['user_id'], 'p_kind': kind, 'p_case_kind': r['kind'], 'p_case_id': r['row_id'], 'p_title': title,
                'p_case_no': d.caseNo, 'p_court': court, 'p_text': text, 'p_next': d.next,
              });
          final warn = officialWarningIn(d);
          if (warn.isNotEmpty) await send('warning', warn);
          if (d.next.isNotEmpty && d.next != '${r['next_date']}' && unusuallyClose(d)) await send('soon', d.stage);
        } catch (_) {}
      }
    } catch (_) {}
    // the team's own watch list, from the saved official pages
    read += await refreshWatched((url) async {
      await Future.delayed(const Duration(seconds: 3));
      try {
        final res = await http.get(Uri.parse(url), headers: {'User-Agent': 'Mozilla/5.0 (Linux; Android) CaseDiary'})
            .timeout(const Duration(seconds: 20));
        return res.statusCode == 200 ? parseCaseDetail(htmlPage(res.body, url)) : null;
      } catch (_) {
        return null;
      }
    }, _perRun - read > 0 ? _perRun - read : 0);
    return read;
  }
}
