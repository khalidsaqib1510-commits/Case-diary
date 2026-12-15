import 'package:material_ui/material_ui.dart';

import 'common.dart';
import 'store.dart';

const demoLabels = {
  'lawyer': ['نمونہ وکیل (مقدمات، پوسٹ، دفتر)', 'Demo lawyer (cases, post, office)'],
  'lawyer2': ['دوسرا نمونہ وکیل (فوجداری)', 'Second demo lawyer (criminal)'],
  'client': ['نمونہ عوامی اکاؤنٹ (کلائنٹ)', 'Demo public account (client)'],
  'judge': ['نمونہ جج (عدالت کی کاز لسٹ)', 'Demo judge (court cause list)'],
  'president': ['نمونہ بار صدر', 'Demo bar president'],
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
        appBar: AppBar(title: Text(t('نمونہ اکاؤنٹس (تربیت)', 'Demo accounts (training)'))),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: rows,
          builder: (context, snap) {
            final list = snap.data ?? [];
            return ListView(padding: const EdgeInsets.all(16), children: [
              Text(
                  t('یہ فرضی ناموں والے اکاؤنٹ ہیں جن میں مثالی مقدمات، پیشیاں، کاز لسٹ، پوسٹ اور اسٹیٹس بھرے ہیں۔ آپ کسی بھی اکاؤنٹ کو کھول کر دیکھ سکتے ہیں کہ ہر فیچر کیسے کام کرتا ہے، اور اوپر والی پٹی سے ایڈمن میں واپس آ سکتے ہیں۔ ہر جگہ "نمونہ" لکھا ہوتا ہے، Google پر نہیں جاتے، ان کو کال یا SMS نہیں جاتا، اور کوئی ان سے رابطہ نہیں کر سکتا۔',
                      'Made-up accounts filled with example cases, hearings, a cause list, posts and statuses. Open any to see how each feature works and come back to admin from the bar at the top. They are marked "Demo" everywhere, never go to Google, get no calls or SMS, and nobody can contact them.'),
                  style: TextStyle(color: Colors.grey.shade700)),
              const SizedBox(height: 12),
              if (snap.hasError) Text(_err(snap.error!), style: const TextStyle(color: Colors.red)),
              if (!snap.hasData && !snap.hasError) const Center(child: CircularProgressIndicator()),
              if (snap.hasData && list.length < demoLabels.length)
                FilledButton.icon(
                  onPressed: busy ? null : () => run(Store.I.createDemoAccounts, t('نمونہ اکاؤنٹ بن گئے', 'Demo accounts made')),
                  icon: const Icon(Icons.group_add),
                  label: Text(list.isEmpty ? t('نمونہ اکاؤنٹس بنائیں', 'Make demo accounts') : t('باقی نمونہ اکاؤنٹ بنائیں', 'Make the missing demo accounts')),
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
                  onPressed: busy ? null : () => run(Store.I.seedDemo, t('نمونہ ڈیٹا نئے سرے سے بھر دیا گیا', 'Demo data refilled')),
                  icon: const Icon(Icons.refresh),
                  label: Text(t('نمونہ ڈیٹا نئے سرے سے بھریں', 'Refill demo data')),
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
              Expanded(child: Text(t('نمونہ اکاؤنٹ: فرضی نام اور مقدمات، صرف تربیت کے لیے', 'Demo account: made-up names and cases, for training only'))),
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

/// Small "Demo" badge next to a demo account's name.
class DemoBadge extends StatelessWidget {
  const DemoBadge({super.key});
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsetsDirectional.only(start: 6),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
        decoration: BoxDecoration(color: Colors.amber.shade200, borderRadius: BorderRadius.circular(10)),
        child: Text(t('نمونہ', 'Demo'), style: const TextStyle(fontSize: 12)),
      );
}
