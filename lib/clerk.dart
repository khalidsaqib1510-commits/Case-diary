import 'package:material_ui/material_ui.dart';

import 'admin.dart';
import 'auth.dart';
import 'common.dart';
import 'lawyer.dart';
import 'store.dart';

/// Licence review for the app team, and clerk accounts that work on a lawyer's case diary.

String _err(Object e) {
  final s = '$e';
  if (s.contains('no lawyer found'))
    return t('اس نمبر یا کوڈ پر کوئی منظور شدہ وکیل نہیں ملا', 'No approved lawyer found with this number or code');
  if (s.contains('only a public account'))
    return t('صرف عوامی اکاؤنٹ کلرک اکاؤنٹ بن سکتا ہے', 'Only a public account can become a clerk account');
  if (s.contains('clerk account first')) return t('پہلے اکاؤنٹ کو کلرک اکاؤنٹ بنائیں', 'Make your account a clerk account first');
  if (s.contains('Could not find the function') || s.contains('does not exist')) {
    return t('سرور پر phase30 والی SQL ابھی نہیں چلی', 'Run the phase30 SQL on the server first');
  }
  return s;
}

// ---------------- team: lawyers under review ----------------

class LawyerReviews extends StatefulWidget {
  const LawyerReviews({super.key});
  @override
  State<LawyerReviews> createState() => _LawyerReviewsState();
}

class _LawyerReviewsState extends State<LawyerReviews> {
  late Future<List<Map<String, dynamic>>> rows = Store.I.lawyerReviews();
  final lic = TextEditingController();
  Future<List<Map<String, dynamic>>>? found;

  void _reload() => setState(() {
    rows = Store.I.lawyerReviews();
    if (lic.text.trim().isNotEmpty) found = Store.I.lawyersByLicence(lic.text);
  });

  Future<void> _decide(Map<String, dynamic> r, String decision) async {
    final reply = TextEditingController(text: '${r['review_reply'] ?? ''}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(switch (decision) {
          'approve' => t('منظور کریں', 'Approve'),
          'clear' => t('وضاحت قبول', 'Explanation accepted'),
          'reject' => t('رد کریں', 'Reject'),
          _ => t('زیر غور رکھیں', 'Keep pending'),
        }),
        content: TextField(
          controller: reply,
          maxLines: 3,
          decoration: InputDecoration(labelText: t('وکیل کے لیے جواب (اختیاری)', 'Answer for the lawyer (optional)')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('ٹھیک ہے', 'OK'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await Store.I.lawyerReviewDecide(r['id'], decision, reply.text.trim());
      _reload();
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Map<String, dynamic>>>(
    future: rows,
    builder: (context, snap) {
      if (snap.hasError) return Padding(padding: const EdgeInsets.all(8), child: Text(_err(snap.error!)));
      if (!snap.hasData)
        return const Padding(
          padding: EdgeInsets.all(16),
          child: Center(child: CircularProgressIndicator()),
        );
      final list = snap.data!;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            t('لائسنس نمبر سے تلاش (صرف ٹیم کے لیے)', 'Search by licence number (team only)'),
            style: const TextStyle(fontWeight: FontWeight.bold, color: brand),
          ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: lic,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(hintText: t('لائسنس نمبر', 'Licence number')),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.search),
                onPressed: () => setState(() => found = lic.text.trim().isEmpty ? null : Store.I.lawyersByLicence(lic.text)),
              ),
            ],
          ),
          if (found != null)
            FutureBuilder<List<Map<String, dynamic>>>(
              future: found,
              builder: (context, f) => !f.hasData
                  ? (f.hasError ? Text(_err(f.error!)) : const LinearProgressIndicator())
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (f.data!.isEmpty) Text(t('اس نمبر پر کوئی اکاؤنٹ نہیں', 'No account on this number')),
                        for (final o in f.data!) _OtherAccount(o: o, onChanged: _reload),
                      ],
                    ),
            ),
          const SizedBox(height: 12),
          Text(
            t(
              'لائسنس کی جانچ کے منتظر (${list.where((r) => r['review_state'] == 'pending').length})',
              'Waiting for licence check (${list.where((r) => r['review_state'] == 'pending').length})',
            ),
            style: const TextStyle(fontWeight: FontWeight.bold, color: brand),
          ),
          if (list.isEmpty) Empty(t('کوئی درخواست نہیں۔', 'No requests.')),
          for (final r in list)
            Card(
              color: r['review_state'] == 'rejected' ? Colors.grey.shade200 : null,
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${r['name']}  ·  ${r['phone']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                    Text(
                      '${t('لائسنس', 'Licence')}: ${'${r['license']}'.isEmpty ? t('نہیں', 'none') : r['license']}  ·  ${r['bar_council']}  ·  ${r['city']}',
                    ),
                    Text(switch ('${r['review_reason']}') {
                      'duplicate' => t('یہی لائسنس نمبر پہلے سے کسی اور اکاؤنٹ پر ہے', 'This licence number is already on another account'),
                      'no_licence' => t('لائسنس نمبر نہیں', 'No licence number'),
                      _ => t('لائسنس نمبر کام نہیں کر رہا', 'Licence number not working'),
                    }, style: const TextStyle(color: Colors.deepOrange)),
                    for (final o in (r['same_licence'] as List? ?? [])) _OtherAccount(o: Map<String, dynamic>.from(o), onChanged: _reload),
                    if ('${r['review_note']}'.isNotEmpty) Text('${t('صورت حال', 'Situation')}: ${r['review_note']}'),
                    if ('${r['review_contact']}'.isNotEmpty)
                      InkWell(
                        onTap: () => '${r['review_contact']}'.contains('@')
                            ? openUri('mailto:${r['review_contact']}')
                            : callNumber('${r['review_contact']}'),
                        child: Text('${t('رابطہ', 'Contact')}: ${r['review_contact']}', style: const TextStyle(color: Colors.blue)),
                      ),
                    if ('${r['review_reply']}'.isNotEmpty)
                      Text('${t('ٹیم کا جواب', 'Team answer')}: ${r['review_reply']}', style: TextStyle(color: Colors.grey.shade700)),
                    if (r['review_state'] == 'rejected') Text(t('رد شدہ', 'Rejected'), style: const TextStyle(color: Colors.red)),
                    if (r['review_state'] == 'explain')
                      Text(
                        t('اس اکاؤنٹ سے وضاحت مانگی گئی ہے (اکاؤنٹ چل رہا ہے)', 'Explanation asked from this account (it keeps working)'),
                        style: const TextStyle(color: Colors.deepOrange),
                      ),
                    Wrap(
                      spacing: 8,
                      children: [
                        if (r['review_state'] == 'explain')
                          OutlinedButton(onPressed: () => _decide(r, 'clear'), child: Text(t('وضاحت کافی ہے', 'Explanation accepted'))),
                        if (r['review_state'] != 'explain')
                          FilledButton(onPressed: () => _decide(r, 'approve'), child: Text(t('منظور', 'Approve'))),
                        if (r['review_state'] != 'explain') ...[
                          OutlinedButton(onPressed: () => _decide(r, 'pending'), child: Text(t('زیر غور', 'Pending'))),
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                            onPressed: () => _decide(r, 'reject'),
                            child: Text(t('دعویٰ رد', 'Reject claim')),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}

/// Another lawyer account on the same licence number, with the team's actions.
class _OtherAccount extends StatelessWidget {
  const _OtherAccount({required this.o, required this.onChanged});
  final Map<String, dynamic> o;
  final VoidCallback onChanged;

  Future<void> _ask(BuildContext context) async {
    final q = TextEditingController(
      text: t(
        'آپ کے لائسنس نمبر پر کسی اور نے دعویٰ کیا ہے۔ براہ کرم بتائیں کہ یہ لائسنس آپ کو کب اور کس بار کونسل سے ملا، اور رابطے کا نمبر دیں۔',
        'Someone else has claimed your licence number. Please tell us when and from which Bar Council you got this licence, and give a contact number.',
      ),
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('وضاحت طلب کریں', 'Ask for an explanation')),
        content: TextField(controller: q, maxLines: 4),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('بھیجیں', 'Send'))),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await _run(context, () => Store.I.lawyerReviewDecide(o['id'], 'explain', q.text.trim()));
  }

  Future<void> _run(BuildContext context, Future<void> Function() f) async {
    try {
      await f();
      onChanged();
    } catch (e) {
      if (context.mounted) toast(context, _err(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final blocked = o['status'] == 'blocked';
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        border: Border.all(color: Colors.orange.shade200),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${t('اسی لائسنس پر اکاؤنٹ', 'Account on this licence')}: ${o['name']}  ${o['phone']}'),
          Text(
            [
              '${o['created_at'] ?? ''}'.split('T').first,
              if ('${o['bar_council'] ?? ''}'.isNotEmpty) '${o['bar_council']}',
              o['approved'] == true ? t('منظور شدہ', 'approved') : t('غیر منظور', 'not approved'),
              if (o['review_state'] == 'explain') t('وضاحت مانگی گئی', 'explanation asked'),
              if (blocked) t('بند', 'blocked'),
            ].join('  ·  '),
            style: TextStyle(color: Colors.grey.shade700, fontSize: 12),
          ),
          Wrap(
            spacing: 4,
            children: [
              TextButton(
                onPressed: () => openPersonForTeam(context, o['id'], lawyer: true),
                child: Text(t('اکاؤنٹ دیکھیں', 'Open account')),
              ),
              TextButton(onPressed: () => callNumber('${o['phone']}'), child: Text(t('کال', 'Call'))),
              TextButton(onPressed: () => _ask(context), child: Text(t('وضاحت طلب کریں', 'Ask to explain'))),
              if (!blocked)
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: Colors.red),
                  onPressed: () =>
                      _run(context, () => Store.I.setAccountStatus(o['id'], 'blocked', note: t('جعلی لائسنس نمبر', 'Fake licence number'))),
                  child: Text(t('جعلی: بند کریں', 'Fake: block')),
                ),
              if (blocked)
                TextButton(
                  onPressed: () => _run(context, () => Store.I.setAccountStatus(o['id'], 'active')),
                  child: Text(t('بحال کریں', 'Restore')),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Shown to an approved lawyer when the team asks them to explain (e.g. someone else claimed their licence).
class ExplainBanner extends StatefulWidget {
  const ExplainBanner({super.key});
  @override
  State<ExplainBanner> createState() => _ExplainBannerState();
}

class _ExplainBannerState extends State<ExplainBanner> {
  Future<void> _answer() async {
    final me = Store.I.me!;
    final note = TextEditingController(text: me.reviewNote);
    final contact = TextEditingController(text: me.reviewContact.isEmpty ? me.phone : me.reviewContact);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('ٹیم کو وضاحت', 'Explanation for the team')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(me.reviewReply),
              TextField(
                controller: note,
                maxLines: 4,
                decoration: InputDecoration(labelText: t('آپ کی وضاحت', 'Your explanation')),
              ),
              TextField(
                controller: contact,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(labelText: t('رابطے کا نمبر یا ای میل', 'Phone or email')),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('بھیجیں', 'Send'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await Store.I.lawyerExplain(note.text.trim(), contact.text.trim());
      if (mounted) toast(context, t('ٹیم کو بھیج دیا گیا', 'Sent to the team'));
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = Store.I.me!;
    return Material(
      color: Colors.amber.shade100,
      child: ListTile(
        leading: const Icon(Icons.support_agent),
        title: Text(t('ایپ ٹیم آپ سے وضاحت چاہتی ہے', 'The app team asks you to explain')),
        subtitle: Text(
          me.reviewNote.isEmpty
              ? me.reviewReply
              : t('آپ کی وضاحت بھیج دی گئی، ٹیم کے فیصلے کا انتظار ہے', 'Your explanation was sent; waiting for the team'),
        ),
        trailing: TextButton(onPressed: _answer, child: Text(t('جواب دیں', 'Answer'))),
      ),
    );
  }
}

// ---------------- clerk account ----------------

/// Public account settings: turn this account into a clerk account.
class BecomeClerkTile extends StatelessWidget {
  const BecomeClerkTile({super.key});
  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      leading: const Icon(Icons.badge_outlined, color: brand),
      title: Text(t('میں کسی وکیل کا کلرک ہوں', 'I am a lawyer\'s clerk')),
      subtitle: Text(
        t('اس اکاؤنٹ کو کلرک اکاؤنٹ بنائیں اور وکیل کی ڈائری میں کام کریں', 'Make this a clerk account and work on the lawyer\'s diary'),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () async {
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(t('کلرک اکاؤنٹ', 'Clerk account')),
            content: Text(
              t(
                'آپ کا اکاؤنٹ کلرک اکاؤنٹ بن جائے گا۔ پھر آپ اپنے وکیل کا موبائل نمبر یا کوڈ لکھ کر درخواست بھیجیں گے، اور وکیل کی منظوری کے بعد آپ دونوں ایک ہی کیس ڈائری میں کام کریں گے۔ آپ کے اپنے فالو کیے ہوئے مقدمات کلرک اکاؤنٹ میں نظر نہیں آئیں گے، واپس عوامی اکاؤنٹ بنانے پر پھر آ جائیں گے۔',
                'Your account becomes a clerk account. Then you send a request with your lawyer\'s mobile number or code, and once the lawyer accepts, you both work on the same case diary. Cases you follow yourself are hidden while it is a clerk account and come back when you switch back to public.',
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('واپس', 'Back'))),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('کلرک اکاؤنٹ بنائیں', 'Make clerk account'))),
            ],
          ),
        );
        if (ok != true) return;
        try {
          await Store.I.becomeClerk(true);
        } catch (e) {
          if (context.mounted) toast(context, _err(e));
        }
      },
    ),
  );
}

/// Home of a clerk account: link to a lawyer, then the lawyer's diary.
class ClerkHome extends StatefulWidget {
  const ClerkHome({super.key});
  @override
  State<ClerkHome> createState() => _ClerkHomeState();
}

class _ClerkHomeState extends State<ClerkHome> {
  int tab = 0;
  final q = TextEditingController();
  bool busy = false;

  Map<String, dynamic>? get link => Store.I.clerkLinks.where((l) => l['clerk_id'] == Store.I.currentId).firstOrNull;

  Future<void> _request() async {
    if (q.text.trim().isEmpty) return;
    setState(() => busy = true);
    try {
      final n = await Store.I.clerkRequest(q.text);
      if (mounted) toast(context, t('درخواست $n کو بھیج دی گئی', 'Request sent to $n'));
    } catch (e) {
      if (mounted) toast(context, _err(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _settings() {
    final l = link;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        if (l != null)
          Card(
            child: ListTile(
              leading: Icon(l['status'] == 'active' ? Icons.link : Icons.hourglass_top, color: brand),
              title: Text('${l['other_name']}  ${l['other_phone']}'),
              subtitle: Text(
                l['status'] == 'active'
                    ? t('آپ اس وکیل کی ڈائری میں کام کر رہے ہیں', 'You work on this lawyer\'s diary')
                    : t('وکیل کی منظوری کا انتظار ہے', 'Waiting for the lawyer to accept'),
              ),
              trailing: TextButton(
                onPressed: () async {
                  try {
                    await Store.I.clerkDecide(l['id'], 'removed');
                  } catch (e) {
                    if (mounted) toast(context, _err(e));
                  }
                },
                child: Text(t('الگ ہوں', 'Leave')),
              ),
            ),
          ),
        if (l == null || l['status'] != 'active') ...[
          const SizedBox(height: 8),
          Text(
            t('اپنے وکیل کا موبائل نمبر یا ان کا کوڈ (QR والا) لکھیں', 'Enter your lawyer\'s mobile number or their code (from their QR)'),
          ),
          TextField(
            controller: q,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(hintText: phoneHint()),
          ),
          const SizedBox(height: 8),
          FilledButton(onPressed: busy ? null : _request, child: Text(t('درخواست بھیجیں', 'Send request'))),
        ],
        const SizedBox(height: 16),
        OutlinedButton.icon(
          icon: const Icon(Icons.person_outline),
          label: Text(t('واپس عوامی اکاؤنٹ بنائیں', 'Switch back to a public account')),
          onPressed: () async {
            try {
              await Store.I.becomeClerk(false);
            } catch (e) {
              if (mounted) toast(context, _err(e));
            }
          },
        ),
        const SizedBox(height: 12),
        const AccountCard(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Store.I,
    builder: (context, _) {
      final linked = Store.I.clerkLawyerId != null;
      final lawyerName = '${link?['other_name'] ?? ''}';
      final pages = linked ? [const DailyList(), const AllCases(), _settings()] : [_settings()];
      final i = tab.clamp(0, pages.length - 1);
      return Scaffold(
        appBar: AppBar(
          title: Text(linked ? t('$lawyerName کی ڈائری (کلرک)', '$lawyerName\'s diary (clerk)') : t('کلرک اکاؤنٹ', 'Clerk account')),
          actions: const [LangButton()],
        ),
        body: pages[i],
        floatingActionButton: linked && i < 2
            ? FloatingActionButton.extended(
                onPressed: () => openCaseForm(context, null),
                icon: const Icon(Icons.add),
                label: Text(t('نیا مقدمہ', 'New case')),
              )
            : null,
        bottomNavigationBar: linked
            ? NavigationBar(
                selectedIndex: i,
                onDestinationSelected: (v) => setState(() => tab = v),
                destinations: [
                  NavigationDestination(icon: const Icon(Icons.today), label: t('روزانہ لسٹ', 'Daily list')),
                  NavigationDestination(icon: const Icon(Icons.list_alt), label: t('تمام مقدمات', 'All cases')),
                  NavigationDestination(icon: const Icon(Icons.settings), label: t('ترتیبات', 'Settings')),
                ],
              )
            : null,
      );
    },
  );
}

/// Lawyer settings: clerk requests and linked clerks.
class LawyerClerks extends StatelessWidget {
  const LawyerClerks({super.key});
  @override
  Widget build(BuildContext context) {
    final links = Store.I.clerkLinks.where((l) => l['lawyer_id'] == Store.I.currentId).toList();
    Future<void> run(Future<void> Function() f) async {
      try {
        await f();
      } catch (e) {
        if (context.mounted) toast(context, _err(e));
      }
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              t('میرے کلرک', 'My clerks'),
              style: const TextStyle(fontWeight: FontWeight.bold, color: brand),
            ),
            Text(
              t(
                'کلرک اپنا عوامی اکاؤنٹ کلرک اکاؤنٹ بنا کر آپ کا نمبر لکھ کر درخواست بھیجتا ہے۔ منظور کرنے پر وہ آپ کے تمام مقدمات دیکھ، شامل، تبدیل اور مٹا سکے گا۔',
                'A clerk turns their public account into a clerk account and sends a request with your number. Once you accept, they can see, add, edit and delete all your cases.',
              ),
              style: TextStyle(color: Colors.grey.shade700, fontSize: 12),
            ),
            if (links.isEmpty) Text(t('ابھی کوئی کلرک نہیں', 'No clerks yet')),
            for (final l in links)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(l['status'] == 'active' ? Icons.badge : Icons.hourglass_top),
                title: Text('${l['other_name']}  ${l['other_phone']}'),
                subtitle: Text(l['status'] == 'active' ? t('منسلک', 'Linked') : t('درخواست', 'Request')),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (l['status'] == 'pending')
                      IconButton(
                        tooltip: t('منظور', 'Accept'),
                        icon: const Icon(Icons.check, color: Colors.green),
                        onPressed: () => run(() => Store.I.clerkDecide(l['id'], 'active')),
                      ),
                    IconButton(
                      tooltip: t('ہٹائیں', 'Remove'),
                      icon: const Icon(Icons.close, color: Colors.red),
                      onPressed: () => run(() => Store.I.clerkDecide(l['id'], l['status'] == 'pending' ? 'rejected' : 'removed')),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
