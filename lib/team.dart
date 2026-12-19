import 'package:material_ui/material_ui.dart';

import 'common.dart';
import 'store.dart';

/// Names of the team permissions, in Urdu and English.
const permNames = {
  'lawyers': ['وکلاء کی فہرست اور منظوری', 'Lawyer list and approval'],
  'public': ['عوام کی فہرست', 'Public list'],
  'search': ['تلاش (تمام لوگ اور کیس)', 'Search (all people and cases)'],
  'report': ['کال اور SMS رپورٹ', 'Call and SMS report'],
  'bars': ['بار کونسل کی درخواستیں، شکایات، معطلی', 'Bar requests, reports, suspension'],
  'courts': ['عدالتیں اور ججوں کی تصدیق', 'Courts and judge verification'],
  'broadcast': ['اعلان بھیجنا', 'Send announcements'],
  'posts': ['پوسٹوں اور سوالات کی نگرانی', 'Moderate posts and questions'],
  'ai': ['AI Team Service اکاؤنٹس کھولنا، مواد لگانا اور ہٹانا', 'Open AI Team Service accounts, add and delete content'],
};

/// Ready-made sets of permissions.
const presets = {
  'verify': (['تصدیقی افسر', 'Verification officer'], ['lawyers', 'bars', 'courts']),
  'support': (['سپورٹ', 'Support'], ['lawyers', 'public', 'search']),
  'reports': (['رپورٹ دیکھنے والا', 'Reports viewer'], ['report']),
};

/// Owner only: add employees, tick what each may open, suspend or remove them, and read the activity log.
class TeamPage extends StatefulWidget {
  const TeamPage({super.key});
  @override
  State<TeamPage> createState() => _TeamPageState();
}

class _TeamPageState extends State<TeamPage> {
  late Future<List<Map<String, dynamic>>> rows = Store.I.teamList();
  void reload() => setState(() => rows = Store.I.teamList());

  Future<void> edit([Map<String, dynamic>? r]) async {
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => _TeamForm(row: r)));
    if (saved == true) reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('ٹیم کے ملازمین', 'Team members')), actions: [
        IconButton(
          tooltip: t('کام کا ریکارڈ', 'Activity log'),
          icon: const Icon(Icons.history),
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const TeamLogPage())),
        ),
      ]),
      floatingActionButton: FloatingActionButton.extended(
          onPressed: edit, icon: const Icon(Icons.person_add_alt), label: Text(t('نیا ملازم', 'Add member'))),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: rows,
        builder: (context, snap) {
          if (snap.hasError) return Empty(t('server پر phase9.sql چلانا باقی ہے', 'Run phase9.sql on the server first'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final list = snap.data!;
          return ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 90), children: [
            Text(
                t('ملازم پہلے ایپ میں اپنا عام اکاؤنٹ بنائے، پھر یہاں اس کا موبائل نمبر ڈال کر بتائیں کہ وہ کون کون سے حصے کھول سکتا ہے۔ ٹیم بنانا، قیمتیں اور SMS / کال والے اکاؤنٹ صرف آپ کے پاس رہیں گے۔ ملازم کا ہر کام ریکارڈ میں لکھا جاتا ہے۔',
                    'The employee first signs up normally in the app. Then add their mobile number here and tick what they may open. Team, prices and SMS/call accounts stay with you only. Every change they make is logged.'),
                style: TextStyle(color: Colors.grey.shade700)),
            const SizedBox(height: 8),
            if (list.isEmpty) Empty(t('ابھی کوئی ملازم نہیں', 'No team members yet')),
            for (final r in list)
              Card(
                child: ListTile(
                  leading: Icon(Icons.badge_outlined, color: r['status'] == 'active' ? Colors.green : Colors.red),
                  title: Text('${r['name'] ?? ''}  ·  ${r['phone'] ?? ''}'),
                  subtitle: Text([
                    if ((r['title'] ?? '').toString().isNotEmpty) r['title'],
                    if (r['status'] != 'active') t('معطل', 'Suspended'),
                    (r['perms'] as List? ?? []).map((p) => t(permNames[p]?[0] ?? p, permNames[p]?[1] ?? p)).join('، '),
                  ].join('  ·  ')),
                  onTap: () => edit(r),
                ),
              ),
          ]);
        },
      ),
    );
  }
}

class _TeamForm extends StatefulWidget {
  const _TeamForm({this.row});
  final Map<String, dynamic>? row;
  @override
  State<_TeamForm> createState() => _TeamFormState();
}

class _TeamFormState extends State<_TeamForm> {
  late final phone = TextEditingController(text: widget.row?['phone'] ?? '');
  late final title = TextEditingController(text: widget.row?['title'] ?? '');
  late String preset = widget.row?['preset'] ?? '';
  late final perms = <String>{for (final p in (widget.row?['perms'] as List? ?? [])) p.toString()};
  late bool active = (widget.row?['status'] ?? 'active') == 'active';
  bool busy = false;

  bool get isNew => widget.row == null;

  void usePreset(String key) {
    final p = presets[key];
    setState(() {
      preset = key;
      if (p != null) {
        perms
          ..clear()
          ..addAll(p.$2);
        if (title.text.trim().isEmpty) title.text = t(p.$1[0], p.$1[1]);
      }
    });
  }

  Future<void> save() async {
    if (isNew && phone.text.trim().length < 10) return toast(context, t('موبائل نمبر لکھیں', 'Enter the mobile number'));
    if (perms.isEmpty) return toast(context, t('کم از کم ایک اختیار چنیں', 'Tick at least one section'));
    setState(() => busy = true);
    try {
      final list = Store.allPerms.where(perms.contains).toList();
      if (isNew) {
        await Store.I.teamAdd(phone.text, list, preset, title.text.trim());
      } else {
        await Store.I.teamUpdate(widget.row!['user_id'], list, preset, title.text.trim(), active);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      final msg = '$e';
      if (mounted) {
        toast(
            context,
            msg.contains('no account')
                ? t('اس نمبر کا کوئی اکاؤنٹ نہیں۔ پہلے ملازم ایپ میں اپنا اکاؤنٹ بنائے۔', 'No account with this number. Ask them to sign up first.')
                : '${t('محفوظ نہیں ہو سکا', 'Could not save')}\n$msg');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> remove() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('ٹیم سے نکالیں؟', 'Remove from team?')),
        content: Text(t('اس کے تمام ٹیم اختیارات ختم ہو جائیں گے۔ اس کا اپنا اکاؤنٹ اور پرانا ریکارڈ باقی رہے گا۔',
            'All their team access ends. Their own account and the past log stay.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('نکالیں', 'Remove'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await Store.I.teamRemove(widget.row!['user_id']);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(isNew ? t('نیا ملازم', 'Add member') : (widget.row!['name'] ?? '').toString()), actions: [
        if (!isNew)
          IconButton(
            tooltip: t('کام کا ریکارڈ', 'Activity log'),
            icon: const Icon(Icons.history),
            onPressed: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => TeamLogPage(actor: widget.row!['user_id'], name: widget.row!['name']))),
          ),
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (isNew)
          TextField(
            controller: phone,
            keyboardType: TextInputType.phone,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(labelText: t('ملازم کا موبائل نمبر (جس سے اکاؤنٹ بنایا)', 'Employee\'s mobile number (their login)')),
          )
        else
          Text('${widget.row!['phone']}', textDirection: TextDirection.ltr),
        const SizedBox(height: 12),
        TextField(controller: title, decoration: InputDecoration(labelText: t('عہدہ (مثلاً تصدیقی افسر)', 'Job title'))),
        const SizedBox(height: 16),
        Text(t('تیار شدہ انتخاب', 'Ready-made sets'), style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (final e in presets.entries)
            ChoiceChip(label: Text(t(e.value.$1[0], e.value.$1[1])), selected: preset == e.key, onSelected: (_) => usePreset(e.key)),
        ]),
        const SizedBox(height: 16),
        Text(t('یہ ملازم کیا کیا کھول سکتا ہے', 'What this member may open'), style: Theme.of(context).textTheme.titleSmall),
        for (final p in Store.allPerms)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: perms.contains(p),
            title: Text(t(permNames[p]![0], permNames[p]![1])),
            onChanged: (v) => setState(() {
              v == true ? perms.add(p) : perms.remove(p);
              preset = '';
            }),
          ),
        Text(t('ٹیم بنانا، قیمتیں اور SMS / کال اکاؤنٹ صرف مالک کے پاس ہیں۔', 'Team, prices and SMS/call accounts are owner-only.'),
            style: TextStyle(color: Colors.grey.shade700)),
        if (!isNew) ...[
          const Divider(height: 32),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: active,
            title: Text(active ? t('چالو', 'Active') : t('معطل (کوئی حصہ نہیں کھلے گا)', 'Suspended (no access)')),
            onChanged: (v) => setState(() => active = v),
          ),
        ],
        const SizedBox(height: 16),
        FilledButton(onPressed: busy ? null : save, child: Text(t('محفوظ کریں', 'Save'))),
        if (!isNew) ...[
          const SizedBox(height: 8),
          OutlinedButton(onPressed: busy ? null : remove, child: Text(t('ٹیم سے نکالیں', 'Remove from team'))),
        ],
      ]),
    );
  }
}

/// Owner only: who in the team did what, and when.
class TeamLogPage extends StatelessWidget {
  const TeamLogPage({super.key, this.actor, this.name});
  final String? actor;
  final String? name;

  static const _actions = {
    'profiles update': ['اکاؤنٹ میں تبدیلی', 'Account changed'],
    'bars insert': ['نئی بار', 'Bar added'],
    'bars update': ['بار میں تبدیلی', 'Bar changed'],
    'bars delete': ['بار حذف', 'Bar deleted'],
    'bar_roles update': ['بار عہدے کا فیصلہ', 'Bar post decided'],
    'bar_roles insert': ['بار عہدہ شامل', 'Bar post added'],
    'account_reports update': ['شکایت کا فیصلہ', 'Report decided'],
    'courts insert': ['نئی عدالت', 'Court added'],
    'courts update': ['عدالت میں تبدیلی', 'Court changed'],
    'court_members update': ['عدالتی رکن کی منظوری/تصدیق', 'Court member decided'],
    'court_members delete': ['عدالتی رکن ہٹایا', 'Court member removed'],
    'broadcasts insert': ['اعلان بھیجا', 'Announcement sent'],
    'senders insert': ['SMS/کال اکاؤنٹ شامل', 'Sender added'],
    'senders update': ['SMS/کال اکاؤنٹ میں تبدیلی', 'Sender changed'],
    'senders delete': ['SMS/کال اکاؤنٹ حذف', 'Sender deleted'],
    'team_members insert': ['ملازم شامل', 'Member added'],
    'team_members update': ['ملازم کے اختیارات میں تبدیلی', 'Member changed'],
    'team_members delete': ['ملازم نکالا', 'Member removed'],
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(name == null ? t('کام کا ریکارڈ', 'Activity log') : '${t('ریکارڈ', 'Log')}: $name')),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: Store.I.teamLog(actor: actor),
        builder: (context, snap) {
          if (snap.hasError) return Empty(t('server پر phase9.sql چلانا باقی ہے', 'Run phase9.sql on the server first'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final list = snap.data!;
          if (list.isEmpty) return Empty(t('ابھی کوئی ریکارڈ نہیں', 'Nothing logged yet'));
          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: list.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (_, i) {
              final r = list[i];
              final a = _actions[r['action']];
              final when = DateTime.tryParse('${r['created_at']}')?.toLocal();
              final detail = (r['detail'] is Map ? (r['detail'] as Map) : {})
                  .entries
                  .where((e) => !const {'id', 'created_at', 'user_id', 'added_by', 'created_by'}.contains(e.key))
                  .map((e) => '${e.key}: ${e.value}')
                  .join('، ');
              return ListTile(
                dense: true,
                title: Text('${r['actor_name']}  ·  ${a == null ? r['action'] : t(a[0], a[1])}'),
                subtitle: Text([
                  if (when != null) '${when.year}-${_two(when.month)}-${_two(when.day)} ${_two(when.hour)}:${_two(when.minute)}',
                  if (detail.isNotEmpty) detail.length > 220 ? '${detail.substring(0, 220)}…' : detail,
                ].join('\n')),
              );
            },
          );
        },
      ),
    );
  }

  static String _two(int n) => n.toString().padLeft(2, '0');
}
