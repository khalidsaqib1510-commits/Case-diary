import 'package:material_ui/material_ui.dart';

import 'auth.dart';
import 'bar.dart';
import 'court.dart';
import 'clerk.dart';
import 'common.dart';
import 'countries.dart';
import 'demo.dart';
import 'identity.dart';
import 'community.dart';
import 'messages.dart';
import 'status.dart';
import 'models.dart';
import 'online_case.dart';
import 'roster_import.dart';
import 'places.dart';
import 'store.dart';
import 'team_call.dart';
import 'team_help.dart';
import 'team.dart';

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
    // each tab shows only if this team member has its permission; the owner has all of them
    final tabs = <(Widget, NavigationDestination)>[
      if (s.can('lawyers'))
        (
          _Lawyers(pending: pending),
          NavigationDestination(
              icon: Badge(isLabelVisible: pending.isNotEmpty, label: Text('${pending.length}'), child: const Icon(Icons.work_outline)),
              label: t('وکلاء', 'Lawyers'))
        ),
      if (s.can('public'))
        (
          _People(users: s.clients, empty: t('ابھی کوئی کلائنٹ نہیں۔', 'No clients yet.')),
          NavigationDestination(icon: const Icon(Icons.people_outline), label: t('عوام', 'Public'))
        ),
      if (s.can('search')) (const _Search(), NavigationDestination(icon: const Icon(Icons.search), label: t('تلاش', 'Search'))),
      if (s.can('report')) (const _Report(), NavigationDestination(icon: const Icon(Icons.insights), label: t('رپورٹ', 'Report'))),
      if (serverMode && s.isOwner)
        (const SendersPage(), NavigationDestination(icon: const Icon(Icons.cell_tower), label: t('SMS اور کال', 'SMS & calls'))),
      if (serverMode && s.can('bars'))
        (const AdminBars(), NavigationDestination(icon: const Icon(Icons.account_balance), label: t('بار', 'Bars'))),
    ];
    if (tab >= tabs.length) tab = 0;
    final title = s.isOwner ? t('ٹیم', 'Team') : (s.teamTitle.isNotEmpty ? s.teamTitle : t('ٹیم', 'Team'));
    return Scaffold(
      appBar: AppBar(title: Text('$title $appBuild'), actions: [
        if (serverMode) const CommunityButton(),
        const LangButton(),
      ]),
      drawer: _AdminMenu(s: s),
      body: tabs.isEmpty
          ? Empty(t('آپ کے لیے مینو (☰) کے بٹن کھلے ہیں۔ مزید اختیار مالک دے سکتا ہے۔', 'Use the menu (☰). The owner can give you more sections.'))
          : tabs[tab].$1,
      bottomNavigationBar: tabs.length < 2
          ? null
          : NavigationBar(
              selectedIndex: tab,
              onDestinationSelected: (i) => setState(() => tab = i),
              destinations: [for (final x in tabs) x.$2],
            ),
    );
  }
}

/// The admin tools, in a side menu so they never run off a small screen.
class _AdminMenu extends StatelessWidget {
  const _AdminMenu({required this.s});
  final Store s;
  @override
  Widget build(BuildContext context) {
    Widget item(IconData icon, String label, Widget Function() page) => ListTile(
          leading: Icon(icon, color: brand),
          title: Text(label),
          onTap: () {
            Navigator.pop(context);
            Navigator.push(context, MaterialPageRoute(builder: (_) => page()));
          },
        );
    return Drawer(
      child: SafeArea(
        child: ListView(children: [
          ListTile(
            title: Text(t('ٹیم کے اوزار', 'Team tools'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            subtitle: Text('build-${appBuild.isEmpty ? '?' : appBuild}'),
          ),
          const Divider(),
          if (serverMode && !Store.I.isGoogleUser)
            item(Icons.password, Store.I.usesOldPin ? t('PIN کی جگہ مضبوط پاس ورڈ لگائیں', 'Change PIN to a strong password') : t('پاس ورڈ تبدیل کریں', 'Change password'),
                () => ChangePasswordPage(fromPin: Store.I.usesOldPin)),
          if (serverMode && s.can('ai'))
            item(Icons.smart_toy_outlined, t('AI Team Service اکاؤنٹس (الگ فولڈر)', 'AI Team Service accounts (separate folder)'),
                () => const DemoAccountsPage()),
          if (serverMode && (s.can('search') || s.can('lawyers') || s.can('public')))
            item(Icons.manage_search, t('ہر اکاؤنٹ تلاش کریں', 'Search every account'), () => const AllAccountsPage()),
          if (serverMode && s.can('courts')) item(Icons.gavel, t('عدالتیں', 'Courts'), () => const AdminCourts()),
          if (serverMode && (s.can('lawyers') || s.can('public')))
            item(Icons.lock_reset, t('پاس ورڈ بھولنے کی درخواستیں', 'Forgot password requests'), () => const ResetRequestsPage()),
          if (serverMode && (s.can('lawyers') || s.can('public')))
            item(Icons.smart_toy_outlined, t('مشکوک اکاؤنٹ (بوٹ)', 'Suspicious accounts (bots)'), () => const SuspiciousPage()),
          if (serverMode && s.can('courts')) item(Icons.groups_outlined, t('ججوں کی سرکاری فہرستیں', 'Official judge lists'), () => const RosterImportPage()),
          if (serverMode && (s.can('courts') || s.can('search')))
            item(Icons.rule, t('آن لائن چیک میں اختلاف', 'Online check conflicts'), () => const OfficialConflictsPage()),
          if (serverMode && (s.can('public') || s.can('lawyers')))
            item(Icons.support_agent, t('فوری کیس: کال کی فہرست', 'Urgent cases to call'), () => const UrgentCallsPage()),
          if (serverMode && (s.can('public') || s.can('lawyers') || s.can('search')))
            item(Icons.visibility_outlined, t('نگرانی والے کیس اور مدد کی درخواستیں', 'Watched cases and help requests'), () => const WatchedCasesPage()),
          if (serverMode && s.can('broadcast')) item(Icons.campaign, t('اعلان بھیجیں', 'Send announcement'), () => const BroadcastPage()),
          if (serverMode && (s.can('bars') || s.can('posts')))
            item(Icons.flag_outlined, t('پیغامات اور پوسٹوں کی شکایات', 'Reported messages and posts'), () => const MessageReportsPage()),
          if (serverMode && s.can('report'))
            item(Icons.support_agent, t('تجاویز، شکایات اور رابطے', 'Suggestions, complaints and contacts'), () => const SuggestionsAdminPage()),
          if (serverMode && s.isOwner) item(Icons.manage_accounts, t('ٹیم کے ملازمین', 'Team members'), () => const TeamPage()),
          if (serverMode) item(Icons.travel_explore, t('وکلاء اور پوسٹیں', 'Lawyers and posts'), () => const CommunityPage()),
          if (!s.isOwner)
            ListTile(
              leading: const Icon(Icons.person_outline, color: brand),
              title: Text(t('میرا اپنا اکاؤنٹ', 'My own account')),
              onTap: () {
                Navigator.pop(context);
                s.setPersonalView(true);
              },
            ),
        ]),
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
          subtitle: Text('${u.phone}  ·  ${showCnic(u.cnic)}  ·  ${u.city}\n${t('لائسنس', 'Licence')} ${u.license}  ${u.barCouncil}  ·  ${t('مقدمات', 'Cases')} $n'),
          isThreeLine: true,
          onTap: serverMode ? () => openPersonForTeam(context, u.id, lawyer: true) : null,
          trailing: u.approved
              ? TextButton(onPressed: () => Store.I.setApproved(u.id, false), child: Text(t('روکیں', 'Suspend')))
              : FilledButton(onPressed: () => Store.I.setApproved(u.id, true), child: Text(t('منظور', 'Approve'))),
        ),
      );
    }

    return ListView(padding: const EdgeInsets.all(12), children: [
      if (serverMode) const LawyerReviews(),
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
              subtitle: Text('${u.phone}  ·  ${showCnic(u.cnic)}  ·  ${[u.city, u.profession].where((x) => x.isNotEmpty).join(t('، ', ', '))}'
                  '  ·  ${t('مقدمات', 'Cases')} ${Store.I.follows.where((f) => f.clientId == u.id).length}'),
              onTap: serverMode ? () => openPersonForTeam(context, u.id, lawyer: false) : null,
            ),
          ),
      ]);
}

/// Network of a Pakistani mobile number by its prefix (a guess: ported numbers keep the old prefix).
String networkOf(String phone) {
  final p = cleanPhone(phone);
  if (p.length < 4) return 'any';
  if (p.startsWith('0355')) return 'scom';
  final n = int.tryParse(p.substring(1, 3)) ?? 0;
  if (n == 30 || n == 32) return 'jazz';
  if (n == 31 || p.startsWith('0370')) return 'zong';
  if (n == 33) return 'ufone';
  if (n == 34) return 'telenor';
  return 'any';
}

Widget _stat(String label, Object v) => Card(
      child: ListTile(
          dense: true,
          title: Text(label),
          trailing: Text('$v', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: brand))),
    );

Widget _head(String text) => Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 4),
      child: Text(text, style: const TextStyle(fontWeight: FontWeight.bold, color: brand)),
    );

/// Totals: accounts, cases, numbers by network, and reminder calls and SMS of the last 30 days.
class _Report extends StatefulWidget {
  const _Report();
  @override
  State<_Report> createState() => _ReportState();
}

class _ReportState extends State<_Report> {
  late Future<List<Map<String, dynamic>>> rem = Store.I.reminderReport();

  @override
  Widget build(BuildContext context) {
    final s = Store.I;
    final td = today();
    bool soon(String d) => d.isNotEmpty && d.compareTo(td) >= 0 && d.compareTo(addDays(td, 2)) <= 0;
    // cases public accounts added or follow (real accounts only, not AI Team Service)
    final realClients = {for (final u in s.clients) u.id};
    final publicCases = s.follows.where((f) => realClients.contains(f.clientId)).toList();
    final upcoming = s.cases.where((c) => !c.closed && soon(c.next)).length + publicCases.where((f) => soon(f.next)).length;

    // every public number the app knows: public accounts and client numbers in cases
    final numbers = <String>{
      for (final u in s.clients) cleanPhone(u.phone),
      for (final c in s.cases) cleanPhone(c.clientPhone),
    }..remove('');
    final byNet = <String, int>{};
    for (final n in numbers) {
      byNet.update(networkOf(n), (v) => v + 1, ifAbsent: () => 1);
    }

    return RefreshIndicator(
      onRefresh: () async {
        await s.refresh();
        setState(() => rem = s.reminderReport());
      },
      child: ListView(padding: const EdgeInsets.all(12), children: [
        _head(t('خلاصہ', 'Overview')),
        _stat(t('وکلاء', 'Lawyers'), s.lawyers.length),
        _stat(t('عوام / کلائنٹس', 'Public / clients'), s.clients.length),
        _stat(t('کل مقدمات', 'Total cases'), s.cases.length + publicCases.length),
        _stat(t('وکلاء کے مقدمات', 'Lawyers\' cases'), s.cases.length),
        _stat(t('عوام کے اپنے ڈالے مقدمات', 'Cases added by the public'), publicCases.length),
        _stat(t('زیر سماعت مقدمات (وکلاء)', 'Pending cases (lawyers)'), s.cases.where((c) => !c.closed).length),
        _stat(t('اگلے دو دن کی پیشیاں', 'Hearings in the next 2 days'), upcoming),
        _head(t('عوامی نمبر نیٹ ورک کے حساب سے (${numbers.length})', 'Public numbers by network (${numbers.length})')),
        for (final e in byNet.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
          _stat(e.key == 'any' ? t('نامعلوم', 'Unknown') : _networks[e.key]![1], e.value),
        Text(t('نیٹ ورک نمبر کے شروع کے ہندسوں سے اندازہ ہے، منتقل شدہ نمبر غلط گنے جا سکتے ہیں۔', 'Network is guessed from the prefix; ported numbers may be counted wrong.'),
            style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
        FutureBuilder<List<Map<String, dynamic>>>(
          future: rem,
          builder: (context, snap) {
            if (!snap.hasData) return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
            final rows = snap.data!;
            int count(String kind, String status) => rows.where((r) => r['kind'] == kind && r['status'] == status).length;
            final bySender = <String, int>{};
            final byDay = <String, List<int>>{};
            for (final r in rows) {
              if (r['status'] == 'sent') bySender.update(r['sender_name'] ?? '', (v) => v + 1, ifAbsent: () => 1);
              final day = (r['created_at'] ?? '').toString().split('T').first;
              final d = byDay.putIfAbsent(day, () => [0, 0, 0]);
              if (r['status'] == 'sent') {
                d[r['kind'] == 'call' ? 0 : 1]++;
              } else {
                d[2]++;
              }
            }
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _head(t('یاد دہانیاں، پچھلے 30 دن', 'Reminders, last 30 days')),
              _stat(t('کالیں گئیں', 'Calls placed'), count('call', 'sent')),
              _stat(t('SMS گئے', 'SMS sent'), count('sms', 'sent')),
              _stat(t('ناکام', 'Failed'), rows.where((r) => r['status'] == 'failed').length),
              _stat(t('کمپنی نہ ہونے سے رکے', 'Held, no provider'), rows.where((r) => r['status'] == 'skipped').length),
              if (bySender.isNotEmpty) _head(t('اکاؤنٹ کے حساب سے', 'By account')),
              for (final e in bySender.entries) _stat(e.key.isEmpty ? '-' : e.key, e.value),
              if (byDay.isNotEmpty) _head(t('دن کے حساب سے (کال / SMS / ناکام)', 'By day (calls / SMS / failed)')),
              for (final e in byDay.entries)
                Card(child: ListTile(dense: true, title: Text(showDate(e.key)), trailing: Text('${e.value[0]} / ${e.value[1]} / ${e.value[2]}'))),
              Text(t('کال اٹھائی گئی یا نہیں، یہ کال والی کمپنی جڑنے کے بعد اس کی رپورٹ سے شامل ہوگا۔', 'Whether a call was answered will be added from the call company\'s report once connected.'),
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
            ]);
          },
        ),
        const SizedBox(height: 12),
        const AccountCard(),
      ]),
    );
  }
}

/// Search everything the app holds: lawyers, public users and cases, by name, city, profession,
/// court, case title or lawyer name.
class _Search extends StatefulWidget {
  const _Search();
  @override
  State<_Search> createState() => _SearchState();
}

class _SearchState extends State<_Search> {
  String q = '';
  String what = 'cases';

  bool hit(List<String> fields) => anyHit(fields, q);

  @override
  Widget build(BuildContext context) {
    final s = Store.I;
    String lawyerName(String id) => s.users.where((u) => u.id == id).firstOrNull?.name ?? '';
    final List<Widget> results;
    if (what == 'cases') {
      final list = s.cases.where((c) => hit([c.title, c.courtName, c.district, c.caseNo, c.partyA, c.partyB, c.clientName,
            c.clientPhone, lawyerName(c.lawyerId), c.history.isEmpty ? '' : c.history.last.judge])).toList();
      results = [
        Text(t('${list.length} مقدمات', '${list.length} cases'), style: TextStyle(color: Colors.grey.shade700)),
        for (final c in list)
          Card(
            child: ListTile(
              title: Text(c.title.isNotEmpty ? c.title : '${c.partyA} / ${c.partyB}'),
              subtitle: Text('${c.courtName} ${c.district}  ·  ${t('وکیل', 'Lawyer')} ${lawyerName(c.lawyerId)}\\n'
                  '${t('کلائنٹ', 'Client')} ${c.clientName} ${c.clientPhone}  ·  ${t('اگلی پیشی', 'Next')} ${c.next.isEmpty ? '-' : showDate(c.next)}'),
              isThreeLine: true,
            ),
          ),
      ];
    } else {
      final role = what == 'lawyers' ? Role.lawyer : Role.client;
      final list = s.users.where((u) => u.role == role && hit([u.name, u.phone, u.cnic, u.city, u.profession, u.license, u.barCouncil])).toList();
      results = [
        Text(t('${list.length} افراد', '${list.length} people'), style: TextStyle(color: Colors.grey.shade700)),
        for (final u in list)
          Card(
            child: ListTile(
              title: Text(u.name),
              subtitle: Text('${u.phone}  ·  ${showCnic(u.cnic)}\\n'
                  '${[u.city, u.profession, if (u.role == Role.lawyer) '${t('لائسنس', 'Licence')} ${u.license} ${u.barCouncil}'].where((x) => x.trim().isNotEmpty).join('  ·  ')}'),
              isThreeLine: true,
              trailing: Text(networkOf(u.phone) == 'any' ? '' : _networks[networkOf(u.phone)]![1]),
            ),
          ),
      ];
    }
    return ListView(padding: const EdgeInsets.all(12), children: [
      TextField(
        decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: t('نام، شہر، پیشہ، عدالت، کیس یا وکیل', 'Name, city, profession, court, case or lawyer')),
        onChanged: (v) => setState(() => q = v.trim().toLowerCase()),
      ),
      const SizedBox(height: 8),
      SegmentedButton<String>(
        segments: [
          ButtonSegment(value: 'cases', label: Text(t('مقدمات', 'Cases'))),
          ButtonSegment(value: 'lawyers', label: Text(t('وکلاء', 'Lawyers'))),
          ButtonSegment(value: 'public', label: Text(t('عوام', 'Public'))),
        ],
        selected: {what},
        onSelectionChanged: (v) => setState(() => what = v.first),
      ),
      const SizedBox(height: 8),
      ...results,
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

/// App team announcements: write one Urdu message and send it as SMS and/or a spoken call
/// to everyone, lawyers, public, a city, a court, or chosen people.
class BroadcastPage extends StatefulWidget {
  const BroadcastPage({super.key});
  @override
  State<BroadcastPage> createState() => _BroadcastPageState();
}

class _BroadcastPageState extends State<BroadcastPage> {
  String to = 'all';
  final value = TextEditingController();
  final msg = TextEditingController();
  final picked = <String>{};
  bool app = true, sms = false, call = false, busy = false;
  late Future<List<Map<String, dynamic>>> past = Store.I.listBroadcasts();

  /// where: '' everywhere, 'country' the admin's current country, 'province' one province / state of it
  String where = '';
  String region = '';

  Map<String, dynamic> get audience => {
        'to': to,
        'value': value.text.trim(),
        'ids': picked.toList(),
        if (where.isNotEmpty) 'country': Store.I.country,
        if (where == 'province') 'province': region,
      };

  static const audiences = {
    'all': ['سب', 'Everyone'],
    'lawyers': ['تمام وکلاء', 'All lawyers'],
    'clients': ['تمام عوام / کلائنٹس', 'All public / clients'],
    'city': ['کسی شہر کے لوگ', 'People in a city'],
    'court': ['کسی عدالت کے وکلاء اور کلائنٹس', 'Lawyers and clients of a court'],
    'users': ['خاص افراد', 'Chosen people'],
  };

  Future<void> send() async {
    if (msg.text.trim().length < 2) return toast(context, t('پیغام لکھیں', 'Write the message'));
    if (!app && !sms && !call) return toast(context, t('ایپ، SMS یا کال میں سے کم از کم ایک چنیں', 'Choose app, SMS or call'));
    if (where == 'province' && region.isEmpty) return toast(context, t('${regionWord(activeCountry).$1} چنیں', 'Choose the ${regionWord(activeCountry).$2}'));
    setState(() => busy = true);
    try {
      final n = await Store.I.audienceCount(audience);
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(t('اعلان بھیجیں؟', 'Send announcement?')),
          content: Text(t('یہ پیغام $n لوگوں تک ${[if (app) 'ایپ میں نوٹس', if (sms) 'SMS', if (call) 'کال'].join('، ')} کی صورت میں جائے گا۔${sms || call ? ' ہر SMS اور کال کا خرچ آئے گا، ایپ کا نوٹس مفت ہے۔' : ' ایپ کا نوٹس مفت ہے۔'}',
              'This goes to $n people as ${[if (app) 'an in-app notice', if (sms) 'SMS', if (call) 'a call'].join(', ')}.${sms || call ? ' Each SMS and call costs money; the in-app notice is free.' : ' The in-app notice is free.'}')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('واپس', 'Back'))),
            FilledButton(onPressed: n == 0 ? null : () => Navigator.pop(c, true), child: Text(t('بھیجیں', 'Send'))),
          ],
        ),
      );
      if (ok != true) return;
      await Store.I.sendBroadcast(audience, msg.text.trim(), sms: sms, call: call, app: app);
      if (!mounted) return;
      toast(
          context,
          sms || call
              ? t('اعلان قطار میں لگ گیا، SMS اور کال ایک دو منٹ میں جانا شروع ہو جائیں گی${app ? '۔ ایپ کا نوٹس ابھی سے نظر آ رہا ہے' : ''}',
                  'Queued: SMS and calls start within a minute or two${app ? '. The in-app notice shows now' : ''}')
              : t('اعلان بھیج دیا گیا، لوگوں کی ایپ میں گھنٹی والے نوٹس میں ابھی سے نظر آ رہا ہے', 'Sent. It shows now in people\'s in-app notices (bell)'));
      msg.clear();
      setState(() => past = Store.I.listBroadcasts());
    } catch (e) {
      if (mounted) toast(context, t('نہیں بھیجا جا سکا، server پر phase6.sql چلانا باقی ہو سکتا ہے', 'Could not send; phase6.sql may not be run yet') + '\n$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final people = Store.I.users.where((u) => u.role != Role.admin).toList();
    return Scaffold(
      appBar: AppBar(title: Text(t('اعلان بھیجیں', 'Send announcement'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        DropdownButtonFormField<String>(
          initialValue: to,
          decoration: InputDecoration(labelText: t('کس کو', 'To whom')),
          items: [for (final e in audiences.entries) DropdownMenuItem(value: e.key, child: Text(t(e.value[0], e.value[1])))],
          onChanged: (v) => setState(() => to = v!),
        ),
        if (to == 'city' || to == 'court') ...[
          const SizedBox(height: 12),
          TextField(
              controller: value,
              decoration: InputDecoration(
                  labelText: to == 'city' ? t('شہر کا نام', 'City') : t('عدالت یا ضلع کا نام', 'Court or district name'))),
        ],
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: where,
          decoration: InputDecoration(labelText: t('کہاں', 'Where')),
          items: [
            DropdownMenuItem(value: '', child: Text(t('ہر جگہ', 'Everywhere'))),
            DropdownMenuItem(value: 'country', child: Text(t('صرف ${activeCountry.nameUr}', 'Only ${activeCountry.nameEn}'))),
            if (activeCountry.provinces.isNotEmpty)
              DropdownMenuItem(
                  value: 'province', child: Text(t('${activeCountry.nameUr} کا ایک ${regionWord(activeCountry).$1}', 'One ${regionWord(activeCountry).$2} of ${activeCountry.nameEn}'))),
          ],
          onChanged: (v) => setState(() => where = v ?? ''),
        ),
        if (where == 'province') ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: activeCountry.provinces.containsKey(region) ? region : null,
            decoration: InputDecoration(labelText: t(regionWord(activeCountry).$1, _cap(regionWord(activeCountry).$2))),
            items: [
              for (final p in activeCountry.provinces.entries)
                DropdownMenuItem(value: p.key, child: Text(t(p.value.isNotEmpty ? p.value[0] : p.key, p.value.length > 1 ? p.value[1] : p.key)))
            ],
            onChanged: (v) => setState(() => region = v ?? ''),
          ),
        ],
        if (where.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(t('دوسرے ملک کے لیے پہلے اپنی سیٹنگ میں ملک بدلیں۔', 'For another country, change your country in settings first.'),
                style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
          ),
        if (to == 'users') ...[
          const SizedBox(height: 8),
          Text(t('${picked.length} افراد چنے گئے', '${picked.length} chosen'), style: TextStyle(color: Colors.grey.shade700)),
          SizedBox(
            height: 220,
            child: ListView(children: [
              for (final u in people)
                CheckboxListTile(
                  dense: true,
                  value: picked.contains(u.id),
                  onChanged: (v) => setState(() => v == true ? picked.add(u.id) : picked.remove(u.id)),
                  title: Text(u.name),
                  subtitle: Text('${u.role == Role.lawyer ? t('وکیل', 'Lawyer') : t('عوام', 'Public')}  ·  ${u.phone}  ·  ${u.city}'),
                ),
            ]),
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          controller: msg,
          maxLines: 5,
          maxLength: 600,
          decoration: InputDecoration(
              labelText: t('پیغام (اردو میں)', 'Message (Urdu)'),
              hintText: t('مثلاً عید مبارک، یا ایپ کی نئی سہولت کی اطلاع', 'e.g. Eid greetings or news about the app')),
        ),
        CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: app,
            onChanged: (v) => setState(() => app = v!),
            title: Text(t('ایپ میں نوٹس (مفت)، سب کی ایپ میں گھنٹی والے خانے میں نظر آئے گا', 'In-app notice (free), shows under the bell in everyone\'s app'))),
        CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: sms,
            onChanged: (v) => setState(() => sms = v!),
            title: const Text('SMS')),
        CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: call,
            onChanged: (v) => setState(() => call = v!),
            title: Text(t('کال، پیغام کمپیوٹر کی اردو آواز میں سنایا جائے گا', 'Call, the message is read out in an Urdu voice'))),
        const SizedBox(height: 8),
        FilledButton.icon(
            onPressed: busy ? null : send, icon: const Icon(Icons.send), label: Text(t('آگے', 'Next'))),
        _head(t('پچھلے اعلانات', 'Past announcements')),
        FutureBuilder<List<Map<String, dynamic>>>(
          future: past,
          builder: (context, snap) {
            final rows = snap.data ?? [];
            if (rows.isEmpty) return Empty(t('ابھی کوئی اعلان نہیں', 'No announcements yet'));
            return Column(children: [
              for (final r in rows)
                Card(
                  child: ListTile(
                    title: Text(r['message'] ?? '', maxLines: 2, overflow: TextOverflow.ellipsis),
                    subtitle: Text('${showDate((r['created_at'] ?? '').toString().split('T').first)}  ·  '
                        '${t(audiences[r['audience']?['to']]?[0] ?? '', audiences[r['audience']?['to']]?[1] ?? '')}  ·  '
                        '${r['via'] == 'app' ? t('ایپ میں نوٹس، ${r['total'] ?? ''} لوگ', 'In-app notice, ${r['total'] ?? ''} people') : '${(r['via'] ?? '').toString().toUpperCase()}  ·  ${t('بھیجے', 'Sent')} ${r['sent']}/${r['total']}  ·  ${t('ناکام', 'Failed')} ${r['failed']}'}'),
                  ),
                ),
            ]);
          },
        ),
      ]),
    );
  }
}


/// The team taps a person: their profile with photo and status, or their ID card copies.
void openPersonForTeam(BuildContext context, String id, {required bool lawyer}) => showModalBottomSheet(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.account_circle_outlined),
            title: Text(t('پروفائل، تصویر اور سٹیٹس', 'Profile, photo and status')),
            onTap: () {
              Navigator.pop(c);
              Navigator.push(context, MaterialPageRoute(
                  builder: (_) => PersonPage(userId: id)));
            },
          ),
          ListTile(
            leading: const Icon(Icons.badge_outlined),
            title: Text(t('شناختی کارڈ کی تصویریں', 'ID card photos')),
            onTap: () {
              Navigator.pop(c);
              Navigator.push(context, MaterialPageRoute(builder: (_) => IdDocsPage(userId: id)));
            },
          ),
          ListTile(
            leading: const Icon(Icons.support_agent),
            title: Text(t('ٹیم کال سروس (ایمرجنسی)', 'Team call service (emergency)')),
            onTap: () {
              Navigator.pop(c);
              editCallService(context, id, Store.I.users.where((u) => u.id == id).firstOrNull?.name ?? '');
            },
          ),
        ]),
      ),
    );


/// The team searches every account (lawyer, public, court, bar office-bearers), public or not.
class AllAccountsPage extends StatefulWidget {
  const AllAccountsPage({super.key});
  @override
  State<AllAccountsPage> createState() => _AllAccountsPageState();
}

class _AllAccountsPageState extends State<AllAccountsPage> {
  String q = '', role = '';

  @override
  Widget build(BuildContext context) {
    final words = q.toLowerCase();
    final list = Store.I.users.where((u) {
      if (u.role == Role.admin) return false;
      if (role.isNotEmpty && u.role.name != role) return false;
      if (words.isEmpty) return true;
      return anyHit([u.name, u.phone, u.cnic, u.city, u.barCouncil, u.license], words);
    }).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    String roleName(Role r) => switch (r) {
          Role.lawyer => t('وکیل', 'Lawyer'),
          Role.client => t('عوام', 'Public'),
          Role.court => t('عدالت', 'Court'),
          Role.admin => t('ٹیم', 'Team'),
          Role.clerk => t('کلرک', 'Clerk'),
        };
    return Scaffold(
      appBar: AppBar(title: Text(t('ہر اکاؤنٹ تلاش کریں', 'Search every account'))),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        TextField(
          decoration: InputDecoration(prefixIcon: const Icon(Icons.search),
              hintText: t('نام، موبائل، شناختی کارڈ، شہر، بار یا لائسنس', 'Name, mobile, ID card, city, bar or licence')),
          onChanged: (v) => setState(() => q = v.trim()),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 6, children: [
          for (final (k, l) in [('', t('سب', 'All')), ('lawyer', t('وکیل', 'Lawyer')), ('client', t('عوام', 'Public')), ('court', t('عدالت', 'Court'))])
            ChoiceChip(label: Text(l), selected: role == k, onSelected: (_) => setState(() => role = k)),
        ]),
        const SizedBox(height: 8),
        Text(t('${list.length} اکاؤنٹ', '${list.length} accounts'), style: TextStyle(color: Colors.grey.shade700)),
        for (final u in list.take(300))
          Card(
            child: ListTile(
              title: Text(u.name),
              subtitle: Text('${roleName(u.role)}  ·  ${u.phone}  ·  ${showCnic(u.cnic)}'
                  '${u.city.isEmpty ? '' : '  ·  ${u.city}'}${u.barCouncil.isEmpty ? '' : '\n${u.barCouncil}'}'
                  '${u.status == 'active' ? '' : '  ·  ${u.status}'}'),
              onTap: () => openPersonForTeam(context, u.id, lawyer: u.role == Role.lawyer),
            ),
          ),
      ]),
    );
  }
}


/// Accounts flagged because many were made from one internet address within an hour. The team checks and either
/// clears the flag or blocks the account.
class SuspiciousPage extends StatefulWidget {
  const SuspiciousPage({super.key});
  @override
  State<SuspiciousPage> createState() => _SuspiciousPageState();
}

class _SuspiciousPageState extends State<SuspiciousPage> {
  late Future<List<Map<String, dynamic>>> list = Store.I.suspiciousAccounts();
  void _reload() => setState(() => list = Store.I.suspiciousAccounts());

  Future<void> _act(Future<void> Function() f) async {
    try {
      await f();
      _reload();
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('مشکوک اکاؤنٹ', 'Suspicious accounts'))),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: list,
          builder: (context, snap) {
            if (snap.hasError) return Center(child: Text('${snap.error}'));
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final rows = snap.data!;
            return ListView(padding: const EdgeInsets.all(12), children: [
              Text(t(
                  'ایک ہی انٹرنیٹ پتے سے ایک گھنٹے میں 10 سے زیادہ اکاؤنٹ بنیں تو یہاں آتے ہیں۔ موبائل نیٹ ورک پر بہت لوگوں کا پتہ ایک ہوتا ہے، اس لیے دیکھ کر فیصلہ کریں: ٹھیک ہو تو "ٹھیک ہے"، بوٹ لگے تو "بند کریں"۔',
                  'Accounts land here when more than 10 are made from one internet address within an hour. Mobile networks share addresses, so check first: "OK" if genuine, "Block" if it looks like a bot.')),
              const SizedBox(height: 8),
              if (rows.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(t('کوئی مشکوک اکاؤنٹ نہیں', 'No suspicious accounts')))),
              for (final r in rows)
                Card(
                  child: ListTile(
                    title: Text('${r['name']}  ·  ${r['role']}'),
                    subtitle: Text('${r['phone']}  ·  ${r['city']}  ·  ${'${r['created_at']}'.split('.').first.replaceAll('T', ' ')}\n'
                        '${t('پتہ', 'Address')}: ${r['signup_ip']} (${r['same_address']})  ·  ${r['status']}'),
                    isThreeLine: true,
                    trailing: Wrap(spacing: 4, children: [
                      IconButton(
                          tooltip: t('ٹھیک ہے', 'OK'),
                          icon: const Icon(Icons.check, color: Colors.green),
                          onPressed: () => _act(() => Store.I.botFlagClear('${r['id']}'))),
                      IconButton(
                          tooltip: t('بند کریں', 'Block'),
                          icon: const Icon(Icons.block, color: Colors.red),
                          onPressed: () => _act(() => Store.I.setAccountStatus('${r['id']}', 'blocked', note: 'bot'))),
                    ]),
                  ),
                ),
            ]);
          },
        ),
      );
}


/// Forgot-password requests. The team calls the account's registered number, checks the person (ID card photos
/// if any), then gives a one-time temporary password, or rejects the request.
class ResetRequestsPage extends StatefulWidget {
  const ResetRequestsPage({super.key});
  @override
  State<ResetRequestsPage> createState() => _ResetRequestsPageState();
}

class _ResetRequestsPageState extends State<ResetRequestsPage> {
  late Future<List<Map<String, dynamic>>> list = Store.I.resetRequests();
  void _reload() => setState(() => list = Store.I.resetRequests());

  Future<void> _give(Map<String, dynamic> r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dc) => AlertDialog(
        title: Text(t('عارضی پاس ورڈ دیں؟', 'Give a temporary password?')),
        content: Text(t(
            'کیا آپ نے اکاؤنٹ کے رجسٹرڈ نمبر ${r['phone']} پر کال کر کے تسلی کر لی ہے کہ یہی شخص ہے؟ عارضی پاس ورڈ صرف اسی نمبر پر کال میں بتائیں۔',
            'Have you called the registered number ${r['phone']} and made sure it is the same person? Tell the temporary password only on a call to that number.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc, false), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(dc, true), child: Text(t('ہاں، دیں', 'Yes, give'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final pw = await Store.I.teamReset('${r['id']}');
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dc) => AlertDialog(
          title: Text(t('عارضی پاس ورڈ', 'Temporary password')),
          content: SelectableText(pw, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 24, fontFamily: 'monospace')),
          actions: [FilledButton(onPressed: () => Navigator.pop(dc), child: Text(t('ٹھیک ہے', 'OK')))],
        ),
      );
    } on AuthError catch (e) {
      if (mounted) toast(context, t(e.ur, e.en));
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
    _reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('پاس ورڈ بھولنے کی درخواستیں', 'Forgot password requests'))),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: list,
          builder: (context, snap) {
            if (snap.hasError) return Center(child: Text('${snap.error}'));
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final rows = snap.data!;
            if (rows.isEmpty) return Center(child: Text(t('کوئی درخواست نہیں', 'No requests')));
            return ListView(padding: const EdgeInsets.all(12), children: [
              for (final r in rows)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${r['phone']}  ·  ${r['cnic']}', textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.bold)),
                      Text('${r['user_id'] == null ? t('اس نمبر اور شناختی کارڈ کا کوئی اکاؤنٹ نہیں ملا', 'No account matches this number and ID card') : '${r['name']} (${r['role']})'}'
                          '${r['has_id_photos'] == true ? t('  ·  شناختی کارڈ کی تصویریں موجود ہیں', '  ·  ID card photos on file') : ''}'),
                      if (r['google'] == true)
                        Container(
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          padding: const EdgeInsets.all(8),
                          color: Colors.amber.shade50,
                          child: Text(t('یہ اکاؤنٹ Google (Gmail) سے بنا ہے۔ تصدیق کے بعد انہیں بتائیں کہ لاگ ان کے صفحے پر Google والا بٹن دبائیں، پاس ورڈ کی ضرورت نہیں۔',
                              'This account was made with Google (Gmail). After checking it is them, tell them to tap the Google button on the sign-in page; no password is needed.')),
                        ),
                      if ('${r['contact']}'.isNotEmpty) Text('${t('دوسرا رابطہ', 'Other contact')}: ${r['contact']}'),
                      if ('${r['note']}'.isNotEmpty) Text('${r['note']}'),
                      Text('${r['created_at']}'.split('.').first.replaceAll('T', ' '), style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
                      Row(children: [
                        if (r['user_id'] != null)
                          TextButton.icon(onPressed: () => openUri('tel:${r['phone']}'), icon: const Icon(Icons.call), label: Text(t('کال', 'Call'))),
                        const Spacer(),
                        TextButton(
                            onPressed: () async {
                              await Store.I.resetReject('${r['id']}');
                              _reload();
                            },
                            child: Text(t('رد کریں', 'Reject'))),
                        if (r['user_id'] != null)
                          FilledButton(onPressed: () => _give(r), child: Text(t('عارضی پاس ورڈ', 'Temporary password'))),
                      ]),
                    ]),
                  ),
                ),
            ]);
          },
        ),
      );
}
String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
