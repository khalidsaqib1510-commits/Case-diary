import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'auth.dart';
import 'bar.dart';
import 'common.dart';
import 'court_dir.dart';
import 'store.dart';

// Phase 8: court login. Judges and court staff join their court, see its cause list, write remarks and
// drafts, talk and swap files in the court office, and post notices.

String _err(Object e) {
  final m = e.toString();
  final i = m.indexOf('message: ');
  if (i < 0) return m;
  final rest = m.substring(i + 9);
  final j = rest.indexOf(',');
  return j < 0 ? rest : rest.substring(0, j);
}

String postName(String p) => switch (p) {
      'judge' => t('جج', 'Judge'),
      'reader' => t('ریڈر', 'Reader'),
      'ahlmad' => t('اہلمد', 'Ahlmad'),
      _ => t('عملہ', 'Staff'),
    };

String noticeName(String k) => switch (k) {
      'court_off' => t('عدالت بند', 'Court closed'),
      'judge_leave' => t('جج صاحب چھٹی پر', 'Judge on leave'),
      'transfer' => t('مقدمہ منتقل', 'Case transferred'),
      'bar_notice' => t('بار کونسل نوٹس', 'Bar council notice'),
      'strike' => t('ہڑتال', 'Strike'),
      'strike_cancel' => t('ہڑتال منسوخ', 'Strike cancelled'),
      _ => t('اطلاع', 'Notice'),
    };

Widget _future<T>(Future<T> f, Widget Function(T) build) => FutureBuilder<T>(
      future: f,
      builder: (context, s) {
        if (s.hasError) return Padding(padding: const EdgeInsets.all(16), child: Text(_err(s.error!)));
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        return build(s.data as T);
      },
    );

Future<bool> _confirm(BuildContext context, String title, Widget body, String ok) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(ok)),
        ],
      ),
    ) ==
    true;

class CourtHome extends StatefulWidget {
  const CourtHome({super.key});
  @override
  State<CourtHome> createState() => _CourtHomeState();
}

class _CourtHomeState extends State<CourtHome> {
  int tab = 0;

  @override
  Widget build(BuildContext context) {
    final m = Store.I.myCourt;
    if (m == null) return const _JoinCourt();
    final court = Map<String, dynamic>.from(m['courts'] as Map);
    if (m['status'] != 'approved') {
      return Scaffold(
        appBar: AppBar(title: Text(court['name']), actions: const [LangButton()]),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          const Icon(Icons.hourglass_top, size: 48),
          const SizedBox(height: 8),
          Text(t('آپ کی درخواست جج صاحب یا ایپ ٹیم کی منظوری کی منتظر ہے۔', 'Your request is waiting for the judge or the app team.'),
              textAlign: TextAlign.center),
          const SizedBox(height: 16),
          OutlinedButton(
              onPressed: () async {
                await Store.I.loadMyCourt();
                setState(() {});
              },
              child: Text(t('دوبارہ دیکھیں', 'Check again'))),
          OutlinedButton(
              onPressed: () => Store.I.removeCourtMember(m['id'], self: true), child: Text(t('درخواست واپس لیں', 'Withdraw request'))),
          const SizedBox(height: 16),
          const AccountCard(),
        ]),
      );
    }
    final cid = court['id'] as String;
    final judge = m['post'] == 'judge';
    final pages = [
      _CauseList(courtId: cid, judge: judge),
      _Office(courtId: cid),
      _CourtNotices(courtId: cid),
      _CourtSettings(court: court, member: m),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text('${court['name']}'),
        actions: [
          if (m['verified'] != true)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 4),
              child: Chip(label: Text(t('زیر تصدیق', 'Unverified')), visualDensity: VisualDensity.compact),
            ),
          const LangButton(),
        ],
      ),
      body: pages[tab],
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: [
          NavigationDestination(icon: const Icon(Icons.today), label: t('cause list', 'Cause list')),
          NavigationDestination(icon: const Icon(Icons.forum_outlined), label: t('دفتر', 'Office')),
          NavigationDestination(icon: const Icon(Icons.campaign_outlined), label: t('اطلاعات', 'Notices')),
          NavigationDestination(icon: const Icon(Icons.settings), label: t('عدالت', 'Court')),
        ],
      ),
    );
  }
}

// ---------------- joining a court ----------------

class _JoinCourt extends StatefulWidget {
  const _JoinCourt();
  @override
  State<_JoinCourt> createState() => _JoinCourtState();
}

class _JoinCourtState extends State<_JoinCourt> {
  late Future<List<Map<String, dynamic>>> courts = Store.I.listCourts();
  Map<String, dynamic>? court;
  String post = 'judge';
  final title = TextEditingController();
  final q = TextEditingController();
  PlatformFile? file;
  Uint8List? bytes;
  bool busy = false;

  Future<void> _newCourt() async {
    final name = TextEditingController(), district = TextEditingController();
    Map<String, dynamic>? bar;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(t('نئی عدالت شامل کریں', 'Add a new court')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, decoration: InputDecoration(labelText: t('عدالت کا نام', 'Court name'),
                hintText: t('مثلاً سول جج کورٹ نمبر 3', 'e.g. Civil Judge Court No. 3'))),
            TextField(controller: district, decoration: InputDecoration(labelText: t('ضلع / تحصیل', 'District / tehsil'))),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () async {
                final b = await pickBar(c);
                if (b != null) set(() => bar = b);
              },
              child: Text(bar == null ? t('اس عدالت کی بار چنیں', 'Choose this court\'s bar') : Store.I.barName(bar)),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('واپس', 'Back'))),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('شامل کریں', 'Add'))),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      final id = await Store.I.createCourt(name.text, district.text, '', (bar?['id'] ?? '') == '' ? null : bar!['id']);
      final all = await Store.I.listCourts();
      setState(() {
        courts = Future.value(all);
        court = all.where((c) => c['id'] == id).firstOrNull;
      });
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
  }

  Future<void> _pick() async {
    final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf']);
    if (r.isEmpty) return;
    final b = await r.first.readAsBytes();
    setState(() {
      file = r.first;
      bytes = b;
    });
  }

  Future<void> _join() async {
    if (court == null) return toast(context, t('عدالت چنیں', 'Choose the court'));
    if (bytes != null && bytes!.length > 10 * 1024 * 1024) return toast(context, t('فائل 10 MB سے چھوٹی ہو', 'File must be under 10 MB'));
    setState(() => busy = true);
    try {
      final doc = bytes == null ? '' : await Store.I.uploadCourtDoc(bytes!, (file!.extension ?? 'jpg').toLowerCase());
      await Store.I.joinCourt(court!['id'], post, title.text, doc);
    } catch (e) {
      if (mounted) toast(context, _err(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('اپنی عدالت سے جڑیں', 'Join your court')), actions: const [LangButton()]),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Text(t('اپنا عہدہ', 'Your post'), style: const TextStyle(fontWeight: FontWeight.bold)),
          Wrap(spacing: 8, children: [
            for (final p in ['judge', 'reader', 'ahlmad', 'staff'])
              ChoiceChip(label: Text(postName(p)), selected: post == p, onSelected: (_) => setState(() => post = p)),
          ]),
          if (post == 'staff') TextField(controller: title, decoration: InputDecoration(labelText: t('عہدے کا نام', 'Post name'))),
          const SizedBox(height: 12),
          Text(t('عدالت', 'Court'), style: const TextStyle(fontWeight: FontWeight.bold)),
          if (court != null)
            Card(child: ListTile(leading: const Icon(Icons.check_circle, color: Colors.green), title: Text(courtLabel(court!)), subtitle: Text(courtPlace(court!)))),
          TextField(
            controller: q,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: t('عدالت یا ضلع تلاش کریں', 'Search court or district')),
          ),
          SizedBox(
            height: 220,
            child: _future(courts, (List<Map<String, dynamic>> all) {
              final w = q.text.trim().toLowerCase();
              final list = all
                  .where((c) => w.isEmpty || '${c['name']} ${courtLabel(c)} ${c['district']} ${c['tehsil'] ?? ''}'.toLowerCase().contains(w))
                  .take(100)
                  .toList();
              return ListView(children: [
                for (final c in list)
                  ListTile(dense: true, title: Text(courtLabel(c)), subtitle: Text(courtPlace(c)), onTap: () => setState(() => court = c)),
                ListTile(dense: true, leading: const Icon(Icons.add), title: Text(t('میری عدالت فہرست میں نہیں', 'My court is not listed')), onTap: _newCourt),
              ]);
            }),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.attach_file),
            label: Text(file == null
                ? t('تعیناتی کا حکم نامہ یا مہر والا خط لگائیں (تصدیق کے لیے)', 'Attach posting order or court-stamped letter (for verification)')
                : file!.name),
            onPressed: _pick,
          ),
          const SizedBox(height: 8),
          Text(
              post == 'judge'
                  ? t('جج کا اکاؤنٹ فوراً کام کرے گا، اور ایپ ٹیم کی تصدیق تک "زیر تصدیق" لکھا رہے گا۔', 'A judge account works at once and shows "unverified" until the app team checks it.')
                  : t('عملے کا اکاؤنٹ جج صاحب کی منظوری کے بعد کھلے گا۔', 'A staff account opens after the judge approves it.'),
              style: TextStyle(color: Colors.grey.shade700)),
          const SizedBox(height: 12),
          FilledButton(onPressed: busy ? null : _join, child: Text(t('عدالت سے جڑیں', 'Join court'))),
          const SizedBox(height: 16),
          const AccountCard(),
        ]),
      );
}

// ---------------- cause list ----------------

class _CauseList extends StatefulWidget {
  final String courtId;
  final bool judge;
  const _CauseList({required this.courtId, required this.judge});
  @override
  State<_CauseList> createState() => _CauseListState();
}

class _CauseListState extends State<_CauseList> {
  String day = today();
  bool week = false;
  late Future<List<Map<String, dynamic>>> list = _load();

  Future<List<Map<String, dynamic>>> _load() => Store.I.causeList(widget.courtId, day, week ? addDays(day, 6) : day);
  void _reload() => setState(() => list = _load());

  Future<void> _addEntry() async {
    final no = TextEditingController(), title = TextEditingController(), parties = TextEditingController(), stage = TextEditingController();
    var d = day;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(t('cause list میں اندراج', 'Add to cause list')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${showDate(d)}  ${dayName(d)}'),
                trailing: TextButton(
                    onPressed: () async {
                      final x = await pickDate(c, d);
                      if (x != null) set(() => d = x);
                    },
                    child: Text(t('تاریخ', 'Date'))),
              ),
              TextField(controller: no, decoration: InputDecoration(labelText: t('کیس نمبر', 'Case number'))),
              TextField(controller: title, decoration: InputDecoration(labelText: t('عنوان', 'Title'))),
              TextField(controller: parties, decoration: InputDecoration(labelText: t('فریقین', 'Parties'))),
              TextField(controller: stage, decoration: InputDecoration(labelText: t('مرحلہ / کاروائی', 'Stage'))),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('واپس', 'Back'))),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('محفوظ کریں', 'Save'))),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await Store.I.addEntry(widget.courtId, {'day': d, 'case_no': no.text.trim(), 'title': title.text.trim(), 'parties': parties.text.trim(), 'stage': stage.text.trim()});
      _reload();
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        floatingActionButton: FloatingActionButton.extended(onPressed: _addEntry, icon: const Icon(Icons.add), label: Text(t('اندراج', 'Add entry'))),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: Row(children: [
              IconButton.filledTonal(
                  onPressed: () {
                    day = addDays(day, week ? -7 : -1);
                    _reload();
                  },
                  icon: const Icon(Icons.chevron_left)),
              Expanded(
                child: TextButton(
                  onPressed: () async {
                    final d = await pickDate(context, day);
                    if (d != null) {
                      day = d;
                      _reload();
                    }
                  },
                  child: Text(week ? '${showDate(day)} – ${showDate(addDays(day, 6))}' : '${showDate(day)}  ${dayName(day)}', textAlign: TextAlign.center),
                ),
              ),
              IconButton.filledTonal(
                  onPressed: () {
                    day = addDays(day, week ? 7 : 1);
                    _reload();
                  },
                  icon: const Icon(Icons.chevron_right)),
            ]),
          ),
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: false, label: Text(t('ایک دن', 'One day'))),
              ButtonSegment(value: true, label: Text(t('7 دن', '7 days'))),
            ],
            selected: {week},
            onSelectionChanged: (v) {
              week = v.first;
              _reload();
            },
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async => _reload(),
              child: _future(list, (List<Map<String, dynamic>> rows) {
                if (rows.isEmpty) {
                  return ListView(children: [
                    Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(t('اس تاریخ پر کوئی مقدمہ نہیں۔ وکلاء جب مقدمہ اس عدالت سے جوڑیں گے یا عملہ اندراج کرے گا تو یہاں آئے گا۔',
                            'No cases on this date. Cases appear when lawyers link them to this court or the office adds them.'), textAlign: TextAlign.center)),
                  ]);
                }
                return ListView(padding: const EdgeInsets.fromLTRB(8, 8, 8, 80), children: [
                  Text(t('کل ${rows.length} مقدمات', '${rows.length} cases')),
                  for (final r in rows)
                    Card(
                      child: ListTile(
                        title: Text('${r['title'] == '' ? r['case_no'] : r['title']}'),
                        subtitle: Text([
                          if (week) '${showDate(r['day'])} ${dayName(r['day'])}',
                          if ('${r['case_no']}' != '') '${r['case_no']}',
                          if ('${r['parties']}' != '') '${r['parties']}',
                          if ('${r['stage']}' != '') '${r['stage']}',
                          r['source'] == 'lawyer' ? '${t('وکیل', 'Lawyer')} ${r['lawyer']}' : t('دفتری اندراج', 'Office entry'),
                        ].join('\n')),
                        isThreeLine: true,
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => _CaseDesk(courtId: widget.courtId, row: r, judge: widget.judge)))
                            .then((_) => _reload()),
                      ),
                    ),
                ]);
              }),
            ),
          ),
        ]),
      );
}

/// One case on the list: the judge's remarks (only this court sees them) and drafts the judge approves.
class _CaseDesk extends StatefulWidget {
  final String courtId;
  final Map<String, dynamic> row;
  final bool judge;
  const _CaseDesk({required this.courtId, required this.row, required this.judge});
  @override
  State<_CaseDesk> createState() => _CaseDeskState();
}

class _CaseDeskState extends State<_CaseDesk> {
  String get key => widget.row['key'];
  late Future<(List<Map<String, dynamic>>, List<Map<String, dynamic>>)> data = _load();
  Future<(List<Map<String, dynamic>>, List<Map<String, dynamic>>)> _load() async =>
      (await Store.I.remarks(widget.courtId, key), await Store.I.drafts(widget.courtId, key));
  void _reload() => setState(() => data = _load());

  Future<void> _run(Future<void> Function() f) async {
    try {
      await f();
      _reload();
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
  }

  Future<String?> _text(String title, String initial, {int lines = 6}) async {
    final c = TextEditingController(text: initial);
    final ok = await _confirm(context, title, SizedBox(width: 500, child: TextField(controller: c, maxLines: lines, autofocus: true)), t('محفوظ کریں', 'Save'));
    return ok && c.text.trim().isNotEmpty ? c.text.trim() : null;
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.row;
    return Scaffold(
      appBar: AppBar(title: Text('${r['title'] == '' ? r['case_no'] : r['title']}')),
      body: _future(data, ((List<Map<String, dynamic>>, List<Map<String, dynamic>>) d) {
        final (remarks, drafts) = d;
        return ListView(padding: const EdgeInsets.all(12), children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text([
                '${showDate(r['day'])}  ${dayName(r['day'])}',
                if ('${r['case_no']}' != '') '${t('کیس نمبر', 'Case no.')} ${r['case_no']}',
                if ('${r['parties']}' != '') '${r['parties']}',
                if ('${r['stage']}' != '') '${r['stage']}',
                if (r['source'] == 'lawyer') '${t('وکیل', 'Lawyer')} ${r['lawyer']}  ${r['lawyer_phone']}',
              ].join('\n')),
            ),
          ),
          Row(children: [
            Expanded(child: Text(t('جج صاحب کے ریمارکس', 'Judge\'s remarks'), style: const TextStyle(fontWeight: FontWeight.bold))),
            if (widget.judge)
              TextButton.icon(
                icon: const Icon(Icons.add),
                label: Text(t('ریمارک', 'Remark')),
                onPressed: () async {
                  final s = await _text(t('نیا ریمارک', 'New remark'), '', lines: 4);
                  if (s != null) await _run(() => Store.I.addRemark(widget.courtId, key, s));
                },
              ),
          ]),
          Text(t('یہ صرف اسی عدالت کا عملہ دیکھ سکتا ہے۔', 'Only this court\'s staff can see these.'), style: TextStyle(color: Colors.grey.shade600)),
          if (remarks.isEmpty) Padding(padding: const EdgeInsets.all(8), child: Text(t('کوئی ریمارک نہیں', 'No remarks'))),
          for (final m in remarks)
            CheckboxListTile(
              value: m['done'] == true,
              onChanged: (v) => _run(() => Store.I.markRemark(m['id'], v!)),
              title: Text('${m['body']}'),
              subtitle: Text(m['done'] == true ? t('عمل ہو گیا', 'Done') : t('عمل باقی', 'To do')),
            ),
          const Divider(),
          Row(children: [
            Expanded(child: Text(t('مسودے', 'Drafts'), style: const TextStyle(fontWeight: FontWeight.bold))),
            TextButton.icon(
              icon: const Icon(Icons.add),
              label: Text(t('نیا مسودہ', 'New draft')),
              onPressed: () async {
                final s = await _text(t('نیا مسودہ', 'New draft'), '', lines: 12);
                if (s != null) await _run(() => Store.I.saveDraft(null, widget.courtId, key, s));
              },
            ),
          ]),
          if (drafts.isEmpty) Padding(padding: const EdgeInsets.all(8), child: Text(t('کوئی مسودہ نہیں', 'No drafts'))),
          for (final dr in drafts)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Chip(
                    label: Text(switch (dr['status']) {
                      'approved' => t('منظور شدہ', 'Approved'),
                      'returned' => t('واپس', 'Returned'),
                      _ => t('مسودہ، منظوری باقی', 'Draft, awaiting approval'),
                    }),
                    visualDensity: VisualDensity.compact,
                  ),
                  SelectableText('${dr['body']}'),
                  Wrap(spacing: 8, children: [
                    if (dr['status'] != 'approved' || widget.judge)
                      TextButton(
                        onPressed: () async {
                          final s = await _text(t('مسودے میں ترمیم', 'Edit draft'), '${dr['body']}', lines: 12);
                          if (s != null) await _run(() => Store.I.saveDraft(dr['id'], widget.courtId, key, s));
                        },
                        child: Text(t('ترمیم', 'Edit')),
                      ),
                    if (widget.judge && dr['status'] != 'approved')
                      FilledButton(onPressed: () => _run(() => Store.I.decideDraft(dr['id'], 'approved')), child: Text(t('منظور', 'Approve'))),
                    if (widget.judge && dr['status'] == 'draft')
                      OutlinedButton(onPressed: () => _run(() => Store.I.decideDraft(dr['id'], 'returned')), child: Text(t('واپس کریں', 'Return'))),
                  ]),
                ]),
              ),
            ),
        ]);
      }),
    );
  }
}

// ---------------- court office: messages and files ----------------

class _Office extends StatefulWidget {
  final String courtId;
  const _Office({required this.courtId});
  @override
  State<_Office> createState() => _OfficeState();
}

class _OfficeState extends State<_Office> {
  late Future<(List<Map<String, dynamic>>, List<Map<String, dynamic>>)> data = _load();
  final msg = TextEditingController();
  bool busy = false;

  Future<(List<Map<String, dynamic>>, List<Map<String, dynamic>>)> _load() async =>
      (await Store.I.courtMessages(widget.courtId), await Store.I.courtPeople(widget.courtId));
  void _reload() => setState(() => data = _load());

  Future<void> _send({bool attach = false}) async {
    Uint8List? bytes;
    String name = '';
    if (attach) {
      final r = await FilePicker.pickFiles();
      if (r.isEmpty) return;
      bytes = await r.first.readAsBytes();
      name = r.first.name;
      if (bytes.length > 10 * 1024 * 1024) {
        if (mounted) toast(context, t('فائل 10 MB سے چھوٹی ہو', 'File must be under 10 MB'));
        return;
      }
    } else if (msg.text.trim().isEmpty) {
      return;
    }
    setState(() => busy = true);
    try {
      await Store.I.sendCourtMessage(widget.courtId, msg.text, bytes: bytes, fileName: name);
      msg.clear();
      _reload();
    } catch (e) {
      if (mounted) toast(context, _err(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async => _reload(),
            child: _future(data, ((List<Map<String, dynamic>>, List<Map<String, dynamic>>) d) {
              final (msgs, people) = d;
              String who(String? id) => '${people.where((p) => p['id'] == id).firstOrNull?['name'] ?? ''}';
              if (msgs.isEmpty) {
                return ListView(children: [
                  Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(t('عدالت کے دفتر کی آپس کی بات چیت یہاں ہوگی۔ فائلیں 7 دن بعد server سے خود مٹ جاتی ہیں، اس لیے ضروری فائل اپنے فون میں محفوظ کر لیں۔',
                          'Court office messages appear here. Files are removed from the server after 7 days, so save the ones you need.'), textAlign: TextAlign.center)),
                ]);
              }
              return ListView(reverse: true, padding: const EdgeInsets.all(8), children: [
                for (final m in msgs)
                  Align(
                    alignment: m['user_id'] == Store.I.currentId ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
                    child: Card(
                      color: m['user_id'] == Store.I.currentId ? const Color(0xFFDDE8F6) : null,
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(who(m['user_id']), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                          if ('${m['body']}' != '') SelectableText('${m['body']}'),
                          if ('${m['file_name']}' != '')
                            TextButton.icon(
                              icon: const Icon(Icons.download),
                              label: Text('${m['file_name']}'),
                              onPressed: '${m['file_path']}' == ''
                                  ? null
                                  : () async {
                                      try {
                                        openUri(await Store.I.courtFileUrl(m['file_path']));
                                      } catch (e) {
                                        if (context.mounted) toast(context, _err(e));
                                      }
                                    },
                            ),
                          Text('${m['created_at']}'.replaceFirst('T', ' ').split('.').first, style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
                        ]),
                      ),
                    ),
                  ),
              ]);
            }),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(children: [
            IconButton(tooltip: t('فائل بھیجیں', 'Send a file'), onPressed: busy ? null : () => _send(attach: true), icon: const Icon(Icons.attach_file)),
            Expanded(child: TextField(controller: msg, minLines: 1, maxLines: 4, decoration: InputDecoration(hintText: t('پیغام لکھیں', 'Write a message')))),
            IconButton(onPressed: busy ? null : _send, icon: const Icon(Icons.send)),
            IconButton(tooltip: t('تازہ کریں', 'Refresh'), onPressed: _reload, icon: const Icon(Icons.refresh)),
          ]),
        ),
      ]);
}

// ---------------- notices ----------------

class _CourtNotices extends StatefulWidget {
  final String courtId;
  const _CourtNotices({required this.courtId});
  @override
  State<_CourtNotices> createState() => _CourtNoticesState();
}

class _CourtNoticesState extends State<_CourtNotices> {
  late Future<List<Map<String, dynamic>>> list = Store.I.courtNotices(widget.courtId);

  Future<void> _post() async {
    var kind = 'court_off';
    var day = addDays(today(), 1);
    var sms = false;
    final msg = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(t('نئی اطلاع', 'New notice')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButtonFormField<String>(
                initialValue: kind,
                items: [for (final k in ['court_off', 'judge_leave', 'transfer', 'bar_notice', 'other']) DropdownMenuItem(value: k, child: Text(noticeName(k)))],
                onChanged: (v) => set(() => kind = v!),
              ),
              if (kind != 'bar_notice' && kind != 'other')
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${showDate(day)}  ${dayName(day)}'),
                  trailing: TextButton(
                      onPressed: () async {
                        final d = await pickDate(c, day);
                        if (d != null) set(() => day = d);
                      },
                      child: Text(t('تاریخ', 'Date'))),
                ),
              TextField(controller: msg, maxLines: kind == 'bar_notice' ? 10 : 4, maxLength: 6000,
                  decoration: InputDecoration(labelText: t('اطلاع کی تحریر', 'Notice text'))),
              if (kind != 'bar_notice' && kind != 'other')
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: sms,
                  onChanged: (v) => set(() => sms = v!),
                  title: Text(t('اس دن کے وکلاء اور کلائنٹس کو SMS بھی', 'Also SMS that day\'s lawyers and clients')),
                ),
              Text(
                  kind == 'bar_notice'
                      ? t('یہ نوٹس اس عدالت کی بار کے سب وکلاء کی ایپ میں نظر آئے گا۔', 'This notice shows in the app of every lawyer of this court\'s bar.')
                      : t('یہ اطلاع ان وکلاء اور کلائنٹس کی ایپ میں نظر آئے گی جن کے مقدمات اس عدالت میں ہیں۔', 'This shows in the app of lawyers and clients with cases in this court.'),
                  style: TextStyle(color: Colors.grey.shade700)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('واپس', 'Back'))),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('بھیجیں', 'Send'))),
          ],
        ),
      ),
    );
    if (ok != true || msg.text.trim().length < 2) return;
    try {
      await Store.I.courtNotice(widget.courtId, kind, kind == 'bar_notice' || kind == 'other' ? null : day, msg.text, sms: sms);
      setState(() => list = Store.I.courtNotices(widget.courtId));
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        floatingActionButton: FloatingActionButton.extended(onPressed: _post, icon: const Icon(Icons.campaign), label: Text(t('نئی اطلاع', 'New notice'))),
        body: _future(list, (List<Map<String, dynamic>> rows) {
          if (rows.isEmpty) return Center(child: Text(t('ابھی کوئی اطلاع نہیں', 'No notices yet')));
          return ListView(padding: const EdgeInsets.fromLTRB(8, 8, 8, 80), children: [
            for (final n in rows)
              Card(
                child: ListTile(
                  title: Text('${noticeName(n['kind'])}${n['day'] == null ? '' : '  ·  ${showDate(n['day'])}'}'),
                  subtitle: Text('${n['message']}'),
                ),
              ),
          ]);
        }),
      );
}

// ---------------- court settings: people and staff limit ----------------

class _CourtSettings extends StatefulWidget {
  final Map<String, dynamic> court;
  final Map<String, dynamic> member;
  const _CourtSettings({required this.court, required this.member});
  @override
  State<_CourtSettings> createState() => _CourtSettingsState();
}

class _CourtSettingsState extends State<_CourtSettings> {
  String get cid => widget.court['id'];
  bool get judge => widget.member['post'] == 'judge';
  late Future<List<Map<String, dynamic>>> people = Store.I.courtPeople(cid);

  Future<void> _run(Future<void> Function() f) async {
    try {
      await f();
      setState(() => people = Store.I.courtPeople(cid));
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cap = (Store.I.myCourt?['courts']?['staff_cap'] ?? widget.court['staff_cap'] ?? 3) as int;
    return ListView(padding: const EdgeInsets.all(12), children: [
      Card(
        child: ListTile(
          leading: const Icon(Icons.account_balance),
          title: Text('${widget.court['name']}'),
          subtitle: Text('${widget.court['district']}\n${postName(widget.member['post'])}  ·  '
              '${widget.member['verified'] == true ? t('تصدیق شدہ', 'Verified') : t('زیر تصدیق', 'Unverified')}'),
          isThreeLine: true,
        ),
      ),
      if (widget.member['status'] == 'approved') JudgeNameTile(court: widget.court, judge: judge),
      if (judge)
        Card(
          child: ListTile(
            title: Text(t('عملے کی تعداد کی حد', 'Staff limit')),
            subtitle: Text(t('زیادہ سے زیادہ 10', 'Up to 10')),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(onPressed: cap <= 0 ? null : () => _run(() => Store.I.setStaffCap(cid, cap - 1)), icon: const Icon(Icons.remove)),
              Text('$cap', style: const TextStyle(fontSize: 18)),
              IconButton(onPressed: cap >= 10 ? null : () => _run(() => Store.I.setStaffCap(cid, cap + 1)), icon: const Icon(Icons.add)),
            ]),
          ),
        ),
      Padding(padding: const EdgeInsets.all(8), child: Text(t('عدالت کے لوگ', 'Court members'), style: const TextStyle(fontWeight: FontWeight.bold))),
      _future(people, (List<Map<String, dynamic>> ps) => Column(children: [
            for (final p in ps)
              ListTile(
                leading: Icon(p['status'] == 'pending' ? Icons.hourglass_top : Icons.person),
                title: Text('${p['name']}'),
                subtitle: Text('${p['title'] == '' ? postName(p['post']) : p['title']}'
                    '${p['status'] == 'pending' ? '  ·  ${t('منظوری باقی', 'awaiting approval')}' : ''}'
                    '${p['verified'] == true ? '  ·  ${t('تصدیق شدہ', 'verified')}' : ''}'),
                trailing: !judge || p['post'] == 'judge'
                    ? null
                    : Row(mainAxisSize: MainAxisSize.min, children: [
                        if (p['status'] == 'pending')
                          IconButton(tooltip: t('منظور', 'Approve'), icon: const Icon(Icons.check), onPressed: () => _run(() => Store.I.decideCourtMember(p['member_id'], true))),
                        IconButton(
                            tooltip: t('ہٹائیں', 'Remove'),
                            icon: const Icon(Icons.remove_circle_outline),
                            onPressed: () => _run(() => p['status'] == 'pending'
                                ? Store.I.decideCourtMember(p['member_id'], false)
                                : Store.I.removeCourtMember(p['member_id']))),
                      ]),
              ),
          ])),
      const SizedBox(height: 8),
      OutlinedButton(
        onPressed: () async {
          if (await _confirm(context, t('عدالت چھوڑیں؟', 'Leave court?'), Text(t('تبادلے پر یہ کریں، پھر نئی عدالت سے جڑ سکیں گے۔', 'Do this on transfer, then join the new court.')),
              t('چھوڑیں', 'Leave'))) {
            await _run(() => Store.I.removeCourtMember(widget.member['id'], self: true));
          }
        },
        child: Text(t('عدالت چھوڑیں', 'Leave court')),
      ),
      const SizedBox(height: 12),
      const AccountCard(),
    ]);
  }
}

// ---------------- notices for lawyers and clients ----------------

class NoticesPage extends StatelessWidget {
  const NoticesPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('اطلاعات', 'Notices'))),
        body: _future(Store.I.myNotices(), (List<Map<String, dynamic>> rows) {
          if (rows.isEmpty) return Center(child: Text(t('ابھی کوئی اطلاع نہیں', 'No notices yet')));
          return ListView(padding: const EdgeInsets.all(8), children: [
            for (final n in rows)
              Card(
                child: ListTile(
                  title: Text('${noticeName(n['kind'])}${n['day'] == null ? '' : '  ·  ${showDate(n['day'])} ${dayName(n['day'])}'}'),
                  subtitle: Text('${n['place']}\n${n['message']}'),
                  isThreeLine: true,
                ),
              ),
          ]);
        }),
      );
}

// ---------------- app team: courts ----------------

class AdminCourts extends StatefulWidget {
  const AdminCourts({super.key});
  @override
  State<AdminCourts> createState() => _AdminCourtsState();
}

class _AdminCourtsState extends State<AdminCourts> {
  late Future<List<Map<String, dynamic>>> courts = Store.I.listCourts(withHidden: true);
  String q = '';

  void _reload() => setState(() => courts = Store.I.listCourts(withHidden: true));

  Future<void> _add() async {
    if (await editCourtDialog(context, null)) _reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('عدالتیں', 'Courts'))),
        floatingActionButton: FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.add), label: Text(t('نئی عدالت', 'New court'))),
        body: _future(courts, (List<Map<String, dynamic>> all) {
          final list = all
              .where((c) => q.isEmpty ||
                  '${c['name']} ${courtLabel(c)} ${c['district']} ${c['tehsil'] ?? ''} ${c['judge_name'] ?? ''}'.toLowerCase().contains(q))
              .take(300)
              .toList();
          return ListView(padding: const EdgeInsets.all(12), children: [
            TextField(
                onChanged: (v) => setState(() => q = v.trim().toLowerCase()),
                decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: t('عدالت، ضلع، تحصیل یا جج تلاش کریں', 'Search court, district, tehsil or judge'))),
            Text(t('کل ${all.length} عدالتیں', '${all.length} courts')),
            Text(t(courtListNote[0], courtListNote[1]), style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
            for (final c in all.where((c) => '${c['judge_proposed'] ?? ''}' != ''))
              Card(
                color: Colors.amber.shade50,
                child: ListTile(
                  leading: const Icon(Icons.swap_horiz),
                  title: Text(courtLabel(c)),
                  subtitle: Text(t('جج کا نیا نام تجویز: ${c['judge_proposed']}\nپہلے: ${c['judge_name'] ?? ''}',
                      'New judge name proposed: ${c['judge_proposed']}\nBefore: ${c['judge_name'] ?? ''}')),
                  isThreeLine: true,
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                        tooltip: t('منظور', 'Approve'),
                        icon: const Icon(Icons.check, color: Colors.green),
                        onPressed: () async {
                          await Store.I.courtDecideJudgeName(c['id'], true);
                          _reload();
                        }),
                    IconButton(
                        tooltip: t('رد', 'Reject'),
                        icon: const Icon(Icons.close, color: Colors.red),
                        onPressed: () async {
                          await Store.I.courtDecideJudgeName(c['id'], false);
                          _reload();
                        }),
                  ]),
                ),
              ),
            for (final c in list)
              ListTile(
                title: Text(courtLabel(c), style: TextStyle(color: c['hidden'] == true ? Colors.grey : null)),
                subtitle: Text([
                  courtPlace(c),
                  if (judgeLine(c).isNotEmpty) judgeLine(c),
                  if (c['hidden'] == true) t('چھپی ہوئی', 'hidden'),
                ].join('  ·  ')),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => _AdminCourt(court: c))).then((_) => _reload()),
              ),
            if (all.length > list.length) Padding(padding: const EdgeInsets.all(8), child: Text(t('مزید دیکھنے کے لیے تلاش کریں', 'Search to see more'))),
          ]);
        }),
      );
}

class _AdminCourt extends StatefulWidget {
  final Map<String, dynamic> court;
  const _AdminCourt({required this.court});
  @override
  State<_AdminCourt> createState() => _AdminCourtState();
}

class _AdminCourtState extends State<_AdminCourt> {
  String get cid => widget.court['id'];
  late int seats = widget.court['judge_seats'] as int;
  late Future<(List<Map<String, dynamic>>, List<Map<String, dynamic>>)> data = _load();
  Future<(List<Map<String, dynamic>>, List<Map<String, dynamic>>)> _load() async =>
      (await Store.I.courtPeople(cid), await Store.I.courtMemberRows(cid));

  Future<void> _run(Future<void> Function() f) async {
    try {
      await f();
      setState(() => data = _load());
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(courtLabel(widget.court)), actions: [
          IconButton(
            tooltip: t('تفصیل بدلیں', 'Edit details'),
            icon: const Icon(Icons.edit),
            onPressed: () async {
              if (await editCourtDialog(context, widget.court) && context.mounted) Navigator.pop(context);
            },
          ),
        ]),
        body: ListView(padding: const EdgeInsets.all(12), children: [
          ListTile(
            leading: const Icon(Icons.place_outlined),
            title: Text(courtPlace(widget.court)),
            subtitle: Text([
              '${widget.court['name']}',
              if (judgeLine(widget.court).isNotEmpty) judgeLine(widget.court),
            ].join('\n')),
          ),
          RosterBox(court: widget.court),
          ListTile(
            title: Text(t('جج کی نشستیں (اصل ججوں جتنی)', 'Judge seats (as many as real judges)')),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                  onPressed: seats <= 1 ? null : () => _run(() async {
                        await Store.I.setJudgeSeats(cid, seats - 1);
                        seats--;
                      }),
                  icon: const Icon(Icons.remove)),
              Text('$seats', style: const TextStyle(fontSize: 18)),
              IconButton(
                  onPressed: () => _run(() async {
                        await Store.I.setJudgeSeats(cid, seats + 1);
                        seats++;
                      }),
                  icon: const Icon(Icons.add)),
            ]),
          ),
          _future(data, ((List<Map<String, dynamic>>, List<Map<String, dynamic>>) d) {
            final (people, rows) = d;
            return Column(children: [
              for (final p in people)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${p['name']}  ${p['phone']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                      Text('${postName(p['post'])}  ·  ${p['status'] == 'pending' ? t('منظوری باقی', 'pending') : t('فعال', 'active')}'),
                      Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                        FilterChip(
                          label: Text(t('تصدیق شدہ', 'Verified')),
                          selected: p['verified'] == true,
                          onSelected: (v) => _run(() => Store.I.verifyCourtMember(p['member_id'], v)),
                        ),
                        if ('${rows.where((r) => r['id'] == p['member_id']).firstOrNull?['doc_path'] ?? ''}' != '')
                          TextButton(
                            onPressed: () => _run(() async => openUri(await Store.I.courtDocUrl(rows.firstWhere((r) => r['id'] == p['member_id'])['doc_path']))),
                            child: Text(t('حکم نامہ دیکھیں', 'View order')),
                          ),
                        if (p['status'] == 'pending')
                          FilledButton(onPressed: () => _run(() => Store.I.decideCourtMember(p['member_id'], true)), child: Text(t('منظور', 'Approve'))),
                        OutlinedButton(onPressed: () => _run(() => Store.I.removeCourtMember(p['member_id'])), child: Text(t('ہٹائیں', 'Remove'))),
                      ]),
                    ]),
                  ),
                ),
            ]);
          }),
        ]),
      );
}
