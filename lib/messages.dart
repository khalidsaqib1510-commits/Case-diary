import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'common.dart';
import 'models.dart';
import 'store.dart';

String _missing(Object e) => '$e'.contains('case_messages') || '$e'.contains('my_threads') || '$e'.contains('PGRST202') ||
        '$e'.contains('direct_messages') || '$e'.contains('my_links')
    ? t('server پر phase12-messages.sql چلانا باقی ہے', 'Run phase12-messages.sql on the server first')
    : '$e';

String _time(String iso) {
  final d = DateTime.tryParse(iso)?.toLocal();
  if (d == null) return '';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${showDate('${d.year}-${two(d.month)}-${two(d.day)}')} ${two(d.hour)}:${two(d.minute)}';
}

/// One conversation: a case thread (with a client, or the lawyers' team thread) or a direct lawyer thread.
class ChatPage extends StatefulWidget {
  const ChatPage.caseThread({super.key, required this.caseId, this.clientId, required this.title})
      : linkId = null;
  const ChatPage.direct({super.key, required this.linkId, required this.title})
      : caseId = null,
        clientId = null;
  final String? caseId;
  final String? clientId;
  final String? linkId;
  final String title;

  String get key_ => linkId != null ? 'd:$linkId' : 'c:$caseId:${clientId ?? 'team'}';

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final input = TextEditingController();
  List<Map<String, dynamic>> msgs = [];
  Map<String, String> names = {};
  String? error;
  bool sending = false;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    load();
    // no push notifications yet: while the page is open it checks for new messages every 10 seconds
    timer = Timer.periodic(const Duration(seconds: 10), (_) => load());
  }

  @override
  void dispose() {
    timer?.cancel();
    Store.I.markSeen(widget.key_);
    super.dispose();
  }

  Future<void> load() async {
    try {
      final s = Store.I;
      final m = widget.linkId != null ? await s.directMessages(widget.linkId!) : await s.caseMessages(widget.caseId!, widget.clientId);
      if (widget.caseId != null) names = await s.threadNames(widget.caseId!, widget.clientId);
      if (!mounted) return;
      setState(() {
        msgs = m;
        error = null;
      });
      await s.markSeen(widget.key_);
    } catch (e) {
      if (mounted) setState(() => error = _missing(e));
    }
  }

  Future<void> send() async {
    final text = input.text.trim();
    if (text.isEmpty) return;
    setState(() => sending = true);
    try {
      if (widget.linkId != null) {
        await Store.I.sendDirect(widget.linkId!, text);
      } else {
        await Store.I.sendCaseMessage(widget.caseId!, widget.clientId, text);
      }
      input.clear();
      await load();
      Store.I.reloadThreads();
    } catch (e) {
      if (mounted) {
        toast(context, '$e'.contains('row-level security')
            ? t('پیغام نہیں جا سکا۔ ہو سکتا ہے رابطہ یا اجازت ختم ہو چکی ہو۔', 'Could not send. The connection or access may have ended.')
            : _missing(e));
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> report(Map<String, dynamic> m) async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(t('پیغام کی شکایت کریں', 'Report message')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(m['body'] ?? '', maxLines: 4, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 8),
          TextField(controller: reason, decoration: InputDecoration(labelText: t('وجہ (اختیاری)', 'Reason (optional)'))),
          const SizedBox(height: 8),
          Text(t('یہ پیغام ایپ ٹیم کو جائے گا جو جانچ کر کارروائی کرے گی۔', 'The app team will see this message and act on it.'),
              style: TextStyle(color: Colors.grey.shade700)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t('شکایت بھیجیں', 'Report'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await Store.I.reportMessage(widget.linkId != null ? 'direct' : 'case', m['id'], reason.text.trim());
      if (mounted) toast(context, t('شکایت ایپ ٹیم کو بھیج دی گئی', 'Reported to the app team'));
    } catch (e) {
      if (mounted) toast(context, _missing(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = Store.I.currentId;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Column(children: [
        if (widget.caseId != null)
          Container(
            width: double.infinity,
            color: Colors.blueGrey.shade50,
            padding: const EdgeInsets.all(8),
            child: Text(
              widget.clientId == null
                  ? t('یہ پیغامات صرف اس مقدمے کے وکیل اور ان وکلاء کو نظر آتے ہیں جن سے مقدمہ شیئر ہے۔', 'Only the case\'s lawyer and lawyers it is shared with see these.')
                  : t('یہ پیغامات صرف وکیل اور اسی کلائنٹ کو نظر آتے ہیں، اور مقدمے کے ساتھ محفوظ رہتے ہیں۔', 'Only the lawyer and this client see these. They are kept with the case.'),
              style: TextStyle(color: Colors.grey.shade800, fontSize: 12),
            ),
          ),
        Expanded(
          child: error != null
              ? Empty(error!)
              : msgs.isEmpty
                  ? Empty(t('ابھی کوئی پیغام نہیں۔', 'No messages yet.'))
                  : ListView.builder(
                      reverse: true,
                      padding: const EdgeInsets.all(12),
                      itemCount: msgs.length,
                      itemBuilder: (_, i) {
                        final m = msgs[msgs.length - 1 - i];
                        final mine = m['sender'] == me;
                        return Align(
                          alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
                          child: GestureDetector(
                            onLongPress: mine ? null : () => report(m),
                            child: Container(
                              constraints: const BoxConstraints(maxWidth: 320),
                              margin: const EdgeInsets.symmetric(vertical: 3),
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: mine ? const Color(0xFFDCEBFF) : Colors.grey.shade200,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                if (!mine && names[m['sender']] != null)
                                  Text(names[m['sender']]!, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: brand)),
                                SelectableText(m['body'] ?? ''),
                                Text(_time('${m['created_at']}'), style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
                              ]),
                            ),
                          ),
                        );
                      },
                    ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: input,
                  minLines: 1,
                  maxLines: 5,
                  decoration: InputDecoration(hintText: t('پیغام لکھیں', 'Write a message')),
                ),
              ),
              IconButton.filled(onPressed: sending ? null : send, icon: const Icon(Icons.send)),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// All conversations, newest first. Lawyers also reach their lawyer connections from here.
class InboxPage extends StatefulWidget {
  const InboxPage({super.key});
  @override
  State<InboxPage> createState() => _InboxPageState();
}

class _InboxPageState extends State<InboxPage> {
  @override
  void initState() {
    super.initState();
    Store.I.reloadThreads();
  }

  void open(Map<String, dynamic> r) {
    final page = r['kind'] == 'direct'
        ? ChatPage.direct(linkId: r['link_id'], title: r['other_name'] ?? '')
        : ChatPage.caseThread(
            caseId: r['case_id'],
            clientId: r['client_id'],
            title: r['kind'] == 'team' ? '${r['title']} · ${t('وکلاء', 'Lawyers')}' : '${r['title']} · ${r['other_name']}');
    Navigator.push(context, MaterialPageRoute(builder: (_) => page)).then((_) => Store.I.reloadThreads());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('پیغامات', 'Messages')), actions: [
        if (Store.I.me?.role != Role.admin)
          IconButton(
            tooltip: t('رابطے اور درخواستیں', 'Connections and requests'),
            icon: const Icon(Icons.group_add_outlined),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LinksPage())),
          ),
      ]),
      body: ListenableBuilder(
        listenable: Store.I,
        builder: (context, _) {
          final list = Store.I.threads;
          return RefreshIndicator(
            onRefresh: Store.I.reloadThreads,
            child: ListView(padding: const EdgeInsets.all(12), children: [
              if (list.isEmpty)
                Empty(t('ابھی کوئی پیغام نہیں۔ مقدمہ کھول کر "پیغام" بٹن سے بات شروع کریں۔',
                    'No messages yet. Open a case and use the message button.')),
              for (final r in list)
                Card(
                  child: ListTile(
                    leading: Icon(r['kind'] == 'direct'
                        ? Icons.person_outline
                        : r['kind'] == 'team'
                            ? Icons.groups_outlined
                            : Icons.chat_outlined),
                    title: Text(
                      r['kind'] == 'direct'
                          ? '${r['other_name']}'
                          : r['kind'] == 'team'
                              ? '${r['title']} · ${t('وکلاء', 'Lawyers')}'
                              : '${r['title']} · ${r['other_name']}',
                      style: TextStyle(fontWeight: Store.I.isUnread(r) ? FontWeight.bold : FontWeight.normal),
                    ),
                    subtitle: Text('${r['last_mine'] == true ? '${t('آپ', 'You')}: ' : ''}${r['last_body']}',
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: Store.I.isUnread(r) ? const Icon(Icons.circle, size: 12, color: Colors.green) : null,
                    onTap: () => open(r),
                  ),
                ),
            ]),
          );
        },
      ),
    );
  }
}

/// Inbox icon with a dot for unread conversations.
class InboxButton extends StatelessWidget {
  const InboxButton({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Store.I,
        builder: (context, _) {
          final n = Store.I.unreadCount;
          return IconButton(
            tooltip: t('پیغامات', 'Messages'),
            icon: Badge(isLabelVisible: n > 0, label: Text('$n'), child: const Icon(Icons.forum_outlined)),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const InboxPage())),
          );
        },
      );
}

/// Lawyer connections: requests in and out, connected lawyers, blocked ones.
class LinksPage extends StatefulWidget {
  const LinksPage({super.key});
  @override
  State<LinksPage> createState() => _LinksPageState();
}

class _LinksPageState extends State<LinksPage> {
  late Future<List<Map<String, dynamic>>> rows = Store.I.myLinks();
  void reload() => setState(() => rows = Store.I.myLinks());

  Future<void> act(Map<String, dynamic> l, String action) async {
    if (action == 'block' || action == 'remove') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text(action == 'block' ? t('بلاک کریں؟', 'Block?') : t('رابطہ ختم کریں؟', 'Remove connection?')),
          content: Text(action == 'block'
              ? t('${l['name']} آپ کو پیغام یا نئی درخواست نہیں بھیج سکیں گے۔', '${l['name']} can no longer message you or ask again.')
              : t('آپس کے پیغامات بند ہو جائیں گے۔', 'Messages between you stop.')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('واپس', 'Back'))),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t('ہاں', 'Yes'))),
          ],
        ),
      );
      if (ok != true) return;
    }
    try {
      await Store.I.decideLink(l['id'], action);
      reload();
    } catch (e) {
      if (mounted) toast(context, _missing(e));
    }
  }

  Future<void> add() async {
    final phone = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(t('رابطہ کریں', 'Connect')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: phone,
            keyboardType: TextInputType.phone,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(labelText: t('پورا موبائل نمبر', 'Full mobile number')),
          ),
          const SizedBox(height: 8),
          Text(t('یا ان کا QR code ایپ کے QR بٹن سے اسکین کریں، یا "لوگ" اور "وکلاء تلاش کریں" میں ڈھونڈیں۔', 'Or scan their QR code with the app\'s QR button, or find them under "People" and "Find a lawyer".'),
              style: TextStyle(color: Colors.grey.shade700)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t('درخواست بھیجیں', 'Send request'))),
        ],
      ),
    );
    if (ok != true || phone.text.trim().isEmpty) return;
    try {
      await Store.I.linkLawyer(phone: phone.text);
      if (mounted) toast(context, t('درخواست بھیج دی گئی', 'Request sent'));
      reload();
    } catch (e) {
      if (mounted) toast(context, linkError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('رابطے اور درخواستیں', 'Connections and requests'))),
      floatingActionButton:
          FloatingActionButton.extended(onPressed: add, icon: const Icon(Icons.person_add_alt), label: Text(t('نیا رابطہ', 'Connect'))),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: rows,
        builder: (context, snap) {
          if (snap.hasError) return Empty(_missing(snap.error!));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final list = snap.data!;
          return ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 90), children: [
            Text(
                t('کسی سے پیغامات تبھی ہو سکتے ہیں جب وہ آپ کی درخواست قبول کرے۔ کسی کو بھی بلاک کر سکتے ہیں۔ رابطے سے کسی مقدمے تک رسائی نہیں ملتی۔',
                    'You can message someone only after they accept your request. You can block anyone. A connection gives no access to any case.'),
                style: TextStyle(color: Colors.grey.shade700)),
            if (list.isEmpty) Empty(t('ابھی کوئی رابطہ نہیں۔', 'No connections yet.')),
            for (final l in list)
              Card(
                child: ListTile(
                  title: Text('${l['name']}  ·  ${l['phone']}'),
                  subtitle: Text([
                    if ((l['bar'] ?? '').toString().isNotEmpty) l['bar'],
                    if (l['status'] == 'pending' && l['incoming'] == true && '${l['first_message'] ?? ''}'.isNotEmpty) '"${l['first_message']}"',
                    switch (l['status']) {
                      'accepted' => t('جڑے ہوئے', 'Connected'),
                      'blocked' => t('آپ نے بلاک کیا', 'Blocked by you'),
                      _ => l['incoming'] == true ? t('آپ کو درخواست آئی ہے', 'Asked to connect with you') : t('آپ کی درخواست زیر انتظار', 'Your request is waiting'),
                    },
                  ].join('\n')),
                  isThreeLine: (l['bar'] ?? '').toString().isNotEmpty,
                  onTap: l['status'] == 'accepted'
                      ? () => Navigator.push(context, MaterialPageRoute(builder: (_) => ChatPage.direct(linkId: l['id'], title: l['name'] ?? '')))
                      : null,
                  trailing: l['status'] == 'pending' && l['incoming'] == true
                      ? Wrap(spacing: 4, children: [
                          IconButton(tooltip: t('انکار', 'Reject'), icon: const Icon(Icons.close), onPressed: () => act(l, 'reject')),
                          FilledButton(onPressed: () => act(l, 'accept'), child: Text(t('قبول', 'Accept'))),
                        ])
                      : PopupMenuButton<String>(
                          onSelected: (a) => act(l, a),
                          itemBuilder: (_) => [
                            if (l['status'] == 'blocked')
                              PopupMenuItem(value: 'unblock', child: Text(t('بلاک ختم کریں', 'Unblock')))
                            else ...[
                              PopupMenuItem(value: 'remove', child: Text(l['status'] == 'accepted' ? t('رابطہ ختم کریں', 'Remove') : t('درخواست واپس لیں', 'Cancel request'))),
                              PopupMenuItem(value: 'block', child: Text(t('بلاک کریں', 'Block'))),
                            ],
                          ],
                        ),
                ),
              ),
          ]);
        },
      ),
    );
  }
}

String linkError(Object e) {
  final m = '$e';
  if (m.contains('lawyer not found')) return t('اس نمبر یا کوڈ کا کوئی وکیل نہیں ملا۔', 'No lawyer with this number or code.');
  if (m.contains('this is you')) return t('یہ آپ کا اپنا نمبر ہے۔', 'This is you.');
  if (m.contains('blocked')) return t('یہ رابطہ ممکن نہیں۔', 'This connection is not possible.');
  if (m.contains('only lawyers')) return t('یہ صرف وکیل کے اکاؤنٹ سے ہو سکتا ہے۔', 'Only a lawyer account can do this.');
  return _missing(e);
}

/// Message buttons on a case page: the lawyer gets one per allowed client plus the lawyers' thread;
/// a client gets one thread with the lawyer; a lawyer the case is shared with gets the lawyers' thread.
class CaseMessageButtons extends StatelessWidget {
  const CaseMessageButtons({super.key, required this.caseRec});
  final CaseRec caseRec;
  @override
  Widget build(BuildContext context) {
    final s = Store.I;
    final me = s.me!;
    final c = caseRec;
    final isOwner = c.lawyerId == me.id;
    void go(String? clientId, String title) => Navigator.push(
        context, MaterialPageRoute(builder: (_) => ChatPage.caseThread(caseId: c.id, clientId: clientId, title: '${c.title} · $title')));
    final buttons = <Widget>[];
    if (me.role == Role.client) {
      buttons.add(FilledButton.tonalIcon(
          onPressed: () => go(me.id, t('وکیل', 'Lawyer')), icon: const Icon(Icons.chat_outlined), label: Text(t('وکیل کو پیغام', 'Message lawyer'))));
    } else {
      if (isOwner) {
        for (final cnic in c.allowedCnics) {
          final u = s.users.where((u) => u.cnic == cnic && u.role == Role.client).firstOrNull;
          if (u != null) {
            buttons.add(OutlinedButton.icon(
                onPressed: () => go(u.id, u.name), icon: const Icon(Icons.chat_outlined), label: Text('${t('پیغام', 'Message')}: ${u.name}')));
          }
        }
      }
      if ((isOwner && s.sharesOfCase(c.id).any((x) => x['status'] == 'approved')) || s.myShareOf(c.id) != null) {
        buttons.add(OutlinedButton.icon(
            onPressed: () => go(null, t('وکلاء', 'Lawyers')), icon: const Icon(Icons.groups_outlined), label: Text(t('ساتھی وکلاء سے بات', 'Lawyers\' thread'))));
      }
    }
    if (buttons.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(spacing: 8, runSpacing: 8, children: buttons),
    );
  }
}

/// App team: messages people reported.
class MessageReportsPage extends StatefulWidget {
  const MessageReportsPage({super.key});
  @override
  State<MessageReportsPage> createState() => _MessageReportsPageState();
}

class _MessageReportsPageState extends State<MessageReportsPage> {
  late Future<List<Map<String, dynamic>>> rows = Store.I.openMessageReports();

  Future<void> decide(Map<String, dynamic> r, String? status, {bool hide = false}) async {
    try {
      if (hide) await Store.I.hideContent('${r['kind']}', '${r['message_id']}', true);
      if (status != null) {
        await Store.I.setAccountStatus(r['user_id'], status, days: status == 'suspended' ? 7 : 0, note: t('پیغامات کی شکایت', 'Message report'));
      }
      await Store.I.closeMessageReport(r['id']);
      setState(() => rows = Store.I.openMessageReports());
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('پیغامات کی شکایات', 'Reported messages'))),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: rows,
        builder: (context, snap) {
          if (snap.hasError) return Empty(_missing(snap.error!));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final list = snap.data!;
          if (list.isEmpty) return Empty(t('کوئی کھلی شکایت نہیں۔', 'No open reports.'));
          return ListView(padding: const EdgeInsets.all(12), children: [
            for (final r in list)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${r['name']}  ·  ${r['phone']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                    Text(switch ('${r['kind']}') {
                      'post' => t('قسم: پوسٹ / سوال', 'Type: post / question'),
                      'comment' => t('قسم: تبصرہ', 'Type: comment'),
                      'photo' => t('قسم: پروفائل تصویر', 'Type: profile photo'),
                      'status' => t('قسم: اسٹیٹس', 'Type: status'),
                      _ => t('قسم: پیغام', 'Type: message'),
                    }),
                    Text('${t('شکایت کنندہ', 'Reported by')}: ${r['reporter']}  ·  ${_time('${r['created_at']}')}'),
                    if ((r['reason'] ?? '').toString().isNotEmpty) Text('${t('وجہ', 'Reason')}: ${r['reason']}'),
                    const SizedBox(height: 6),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(8),
                      color: Colors.grey.shade100,
                      child: r['kind'] == 'photo'
                          ? Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: Image.network(Store.I.photoUrl('${r['body']}'), height: 160,
                                  errorBuilder: (_, _, _) => Text(t('تصویر پہلے ہی ہٹ چکی ہے', 'Photo already removed'))),
                            )
                          : SelectableText(r['body'] ?? ''),
                    ),
                    const SizedBox(height: 6),
                    Wrap(spacing: 8, runSpacing: 6, children: [
                      if (const ['post', 'comment', 'photo', 'status'].contains(r['kind']))
                        FilledButton(
                          onPressed: () => decide(r, null, hide: true),
                          child: Text(r['kind'] == 'photo' ? t('تصویر ہٹا دیں', 'Remove photo') : t('یہ مواد چھپا دیں', 'Hide this content')),
                        ),
                      if (Store.I.can('bars'))
                      OutlinedButton(
                        onPressed: () => decide(r, 'suspended'),
                        child: Text(t('7 دن کے لیے معطل', 'Suspend 7 days')),
                      ),
                      if (Store.I.can('bars'))
                        OutlinedButton(onPressed: () => decide(r, 'blocked'), child: Text(t('اکاؤنٹ بند', 'Block account'))),
                      TextButton(onPressed: () => decide(r, null), child: Text(t('کارروائی کے بغیر نمٹا دیں', 'Close, no action'))),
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
