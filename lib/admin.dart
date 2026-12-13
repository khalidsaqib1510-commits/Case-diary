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
