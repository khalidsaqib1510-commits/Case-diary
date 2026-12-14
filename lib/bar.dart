import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'common.dart';
import 'models.dart';
import 'store.dart';

// Phase 7: bar councils. Lawyers choose their bar; the president (approved by the app team) and the
// general secretary run the bar's page: names list, office-bearers, messages, strikes and fake-account reports.

String _err(Object e) {
  final m = e.toString();
  final i = m.indexOf('message: ');
  if (i < 0) return m;
  final rest = m.substring(i + 9);
  final j = rest.indexOf(',');
  return j < 0 ? rest : rest.substring(0, j);
}

String roleName(String r) => switch (r) {
      'president' => t('صدر', 'President'),
      'gs' => t('جنرل سیکرٹری', 'General Secretary'),
      _ => t('عہدیدار', 'Office-bearer'),
    };

/// Opens a searchable list of bars. Returns the chosen bar. When the bar is missing the person can type
/// its name: signed in, it is added to the list (shown to others after the app team approves it);
/// not yet signed in, the name is kept as text with no id.
Future<Map<String, dynamic>?> pickBar(BuildContext context) =>
    Navigator.push<Map<String, dynamic>>(context, MaterialPageRoute(builder: (_) => const _BarPicker()));

class _BarPicker extends StatefulWidget {
  const _BarPicker();
  @override
  State<_BarPicker> createState() => _BarPickerState();
}

class _BarPickerState extends State<_BarPicker> {
  final q = TextEditingController();
  List<Map<String, dynamic>>? bars;
  String? error;

  @override
  void initState() {
    super.initState();
    Store.I.listBars().then((b) => setState(() => bars = b)).catchError((e) => setState(() => error = _err(e)));
  }

  Future<void> _missing() async {
    final name = TextEditingController();
    final district = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('میری بار فہرست میں نہیں', 'My bar is not listed')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: InputDecoration(labelText: t('بار کا پورا نام', 'Full name of the bar'),
              hintText: t('مثلاً تحصیل بار ایسوسی ایشن رائیونڈ', 'e.g. Tehsil Bar Association Raiwind'))),
          TextField(controller: district, decoration: InputDecoration(labelText: t('ضلع', 'District'))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('ٹھیک ہے', 'OK'))),
        ],
      ),
    );
    if (ok != true || name.text.trim().length < 3 || !mounted) return;
    if (Store.I.me == null) {
      Navigator.pop(context, {'id': '', 'name_en': name.text.trim(), 'name_ur': name.text.trim()});
      return;
    }
    try {
      final id = await Store.I.addBar(name.text, district.text, '');
      if (mounted) Navigator.pop(context, Store.I.barById(id) ?? {'id': id, 'name_en': name.text.trim(), 'name_ur': name.text.trim()});
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final words = q.text.trim().toLowerCase();
    final list = (bars ?? [])
        .where((b) => words.isEmpty || '${b['name_en']} ${b['name_ur']} ${b['district']}'.toLowerCase().contains(words))
        .toList();
    return Scaffold(
      appBar: AppBar(title: Text(t('بار ایسوسی ایشن چنیں', 'Choose bar association'))),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            controller: q,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: t('شہر یا بار کا نام لکھیں', 'Type a city or bar name')),
          ),
        ),
        if (error != null) Padding(padding: const EdgeInsets.all(12), child: Text(error!)),
        if (bars == null && error == null) const LinearProgressIndicator(),
        Expanded(
          child: ListView(children: [
            for (final b in list.take(200))
              ListTile(
                title: Text(Store.I.barName(b)),
                subtitle: Text('${b['district'] ?? ''}${b['approved'] == false ? '  ·  ${t('منظوری باقی', 'awaiting approval')}' : ''}'),
                onTap: () => Navigator.pop(context, b),
              ),
            ListTile(
              leading: const Icon(Icons.add),
              title: Text(t('میری بار فہرست میں نہیں', 'My bar is not listed')),
              onTap: _missing,
            ),
          ]),
        ),
      ]),
    );
  }
}

// ---------------- lawyer: my bar and posts ----------------

class BarPage extends StatefulWidget {
  const BarPage({super.key});
  @override
  State<BarPage> createState() => _BarPageState();
}

class _BarPageState extends State<BarPage> {
  late Future<List<Map<String, dynamic>>> roles = Store.I.myBarRoles();

  void _reload() => setState(() => roles = Store.I.myBarRoles());

  Future<void> _changeBar() async {
    final b = await pickBar(context);
    if (b == null || (b['id'] ?? '') == '') return;
    try {
      await Store.I.setMyBar(b['id']);
      _reload();
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = Store.I.me!;
    final myBar = Store.I.barById(me.barId);
    return Scaffold(
      appBar: AppBar(title: Text(t('بار کونسل', 'Bar council'))),
      body: FutureBuilder(
        future: roles,
        builder: (context, snap) {
          if (snap.hasError) return Padding(padding: const EdgeInsets.all(16), child: Text(_err(snap.error!)));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final rs = snap.data!;
          final heads = rs.where((r) => r['status'] == 'approved' && r['role'] != 'office').toList();
          return ListView(padding: const EdgeInsets.all(12), children: [
            Card(
              child: ListTile(
                leading: const Icon(Icons.account_balance),
                title: Text(myBar == null ? (me.barCouncil.isEmpty ? t('بار نہیں چنی گئی', 'No bar chosen') : me.barCouncil) : Store.I.barName(myBar)),
                subtitle: Text(t('میری بار', 'My bar')),
                trailing: TextButton(onPressed: _changeBar, child: Text(t('بدلیں', 'Change'))),
              ),
            ),
            for (final r in rs)
              Card(
                child: ListTile(
                  leading: Icon(r['status'] == 'approved' ? Icons.verified : Icons.hourglass_top),
                  title: Text('${r['title'] ?? roleName(r['role'])}  ·  ${Store.I.barName(Store.I.barById(r['bar_id']))}'),
                  subtitle: Text(r['status'] == 'approved' ? t('منظور شدہ', 'Approved') : t('ایپ ٹیم کی منظوری باقی', 'Waiting for the app team')),
                  onTap: r['status'] == 'approved' && r['role'] != 'office'
                      ? () => Navigator.push(context, MaterialPageRoute(builder: (_) => BarDesk(barId: r['bar_id'], role: r['role'])))
                      : null,
                  trailing: r['status'] == 'approved' && r['role'] != 'office' ? const Icon(Icons.chevron_right) : null,
                ),
              ),
            if (heads.isEmpty) ...[
              const SizedBox(height: 8),
              Text(t('اگر آپ اپنی بار کے منتخب صدر یا جنرل سیکرٹری ہیں تو الیکشن جیتنے کا خط ڈال کر درخواست دیں۔ ایپ ٹیم تصدیق کے بعد منظوری دے گی۔',
                  'If you are the elected president or general secretary of your bar, apply with your election letter. The app team approves after checking.')),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final role in ['president', 'gs'])
                  OutlinedButton(
                    onPressed: () async {
                      await Navigator.push(context, MaterialPageRoute(builder: (_) => _ApplyPage(role: role)));
                      _reload();
                    },
                    child: Text(t('${roleName(role)} کی درخواست', 'Apply as ${roleName(role)}')),
                  ),
              ]),
            ],
          ]);
        },
      ),
    );
  }
}

class _ApplyPage extends StatefulWidget {
  final String role;
  const _ApplyPage({required this.role});
  @override
  State<_ApplyPage> createState() => _ApplyPageState();
}

class _ApplyPageState extends State<_ApplyPage> {
  Map<String, dynamic>? bar = Store.I.barById(Store.I.me!.barId);
  PlatformFile? file;
  Uint8List? bytes;
  final note = TextEditingController();
  bool busy = false;

  Future<void> _pick() async {
    final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf']);
    if (r.isEmpty) return;
    final b = await r.first.readAsBytes();
    setState(() {
      file = r.first;
      bytes = b;
    });
  }

  Future<void> _submit() async {
    if (bar == null || (bar!['id'] ?? '') == '') return toast(context, t('بار چنیں', 'Choose the bar'));
    if (bytes == null) return toast(context, t('الیکشن کا خط لگائیں', 'Attach the election letter'));
    if (bytes!.length > 10 * 1024 * 1024) return toast(context, t('فائل 10 MB سے چھوٹی ہو', 'File must be under 10 MB'));
    setState(() => busy = true);
    try {
      final path = await Store.I.uploadLetter(bytes!, (file!.extension ?? 'jpg').toLowerCase());
      await Store.I.applyBarRole(bar!['id'], widget.role, path, note.text);
      if (mounted) {
        toast(context, t('درخواست بھیج دی گئی', 'Request sent'));
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) toast(context, _err(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('${roleName(widget.role)} کی درخواست', 'Apply as ${roleName(widget.role)}'))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          OutlinedButton.icon(
            icon: const Icon(Icons.account_balance),
            label: Text(bar == null ? t('بار چنیں', 'Choose the bar') : Store.I.barName(bar)),
            onPressed: () async {
              final b = await pickBar(context);
              if (b != null) setState(() => bar = b);
            },
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.attach_file),
            label: Text(file == null ? t('الیکشن جیتنے کا خط لگائیں (تصویر یا PDF)', 'Attach the election letter (photo or PDF)') : file!.name),
            onPressed: _pick,
          ),
          const SizedBox(height: 12),
          TextField(controller: note, maxLines: 3, decoration: InputDecoration(labelText: t('مزید معلومات (اختیاری)', 'More details (optional)'))),
          const SizedBox(height: 8),
          Text(t('یہ خط صرف ایپ ٹیم دیکھے گی۔ ٹیم بار کے اعلانات سے بھی تصدیق کرے گی۔', 'Only the app team sees this letter. The team also checks the bar\'s own announcements.'),
              style: TextStyle(color: Colors.grey.shade700)),
          const SizedBox(height: 16),
          FilledButton(onPressed: busy ? null : _submit, child: Text(t('درخواست بھیجیں', 'Send request'))),
        ]),
      );
}

// ---------------- president / GS desk ----------------

class BarDesk extends StatelessWidget {
  final String barId;
  final String role;
  const BarDesk({super.key, required this.barId, required this.role});

  @override
  Widget build(BuildContext context) {
    Widget tile(IconData i, String ur, String en, Widget page) => Card(
          child: ListTile(
            leading: Icon(i),
            title: Text(t(ur, en)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => page)),
          ),
        );
    return Scaffold(
      appBar: AppBar(title: Text(Store.I.barName(Store.I.barById(barId)))),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        tile(Icons.groups, 'بار کے وکلاء کی فہرست', 'Lawyers of the bar', _Members(barId: barId)),
        tile(Icons.badge, 'عہدیدار', 'Office-bearers', _Officers(barId: barId, president: role == 'president')),
        tile(Icons.campaign, 'سب وکلاء کو پیغام', 'Message all lawyers', _Message(barId: barId)),
        tile(Icons.event_busy, 'ہڑتال', 'Strike', _Strikes(barId: barId)),
        tile(Icons.report_outlined, 'میری رپورٹیں', 'My reports', const _Reports()),
      ]),
    );
  }
}

class _Members extends StatefulWidget {
  final String barId;
  const _Members({required this.barId});
  @override
  State<_Members> createState() => _MembersState();
}

class _MembersState extends State<_Members> {
  late final future = Store.I.barMembers(widget.barId);
  String q = '';

  Future<void> _report(Map<String, dynamic> m) async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('جعلی اکاؤنٹ کی رپورٹ: ${m['name']}', 'Report fake account: ${m['name']}')),
        content: TextField(controller: reason, maxLines: 3, decoration: InputDecoration(labelText: t('وجہ', 'Reason'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('رپورٹ کریں', 'Report'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await Store.I.reportAccount(widget.barId, m['id'], reason.text);
      if (mounted) toast(context, t('رپورٹ ایپ ٹیم کو بھیج دی گئی', 'Report sent to the app team'));
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('بار کے وکلاء', 'Lawyers of the bar'))),
        body: FutureBuilder(
          future: future,
          builder: (context, snap) {
            if (snap.hasError) return Padding(padding: const EdgeInsets.all(16), child: Text(_err(snap.error!)));
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final list = snap.data!.where((m) => q.isEmpty || '${m['name']}'.toLowerCase().contains(q)).toList();
            return ListView(padding: const EdgeInsets.all(12), children: [
              TextField(
                onChanged: (v) => setState(() => q = v.trim().toLowerCase()),
                decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: t('نام تلاش کریں', 'Search name')),
              ),
              const SizedBox(height: 8),
              Text(t('کل ${snap.data!.length} وکلاء', '${snap.data!.length} lawyers in all')),
              for (final m in list)
                ListTile(
                  title: Text('${m['name']}'),
                  subtitle: (m['post'] ?? '') == '' ? null : Text('${m['post']}'),
                  trailing: m['id'] == Store.I.currentId
                      ? null
                      : IconButton(tooltip: t('جعلی اکاؤنٹ کی رپورٹ', 'Report fake account'), icon: const Icon(Icons.flag_outlined), onPressed: () => _report(m)),
                ),
            ]);
          },
        ),
      );
}

class _Officers extends StatefulWidget {
  final String barId;
  final bool president;
  const _Officers({required this.barId, required this.president});
  @override
  State<_Officers> createState() => _OfficersState();
}

class _OfficersState extends State<_Officers> {
  late Future<(List<Map<String, dynamic>>, List<Map<String, dynamic>>)> data = _load();

  Future<(List<Map<String, dynamic>>, List<Map<String, dynamic>>)> _load() async =>
      (await Store.I.barOfficers(widget.barId), await Store.I.barMembers(widget.barId));

  Future<void> _add(String role) async {
    final phone = TextEditingController();
    final title = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(role == 'gs' ? t('جنرل سیکرٹری جوڑیں', 'Add general secretary') : t('عہدیدار جوڑیں', 'Add office-bearer')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: phone, keyboardType: TextInputType.phone, textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: t('وکیل کا ایپ والا موبائل نمبر', 'Lawyer\'s app mobile number'), hintText: '03001234567')),
          if (role == 'office')
            TextField(controller: title, decoration: InputDecoration(labelText: t('عہدہ', 'Post'), hintText: t('مثلاً نائب صدر، فنانس سیکرٹری', 'e.g. Vice President, Finance Secretary'))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('جوڑیں', 'Add'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await Store.I.addBarOfficer(widget.barId, phone.text, role, title.text);
      setState(() => data = _load());
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('عہدیدار', 'Office-bearers'))),
        body: FutureBuilder(
          future: data,
          builder: (context, snap) {
            if (snap.hasError) return Padding(padding: const EdgeInsets.all(16), child: Text(_err(snap.error!)));
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final (officers, members) = snap.data!;
            String nameOf(String id) => '${members.where((m) => m['id'] == id).firstOrNull?['name'] ?? ''}';
            final office = officers.where((o) => o['role'] == 'office').length;
            return ListView(padding: const EdgeInsets.all(12), children: [
              for (final o in officers)
                ListTile(
                  leading: const Icon(Icons.badge_outlined),
                  title: Text(nameOf(o['user_id'])),
                  subtitle: Text('${o['title'] ?? roleName(o['role'])}'),
                  trailing: o['role'] == 'president' || (o['role'] == 'gs' && !widget.president)
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.remove_circle_outline),
                          onPressed: () async {
                            try {
                              await Store.I.removeBarRole(o['id']);
                              setState(() => data = _load());
                            } catch (e) {
                              if (context.mounted) toast(context, _err(e));
                            }
                          },
                        ),
                ),
              const SizedBox(height: 12),
              if (widget.president)
                OutlinedButton.icon(icon: const Icon(Icons.person_add), label: Text(t('جنرل سیکرٹری جوڑیں', 'Add general secretary')), onPressed: () => _add('gs')),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.group_add),
                label: Text(t('عہدیدار جوڑیں ($office / 10)', 'Add office-bearer ($office / 10)')),
                onPressed: office >= 10 ? null : () => _add('office'),
              ),
            ]);
          },
        ),
      );
}

class _Message extends StatefulWidget {
  final String barId;
  const _Message({required this.barId});
  @override
  State<_Message> createState() => _MessageState();
}

class _MessageState extends State<_Message> {
  final msg = TextEditingController();
  bool sms = false, call = false, busy = false;

  Future<void> _send() async {
    if (msg.text.trim().length < 2) return toast(context, t('پیغام لکھیں', 'Write the message'));
    setState(() => busy = true);
    try {
      final a = await Store.I.barAudience(widget.barId);
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(t('بھیجنے کی تصدیق', 'Confirm sending')),
          content: Text(t('یہ پیغام بار کے سب وکلاء کی ایپ میں مفت نظر آئے گا۔${sms || call ? ' ساتھ ${a['count']} نمبروں پر SMS یا کال جائے گی۔ اس مہینے کی مفت حد ${a['free']} میں سے ${a['used']} استعمال ہو چکے ہیں۔' : ''}',
              'This shows free in the app of every lawyer of the bar.${sms || call ? ' SMS or calls also go to ${a['count']} numbers. ${a['used']} of this month\'s free ${a['free']} are used.' : ''}')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('واپس', 'Back'))),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('بھیجیں', 'Send'))),
          ],
        ),
      );
      if (ok != true) return;
      await Store.I.barSend(widget.barId, msg.text, sms: sms, call: call);
      if (mounted) {
        toast(context, t('پیغام قطار میں لگ گیا، چند منٹ میں چلا جائے گا', 'Queued, it goes out in a few minutes'));
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) toast(context, _err(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('سب وکلاء کو پیغام', 'Message all lawyers'))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          TextField(controller: msg, maxLines: 6, maxLength: 600, decoration: InputDecoration(labelText: t('پیغام', 'Message'))),
          CheckboxListTile(value: sms, onChanged: (v) => setState(() => sms = v!), title: const Text('SMS')),
          CheckboxListTile(value: call, onChanged: (v) => setState(() => call = v!), title: Text(t('آواز والی کال', 'Voice call'))),
          const SizedBox(height: 8),
          FilledButton(onPressed: busy ? null : _send, child: Text(t('بھیجیں', 'Send'))),
        ]),
      );
}

class _Strikes extends StatefulWidget {
  final String barId;
  const _Strikes({required this.barId});
  @override
  State<_Strikes> createState() => _StrikesState();
}

class _StrikesState extends State<_Strikes> {
  late Future<List<Map<String, dynamic>>> list = Store.I.listStrikes(widget.barId);

  Future<void> _post({String? cancelDay}) async {
    String day = cancelDay ?? addDays(today(), 1);
    final msg = TextEditingController(
        text: cancelDay == null
            ? t('بار ایسوسی ایشن کی جانب سے اطلاع: اس تاریخ کو وکلاء ہڑتال پر ہوں گے اور عدالتوں میں پیش نہیں ہوں گے۔',
                'Notice from the bar association: lawyers will be on strike on this date and will not appear in court.')
            : t('بار ایسوسی ایشن کی جانب سے اطلاع: اس تاریخ کی ہڑتال منسوخ کر دی گئی ہے، عدالتی کام معمول کے مطابق ہوگا۔',
                'Notice from the bar association: the strike on this date is cancelled; court work goes on as usual.'));
    bool call = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(cancelDay == null ? t('ہڑتال کا اعلان', 'Post a strike') : t('ہڑتال منسوخ', 'Cancel strike')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${showDate(day)}  ${dayName(day)}'),
              trailing: cancelDay != null
                  ? null
                  : TextButton(
                      onPressed: () async {
                        final d = await pickDate(c, day);
                        if (d != null) set(() => day = d);
                      },
                      child: Text(t('تاریخ', 'Date'))),
            ),
            TextField(controller: msg, maxLines: 4, maxLength: 600),
            CheckboxListTile(contentPadding: EdgeInsets.zero, value: call, onChanged: (v) => set(() => call = v!), title: Text(t('آواز والی کال بھی', 'Voice call too'))),
            Text(t('اسی وقت اس دن کے اس بار کے وکلاء اور ان کے کلائنٹس کو SMS جائے گا۔', 'That day\'s lawyers of this bar and their clients get an SMS at once.'),
                style: TextStyle(color: Colors.grey.shade700)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('واپس', 'Back'))),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('بھیجیں', 'Send'))),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await Store.I.barStrike(widget.barId, day, msg.text, cancel: cancelDay != null, call: call);
      setState(() => list = Store.I.listStrikes(widget.barId));
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('ہڑتال', 'Strike'))),
        floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _post(), icon: const Icon(Icons.add), label: Text(t('ہڑتال کا اعلان', 'Post a strike'))),
        body: FutureBuilder(
          future: list,
          builder: (context, snap) {
            if (snap.hasError) return Padding(padding: const EdgeInsets.all(16), child: Text(_err(snap.error!)));
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            if (snap.data!.isEmpty) return Center(child: Text(t('ابھی کوئی ہڑتال نہیں', 'No strikes yet')));
            return ListView(padding: const EdgeInsets.all(12), children: [
              for (final s in snap.data!)
                Card(
                  child: ListTile(
                    title: Text('${showDate(s['day'])}  ${dayName(s['day'])}'),
                    subtitle: Text(s['cancelled'] == true ? t('منسوخ', 'Cancelled') : '${s['message']}'),
                    trailing: s['cancelled'] == true || (s['day'] as String).compareTo(today()) < 0
                        ? null
                        : TextButton(onPressed: () => _post(cancelDay: s['day']), child: Text(t('منسوخ کریں', 'Cancel'))),
                  ),
                ),
            ]);
          },
        ),
      );
}

class _Reports extends StatefulWidget {
  const _Reports();
  @override
  State<_Reports> createState() => _ReportsState();
}

class _ReportsState extends State<_Reports> {
  late Future<List<Map<String, dynamic>>> list = Store.I.myReports();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('میری رپورٹیں', 'My reports'))),
        body: FutureBuilder(
          future: list,
          builder: (context, snap) {
            if (snap.hasError) return Padding(padding: const EdgeInsets.all(16), child: Text(_err(snap.error!)));
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            if (snap.data!.isEmpty) {
              return Center(child: Text(t('کوئی رپورٹ نہیں۔ وکلاء کی فہرست سے کسی جعلی اکاؤنٹ کی رپورٹ کی جا سکتی ہے۔', 'No reports. Report a fake account from the lawyers list.')));
            }
            return ListView(padding: const EdgeInsets.all(12), children: [
              for (final r in snap.data!)
                Card(
                  child: ListTile(
                    title: Text('${r['reason']}'),
                    subtitle: Text('${showDate('${r['created_at']}'.split('T').first)}  ·  ${_reportStatus(r['status'])}'),
                    trailing: r['status'] != 'open'
                        ? null
                        : TextButton(
                            onPressed: () async {
                              try {
                                await Store.I.withdrawReport(r['id']);
                                setState(() => list = Store.I.myReports());
                              } catch (e) {
                                if (context.mounted) toast(context, _err(e));
                              }
                            },
                            child: Text(t('واپس لیں', 'Withdraw'))),
                  ),
                ),
            ]);
          },
        ),
      );
}

String _reportStatus(String s) => switch (s) {
      'open' => t('زیر غور', 'Open'),
      'withdrawn' => t('واپس لی گئی', 'Withdrawn'),
      'upheld' => t('اکاؤنٹ بند', 'Account blocked'),
      _ => t('اکاؤنٹ بحال', 'Account restored'),
    };

// ---------------- app team ----------------

class AdminBars extends StatefulWidget {
  const AdminBars({super.key});
  @override
  State<AdminBars> createState() => _AdminBarsState();
}

typedef _AdminData = (List<Map<String, dynamic>>, List<Map<String, dynamic>>, List<Map<String, dynamic>>, List<Map<String, dynamic>>);

class _AdminBarsState extends State<AdminBars> {
  late Future<_AdminData> data = _load();

  Future<_AdminData> _load() async {
    await Store.I.listBars(force: true);
    return (await Store.I.barRoleRequests(), await Store.I.openReports(), await Store.I.unapprovedBars(), await Store.I.allBarHeads());
  }

  void _reload() => setState(() => data = _load());

  String _name(String id) {
    final u = Store.I.users.where((u) => u.id == id).firstOrNull;
    return u == null ? '—' : '${u.name}  ${u.phone}';
  }

  String _bar(String? id) => Store.I.barName(Store.I.barById(id ?? ''));

  Future<void> _run(Future<void> Function() f) async {
    try {
      await f();
      _reload();
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
  }

  Future<void> _suspend(String userId) async {
    final days = TextEditingController(text: '7');
    final note = TextEditingController(text: t('براہ کرم ایپ ٹیم کو اپنی شناخت کا ثبوت دیں', 'Please send the app team proof of identity'));
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('اکاؤنٹ معطل کریں', 'Suspend account')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: days, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: t('ثبوت کے لیے دن', 'Days to give proof'))),
          TextField(controller: note, maxLines: 2, decoration: InputDecoration(labelText: t('صارف کو پیغام', 'Message to the user'))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('معطل کریں', 'Suspend'))),
        ],
      ),
    );
    if (ok == true) await _run(() => Store.I.setAccountStatus(userId, 'suspended', days: int.tryParse(days.text) ?? 7, note: note.text));
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: data,
        builder: (context, snap) {
          if (snap.hasError) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Text(t('بار کا حصہ ابھی server پر نہیں۔ phase7.sql چلائیں۔\n${_err(snap.error!)}', 'Bar tables are not on the server yet. Run phase7.sql.\n${_err(snap.error!)}')),
            );
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final (reqs, reports, bars, heads) = snap.data!;
          Widget head(String s) => Padding(padding: const EdgeInsets.fromLTRB(4, 16, 4, 4), child: Text(s, style: const TextStyle(fontWeight: FontWeight.bold)));
          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView(padding: const EdgeInsets.all(12), children: [
              head(t('صدر اور جنرل سیکرٹری کی درخواستیں (${reqs.length})', 'President and GS requests (${reqs.length})')),
              if (reqs.isEmpty) Text(t('کوئی نئی درخواست نہیں', 'No new requests')),
              for (final r in reqs)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${roleName(r['role'])}  ·  ${_bar(r['bar_id'])}', style: const TextStyle(fontWeight: FontWeight.bold)),
                      Text(_name(r['user_id'])),
                      if ((r['note'] ?? '') != '') Text('${r['note']}'),
                      Wrap(spacing: 8, children: [
                        TextButton.icon(
                          icon: const Icon(Icons.description_outlined),
                          label: Text(t('خط دیکھیں', 'View letter')),
                          onPressed: () async {
                            try {
                              openUri(await Store.I.letterUrl(r['letter_path']));
                            } catch (e) {
                              if (context.mounted) toast(context, _err(e));
                            }
                          },
                        ),
                        FilledButton(onPressed: () => _run(() => Store.I.decideBarRole(r['id'], true)), child: Text(t('منظور', 'Approve'))),
                        OutlinedButton(onPressed: () => _run(() => Store.I.decideBarRole(r['id'], false)), child: Text(t('رد', 'Reject'))),
                      ]),
                    ]),
                  ),
                ),
              head(t('جعلی اکاؤنٹ کی رپورٹیں (${reports.length})', 'Fake-account reports (${reports.length})')),
              if (reports.isEmpty) Text(t('کوئی کھلی رپورٹ نہیں', 'No open reports')),
              for (final r in reports)
                Builder(builder: (context) {
                  final u = Store.I.users.where((u) => u.id == r['user_id']).firstOrNull;
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${_name(r['user_id'])}  ·  ${_bar(r['bar_id'])}', style: const TextStyle(fontWeight: FontWeight.bold)),
                        Text(t('رپورٹ: ${_name(r['reported_by'] ?? '')}', 'Reported by: ${_name(r['reported_by'] ?? '')}')),
                        Text('${r['reason']}'),
                        Text(t('حالت: ${_statusText(u?.status ?? '')}', 'Status: ${_statusText(u?.status ?? '')}')),
                        Wrap(spacing: 8, children: [
                          OutlinedButton(onPressed: () => _suspend(r['user_id']), child: Text(t('معطل', 'Suspend'))),
                          FilledButton(onPressed: () => _run(() => Store.I.setAccountStatus(r['user_id'], 'active')), child: Text(t('بحال', 'Restore'))),
                          OutlinedButton(
                              style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                              onPressed: () => _run(() => Store.I.setAccountStatus(r['user_id'], 'blocked', note: t('جعلی اکاؤنٹ', 'Fake account'))),
                              child: Text(t('مستقل بند', 'Block'))),
                        ]),
                      ]),
                    ),
                  );
                }),
              head(t('وکلاء کی شامل کی گئی نئی بارز (${bars.length})', 'New bars added by lawyers (${bars.length})')),
              if (bars.isEmpty) Text(t('کوئی نئی بار نہیں', 'No new bars')),
              for (final b in bars)
                ListTile(
                  title: Text('${b['name_en']}'),
                  subtitle: Text('${b['district']}'),
                  trailing: Wrap(children: [
                    IconButton(icon: const Icon(Icons.check), onPressed: () => _run(() => Store.I.approveBar(b['id'], true))),
                    IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => _run(() => Store.I.approveBar(b['id'], false))),
                  ]),
                ),
              head(t('موجودہ صدور اور جنرل سیکرٹری (${heads.length})', 'Current presidents and GSs (${heads.length})')),
              for (final h in heads)
                ListTile(
                  title: Text(_bar(h['bar_id'])),
                  subtitle: Text('${roleName(h['role'])}  ·  ${_name(h['user_id'])}'),
                  trailing: IconButton(
                    tooltip: t('عہدے سے ہٹائیں', 'Remove from post'),
                    icon: const Icon(Icons.remove_circle_outline),
                    onPressed: () => _run(() => Store.I.removeBarRole(h['id'])),
                  ),
                ),
            ]),
          );
        },
      );
}

String _statusText(String s) => switch (s) {
      'suspended' => t('معطل', 'Suspended'),
      'blocked' => t('بند', 'Blocked'),
      _ => t('فعال', 'Active'),
    };

/// Shown instead of the app when the app team has suspended or blocked the account.
class SuspendedPage extends StatelessWidget {
  final AppUser me;
  const SuspendedPage({super.key, required this.me});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('کیس ڈائری', 'Case Diary'))),
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.block, size: 56, color: Colors.red),
            const SizedBox(height: 12),
            Text(
                me.status == 'blocked'
                    ? t('آپ کا اکاؤنٹ ایپ ٹیم نے بند کر دیا ہے۔', 'The app team has blocked your account.')
                    : t('آپ کا اکاؤنٹ عارضی طور پر معطل ہے۔', 'Your account is suspended for now.'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            if (me.statusNote.isNotEmpty) Text(me.statusNote, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(t('مزید معلومات کے لیے ایپ ٹیم سے رابطہ کریں۔', 'Contact the app team for details.'), textAlign: TextAlign.center),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: () => Store.I.logout(), child: Text(t('لاگ آؤٹ', 'Sign out'))),
          ]),
        ),
      );
}
