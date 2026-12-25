import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'common.dart';
import 'messages.dart';
import 'models.dart';
import 'status.dart';
import 'store.dart';
import 'lawyer.dart';
import 'local_files.dart';

/// The web address of the app. QR codes hold links to it, so a phone camera without the app also opens something useful.
const webBase = 'https://khalidsaqib1510-commits.github.io/Case-diary/';
String caseLink(String code) => '$webBase?case=$code';
String lawyerLink(String code) => '$webBase?lawyer=$code';

/// The QR on a case record PDF: opens the case only inside the account that owns it (the server shows a case to
/// nobody else), so the PDF can be shared without giving anyone access.
String myCaseLink(String id) => '$webBase?mycase=$id';

/// Reads a scanned text: ('case', code), ('lawyer', code), or null when it is not one of ours.
(String, String)? parseShareCode(String text) {
  final u = Uri.tryParse(text.trim());
  if (u == null || !text.contains('Case-diary')) return null;
  final c = u.queryParameters['case'];
  if (c != null && c.isNotEmpty) return ('case', c);
  final l = u.queryParameters['lawyer'];
  if (l != null && l.isNotEmpty) return ('lawyer', l);
  final m = u.queryParameters['mycase'];
  if (m != null && m.isNotEmpty) return ('mycase', m);
  return null;
}

String _err(Object e) {
  final m = '$e';
  if (m.contains('code not found')) return t('یہ کوڈ پرانا ہو چکا ہے یا غلط ہے۔', 'This code is old or wrong.');
  if (m.contains('only lawyers')) return t('یہ صرف وکیل کے اکاؤنٹ سے ہو سکتا ہے۔', 'Only a lawyer account can do this.');
  if (m.contains('only public')) return t('یہ صرف عوام کے اکاؤنٹ سے ہو سکتا ہے۔', 'Only a public account can do this.');
  if (m.contains('case_by_code') || m.contains('lawyer_by_code') || m.contains('PGRST202')) {
    return t('server پر phase11-share.sql چلانا باقی ہے', 'Run phase11-share.sql on the server first');
  }
  return m;
}

/// What happens after a lawyer or case code is scanned (or opened from a link on the web).
Future<void> handleShareCode(BuildContext context, String kind, String code) async {
  final s = Store.I;
  final role = s.me?.role;
  if (kind == 'mycase') {
    final c = s.cases.where((x) => x.id == code).firstOrNull;
    if (c == null) {
      return toast(context, t('یہ کیس اس اکاؤنٹ میں نہیں ہے۔ جس وکیل کے اکاؤنٹ کا کیس ہے، اسی سے لاگ ان کریں۔',
          'This case is not in this account. Sign in with the account of the lawyer whose case it is.'));
    }
    openCase(context, c);
    if (LocalFiles.supported && (await LocalFiles.I.ofCase(c.id)).isEmpty && context.mounted) {
      toast(context, t('کیس کھل گیا۔ کاغذات واپس لانے کے لیے کیس کے صفحے پر "ZIP سے کاغذات واپس لائیں" دبائیں۔',
          'Case opened. To bring its papers back, press "Restore papers from ZIP" on the case page.'));
    }
    return;
  }
  try {
    if (kind == 'case') {
      final c = await s.caseByCode(code);
      if (!context.mounted) return;
      if (c == null) return toast(context, _err('code not found'));
      if (c['mine'] == true) return toast(context, t('یہ آپ کا اپنا مقدمہ ہے۔', 'This is your own case.'));
      final about = '${c['title']}\n${c['court_name']}  ${c['case_no']}/${c['case_year']}\n${t('وکیل', 'Lawyer')}: ${c['lawyer_name']}';
      if (role == Role.client) {
        final ok = await _confirm(context, t('یہ مقدمہ دیکھنے کی درخواست بھیجیں؟', 'Ask to see this case?'),
            '$about\n\n${t('وکیل اجازت دے گا تو یہ مقدمہ آپ کی لسٹ میں نظر آئے گا۔', 'When the lawyer allows it, the case shows in your list.')}');
        if (ok != true) return;
        await s.followByCode(code);
        if (context.mounted) toast(context, t('درخواست وکیل کو چلی گئی', 'Request sent to the lawyer'));
      } else if (role == Role.lawyer) {
        final level = await showDialog<String>(
          context: context,
          builder: (d) => _LevelDialog(about: about),
        );
        if (level == null) return;
        await s.requestCaseShare(code, level);
        if (context.mounted) toast(context, t('درخواست مقدمے کے وکیل کو چلی گئی', 'Request sent to the case\'s lawyer'));
      } else {
        toast(context, t('یہ کوڈ وکیل یا عوام کے اکاؤنٹ کے لیے ہے۔', 'This code is for lawyer or public accounts.'));
      }
    } else {
      final l = await s.lawyerByCode(code);
      if (!context.mounted) return;
      if (l == null) return toast(context, _err('code not found'));
      if (l['mine'] == true) return toast(context, t('یہ آپ کا اپنا کوڈ ہے۔', 'This is your own code.'));
      final about = '${l['name']}\n${l['phone']}\n${l['bar'] ?? ''}';
      if (role == Role.client) {
        final ok = await _confirm(context, t('اس وکیل سے جڑیں؟', 'Connect with this lawyer?'),
            '$about\n\n${t('آپ کا نام، نمبر اور شناختی کارڈ وکیل کو جائے گا۔ وکیل منظور کر کے آپ کو اپنے مقدمات دکھا سکے گا۔', 'Your name, number and CNIC go to the lawyer, who can then show you your cases.')}');
        if (ok != true) return;
        await s.connectLawyer(code);
        if (context.mounted) toast(context, t('درخواست وکیل کو چلی گئی', 'Request sent to the lawyer'));
      } else {
        await showDialog(
          context: context,
          builder: (d) => AlertDialog(
            title: Text(t('وکیل', 'Lawyer')),
            content: Text(about),
            actions: [
              TextButton(onPressed: () => Navigator.pop(d), child: Text(t('واپس', 'Back'))),
              TextButton.icon(onPressed: () => callNumber(l['phone']), icon: const Icon(Icons.call), label: Text(t('کال', 'Call'))),
              if (role == Role.lawyer)
                FilledButton.icon(
                  onPressed: () async {
                    Navigator.pop(d);
                    try {
                      await s.linkLawyer(code: code);
                      if (context.mounted) toast(context, t('جڑنے کی درخواست بھیج دی گئی', 'Connection request sent'));
                    } catch (e) {
                      if (context.mounted) toast(context, linkError(e));
                    }
                  },
                  icon: const Icon(Icons.person_add_alt),
                  label: Text(t('جڑیں', 'Connect')),
                ),
            ],
          ),
        );
      }
    }
  } catch (e) {
    if (context.mounted) toast(context, _err(e));
  }
}

Future<bool?> _confirm(BuildContext context, String title, String body) => showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t('بھیجیں', 'Send'))),
        ],
      ),
    );

class _LevelDialog extends StatefulWidget {
  const _LevelDialog({required this.about});
  final String about;
  @override
  State<_LevelDialog> createState() => _LevelDialogState();
}

class _LevelDialogState extends State<_LevelDialog> {
  String level = 'view';
  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(t('مقدمے تک رسائی مانگیں', 'Ask for access to the case')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.about),
          const SizedBox(height: 8),
          RadioGroup<String>(
            groupValue: level,
            onChanged: (v) => setState(() => level = v!),
            child: Column(children: [
              RadioListTile(contentPadding: EdgeInsets.zero, value: 'view', title: Text(t('صرف دیکھنا', 'View only'))),
              RadioListTile(contentPadding: EdgeInsets.zero, value: 'edit', title: Text(t('دیکھنا اور پیشی درج کرنا', 'View and record hearings'))),
            ]),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(context, level), child: Text(t('درخواست بھیجیں', 'Send request'))),
        ],
      );
}

/// A big QR code with the link under it, and buttons to copy it or make a new one.
class _QrCard extends StatelessWidget {
  const _QrCard({required this.link, required this.note, required this.onRenew});
  final String link;
  final String note;
  final VoidCallback onRenew;
  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            Container(
              color: Colors.white,
              padding: const EdgeInsets.all(12),
              child: QrImageView(data: link, size: 240, backgroundColor: Colors.white),
            ),
            const SizedBox(height: 8),
            SelectableText(link, textDirection: TextDirection.ltr, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 8),
            Text(note, textAlign: TextAlign.center, style: TextStyle(color: Colors.grey.shade700)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
              OutlinedButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: link));
                  toast(context, t('لنک کاپی ہو گیا', 'Link copied'));
                },
                icon: const Icon(Icons.copy),
                label: Text(t('لنک کاپی', 'Copy link')),
              ),
              TextButton.icon(onPressed: onRenew, icon: const Icon(Icons.refresh), label: Text(t('نیا کوڈ', 'New code'))),
            ]),
          ]),
        ),
      );
}

Future<bool> _askRenew(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(t('نیا کوڈ بنائیں؟', 'Make a new code?')),
        content: Text(t('پرانا QR code اور لنک کام کرنا بند کر دیں گے۔ جنہیں پہلے اجازت مل چکی ہے ان کی اجازت باقی رہے گی۔',
            'The old QR code and link stop working. Access already given stays.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t('نیا کوڈ', 'New code'))),
        ],
      ),
    ) ==
    true;

/// The lawyer's own QR code: a client scans it to connect.
class MyQrPage extends StatefulWidget {
  const MyQrPage({super.key});
  @override
  State<MyQrPage> createState() => _MyQrPageState();
}

class _MyQrPageState extends State<MyQrPage> {
  late Future<String> code = Store.I.myShareCode();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('میرا QR code', 'My QR code'))),
      body: FutureBuilder<String>(
        future: code,
        builder: (context, snap) {
          if (snap.hasError || (snap.hasData && snap.data!.isEmpty)) {
            return Empty(t('server پر phase11-share.sql چلانا باقی ہے', 'Run phase11-share.sql on the server first'));
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          return ListView(padding: const EdgeInsets.all(16), children: [
            Text(Store.I.me?.name ?? '', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            _QrCard(
              link: lawyerLink(snap.data!),
              note: t('کلائنٹ ایپ میں QR بٹن سے یہ کوڈ اسکین کرے تو اس کی درخواست آپ کے "درخواستیں" والے صفحے پر آ جائے گی۔ اسے اپنے کارڈ یا دفتر میں لگا سکتے ہیں۔',
                  'A client scans this with the app\'s QR button and their request appears on your Requests page. You can print it on your card or office.'),
              onRenew: () async {
                if (!await _askRenew(context)) return;
                final c = Store.I.renewMyCode();
                setState(() => code = c);
              },
            ),
          ]);
        },
      ),
    );
  }
}

/// The owner's page for one case: its QR code and who else can see it.
class CaseSharePage extends StatefulWidget {
  const CaseSharePage({super.key, required this.caseRec});
  final CaseRec caseRec;
  @override
  State<CaseSharePage> createState() => _CaseSharePageState();
}

class _CaseSharePageState extends State<CaseSharePage> {
  late Future<String> code = Store.I.caseShareCode(widget.caseRec.id);

  Future<void> decide(Map<String, dynamic> s, String status, String level) async {
    try {
      await Store.I.decideCaseShare(s['id'], status, level);
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
  }

  String levelText(String l) => l == 'edit' ? t('دیکھنا اور پیشی درج کرنا', 'View and record hearings') : t('صرف دیکھنا', 'View only');

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('مقدمہ شیئر کریں', 'Share case'))),
      body: ListenableBuilder(
        listenable: Store.I,
        builder: (context, _) {
          final list = Store.I.sharesOfCase(widget.caseRec.id);
          return ListView(padding: const EdgeInsets.all(12), children: [
            Text(widget.caseRec.title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
            FutureBuilder<String>(
              future: code,
              builder: (context, snap) {
                if (snap.hasError || (snap.hasData && snap.data!.isEmpty)) {
                  return Empty(t('server پر phase11-share.sql چلانا باقی ہے', 'Run phase11-share.sql on the server first'));
                }
                if (!snap.hasData) return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
                return _QrCard(
                  link: caseLink(snap.data!),
                  note: t('کلائنٹ اسکین کرے تو مقدمہ دیکھنے کی درخواست آئے گی۔ دوسرا وکیل اسکین کرے تو صرف دیکھنے یا پیشی درج کرنے کی درخواست آئے گی۔ آپ منظور کریں گے تبھی رسائی ملے گی۔',
                      'A client who scans asks to see the case. Another lawyer asks to view it or to record hearings. Nothing is shared until you approve.'),
                  onRenew: () async {
                    if (!await _askRenew(context)) return;
                    final c = Store.I.renewCaseCode(widget.caseRec.id);
                    setState(() => code = c);
                  },
                );
              },
            ),
            const SizedBox(height: 8),
            Text(t('دوسرے وکلاء', 'Other lawyers'), style: const TextStyle(fontWeight: FontWeight.bold, color: brand)),
            Text(t('جسے اجازت ملے وہ اس مقدمے کی پوری تفصیل اور نوٹس دیکھ سکے گا۔', 'Anyone allowed sees the full case, including notes.'),
                style: TextStyle(color: Colors.grey.shade700)),
            if (list.isEmpty) Empty(t('ابھی کسی وکیل کے ساتھ شیئر نہیں۔', 'Not shared with any lawyer yet.')),
            for (final s in list)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${s['lawyer_name']}  ·  ${s['lawyer_phone']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                    Text(s['status'] == 'pending'
                        ? '${t('درخواست', 'Request')}: ${levelText(s['level'])}'
                        : '${t('اجازت', 'Access')}: ${levelText(s['level'])}'),
                    const SizedBox(height: 6),
                    Wrap(spacing: 8, runSpacing: 6, children: [
                      if (s['status'] == 'pending') ...[
                        FilledButton(onPressed: () => decide(s, 'approved', s['level']), child: Text(t('منظور', 'Approve'))),
                        OutlinedButton(onPressed: () => decide(s, 'rejected', s['level']), child: Text(t('انکار', 'Reject'))),
                      ] else ...[
                        OutlinedButton(
                          onPressed: () => decide(s, 'approved', s['level'] == 'edit' ? 'view' : 'edit'),
                          child: Text(s['level'] == 'edit' ? t('صرف دیکھنے کی اجازت کریں', 'Make view only') : t('پیشی درج کرنے دیں', 'Allow recording hearings')),
                        ),
                        TextButton(onPressed: () => decide(s, 'revoked', s['level']), child: Text(t('اجازت واپس', 'Revoke'))),
                      ],
                    ]),
                  ]),
                ),
              ),
          ]);
        },
      ),
    );
  }
}

/// Cases other lawyers shared with me.
class SharedCasesPage extends StatelessWidget {
  const SharedCasesPage({super.key, required this.open});
  final void Function(BuildContext, CaseRec) open;
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('مجھ سے شیئر کیے گئے مقدمات', 'Cases shared with me'))),
      body: ListenableBuilder(
        listenable: Store.I,
        builder: (context, _) {
          final list = Store.I.sharedWithMe();
          if (list.isEmpty) return Empty(t('کوئی مقدمہ شیئر نہیں ہوا۔', 'No cases shared with you.'));
          return ListView(padding: const EdgeInsets.all(12), children: [
            for (final c in list)
              Card(
                child: ListTile(
                  title: Text(c.title),
                  subtitle: Text([
                    '${t('وکیل', 'Lawyer')}: ${Store.I.myShareOf(c.id)?['owner_name'] ?? ''}',
                    if (c.next.isNotEmpty) '${t('اگلی پیشی', 'Next hearing')}: ${showDate(c.next)}',
                    Store.I.myShareOf(c.id)?['level'] == 'edit' ? t('پیشی درج کر سکتے ہیں', 'You can record hearings') : t('صرف دیکھ سکتے ہیں', 'View only'),
                  ].join('\n')),
                  isThreeLine: true,
                  onTap: () => open(context, c),
                ),
              ),
          ]);
        },
      ),
    );
  }
}

/// Requests on the lawyer's Requests page: lawyers asking for a case, and clients connecting by QR.
class ShareRequests extends StatefulWidget {
  const ShareRequests({super.key});
  @override
  State<ShareRequests> createState() => _ShareRequestsState();
}

class _ShareRequestsState extends State<ShareRequests> {
  late Future<List<Map<String, dynamic>>> clients = Store.I.myLawyerRequests();
  late Future<List<Map<String, dynamic>>> waiting = Store.I.clientsWaitingForMe();

  Future<void> adopt(Map<String, dynamic> w) async {
    try {
      await Store.I.adoptFollow(w['follow_id']);
      if (mounted) {
        toast(context, t('مقدمہ آپ کی ڈائری میں شامل ہو گیا اور کلائنٹ سے جڑ گیا', 'Case added to your diary and linked to the client'));
        setState(() => waiting = Store.I.clientsWaitingForMe());
      }
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
  }

  Future<void> acceptClient(Map<String, dynamic> r, bool ok) async {
    var picked = <String>{};
    if (ok) {
      final mine = Store.I.myCases().where((c) => !c.closed).toList();
      final res = await showDialog<Set<String>>(
        context: context,
        builder: (d) => _PickCases(cases: mine, name: r['name'] ?? ''),
      );
      if (res == null) return;
      picked = res;
    }
    try {
      await Store.I.decideLawyerRequest(r['id'], ok, picked.toList());
      setState(() => clients = Store.I.myLawyerRequests());
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final lawyers = Store.I.pendingShareRequests();
    return FutureBuilder<List<List<Map<String, dynamic>>>>(
      future: Future.wait([clients, waiting]),
      builder: (context, snap) {
        final cl = snap.data?[0] ?? <Map<String, dynamic>>[];
        final wt = snap.data?[1] ?? <Map<String, dynamic>>[];
        if (lawyers.isEmpty && cl.isEmpty && wt.isEmpty) return const SizedBox.shrink();
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (wt.isNotEmpty) ...[
            Text(t('کلائنٹ جنہوں نے آپ کو اپنا وکیل لکھا', 'Clients who named you as their lawyer'),
                style: const TextStyle(fontWeight: FontWeight.bold, color: brand)),
            Text(t('شامل کریں دبانے سے مقدمہ ان کی لکھی تفصیل کے ساتھ آپ کی ڈائری میں آ جائے گا اور کلائنٹ اسے دیکھ سکے گا۔ بعد میں آپ تفصیل بدل سکتے ہیں۔',
                'Add puts the case in your diary with what the client wrote, and the client can see it. You can edit it later.'),
                style: TextStyle(color: Colors.grey.shade700)),
            for (final w in wt)
              Card(
                child: ListTile(
                  title: Text('${w['client_name']}  ·  ${w['client_phone']}'),
                  subtitle: Text('${w['title'] ?? ''}\n${courtName(w['court_type'] ?? '')} ${w['court_name'] ?? ''}  ·  ${'${w['case_no']}'.startsWith('?') ? '' : w['case_no']}/${w['case_year']}'),
                  isThreeLine: true,
                  trailing: FilledButton(onPressed: () => adopt(w), child: Text(t('شامل کریں', 'Add'))),
                ),
              ),
            const SizedBox(height: 12),
          ],
          if (cl.isNotEmpty) ...[
            Text(t('QR سے جڑنے والے کلائنٹ', 'Clients connecting by QR'), style: const TextStyle(fontWeight: FontWeight.bold, color: brand)),
            for (final r in cl)
              Card(
                child: ListTile(
                  title: Text('${r['name']}  ·  ${r['phone']}'),
                  subtitle: Text('${t('شناختی کارڈ', 'CNIC')} ${showCnic(r['cnic'] ?? '')}'),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PersonPage(userId: r['client_id']))),
                  trailing: Wrap(spacing: 4, children: [
                    IconButton(tooltip: t('انکار', 'Reject'), icon: const Icon(Icons.close), onPressed: () => acceptClient(r, false)),
                    FilledButton(onPressed: () => acceptClient(r, true), child: Text(t('قبول', 'Accept'))),
                  ]),
                ),
              ),
            const SizedBox(height: 12),
          ],
          if (lawyers.isNotEmpty) ...[
            Text(t('مقدمہ دیکھنے کی وکلاء کی درخواستیں', 'Lawyers asking for a case'), style: const TextStyle(fontWeight: FontWeight.bold, color: brand)),
            for (final s in lawyers)
              Card(
                child: ListTile(
                  title: Text('${s['lawyer_name']}  ·  ${s['lawyer_phone']}'),
                  subtitle: Text('${s['case_title']}\n${s['level'] == 'edit' ? t('دیکھنا اور پیشی درج کرنا', 'View and record hearings') : t('صرف دیکھنا', 'View only')}'),
                  isThreeLine: true,
                  trailing: Wrap(spacing: 4, children: [
                    IconButton(
                        tooltip: t('انکار', 'Reject'),
                        icon: const Icon(Icons.close),
                        onPressed: () => Store.I.decideCaseShare(s['id'], 'rejected', s['level'])),
                    FilledButton(
                        onPressed: () => Store.I.decideCaseShare(s['id'], 'approved', s['level']), child: Text(t('منظور', 'Approve'))),
                  ]),
                ),
              ),
            const SizedBox(height: 12),
          ],
        ]);
      },
    );
  }
}

class _PickCases extends StatefulWidget {
  const _PickCases({required this.cases, required this.name});
  final List<CaseRec> cases;
  final String name;
  @override
  State<_PickCases> createState() => _PickCasesState();
}

class _PickCasesState extends State<_PickCases> {
  final picked = <String>{};
  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(t('${widget.name} کو کون سے مقدمات دکھائیں؟', 'Which cases may ${widget.name} see?')),
        content: SizedBox(
          width: 400,
          child: widget.cases.isEmpty
              ? Text(t('ابھی کوئی زیر سماعت مقدمہ نہیں۔ بعد میں مقدمے میں کلائنٹ کو اجازت دے سکتے ہیں۔', 'No pending cases yet.'))
              : ListView(shrinkWrap: true, children: [
                  for (final c in widget.cases)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: picked.contains(c.id),
                      title: Text(c.title),
                      subtitle: Text(caseNoText(c)),
                      onChanged: (v) => setState(() => v == true ? picked.add(c.id) : picked.remove(c.id)),
                    ),
                ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(context, picked), child: Text(t('قبول کریں', 'Accept'))),
        ],
      );
}
