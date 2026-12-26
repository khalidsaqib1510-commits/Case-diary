import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'common.dart';
import 'community.dart' show Avatar;
import 'messages.dart';
import 'models.dart';
import 'store.dart';

// Friends (connections), follow, messages, block and report between people (phase52). A connection or a follow
// never gives access to any case: that is only the two-sided case link.

SupabaseClient get _db => Supabase.instance.client;

String _err(Object e) {
  final m = '$e';
  if (m.contains('too many searches')) return t('آج کی تلاش کی حد پوری ہو گئی، کل دوبارہ کوشش کریں', 'Today\'s search limit is reached, try tomorrow');
  if (m.contains('too many requests')) return t('آج کی درخواستوں کی حد پوری ہو گئی', 'Today\'s request limit is reached');
  if (m.contains('blocked')) return t('یہ رابطہ ممکن نہیں۔', 'This connection is not possible.');
  if (m.contains('already reported')) return t('آپ پہلے ہی شکایت کر چکے ہیں', 'You already reported this person');
  if (m.contains('this is you')) return t('یہ آپ خود ہیں', 'This is you');
  if (m.contains('does not exist') || m.contains('PGRST202')) return t('server پر phase52 چلانا باقی ہے', 'Run phase52 on the server first');
  return m;
}

String roleName(String r) => switch (r) {
      'lawyer' => t('وکیل', 'Lawyer'),
      'court' => t('عدالتی عملہ', 'Court staff'),
      'clerk' => t('منشی', 'Clerk'),
      _ => t('عوام', 'Public'),
    };

/// Connect (friend request with a first message), message, follow, block and report, for one person.
class PersonActions extends StatefulWidget {
  const PersonActions({super.key, required this.userId, required this.name, this.canFollow = true});
  final String userId, name;
  final bool canFollow;
  @override
  State<PersonActions> createState() => _PersonActionsState();
}

class _PersonActionsState extends State<PersonActions> {
  Map<String, dynamic>? rel;
  bool busy = false, ready = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await _db.rpc('relation_with', params: {'p_id': widget.userId}) as List;
      if (mounted) setState(() => (rel = r.isEmpty ? {} : Map<String, dynamic>.from(r.first as Map), ready = true));
    } catch (_) {
      if (mounted) setState(() => ready = false);
    }
  }

  Future<void> _do(Future<void> Function() f, [String? done]) async {
    setState(() => busy = true);
    try {
      await f();
      if (done != null && mounted) toast(context, done);
    } catch (e) {
      if (mounted) toast(context, _err(e));
    } finally {
      await _load();
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _connect() async {
    final msg = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(t('${widget.name} کو رابطے کی درخواست', 'Connection request to ${widget.name}')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: msg, maxLength: 500, maxLines: 3, decoration: InputDecoration(labelText: t('پہلا پیغام (اختیاری)', 'First message (optional)'))),
          Text(t('وہ قبول کریں گے تو آپس میں پیغامات ہو سکیں گے۔ اس سے کسی مقدمے تک رسائی نہیں ملتی۔',
              'Once they accept, you can message each other. It gives no access to any case.'),
              style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t('بھیجیں', 'Send'))),
        ],
      ),
    );
    if (ok != true) return;
    await _do(() => _db.rpc('connect_person', params: {'p_id': widget.userId, 'p_message': msg.text}),
        t('درخواست بھیج دی گئی', 'Request sent'));
  }

  Future<void> _report() async {
    final why = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(t('شکایت کریں', 'Report')),
        content: TextField(controller: why, maxLines: 3, decoration: InputDecoration(labelText: t('کیا مسئلہ ہے؟', 'What is wrong?'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t('بھیجیں', 'Send'))),
        ],
      ),
    );
    if (ok != true) return;
    await _do(() => _db.rpc('report_person', params: {'p_id': widget.userId, 'p_reason': why.text}),
        t('شکایت ٹیم کو چلی گئی', 'The report went to the team'));
  }

  Future<void> _block() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(t('بلاک کریں؟', 'Block?')),
        content: Text(t('${widget.name} آپ کو پیغام، درخواست یا فالو نہیں کر سکیں گے اور تلاش میں آپ کو نہیں دیکھیں گے۔',
            '${widget.name} can no longer message, ask or follow you, nor find you in search.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t('بلاک', 'Block'))),
        ],
      ),
    );
    if (ok == true) await _do(() => _db.rpc('block_person', params: {'p_id': widget.userId}), t('بلاک کر دیا', 'Blocked'));
  }

  @override
  Widget build(BuildContext context) {
    if (!serverMode || widget.userId == Store.I.currentId || Store.I.me?.role == Role.admin) return const SizedBox.shrink();
    if (!ready) return const SizedBox.shrink();
    final r = rel ?? {};
    final status = '${r['status'] ?? ''}';
    final incoming = r['incoming'] == true;
    final linkId = '${r['link_id'] ?? ''}';
    if (status == 'blocked') {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.block),
          title: Text(t('آپ نے بلاک کیا ہوا ہے', 'You blocked this person')),
          trailing: TextButton(
              onPressed: () => _do(() => Store.I.decideLink(linkId, 'unblock')), child: Text(t('بلاک ختم کریں', 'Unblock'))),
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (r['followers'] != null)
        Center(
          child: Text('${t('فالورز', 'Followers')} ${r['followers']}  ·  ${t('فالو کر رہے ہیں', 'Following')} ${r['following']}'
              '${r['follows_me'] == true ? '  ·  ${t('آپ کو فالو کرتے ہیں', 'Follows you')}' : ''}',
              style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
        ),
      const SizedBox(height: 6),
      Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 6, children: [
        if (status.isEmpty)
          FilledButton.icon(onPressed: busy ? null : _connect, icon: const Icon(Icons.person_add_alt), label: Text(t('رابطہ کریں', 'Connect'))),
        if (status == 'pending' && incoming) ...[
          FilledButton(
              onPressed: busy ? null : () => _do(() => Store.I.decideLink(linkId, 'accept')), child: Text(t('درخواست قبول کریں', 'Accept request'))),
          OutlinedButton(onPressed: busy ? null : () => _do(() => Store.I.decideLink(linkId, 'reject')), child: Text(t('انکار', 'Reject'))),
        ],
        if (status == 'pending' && !incoming)
          OutlinedButton(
              onPressed: busy ? null : () => _do(() => Store.I.decideLink(linkId, 'remove')),
              child: Text(t('درخواست واپس لیں', 'Cancel request'))),
        if (status == 'accepted')
          FilledButton.icon(
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ChatPage.direct(linkId: linkId, title: widget.name))),
            icon: const Icon(Icons.chat_outlined),
            label: Text(t('پیغام', 'Message')),
          ),
        if (widget.canFollow)
          OutlinedButton.icon(
            onPressed: busy ? null : () => _do(() => _db.rpc('follow_person', params: {'p_id': widget.userId, 'p_on': r['i_follow'] != true})),
            icon: Icon(r['i_follow'] == true ? Icons.check : Icons.add),
            label: Text(r['i_follow'] == true ? t('فالو کر رہے ہیں', 'Following') : t('فالو کریں', 'Follow')),
          ),
        PopupMenuButton<String>(
          icon: const Icon(Icons.more_horiz),
          onSelected: (a) => switch (a) {
            'remove' => _do(() => Store.I.decideLink(linkId, 'remove')),
            'block' => _block(),
            _ => _report(),
          },
          itemBuilder: (_) => [
            if (status == 'accepted') PopupMenuItem(value: 'remove', child: Text(t('رابطہ ختم کریں', 'Remove connection'))),
            PopupMenuItem(value: 'block', child: Text(t('بلاک کریں', 'Block'))),
            PopupMenuItem(value: 'report', child: Text(t('شکایت کریں', 'Report'))),
          ],
        ),
      ]),
    ]);
  }
}

/// Finds a person who did not make their profile public: only by the exact mobile number or ID card number.
/// Only their name and account type show; you can then send a connection request, block or report.
class ExactFindBox extends StatefulWidget {
  const ExactFindBox({super.key});
  @override
  State<ExactFindBox> createState() => _ExactFindBoxState();
}

class _ExactFindBoxState extends State<ExactFindBox> {
  final q = TextEditingController();
  Map<String, dynamic>? found;
  String? msg;
  bool busy = false, open = false;

  Future<void> _find() async {
    setState(() => (busy = true, found = null, msg = null));
    try {
      final r = await _db.rpc('find_person_exact', params: {'p_text': q.text}) as List;
      setState(() => r.isEmpty
          ? msg = t('اس نمبر کا کوئی اکاؤنٹ نہیں ملا', 'No account with this number')
          : found = Map<String, dynamic>.from(r.first as Map));
    } catch (e) {
      setState(() => msg = _err(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!serverMode) return const SizedBox.shrink();
    if (!open) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          onPressed: () => setState(() => open = true),
          icon: const Icon(Icons.pin_outlined),
          label: Text(t('پورے موبائل نمبر یا شناختی کارڈ سے ڈھونڈیں', 'Find by full mobile or ID card number')),
        ),
      );
    }
    final f = found;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: TextField(
                controller: q,
                keyboardType: TextInputType.number,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(labelText: t('پورا موبائل نمبر یا شناختی کارڈ نمبر', 'Full mobile or ID card number')),
                onSubmitted: (_) => _find(),
              ),
            ),
            IconButton.filled(onPressed: busy ? null : _find, icon: const Icon(Icons.search)),
          ]),
          Text(t('جن کا پروفائل عوامی نہیں، وہ صرف پورے نمبر سے ملتے ہیں اور صرف نام دکھتا ہے۔ QR کوڈ اسکین سے بھی مل سکتے ہیں۔',
              'People whose profile is not public are found only by the full number, and only their name shows. Scanning their QR works too.'),
              style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
          if (msg != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(msg!)),
          if (f != null) ...[
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Avatar(path: '${f['photo'] ?? ''}', name: '${f['name']}'),
              title: Text('${f['name']}'),
              subtitle: Text([roleName('${f['role']}'), '${f['city'] ?? ''}'].where((x) => x.isNotEmpty).join('  ·  ')),
            ),
            PersonActions(userId: '${f['id']}', name: '${f['name']}', canFollow: f['is_public'] == true || f['role'] == 'lawyer'),
          ],
        ]),
      ),
    );
  }
}

/// The owner's choice to show their ID card number on their public profile (off by default, with a warning).
class PubCnicTile extends StatefulWidget {
  const PubCnicTile({super.key});
  @override
  State<PubCnicTile> createState() => _PubCnicTileState();
}

class _PubCnicTileState extends State<PubCnicTile> {
  bool? on;

  @override
  void initState() {
    super.initState();
    _db.from('profiles').select('pub_cnic').eq('id', Store.I.currentId ?? '').maybeSingle().then((r) {
      if (mounted) setState(() => on = r?['pub_cnic'] == true);
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    if (on == null) return const SizedBox.shrink();
    return CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      value: on,
      title: Text(t('شناختی کارڈ نمبر', 'ID card number')),
      subtitle: Text(t('عام طور پر بند رکھیں', 'Best kept off')),
      onChanged: (v) async {
        if (v == true) {
          final ok = await showDialog<bool>(
            context: context,
            builder: (d) => AlertDialog(
              title: Text(t('شناختی کارڈ نمبر عوامی کریں؟', 'Make your ID card number public?')),
              content: Text(t('آپ کا شناختی کارڈ نمبر ہر وہ شخص دیکھ سکے گا جو آپ کا عوامی پروفائل کھولے، اور اس نمبر سے آپ کو ڈھونڈ بھی سکے گا۔ دھوکے باز اسے غلط استعمال کر سکتے ہیں۔ کیا آپ واقعی یہ چاہتے ہیں؟',
                  'Everyone who opens your public profile will see your ID card number and can find you by it. Fraudsters can misuse it. Do you really want this?')),
              actions: [
                TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('نہیں', 'No'))),
                FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t('ہاں، عوامی کریں', 'Yes, make it public'))),
              ],
            ),
          );
          if (ok != true) return;
        }
        setState(() => on = v == true);
        try {
          await _db.rpc('set_pub_cnic', params: {'p_on': v == true});
        } catch (e) {
          if (context.mounted) toast(context, _err(e));
          setState(() => on = v != true);
        }
      },
    );
  }
}

/// My followers and the people I follow; remove a follower or stop following.
class FollowListsPage extends StatefulWidget {
  const FollowListsPage({super.key});
  @override
  State<FollowListsPage> createState() => _FollowListsPageState();
}

class _FollowListsPageState extends State<FollowListsPage> {
  late Future<List> rows = _db.rpc('my_follow_lists').then((v) => v as List);
  void _reload() => setState(() => rows = _db.rpc('my_follow_lists').then((v) => v as List));

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: Text(t('فالورز اور فالونگ', 'Followers and following')),
            bottom: TabBar(tabs: [Tab(text: t('فالورز', 'Followers')), Tab(text: t('میں فالو کرتا ہوں', 'I follow'))]),
          ),
          body: FutureBuilder<List>(
            future: rows,
            builder: (context, s) {
              if (s.hasError) return Empty(_err(s.error!));
              if (!s.hasData) return const Center(child: CircularProgressIndicator());
              Widget list(bool mine) {
                final xs = [for (final x in s.data!) if ((x as Map)['i_follow'] == mine) x];
                if (xs.isEmpty) return Empty(t('کوئی نہیں', 'Nobody'));
                return ListView(padding: const EdgeInsets.all(12), children: [
                  for (final x in xs)
                    Card(
                      child: ListTile(
                        leading: Avatar(path: '${x['photo'] ?? ''}', name: '${x['name']}'),
                        title: Text('${x['name']}'),
                        subtitle: Text(roleName('${x['role']}')),
                        trailing: TextButton(
                          onPressed: () async {
                            try {
                              await (mine
                                  ? _db.rpc('follow_person', params: {'p_id': x['other_id'], 'p_on': false})
                                  : _db.rpc('remove_follower', params: {'p_id': x['other_id']}));
                            } catch (e) {
                              if (context.mounted) toast(context, _err(e));
                            }
                            _reload();
                          },
                          child: Text(mine ? t('فالو ختم', 'Unfollow') : t('ہٹائیں', 'Remove')),
                        ),
                      ),
                    ),
                ]);
              }

              return TabBarView(children: [list(false), list(true)]);
            },
          ),
        ),
      );
}
