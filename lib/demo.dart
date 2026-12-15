import 'package:material_ui/material_ui.dart';

import 'common.dart';
import 'store.dart';

const demoLabels = {
  'lawyer': ['وکلاء کا رہبر (مقدمات، پوسٹ، دفتر)', 'Guide for lawyers (cases, post, office)'],
  'lawyer2': ['فوجداری مقدمات کی رہبر وکیلہ', 'Criminal law guide'],
  'client': ['عوام کا رہبر (کلائنٹ اکاؤنٹ)', 'Guide for the public (client account)'],
  'judge': ['اے آئی جج (عدالتی نظام اور کاز لسٹ)', 'AI judge (court system and cause list)'],
  'president': ['بار کونسل کا رہبر (صدر)', 'Bar council guide (president)'],
};

String _err(Object e) {
  final m = '$e';
  if (m.contains('demo_list') || m.contains('seed_demo') || m.contains('PGRST202')) {
    return t('server پر phase17-demo.sql چلانا باقی ہے', 'Run phase17-demo.sql on the server first');
  }
  return m;
}

/// Owner page: make the demo accounts, refill their example data, and open any of them.
class DemoAccountsPage extends StatefulWidget {
  const DemoAccountsPage({super.key});
  @override
  State<DemoAccountsPage> createState() => _DemoAccountsPageState();
}

class _DemoAccountsPageState extends State<DemoAccountsPage> {
  late Future<List<Map<String, dynamic>>> rows = Store.I.demoList();
  bool busy = false;

  Future<void> run(Future<void> Function() job, String done) async {
    setState(() => busy = true);
    try {
      await job();
      if (mounted) toast(context, done);
    } catch (e) {
      if (mounted) toast(context, _err(e));
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          rows = Store.I.demoList();
        });
      }
    }
  }

  Future<void> open(Map<String, dynamic> d) async {
    setState(() => busy = true);
    try {
      await Store.I.openDemo(d);
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    } catch (e) {
      if (mounted) {
        toast(context, _err(e));
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('AI Team Service اکاؤنٹس', 'AI Team Service accounts'))),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: rows,
          builder: (context, snap) {
            final list = snap.data ?? [];
            return ListView(padding: const EdgeInsets.all(16), children: [
              Text(
                  t('یہ ٹیم کے اے آئی رہبر کردار ہیں: جج، وکیل، عوامی رہبر اور بار صدر۔ ان میں مثالی مقدمات، پیشیاں، کاز لسٹ، پوسٹ اور اسٹیٹس بھرے ہیں۔ کسی بھی اکاؤنٹ کو کھول کر ٹیم کا تربیتی مواد اسی سے پوسٹ کریں، اور اوپر والی پٹی سے ایڈمن میں واپس آئیں۔ ان کے نام کے نیچے "AI Team Service" لکھا ہوتا ہے۔ یہ Google صفحات پر نہیں جاتے، ان کو کال یا SMS نہیں جاتا، اور لوگ ان سے ذاتی رابطہ نہیں کر سکتے۔',
                      'The team\'s AI guide characters: judge, lawyer, public guide and bar president, filled with example cases, hearings, a cause list, posts and statuses. Open any to post the team\'s training content from it, and come back to admin from the bar at the top. "AI Team Service" shows under their names. They are kept off the Google pages, get no calls or SMS, and people cannot contact them personally.'),
                  style: TextStyle(color: Colors.grey.shade700)),
              const SizedBox(height: 12),
              if (snap.hasError) Text(_err(snap.error!), style: const TextStyle(color: Colors.red)),
              if (!snap.hasData && !snap.hasError) const Center(child: CircularProgressIndicator()),
              if (snap.hasData && list.length < demoLabels.length)
                FilledButton.icon(
                  onPressed: busy ? null : () => run(Store.I.createDemoAccounts, t('اکاؤنٹ بن گئے', 'Accounts made')),
                  icon: const Icon(Icons.group_add),
                  label: Text(list.isEmpty ? t('AI Team Service اکاؤنٹس بنائیں', 'Make AI Team Service accounts') : t('باقی اکاؤنٹ بنائیں', 'Make the missing accounts')),
                ),
              for (final d in list)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.school_outlined),
                    title: Text(d['name'] ?? ''),
                    subtitle: Text('${t(demoLabels[d['label']]?[0] ?? '', demoLabels[d['label']]?[1] ?? '')}\n${d['phone']}  ·  PIN ${d['pin']}'),
                    isThreeLine: true,
                    trailing: FilledButton.tonal(onPressed: busy ? null : () => open(d), child: Text(t('کھولیں', 'Open'))),
                  ),
                ),
              if (list.isNotEmpty) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: busy ? null : () => run(Store.I.seedDemo, t('مثالی ڈیٹا نئے سرے سے بھر دیا گیا', 'Example data refilled')),
                  icon: const Icon(Icons.refresh),
                  label: Text(t('مثالی ڈیٹا نئے سرے سے بھریں', 'Refill example data')),
                ),
              ],
              if (busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
            ]);
          },
        ),
      );
}

/// Strip at the top of every screen of a demo account.
class DemoBar extends StatelessWidget {
  const DemoBar({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final s = Store.I;
    return Column(children: [
      Material(
        color: Colors.amber.shade200,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(children: [
              const Icon(Icons.school_outlined, size: 18),
              const SizedBox(width: 8),
              Expanded(child: Text(t('AI Team Service: تربیتی اکاؤنٹ، مثالی مقدمات', 'AI Team Service: training account, example cases'))),
              if (s.canReturnToAdmin)
                TextButton(onPressed: () => s.backToAdmin(), child: Text(t('ایڈمن میں واپس', 'Back to admin'))),
            ]),
          ),
        ),
      ),
      Expanded(child: MediaQuery.removePadding(context: context, removeTop: true, child: child)),
    ]);
  }
}

/// "AI Team Service" badge on the team's AI guide accounts.
class DemoBadge extends StatelessWidget {
  const DemoBadge({super.key});
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsetsDirectional.only(start: 6),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
        decoration: BoxDecoration(color: Colors.amber.shade200, borderRadius: BorderRadius.circular(10)),
        child: const Text('AI Team Service', textDirection: TextDirection.ltr, style: TextStyle(fontSize: 12)),
      );
}
