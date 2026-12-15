import 'package:material_ui/material_ui.dart';

import 'auth.dart';
import 'common.dart';
import 'court.dart';
import 'lawyer.dart';
import 'messages.dart';
import 'models.dart';
import 'scan.dart';
import 'store.dart';

/// Public / client interface: follow your own case by court + number + year.
/// The case is shown only after its lawyer allows this client's CNIC.
class ClientHome extends StatelessWidget {
  const ClientHome({super.key});

  @override
  Widget build(BuildContext context) {
    final follows = Store.I.myFollows();
    return Scaffold(
      appBar: AppBar(title: Text(t('میرے مقدمات', 'My cases')), actions: [
        if (serverMode) const InboxButton(),
        if (serverMode)
          IconButton(
            tooltip: t('وکیل یا مقدمے کا QR اسکین کریں', 'Scan a lawyer or case QR'),
            icon: const Icon(Icons.qr_code_scanner),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const QrScanPage())),
          ),
        if (serverMode)
          IconButton(
            tooltip: t('اطلاعات', 'Notices'),
            icon: const Icon(Icons.notifications_outlined),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const NoticesPage())),
          ),
        const LangButton(),
      ]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FollowForm())),
        icon: const Icon(Icons.add),
        label: Text(t('مقدمہ شامل کریں', 'Add case')),
      ),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        if (follows.isEmpty)
          Empty(t('اپنے مقدمے کی عدالت، کیس نمبر اور سال ڈال کر اسے شامل کریں۔ آپ کے وکیل کی اجازت کے بعد اس کی پیشیاں یہاں نظر آئیں گی۔',
              'Add your case by court, case number and year. Its hearings appear here once your lawyer allows it.')),
        for (final f in follows) _FollowCard(f),
        const SizedBox(height: 12),
        const AccountCard(),
        const SizedBox(height: 80),
      ]),
    );
  }
}

class _FollowCard extends StatelessWidget {
  final Follow f;
  const _FollowCard(this.f);
  @override
  Widget build(BuildContext context) {
    final c = Store.I.visibleCase(f);
    if (c != null) return CaseCard(c, full: true, onTap: () => openCase(context, c));
    final exists = Store.I.caseExists(f);
    return Card(
      child: ListTile(
        leading: const Icon(Icons.lock_clock, color: Colors.orange),
        title: Text('${courtName(f.courtType)}  ·  ${f.caseNo}${f.caseYear.isNotEmpty ? ' / ${f.caseYear}' : ''}'),
        subtitle: Text(exists
            ? t('آپ کے وکیل کی اجازت کا انتظار ہے۔ اپنے وکیل سے کہیں کہ ایپ میں درخواستوں میں آپ کو اجازت دیں۔',
                'Waiting for your lawyer\'s permission. Ask your lawyer to allow you under Requests in the app.')
            : t('یہ مقدمہ ابھی کسی وکیل نے ایپ میں درج نہیں کیا۔ جب درج ہوگا اور اجازت ملے گی تو یہاں نظر آئے گا۔',
                'No lawyer has entered this case in the app yet. It appears here once entered and allowed.')),
        trailing: IconButton(icon: const Icon(Icons.close), onPressed: () => Store.I.unfollow(f)),
      ),
    );
  }
}

class FollowForm extends StatefulWidget {
  const FollowForm({super.key});
  @override
  State<FollowForm> createState() => _FollowFormState();
}

class _FollowFormState extends State<FollowForm> {
  String court = 'dist';
  final no = TextEditingController();
  final year = TextEditingController();

  Future<void> _save() async {
    try {
      await Store.I.follow(court, no.text, year.text);
      if (mounted) Navigator.pop(context);
    } on AuthError catch (e) {
      toast(context, t(e.ur, e.en));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('مقدمہ شامل کریں', 'Add case'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        DropdownButtonFormField<String>(
          initialValue: court,
          isExpanded: true,
          decoration: InputDecoration(labelText: t('عدالت کی قسم', 'Court type')),
          items: [for (final k in courts) DropdownMenuItem(value: k.key, child: Text(Store.I.en ? k.en : k.ur))],
          onChanged: (v) => setState(() => court = v!),
        ),
        const SizedBox(height: 12),
        TextField(controller: no, textDirection: TextDirection.ltr, decoration: InputDecoration(labelText: t('کیس نمبر', 'Case number'))),
        const SizedBox(height: 12),
        TextField(
            controller: year,
            keyboardType: TextInputType.number,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(labelText: t('سال', 'Year'), hintText: '2026')),
        const SizedBox(height: 16),
        FilledButton(onPressed: _save, child: Text(t('شامل کریں', 'Add'))),
      ]),
    );
  }
}
