import 'package:material_ui/material_ui.dart';

import 'auth.dart';
import 'common.dart';
import 'models.dart';
import 'store.dart';

/// App team interface: approve lawyers and see everything.
class AdminHome extends StatefulWidget {
  const AdminHome({super.key});
  @override
  State<AdminHome> createState() => _AdminHomeState();
}

class _AdminHomeState extends State<AdminHome> {
  int tab = 0;

  @override
  Widget build(BuildContext context) {
    final s = Store.I;
    final pending = s.lawyers.where((u) => !u.approved).toList();
    final pages = [
      _Lawyers(pending: pending),
      _People(users: s.clients, empty: t('ابھی کوئی کلائنٹ نہیں۔', 'No clients yet.')),
      _Overview(),
      if (serverMode) const SendersPage(),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(t('ایپ ٹیم', 'App team')), actions: const [LangButton()]),
      body: pages[tab],
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: [
          NavigationDestination(
              icon: Badge(isLabelVisible: pending.isNotEmpty, label: Text('${pending.length}'), child: const Icon(Icons.work_outline)),
              label: t('وکلاء', 'Lawyers')),
          NavigationDestination(icon: const Icon(Icons.people_outline), label: t('عوام', 'Public')),
          NavigationDestination(icon: const Icon(Icons.insights), label: t('خلاصہ', 'Overview')),
          if (serverMode) NavigationDestination(icon: const Icon(Icons.cell_tower), label: t('SMS اور کال', 'SMS & calls')),
        ],
      ),
    );
  }
}

class _Lawyers extends StatelessWidget {
  final List<AppUser> pending;
  const _Lawyers({required this.pending});
  @override
  Widget build(BuildContext context) {
    final approved = Store.I.lawyers.where((u) => u.approved).toList();
    Widget card(AppUser u) {
      final n = Store.I.cases.where((c) => c.lawyerId == u.id).length;
      return Card(
        child: ListTile(
          title: Text(u.name),
          subtitle: Text('${u.phone}  ·  ${showCnic(u.cnic)}\n${t('لائسنس', 'Licence')} ${u.license}  ${u.barCouncil}  ·  ${t('مقدمات', 'Cases')} $n'),
          isThreeLine: true,
          trailing: u.approved
              ? TextButton(onPressed: () => Store.I.setApproved(u.id, false), child: Text(t('روکیں', 'Suspend')))
              : FilledButton(onPressed: () => Store.I.setApproved(u.id, true), child: Text(t('منظور', 'Approve'))),
        ),
      );
    }

    return ListView(padding: const EdgeInsets.all(12), children: [
      Text(t('منظوری کے منتظر (${pending.length})', 'Awaiting approval (${pending.length})'),
          style: const TextStyle(fontWeight: FontWeight.bold, color: brand)),
      if (pending.isEmpty) Empty(t('کوئی وکیل منتظر نہیں۔', 'No lawyers waiting.')),
      ...pending.map(card),
      const SizedBox(height: 12),
      Text(t('منظور شدہ وکلاء (${approved.length})', 'Approved lawyers (${approved.length})'),
          style: const TextStyle(fontWeight: FontWeight.bold, color: brand)),
      ...approved.map(card),
    ]);
  }
}

class _People extends StatelessWidget {
  final List<AppUser> users;
  final String empty;
  const _People({required this.users, required this.empty});
  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(12), children: [
        if (users.isEmpty) Empty(empty),
        for (final u in users)
          Card(
            child: ListTile(
              title: Text(u.name),
              subtitle: Text('${u.phone}  ·  ${showCnic(u.cnic)}  ·  ${t('مقدمات', 'Cases')} ${Store.I.follows.where((f) => f.clientId == u.id).length}'),
            ),
          ),
      ]);
}

class _Overview extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final s = Store.I;
    final td = today();
    final upcoming = s.cases.where((c) => !c.closed && c.next.isNotEmpty && c.next.compareTo(td) >= 0 && c.next.compareTo(addDays(td, 2)) <= 0).length;
    Widget stat(String label, int v) => Card(
          child: ListTile(title: Text(label), trailing: Text('$v', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: brand))),
        );
    return ListView(padding: const EdgeInsets.all(12), children: [
      stat(t('وکلاء', 'Lawyers'), s.lawyers.length),
      stat(t('عوام / کلائنٹس', 'Public / clients'), s.clients.length),
      stat(t('کل مقدمات', 'Total cases'), s.cases.length),
      stat(t('زیر سماعت مقدمات', 'Pending cases'), s.cases.where((c) => !c.closed).length),
      stat(t('اگلے دو دن کی پیشیاں (کال جائے گی)', 'Hearings in next 2 days (calls due)'), upcoming),
      const SizedBox(height: 12),
      const AccountCard(),
    ]);
  }
}

const _networks = {
  'any': ['کوئی بھی نیٹ ورک', 'Any network'],
  'jazz': ['Jazz', 'Jazz'],
  'zong': ['Zong', 'Zong'],
  'telenor': ['Telenor', 'Telenor'],
  'ufone': ['Ufone', 'Ufone'],
  'scom': ['SCOM', 'SCOM'],
};

/// The admin's SMS and call accounts with Pakistani companies. The server sends each
/// message through one on the receiver's network when there is one, else any other.
class SendersPage extends StatefulWidget {
  const SendersPage({super.key});
  @override
  State<SendersPage> createState() => _SendersPageState();
}

class _SendersPageState extends State<SendersPage> {
  late Future<List<Map<String, dynamic>>> rows = Store.I.listSenders();
  void reload() => setState(() => rows = Store.I.listSenders());

  Future<void> edit([Map<String, dynamic>? r]) async {
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => SenderForm(row: r)));
    if (saved == true) reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
          onPressed: edit, icon: const Icon(Icons.add), label: Text(t('نیا اکاؤنٹ', 'Add account'))),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: rows,
        builder: (context, snap) {
          if (snap.hasError) return Empty(t('server پر senders.sql چلانا باقی ہے', 'Run senders.sql on the server first'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final list = snap.data!;
          return ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 90), children: [
            Text(
                t('یہاں اپنی SMS اور کال والی پاکستانی کمپنیوں کے اکاؤنٹ ڈالیں۔ server ہر پیغام پہلے اسی نیٹ ورک والے اکاؤنٹ سے بھیجتا ہے جس کا نمبر ہو، نہ ملے یا ناکام ہو تو کسی دوسرے سے۔ نمبر دوسرے نیٹ ورک پر منتقل ہو چکا ہو تو یہ اندازہ غلط بھی ہو سکتا ہے۔',
                    'Add your Pakistani SMS and call accounts here. The server first uses an account on the receiver\'s network, then any other. Ported numbers can make this guess wrong.'),
                style: TextStyle(color: Colors.grey.shade700)),
            const SizedBox(height: 8),
            if (list.isEmpty) Empty(t('ابھی کوئی اکاؤنٹ نہیں', 'No accounts yet')),
            for (final r in list)
              Card(
                child: ListTile(
                  leading: Icon(r['kind'] == 'call' ? Icons.call : Icons.sms,
                      color: r['active'] == true ? Colors.green : Colors.grey),
                  title: Text(r['name'] ?? ''),
                  subtitle: Text('${t(_networks[r['network']]![0], _networks[r['network']]![1])}  ·  '
                      '${r['active'] == true ? t('چالو', 'On') : t('بند', 'Off')}  ·  ${t('ترتیب', 'Order')} ${r['priority']}'),
                  onTap: () => edit(r),
                ),
              ),
          ]);
        },
      ),
    );
  }
}

class SenderForm extends StatefulWidget {
  final Map<String, dynamic>? row;
  const SenderForm({super.key, this.row});
  @override
  State<SenderForm> createState() => _SenderFormState();
}

class _SenderFormState extends State<SenderForm> {
  late final r = Map<String, dynamic>.from(widget.row ??
      {'kind': 'sms', 'network': 'any', 'method': 'GET', 'url': '', 'body': '', 'headers': '{}', 'active': true, 'priority': 1, 'max_parallel': 5, 'name': ''});
  late final name = TextEditingController(text: r['name']);
  late final url = TextEditingController(text: r['url']);
  late final body = TextEditingController(text: r['body']);
  late final headers = TextEditingController(text: r['headers']);
  late final priority = TextEditingController(text: '${r['priority']}');
  late final parallel = TextEditingController(text: '${r['max_parallel'] ?? 5}');

  Future<void> save() async {
    if (name.text.trim().isEmpty || !url.text.trim().startsWith('https://')) {
      return toast(context, t('نام اور https سے شروع ہونے والا API لنک لکھیں', 'Enter a name and an API link starting with https://'));
    }
    r
      ..['name'] = name.text.trim()
      ..['url'] = url.text.trim()
      ..['body'] = body.text.trim()
      ..['headers'] = headers.text.trim().isEmpty ? '{}' : headers.text.trim()
      ..['priority'] = int.tryParse(priority.text) ?? 1
      ..['max_parallel'] = (int.tryParse(parallel.text) ?? 5).clamp(1, 200);
    r.remove('created_at');
    try {
      await Store.I.saveSender(r);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  Future<void> delete() async {
    await Store.I.deleteSender(r['id']);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    InputDecoration dec(String l, [String? h]) => InputDecoration(labelText: l, hintText: h);
    const gap = SizedBox(height: 12);
    return Scaffold(
      appBar: AppBar(title: Text(t('SMS یا کال اکاؤنٹ', 'SMS or call account')), actions: [
        if (r['id'] != null) IconButton(onPressed: delete, icon: const Icon(Icons.delete_outline)),
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(controller: name, decoration: dec(t('نام', 'Name'), t('مثلاً Telenor SMS', 'e.g. Telenor SMS'))),
        gap,
        SegmentedButton<String>(
          segments: [
            ButtonSegment(value: 'sms', label: const Text('SMS'), icon: const Icon(Icons.sms)),
            ButtonSegment(value: 'call', label: Text(t('کال', 'Call')), icon: const Icon(Icons.call)),
          ],
          selected: {r['kind']},
          onSelectionChanged: (v) => setState(() => r['kind'] = v.first),
        ),
        gap,
        DropdownButtonFormField<String>(
          initialValue: r['network'],
          decoration: dec(t('کس نیٹ ورک کے نمبروں کے لیے', 'For numbers on network')),
          items: [for (final e in _networks.entries) DropdownMenuItem(value: e.key, child: Text(t(e.value[0], e.value[1])))],
          onChanged: (v) => setState(() => r['network'] = v),
        ),
        gap,
        SegmentedButton<String>(
          segments: const [ButtonSegment(value: 'GET', label: Text('GET')), ButtonSegment(value: 'POST', label: Text('POST'))],
          selected: {r['method']},
          onSelectionChanged: (v) => setState(() => r['method'] = v.first),
        ),
        gap,
        TextField(
            controller: url,
            maxLines: 3,
            textDirection: TextDirection.ltr,
            decoration: dec(t('کمپنی کا API لنک', 'Company API link'), 'https://...?key=...&to={to}&msg={text}')),
        if (r['method'] == 'POST') ...[
          gap,
          TextField(
              controller: body,
              maxLines: 3,
              textDirection: TextDirection.ltr,
              decoration: dec('Body (JSON)', '{"to":"{to}","message":"{text}"}')),
        ],
        gap,
        TextField(
            controller: headers,
            textDirection: TextDirection.ltr,
            decoration: dec(t('اضافی headers (اختیاری)', 'Extra headers (optional)'), '{"x-api-key":"..."}')),
        gap,
        TextField(
            controller: priority,
            keyboardType: TextInputType.number,
            decoration: dec(t('ترتیب (1 پہلے)', 'Order (1 first)'))),
        gap,
        TextField(
            controller: parallel,
            keyboardType: TextInputType.number,
            decoration: dec(t('ایک وقت میں کتنی کالیں یا SMS', 'How many at the same time'),
                t('ایک SIM والا فون: 1', 'A single SIM phone: 1'))),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: r['active'] == true,
          onChanged: (v) => setState(() => r['active'] = v),
          title: Text(t('چالو', 'On')),
        ),
        Text(
            t('لنک میں یہ نشان لکھیں، server ان کی جگہ اصل چیز ڈال دے گا: {to} نمبر 923001234567، {to0} نمبر 03001234567، {text} پیغام، {date} پیشی کی تاریخ، {days} کتنے دن باقی۔',
                'Use these in the link: {to} = 923001234567, {to0} = 03001234567, {text} = message, {date} = hearing date, {days} = days left.'),
            style: TextStyle(color: Colors.grey.shade700)),
        gap,
        FilledButton(onPressed: save, child: Text(t('محفوظ کریں', 'Save'))),
      ]),
    );
  }
}
