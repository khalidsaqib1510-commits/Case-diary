import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import 'common.dart';
import 'models.dart';
import 'scan.dart';
import 'share.dart';
import 'store.dart';

/// Fields of practice, in Urdu and English.
const practiceFields = {
  'civil': ['دیوانی', 'Civil'],
  'criminal': ['فوجداری', 'Criminal'],
  'family': ['عائلی (فیملی)', 'Family'],
  'property': ['جائیداد', 'Property'],
  'revenue': ['ریونیو', 'Revenue'],
  'rent': ['کرایہ داری', 'Rent'],
  'banking': ['بینکنگ', 'Banking'],
  'tax': ['ٹیکس', 'Tax'],
  'labour': ['لیبر', 'Labour'],
  'service': ['سروس', 'Service'],
  'constitutional': ['آئینی (رٹ)', 'Constitutional (writ)'],
  'corporate': ['کارپوریٹ', 'Corporate'],
  'cyber': ['سائبر', 'Cyber'],
  'other': ['دیگر', 'Other'],
};
String fieldName(String k) => t(practiceFields[k]?[0] ?? k, practiceFields[k]?[1] ?? k);

String postLink(String id) => '$webBase?post=$id';

String _missing(Object e) {
  final m = '$e';
  if (m.contains('daily post limit')) return t('آج کی پوسٹوں کی حد (5) پوری ہو گئی۔', 'Today\'s limit of 5 posts is reached.');
  if (m.contains('daily comment limit')) return t('آج کے تبصروں کی حد پوری ہو گئی۔', 'Today\'s comment limit is reached.');
  if (m.contains('PGRST202') || m.contains('directory') || m.contains('post_feed') || m.contains('save_my_profile')) {
    return t('server پر phase14-community.sql چلانا باقی ہے', 'Run phase14-community.sql on the server first');
  }
  return m;
}

String _date(String iso) => showDate(iso.split('T').first);

/// The community hub: lawyer directory and legal posts / questions.
class CommunityPage extends StatelessWidget {
  const CommunityPage({super.key});
  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: Text(t('وکلاء اور قانونی سوال جواب', 'Lawyers and legal Q&A')),
            bottom: TabBar(tabs: [
              Tab(icon: const Icon(Icons.person_search_outlined), text: t('وکلاء تلاش کریں', 'Find a lawyer')),
              Tab(icon: const Icon(Icons.article_outlined), text: t('پوسٹیں اور سوال', 'Posts and questions')),
            ]),
          ),
          body: const TabBarView(children: [DirectoryTab(), PostsTab()]),
        ),
      );
}

// ---------------- directory ----------------

class DirectoryTab extends StatefulWidget {
  const DirectoryTab({super.key});
  @override
  State<DirectoryTab> createState() => _DirectoryTabState();
}

class _DirectoryTabState extends State<DirectoryTab> {
  final q = TextEditingController();
  final city = TextEditingController();
  String field = '';
  late Future<List<Map<String, dynamic>>> rows = Store.I.directory();

  void search() => setState(() => rows = Store.I.directory(q: q.text.trim(), field: field, city: city.text.trim()));

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(12), children: [
      TextField(
        controller: q,
        decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: t('نام یا مہارت', 'Name or expertise')),
        onSubmitted: (_) => search(),
      ),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: DropdownButtonFormField<String>(
            initialValue: field,
            isExpanded: true,
            decoration: InputDecoration(labelText: t('شعبہ', 'Field')),
            items: [
              DropdownMenuItem(value: '', child: Text(t('سب', 'All'))),
              for (final k in practiceFields.keys) DropdownMenuItem(value: k, child: Text(fieldName(k))),
            ],
            onChanged: (v) {
              field = v ?? '';
              search();
            },
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: TextField(
            controller: city,
            decoration: InputDecoration(labelText: t('شہر یا ضلع', 'City or district')),
            onSubmitted: (_) => search(),
          ),
        ),
        IconButton.filled(onPressed: search, icon: const Icon(Icons.search)),
      ]),
      const SizedBox(height: 8),
      FutureBuilder<List<Map<String, dynamic>>>(
        future: rows,
        builder: (context, snap) {
          if (snap.hasError) return Empty(_missing(snap.error!));
          if (!snap.hasData) return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
          final list = snap.data!;
          if (list.isEmpty) return Empty(t('کوئی وکیل نہیں ملا۔', 'No lawyer found.'));
          return Column(children: [for (final l in list) LawyerCard(l)]);
        },
      ),
      const SizedBox(height: 8),
      Text(
          t('جیت اور ہار صرف وہ مقدمات ہیں جن کا فیصلہ وکیل نے خود اسکین کر کے شمار کروایا۔ یہ وکیل کی قابلیت کا مکمل پیمانہ نہیں۔',
              'Won and lost count only cases whose judgment the lawyer scanned and counted. It is not a full measure of a lawyer.'),
          style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
    ]);
  }
}

class LawyerCard extends StatelessWidget {
  const LawyerCard(this.l, {super.key});
  final Map<String, dynamic> l;
  @override
  Widget build(BuildContext context) {
    final fields = (l['fields'] as List? ?? []).cast<String>();
    final since = l['since'];
    final mine = l['id'] == Store.I.currentId;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l['name'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          Text([
            if ((l['bar'] ?? '').toString().isNotEmpty) l['bar'],
            if ((l['city'] ?? '').toString().isNotEmpty) l['city'],
            if (since != null) t('$since سے وکالت', 'Practising since $since'),
          ].join('  ·  ')),
          if (fields.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(spacing: 6, runSpacing: 4, children: [for (final f in fields) Tag(fieldName(f))]),
            ),
          if ((l['bio'] ?? '').toString().isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(l['bio'])),
          const SizedBox(height: 6),
          Row(children: [
            Icon(Icons.emoji_events_outlined, size: 18, color: Colors.green.shade700),
            Text(' ${t('جیتے', 'Won')} ${l['won']}   '),
            Icon(Icons.remove_circle_outline, size: 18, color: Colors.red.shade700),
            Text(' ${t('ہارے', 'Lost')} ${l['lost']}'),
          ]),
          if (!mine)
            Wrap(spacing: 8, children: [
              if ((l['phone'] ?? '').toString().isNotEmpty)
                TextButton.icon(onPressed: () => callNumber(l['phone']), icon: const Icon(Icons.call), label: Text(t('کال', 'Call'))),
              if ((l['code'] ?? '').toString().isNotEmpty && Store.I.me?.role != Role.court)
                FilledButton.tonalIcon(
                  onPressed: () => handleShareCode(context, 'lawyer', l['code']),
                  icon: const Icon(Icons.person_add_alt),
                  label: Text(t('رابطہ کریں', 'Connect')),
                ),
            ]),
        ]),
      ),
    );
  }
}

/// The lawyer's own public profile: bio, fields, and the results they counted.
class MyPublicProfilePage extends StatefulWidget {
  const MyPublicProfilePage({super.key});
  @override
  State<MyPublicProfilePage> createState() => _MyPublicProfilePageState();
}

class _MyPublicProfilePageState extends State<MyPublicProfilePage> {
  final bio = TextEditingController();
  final since = TextEditingController();
  final city = TextEditingController();
  final fields = <String>{};
  bool listed = true, showPhone = false, loading = true, busy = false;
  String? error;
  List<Map<String, dynamic>> results = [];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final p = await Store.I.myPublicProfile();
      results = await Store.I.myResults();
      bio.text = p['bio'] ?? '';
      since.text = p['practice_since']?.toString() ?? '';
      city.text = p['city'] ?? '';
      fields
        ..clear()
        ..addAll((p['fields'] as List? ?? []).cast<String>());
      listed = p['listed'] ?? true;
      showPhone = p['show_phone'] ?? false;
    } catch (e) {
      error = _missing(e);
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> save() async {
    setState(() => busy = true);
    try {
      await Store.I.saveMyProfile(
          bio: bio.text.trim(), fields: fields.toList(), since: int.tryParse(since.text.trim()), listed: listed, showPhone: showPhone, city: city.text.trim());
      if (mounted) toast(context, t('محفوظ ہو گیا', 'Saved'));
    } catch (e) {
      if (mounted) toast(context, _missing(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final won = results.where((r) => r['result'] == 'won').length;
    return Scaffold(
      appBar: AppBar(title: Text(t('میرا عوامی پروفائل', 'My public profile'))),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : error != null
              ? Empty(error!)
              : ListView(padding: const EdgeInsets.all(16), children: [
                  TextField(
                    controller: bio,
                    maxLines: 5,
                    maxLength: 1500,
                    decoration: InputDecoration(labelText: t('اپنا تعارف اور مہارت', 'About you and your expertise')),
                  ),
                  Text(t('میرے شعبے', 'My fields'), style: Theme.of(context).textTheme.titleSmall),
                  Wrap(spacing: 6, runSpacing: 4, children: [
                    for (final k in practiceFields.keys)
                      FilterChip(
                        label: Text(fieldName(k)),
                        selected: fields.contains(k),
                        onSelected: (v) => setState(() => v ? fields.add(k) : fields.remove(k)),
                      ),
                  ]),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(
                      child: TextField(
                        controller: since,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(labelText: t('وکالت کب سے (سال)', 'Practising since (year)')),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: city, decoration: InputDecoration(labelText: t('شہر', 'City')))),
                  ]),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: listed,
                    title: Text(t('عوام مجھے ڈائریکٹری میں تلاش کر سکیں', 'Show me in the directory')),
                    onChanged: (v) => setState(() => listed = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: showPhone,
                    title: Text(t('میرا موبائل نمبر دکھائیں', 'Show my mobile number')),
                    onChanged: (v) => setState(() => showPhone = v),
                  ),
                  FilledButton(onPressed: busy ? null : save, child: Text(t('محفوظ کریں', 'Save'))),
                  const Divider(height: 32),
                  Text('${t('شمار شدہ فیصلے', 'Counted judgments')}: ${t('جیتے', 'won')} $won، ${t('ہارے', 'lost')} ${results.length - won}',
                      style: const TextStyle(fontWeight: FontWeight.bold, color: brand)),
                  Text(
                      t('جیت یا ہار تبھی شمار ہوتی ہے جب آپ مقدمہ کھول کر "فیصلہ اسکین کر کے شمار کریں" دبائیں اور فیصلے کا اسکین لگائیں۔ ورنہ یہ صفر رہتی ہے۔ ایپ ٹیم اسکین دیکھ سکتی ہے۔',
                          'A result counts only when you open the case, press "Scan judgment and count" and attach the judgment. Otherwise it stays zero. The app team can see the scan.'),
                      style: TextStyle(color: Colors.grey.shade700)),
                  for (final r in results)
                    ListTile(
                      dense: true,
                      leading: Icon(r['result'] == 'won' ? Icons.emoji_events_outlined : Icons.remove_circle_outline,
                          color: r['result'] == 'won' ? Colors.green.shade700 : Colors.red.shade700),
                      title: Text(Store.I.caseById(r['case_id'])?.title ?? ''),
                      subtitle: Text(_date('${r['created_at']}')),
                      trailing: IconButton(
                        tooltip: t('شمار سے ہٹائیں', 'Remove from count'),
                        icon: const Icon(Icons.close),
                        onPressed: () async {
                          await Store.I.uncountResult(r['id']);
                          load();
                        },
                      ),
                    ),
                ]),
    );
  }
}

/// On a decided case: the lawyer scans the judgment and counts it as won or lost.
Future<void> countJudgment(BuildContext context, CaseRec c) async {
  final result = await showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(t('فیصلہ شمار کریں', 'Count the judgment')),
      content: Text(t('اس مقدمے کا فیصلہ کیا ہوا؟ اگلے قدم میں فیصلے کا اسکین لینا ہوگا، اس کے بغیر شمار نہیں ہوگا۔',
          'What was the result? Next you scan the judgment; without it nothing is counted.')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: Text(t('واپس', 'Back'))),
        OutlinedButton(onPressed: () => Navigator.pop(d, 'lost'), child: Text(t('ہار گئے', 'Lost'))),
        FilledButton(onPressed: () => Navigator.pop(d, 'won'), child: Text(t('جیت گئے', 'Won'))),
      ],
    ),
  );
  if (result == null) return;
  try {
    final doc = await scanDocument();
    if (doc == null) return;
    if (doc.bytes.length > 20 * 1024 * 1024) {
      if (context.mounted) toast(context, t('فائل 20 MB سے چھوٹی ہو', 'The file must be under 20 MB'));
      return;
    }
    final fileId = await Store.I.uploadCaseFile(c.id, doc.bytes, t('فیصلہ', 'Judgment'), doc.ext, pages: doc.pages, kind: doc.kind);
    await Store.I.countResult(c.id, fileId, result);
    if (context.mounted) toast(context, t('فیصلہ شمار ہو گیا اور مقدمے کی دستاویزات میں محفوظ ہے', 'Counted; the judgment is saved in the case documents'));
  } catch (e) {
    if (context.mounted) toast(context, _missing(e));
  }
}

// ---------------- posts ----------------

class PostsTab extends StatefulWidget {
  const PostsTab({super.key});
  @override
  State<PostsTab> createState() => _PostsTabState();
}

class _PostsTabState extends State<PostsTab> {
  String kind = '';
  String field = '';
  final q = TextEditingController();
  late Future<List<Map<String, dynamic>>> rows = Store.I.postFeed();

  void reload() => setState(() => rows = Store.I.postFeed(kind: kind, field: field, q: q.text.trim()));

  Future<void> write() async {
    final ok = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const PostForm()));
    if (ok == true) reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: write,
        icon: const Icon(Icons.edit),
        label: Text(Store.I.me?.role == Role.lawyer ? t('لکھیں', 'Write') : t('سوال پوچھیں', 'Ask')),
      ),
      body: RefreshIndicator(
        onRefresh: () async => reload(),
        child: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 90), children: [
          Container(
            padding: const EdgeInsets.all(8),
            color: Colors.amber.shade50,
            child: Text(
                t('یہاں کی تحریریں عام معلومات ہیں، کسی مقدمے کے لیے قانونی مشورہ نہیں۔ اپنے معاملے میں اپنے وکیل سے مشورہ کریں۔',
                    'Posts here are general information, not legal advice for a case. Ask your own lawyer about your matter.'),
                style: const TextStyle(fontSize: 12)),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: q,
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: t('تلاش', 'Search')),
            onSubmitted: (_) => reload(),
          ),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            for (final k in [('', t('سب', 'All')), ('article', t('تحریریں', 'Articles')), ('question', t('سوالات', 'Questions'))])
              ChoiceChip(
                label: Text(k.$2),
                selected: kind == k.$1,
                onSelected: (_) {
                  kind = k.$1;
                  reload();
                },
              ),
            DropdownButton<String>(
              value: field,
              items: [
                DropdownMenuItem(value: '', child: Text(t('ہر شعبہ', 'Every field'))),
                for (final k in practiceFields.keys) DropdownMenuItem(value: k, child: Text(fieldName(k))),
              ],
              onChanged: (v) {
                field = v ?? '';
                reload();
              },
            ),
          ]),
          FutureBuilder<List<Map<String, dynamic>>>(
            future: rows,
            builder: (context, snap) {
              if (snap.hasError) return Empty(_missing(snap.error!));
              if (!snap.hasData) return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
              final list = snap.data!;
              if (list.isEmpty) return Empty(t('ابھی کوئی پوسٹ نہیں۔', 'No posts yet.'));
              return Column(children: [
                for (final p in list)
                  Card(
                    child: ListTile(
                      leading: Icon(p['kind'] == 'question' ? Icons.help_outline : Icons.article_outlined, color: brand),
                      title: Text(p['title'] ?? '', style: TextStyle(color: p['hidden'] == true ? Colors.grey : null)),
                      subtitle: Text([
                        '${p['author_name']}${p['author_role'] == 'lawyer' ? ' (${t('وکیل', 'Lawyer')})' : ''}  ·  ${fieldName(p['field'] ?? 'other')}  ·  ${_date('${p['created_at']}')}',
                        '👍 ${p['likes']}   👎 ${p['dislikes']}   💬 ${p['comments']}${p['hidden'] == true ? '   · ${t('چھپی ہوئی', 'Hidden')}' : ''}',
                      ].join('\n')),
                      isThreeLine: true,
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PostPage(postId: p['id'], first: p)))
                          .then((_) => reload()),
                    ),
                  ),
              ]);
            },
          ),
        ]),
      ),
    );
  }
}

class PostForm extends StatefulWidget {
  const PostForm({super.key});
  @override
  State<PostForm> createState() => _PostFormState();
}

class _PostFormState extends State<PostForm> {
  late String kind = Store.I.me?.role == Role.lawyer ? 'article' : 'question';
  String field = 'civil';
  final title = TextEditingController();
  final body = TextEditingController();
  bool busy = false;

  Future<void> save() async {
    if (title.text.trim().length < 3 || body.text.trim().length < 3) {
      return toast(context, t('عنوان اور تحریر لکھیں', 'Write a title and text'));
    }
    setState(() => busy = true);
    try {
      await Store.I.addPost(kind, field, title.text, body.text);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) toast(context, _missing(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lawyer = Store.I.me?.role == Role.lawyer;
    return Scaffold(
      appBar: AppBar(title: Text(kind == 'article' ? t('نئی تحریر', 'New article') : t('نیا سوال', 'New question'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (lawyer)
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'article', label: Text(t('تحریر', 'Article'))),
              ButtonSegment(value: 'question', label: Text(t('سوال', 'Question'))),
            ],
            selected: {kind},
            onSelectionChanged: (v) => setState(() => kind = v.first),
          ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: field,
          decoration: InputDecoration(labelText: t('شعبہ', 'Field')),
          items: [for (final k in practiceFields.keys) DropdownMenuItem(value: k, child: Text(fieldName(k)))],
          onChanged: (v) => setState(() => field = v!),
        ),
        const SizedBox(height: 12),
        TextField(controller: title, maxLength: 200, decoration: InputDecoration(labelText: t('عنوان', 'Title'))),
        TextField(controller: body, maxLines: 10, maxLength: 8000, decoration: InputDecoration(labelText: t('تحریر', 'Text'))),
        Text(
            t('کسی کا نام، شناختی کارڈ، فون نمبر یا خفیہ مقدمے کی تفصیل نہ لکھیں۔ قواعد کے خلاف تحریر ایپ ٹیم ہٹا سکتی ہے۔',
                'Do not write anyone\'s name, CNIC, phone or confidential case details. The app team can remove posts that break the rules.'),
            style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
        const SizedBox(height: 12),
        FilledButton(onPressed: busy ? null : save, child: Text(t('شائع کریں', 'Publish'))),
      ]),
    );
  }
}

class PostPage extends StatefulWidget {
  const PostPage({super.key, required this.postId, this.first});
  final String postId;
  final Map<String, dynamic>? first;
  @override
  State<PostPage> createState() => _PostPageState();
}

class _PostPageState extends State<PostPage> {
  Map<String, dynamic>? post;
  List<Map<String, dynamic>> comments = [];
  final input = TextEditingController();
  bool busy = false;

  @override
  void initState() {
    super.initState();
    post = widget.first;
    load();
  }

  Future<void> load() async {
    try {
      final p = await Store.I.postById(widget.postId);
      final c = await Store.I.postComments(widget.postId);
      if (mounted) {
        setState(() {
          post = p ?? post;
          comments = c;
        });
      }
    } catch (e) {
      if (mounted) toast(context, _missing(e));
    }
  }

  Future<void> vote(int v) async {
    final mine = post?['my_vote'];
    await Store.I.vote(widget.postId, mine == v ? null : v);
    load();
  }

  Future<void> comment() async {
    if (input.text.trim().isEmpty) return;
    setState(() => busy = true);
    try {
      await Store.I.addComment(widget.postId, input.text);
      input.clear();
      await load();
    } catch (e) {
      if (mounted) toast(context, _missing(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> report(String kind, String id) async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(t('شکایت کریں', 'Report')),
        content: TextField(controller: reason, decoration: InputDecoration(labelText: t('وجہ', 'Reason'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t('بھیجیں', 'Send'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await Store.I.reportContent(kind, id, reason.text.trim());
      if (mounted) toast(context, t('شکایت ایپ ٹیم کو بھیج دی گئی', 'Reported to the app team'));
    } catch (e) {
      if (mounted) toast(context, _missing(e));
    }
  }

  Future<void> share() async {
    final p = post;
    if (p == null) return;
    final text = '${p['title']}\n\n${postLink(widget.postId)}';
    try {
      await SharePlus.instance.share(ShareParams(text: text, subject: p['title']));
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) toast(context, t('لنک کاپی ہو گیا', 'Link copied'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = post;
    final me = Store.I.currentId;
    final mod = Store.I.can('posts');
    return Scaffold(
      appBar: AppBar(title: Text(p?['kind'] == 'question' ? t('سوال', 'Question') : t('تحریر', 'Article')), actions: [
        IconButton(tooltip: t('شیئر', 'Share'), icon: const Icon(Icons.share), onPressed: share),
        PopupMenuButton<String>(
          onSelected: (a) async {
            if (a == 'report') return report('post', widget.postId);
            if (a == 'delete') {
              await Store.I.deletePost(widget.postId);
              if (context.mounted) Navigator.pop(context);
            }
            if (a == 'hide' || a == 'show') {
              await Store.I.hideContent('post', widget.postId, a == 'hide');
              load();
            }
          },
          itemBuilder: (_) => [
            if (p?['author'] != me) PopupMenuItem(value: 'report', child: Text(t('شکایت کریں', 'Report'))),
            if (p?['author'] == me) PopupMenuItem(value: 'delete', child: Text(t('حذف کریں', 'Delete'))),
            if (mod) PopupMenuItem(value: p?['hidden'] == true ? 'show' : 'hide', child: Text(p?['hidden'] == true ? t('دوبارہ دکھائیں', 'Show again') : t('چھپا دیں', 'Hide'))),
          ],
        ),
      ]),
      body: p == null
          ? const Center(child: CircularProgressIndicator())
          : Column(children: [
              Expanded(
                child: ListView(padding: const EdgeInsets.all(16), children: [
                  Text(p['title'] ?? '', style: Theme.of(context).textTheme.titleLarge),
                  Text(
                      '${p['author_name']}${p['author_role'] == 'lawyer' ? ' (${t('وکیل', 'Lawyer')})' : ''}  ·  ${fieldName(p['field'] ?? 'other')}  ·  ${_date('${p['created_at']}')}',
                      style: TextStyle(color: Colors.grey.shade700)),
                  const SizedBox(height: 12),
                  SelectableText(p['body'] ?? ''),
                  const SizedBox(height: 12),
                  Row(children: [
                    IconButton(
                        icon: Icon(p['my_vote'] == 1 ? Icons.thumb_up : Icons.thumb_up_outlined, color: brand), onPressed: () => vote(1)),
                    Text('${p['likes'] ?? 0}'),
                    const SizedBox(width: 12),
                    IconButton(
                        icon: Icon(p['my_vote'] == -1 ? Icons.thumb_down : Icons.thumb_down_outlined, color: Colors.grey.shade700),
                        onPressed: () => vote(-1)),
                    Text('${p['dislikes'] ?? 0}'),
                    const Spacer(),
                    TextButton.icon(onPressed: share, icon: const Icon(Icons.share), label: Text(t('Facebook / TikTok / WhatsApp پر شیئر', 'Share'))),
                  ]),
                  const Divider(),
                  Text('${t('تبصرے اور جواب', 'Comments and answers')} (${comments.length})',
                      style: const TextStyle(fontWeight: FontWeight.bold, color: brand)),
                  for (final c in comments)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('${c['author_name']}${c['author_role'] == 'lawyer' ? ' (${t('وکیل', 'Lawyer')})' : ''}',
                          style: TextStyle(fontWeight: FontWeight.bold, color: c['hidden'] == true ? Colors.grey : null)),
                      subtitle: Text('${c['body']}\n${_date('${c['created_at']}')}'),
                      trailing: PopupMenuButton<String>(
                        onSelected: (a) async {
                          if (a == 'report') return report('comment', c['id']);
                          if (a == 'delete') await Store.I.deleteComment(c['id']);
                          if (a == 'hide' || a == 'show') await Store.I.hideContent('comment', c['id'], a == 'hide');
                          load();
                        },
                        itemBuilder: (_) => [
                          if (c['author'] != me) PopupMenuItem(value: 'report', child: Text(t('شکایت کریں', 'Report'))),
                          if (c['author'] == me) PopupMenuItem(value: 'delete', child: Text(t('حذف کریں', 'Delete'))),
                          if (mod)
                            PopupMenuItem(
                                value: c['hidden'] == true ? 'show' : 'hide',
                                child: Text(c['hidden'] == true ? t('دوبارہ دکھائیں', 'Show again') : t('چھپا دیں', 'Hide'))),
                        ],
                      ),
                    ),
                ]),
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
                        maxLines: 4,
                        decoration: InputDecoration(hintText: t('تبصرہ یا جواب لکھیں', 'Write a comment or answer')),
                      ),
                    ),
                    IconButton.filled(onPressed: busy ? null : comment, icon: const Icon(Icons.send)),
                  ]),
                ),
              ),
            ]),
    );
  }
}

/// A shared post opened from a link by someone not signed in.
class PublicPostPage extends StatelessWidget {
  const PublicPostPage({super.key, required this.postId, required this.onClose});
  final String postId;
  final VoidCallback onClose;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('کیس ڈائری', 'Case Diary')), actions: [const LangButton()]),
        body: FutureBuilder<Map<String, dynamic>?>(
          future: Store.I.publicPost(postId),
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
            final p = snap.data;
            return ListView(padding: const EdgeInsets.all(16), children: [
              if (p == null)
                Empty(t('یہ پوسٹ موجود نہیں۔', 'This post is not available.'))
              else ...[
                Text(p['title'] ?? '', style: Theme.of(context).textTheme.titleLarge),
                Text('${p['author_name']}  ·  ${_date('${p['created_at']}')}', style: TextStyle(color: Colors.grey.shade700)),
                const SizedBox(height: 12),
                SelectableText(p['body'] ?? ''),
                const SizedBox(height: 12),
                Text('👍 ${p['likes']}   💬 ${p['comments']}'),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: onClose,
                child: Text(t('تبصرہ کرنے یا سوال پوچھنے کے لیے ایپ میں داخل ہوں', 'Sign in to comment or ask a question')),
              ),
            ]);
          },
        ),
      );
}

/// Button for the app bars of lawyer and public homes.
class CommunityButton extends StatelessWidget {
  const CommunityButton({super.key});
  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: t('وکلاء اور قانونی سوال جواب', 'Lawyers and legal Q&A'),
        icon: const Icon(Icons.travel_explore),
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CommunityPage())),
      );
}

