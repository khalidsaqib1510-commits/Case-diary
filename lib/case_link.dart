import 'package:material_ui/material_ui.dart';

import 'common.dart';
import 'messages.dart';
import 'models.dart';
import 'store.dart';

// Two-sided links between a lawyer's case and a client's own record (phase51). Either side asks by the other's
// full ID card number; nothing is shared until the other side says yes; either side can end it. Only the official
// record reaches the client's case; notes and papers stay with each side.

Future<void> _guard(BuildContext context, Future<void> Function() f) async {
  try {
    await f();
  } on AuthError catch (e) {
    if (context.mounted) toast(context, t(e.ur, e.en));
  }
}

/// Asks for the other side's full ID card number, shows only their name and type, then sends the request.
Future<void> askToLink(BuildContext context, {String? caseId, String? followId}) async {
  final lawyerSide = caseId != null;
  final c = TextEditingController();
  Map<String, dynamic>? found;
  String? err;
  var busy = false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, set) => AlertDialog(
        title: Text(lawyerSide ? t('کلائنٹ کو جوڑیں', 'Link a client') : t('اپنے وکیل کو جوڑیں', 'Link your lawyer')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
              lawyerSide
                  ? t('کلائنٹ کا پورا شناختی کارڈ نمبر لکھیں۔ وہ ہاں کرے گا تو اس کے اپنے ریکارڈ میں اس کیس کی سرکاری تاریخیں اور کاروائی آنے لگیں گی۔ آپ کے نوٹ اور کاغذات اسے نظر نہیں آئیں گے۔',
                      'Type the client\'s full ID card number. Once they say yes, the case\'s official dates and proceedings reach their own record. Your notes and papers stay hidden from them.')
                  : t('وکیل کا پورا شناختی کارڈ نمبر لکھیں۔ وکیل ہاں کرے گا تو جڑ جائیں گے۔ آپ کے نوٹ اور کاغذات وکیل کو نظر نہیں آئیں گے، اور آپ جب چاہیں یہ تعلق ختم کر سکتے ہیں۔',
                      'Type the lawyer\'s full ID card number. You are linked once the lawyer says yes. Your notes and papers stay hidden from the lawyer, and you can end the link any time.'),
              style: const TextStyle(fontSize: 13)),
          TextField(
            controller: c,
            keyboardType: TextInputType.number,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(labelText: t('شناختی کارڈ نمبر', 'ID card number')),
            onChanged: (_) => set(() => (found = null, err = null)),
          ),
          if (found != null)
            Card(
              color: Colors.green.shade50,
              child: ListTile(
                leading: const Icon(Icons.person),
                title: Text('${found!['name']}'),
                subtitle: Text([found!['role'] == 'lawyer' ? t('وکیل', 'Lawyer') : t('عوامی اکاؤنٹ', 'Public account'), '${found!['city']}']
                    .where((x) => x.isNotEmpty).join('  ·  ')),
              ),
            ),
          if (err != null) Text(err!, style: TextStyle(color: Colors.red.shade700)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('واپس', 'Back'))),
          if (found == null)
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      set(() => busy = true);
                      try {
                        final r = await Store.I.findPerson(c.text, lawyerSide ? 'client' : 'lawyer');
                        set(() => r == null
                            ? err = t('اس نمبر کا کوئی ${lawyerSide ? 'عوامی اکاؤنٹ' : 'وکیل'} نہیں ملا', 'No ${lawyerSide ? 'public account' : 'lawyer'} with this number')
                            : found = r);
                      } on AuthError catch (e) {
                        set(() => err = t(e.ur, e.en));
                      } finally {
                        set(() => busy = false);
                      }
                    },
              child: Text(t('ڈھونڈیں', 'Find')),
            )
          else
            FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t('درخواست بھیجیں', 'Send request'))),
        ],
      ),
    ),
  );
  if (ok != true || found == null || !context.mounted) return;
  await _guard(context, () => Store.I.linkRequest(caseId: caseId, followId: followId, otherId: '${found!['id']}'));
  if (context.mounted) toast(context, t('درخواست چلی گئی، ہاں کا انتظار ہے', 'Request sent; waiting for a yes'));
}

/// Requests other people sent me, with yes and no. A client picks which own record it is (or a new one);
/// a lawyer picks which own case it is (or a new diary entry from the client's details).
class LinkRequestsCard extends StatelessWidget {
  const LinkRequestsCard({super.key});

  Future<void> _accept(BuildContext context, Map<String, dynamic> l) async {
    final s = Store.I;
    final client = s.me?.role == Role.client;
    final options = <(String?, String)>[
      (null, client ? t('نئے مقدمے کے طور پر شامل کریں', 'Add as a new case') : t('ان کی تفصیل سے نیا کیس بنائیں', 'Make a new case from their details')),
      if (client)
        for (final f in s.myFollows())
          if (s.linksOfFollow(f.id).every((x) => x['status'] != 'active' || x['other_id'] != l['other_id'])) (f.id, f.title.isEmpty ? f.shownNo : f.title)
      else
        for (final c in s.myCases()) (c.id, c.title.isEmpty ? caseNoText(c) : '${c.title}  ·  ${caseNoText(c)}'),
    ];
    String? pick;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: Text(client ? t('یہ آپ کا کون سا مقدمہ ہے؟', 'Which of your cases is this?') : t('یہ آپ کا کون سا کیس ہے؟', 'Which of your cases is this?')),
          content: SizedBox(
            width: 480,
            height: 380,
            child: ListView(children: [
              for (final (id, label) in options)
                ListTile(
                  dense: true,
                  leading: Icon(pick == id ? Icons.radio_button_checked : Icons.radio_button_off, color: brand),
                  title: Text(label),
                  onTap: () => set(() => pick = id),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('واپس', 'Back'))),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t('ہاں، جوڑ دیں', 'Yes, link'))),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    await _guard(context, () => Store.I.linkAccept('${l['id']}', pick));
  }

  @override
  Widget build(BuildContext context) {
    final reqs = Store.I.linkRequestsToMe();
    if (reqs.isEmpty) return const SizedBox.shrink();
    final client = Store.I.me?.role == Role.client;
    return Column(children: [
      for (final l in reqs)
        Card(
          color: Colors.amber.shade50,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                  client
                      ? t('وکیل ${l['other_name']} آپ کا مقدمہ جوڑنا چاہتے ہیں', 'Lawyer ${l['other_name']} wants to link your case')
                      : t('${l['other_name']} اپنا مقدمہ آپ سے جوڑنا چاہتے ہیں', '${l['other_name']} wants to link their case with you'),
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              if ('${l['title'] ?? ''}'.isNotEmpty) Text('${l['title']}'),
              Text(
                  client
                      ? t('ہاں کرنے پر اس کیس کی سرکاری تاریخیں اور کاروائی آپ کے اپنے ریکارڈ میں آئیں گی۔ آپ کے نوٹ اور کاغذات وکیل کو نظر نہیں آئیں گے۔ آپ جب چاہیں تعلق ختم کر سکتے ہیں۔',
                          'If you say yes, the case\'s official dates and proceedings reach your own record. Your notes and papers stay hidden from the lawyer. You can end the link any time.')
                      : t('ہاں کرنے پر کلائنٹ کے ریکارڈ میں صرف سرکاری تاریخیں اور کاروائی جائیں گی، آپ کے نوٹ اور کاغذات نہیں۔',
                          'If you say yes, only official dates and proceedings reach the client\'s record, never your notes or papers.'),
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
              Wrap(spacing: 8, children: [
                FilledButton(onPressed: () => _accept(context, l), child: Text(t('ہاں', 'Yes'))),
                OutlinedButton(onPressed: () => _guard(context, () => Store.I.linkDecline('${l['id']}')), child: Text(t('نہیں', 'No'))),
              ]),
            ]),
          ),
        ),
    ]);
  }
}

Future<bool> _confirmEnd(BuildContext context, String name, bool client) async =>
    await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(t('تعلق ختم کریں؟', 'End the link?')),
        content: Text(client
            ? t('$name سے یہ تعلق ختم ہو جائے گا۔ آپ کا اپنا مقدمہ، اس کا سرکاری ریکارڈ اور آپ کے نوٹ آپ کے پاس رہیں گے۔ بعد میں نیا وکیل جوڑ سکتے ہیں۔',
                'The link with $name ends. Your own case, its official record and your notes stay with you. You can link a new lawyer later.')
            : t('$name سے اس کیس کا تعلق ختم ہو جائے گا۔ آپ کا کیس اور ان کا اپنا ریکارڈ دونوں ویسے ہی رہیں گے۔',
                'The link with $name on this case ends. Your case and their own record both stay as they are.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t('ختم کریں', 'End'))),
        ],
      ),
    ) ==
    true;

/// On the client's own case: the linked lawyer, or a way to link one.
class LinkLawyerBox extends StatelessWidget {
  const LinkLawyerBox({super.key, required this.f});
  final Follow f;

  @override
  Widget build(BuildContext context) {
    final s = Store.I;
    if (!serverMode || !s.linksReady) return const SizedBox.shrink();
    final links = s.linksOfFollow(f.id);
    final actives = links.where((l) => l['status'] == 'active').toList();
    final waiting = links.where((l) => l['status'] == 'pending' && l['mine_started'] == true).toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t('ایپ میں میرے وکیل', 'My lawyers in the app'), style: const TextStyle(fontWeight: FontWeight.bold, color: brand)),
          for (final active in actives) ...[
            const Divider(height: 12),
            Text('${active['other_name']}  ·  ${active['other_phone']}'),
            LawyerDateLine(f: f, link: active),
            Wrap(spacing: 8, children: [
              if ('${active['other_phone']}'.isNotEmpty)
                TextButton.icon(onPressed: () => callNumber('${active['other_phone']}'), icon: const Icon(Icons.call), label: Text(t('کال', 'Call'))),
              TextButton.icon(
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ChatPage.caseThread(
                    caseId: '${active['case_id']}', clientId: s.currentId, title: '${active['other_name']}'))),
                icon: const Icon(Icons.chat_outlined),
                label: Text(t('پیغام', 'Message')),
              ),
              TextButton(
                onPressed: () async {
                  if (await _confirmEnd(context, '${active['other_name']}', true) && context.mounted) {
                    await _guard(context, () => s.linkEnd('${active['id']}'));
                  }
                },
                child: Text(t('تعلق ختم کریں', 'End link')),
              ),
            ]),
          ],
          if (actives.length > 1) DateDiffNotice(f: f, links: actives),
          ...[
            for (final w in waiting)
              Row(children: [
                Expanded(child: Text(t('${w['other_name']} کی ہاں کا انتظار', 'Waiting for ${w['other_name']} to say yes'))),
                TextButton(onPressed: () => _guard(context, () => s.linkEnd('${w['id']}')), child: Text(t('واپس لیں', 'Take back'))),
              ]),
            if (actives.isEmpty)
              Text(t('وکیل جڑ جائے تو اس کیس کی سرکاری تاریخیں خود آتی رہیں گی۔ آپ کے نوٹ اور کاغذات وکیل کو نظر نہیں آئیں گے۔',
                  'Once your lawyer is linked, the case\'s official dates keep coming by themselves. Your notes and papers stay hidden from the lawyer.'),
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
            TextButton.icon(
              onPressed: () => askToLink(context, followId: f.id),
              icon: const Icon(Icons.link),
              label: Text(actives.isEmpty ? t('وکیل کو جوڑیں', 'Link a lawyer') : t('ایک اور وکیل جوڑیں', 'Link another lawyer')),
            ),
          ],
        ]),
      ),
    );
  }
}

/// The lawyer's own date, shown only as the lawyer's when it is not the official one.
class LawyerDateLine extends StatelessWidget {
  const LawyerDateLine({super.key, required this.f, required this.link});
  final Follow f;
  final Map<String, dynamic> link;

  @override
  Widget build(BuildContext context) {
    final d = '${link['lawyer_next'] ?? ''}', off = '${link['official_next'] ?? ''}';
    if (d.isEmpty || d == f.next || d == off) return const SizedBox.shrink();
    return Text(
        '${t('وکیل ${link['other_name']} کی لکھی تاریخ (سرکاری طور پر تصدیق شدہ نہیں)', 'Date from lawyer ${link['other_name']} (not officially confirmed)')}  ${dayName(d)} ${showDate(d)}'
        '${'${link['lawyer_stage'] ?? ''}'.isEmpty ? '' : '  ·  ${link['lawyer_stage']}'}',
        style: TextStyle(color: Colors.amber.shade900, fontSize: 12));
  }
}

/// For the client only: a plain notice when the dates written by their lawyers differ from each other or from the official one.
class DateDiffNotice extends StatelessWidget {
  const DateDiffNotice({super.key, required this.f, required this.links});
  final Follow f;
  final List<Map<String, dynamic>> links;

  @override
  Widget build(BuildContext context) {
    final off = links.map((l) => '${l['official_next'] ?? ''}').firstWhere((d) => d.isNotEmpty, orElse: () => f.next);
    final dates = {for (final l in links) if ('${l['lawyer_next'] ?? ''}'.isNotEmpty) '${l['lawyer_next']}'};
    if (off.isNotEmpty) dates.add(off);
    if (dates.length < 2) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: Colors.amber.shade50, borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.amber.shade300)),
      child: Text(
          t('اس کیس کی اگلی تاریخ ایک جیسی نہیں لکھی گئی۔ ${off.isEmpty ? '' : 'سرکاری ریکارڈ میں ${showDate(off)} ہے۔ '}اوپر ہر وکیل کی لکھی تاریخ اس کے نام کے ساتھ ہے۔ صحیح تاریخ عدالت یا اپنے وکیل سے پوچھ لیں۔',
              'The next date for this case is not written the same everywhere. ${off.isEmpty ? '' : 'The official record says ${showDate(off)}. '}Each lawyer\'s date is shown above with their name. Please confirm with the court or your lawyer.'),
          style: TextStyle(fontSize: 12, color: Colors.amber.shade900)),
    );
  }
}

/// On the lawyer's case: linked clients and requests, end a link, link another client.
class LinkClientBox extends StatelessWidget {
  const LinkClientBox({super.key, required this.c});
  final CaseRec c;

  @override
  Widget build(BuildContext context) {
    final s = Store.I;
    if (!serverMode || !s.linksReady) return const SizedBox.shrink();
    final links = s.linksOfCase(c.id);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t('ایپ میں جڑے کلائنٹ', 'Clients linked in the app'), style: const TextStyle(fontWeight: FontWeight.bold, color: brand)),
          if (links.isEmpty)
            Text(t('ابھی کوئی نہیں۔ جڑنے پر کلائنٹ کو صرف سرکاری تاریخیں اور کاروائی جاتی ہیں، آپ کے نوٹ اور کاغذات نہیں۔',
                'None yet. A linked client gets only official dates and proceedings, never your notes or papers.'),
                style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
          for (final l in links)
            Row(children: [
              Icon(l['status'] == 'active' ? Icons.link : Icons.hourglass_top, size: 18, color: l['status'] == 'active' ? Colors.green : Colors.orange),
              const SizedBox(width: 6),
              Expanded(
                  child: Text(l['status'] == 'active'
                      ? '${l['other_name']}'
                      : l['mine_started'] == true
                          ? t('${l['other_name']} کی ہاں کا انتظار', 'Waiting for ${l['other_name']}')
                          : t('${l['other_name']} نے جڑنے کی درخواست کی ہے', '${l['other_name']} asked to link'))),
              TextButton(
                onPressed: () async {
                  if (l['status'] != 'active' || await _confirmEnd(context, '${l['other_name']}', false)) {
                    if (context.mounted) await _guard(context, () => s.linkEnd('${l['id']}'));
                  }
                },
                child: Text(l['status'] == 'active' ? t('ختم کریں', 'End') : t('واپس لیں', 'Take back')),
              ),
            ]),
          TextButton.icon(onPressed: () => askToLink(context, caseId: c.id), icon: const Icon(Icons.person_add_alt), label: Text(t('کلائنٹ کو جوڑیں', 'Link a client'))),
        ]),
      ),
    );
  }
}
