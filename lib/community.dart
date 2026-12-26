import 'dart:async';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'common.dart';
import 'countries.dart';
import 'demo.dart';
import 'models.dart';
import 'scan.dart';
import 'share_card.dart';
import 'status.dart';
import 'share.dart';
import 'social.dart';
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

/// Video links (YouTube, Facebook, TikTok, Instagram) written in a post, for a "Watch video" button.
final _videoLink = RegExp(r'https://(www\.|m\.)?(youtube\.com|youtu\.be|facebook\.com|fb\.watch|tiktok\.com|instagram\.com)/\S+');
List<String> videoLinks(String body) => _videoLink.allMatches(body).map((m) => m[0]!).take(3).toList();

/// Short notice wherever a public user contacts a lawyer: dealings and money are their own responsibility.
class DealingsNotice extends StatelessWidget {
  const DealingsNotice({super.key});
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(vertical: 8),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: Colors.amber.shade100, borderRadius: BorderRadius.circular(8)),
        child: Text(
            t('وکیل سے فیس یا پیسوں کا ہر لین دین آپ کی اپنی ذمہ داری ہے، ایپ اس کی کوئی گارنٹی نہیں دیتی۔ پیسے دینے سے پہلے وکیل کی خود جانچ کریں اور رسید لیں۔',
                'Any fee or money you give a lawyer is your own responsibility; the app gives no guarantee for it. Check the lawyer yourself before paying and get a receipt.'),
            style: const TextStyle(fontSize: 12)),
      );
}

String _date(String iso) => showDate(iso.split('T').first);

/// The community hub: lawyer directory and legal posts / questions.
class CommunityPage extends StatelessWidget {
  const CommunityPage({super.key});
  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 3,
        child: Scaffold(
          appBar: AppBar(
            title: Text(t('وکلاء اور قانونی سوال جواب', 'Lawyers and legal Q&A')),
            bottom: TabBar(
              labelColor: Colors.white,
              unselectedLabelColor: Colors.white70,
              indicatorColor: Colors.white,
              indicatorWeight: 3,
              tabs: [
                Tab(text: t('وکلاء تلاش کریں', 'Find a lawyer')),
                Tab(text: t('پوسٹیں اور سوال', 'Q&A')),
                Tab(text: t('لوگ', 'People')),
              ],
            ),
          ),
          body: const TabBarView(children: [DirectoryTab(), PostsTab(), PeopleTab()]),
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
  final court = TextEditingController();
  String field = '';
  String land = Store.I.country; // '' = every country
  String? barId;
  List<Map<String, dynamic>> bars = [];
  late Future<List<Map<String, dynamic>>> rows = Store.I.directory(countryCode: land);

  @override
  void initState() {
    super.initState();
    Store.I.allBars().then((_) => mounted ? setState(() => bars = Store.I.barsOf(land)) : null).catchError((_) => null);
  }

  Timer? _typing;

  void search() => setState(() => rows = Store.I.directory(
      q: q.text.trim(), field: field, city: city.text.trim(), court: court.text.trim(), barId: barId, countryCode: land));

  /// search a moment after typing stops
  void typed(String _) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 600), () => mounted ? search() : null);
  }

  @override
  void dispose() {
    _typing?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final barItems = land.isEmpty ? <Map<String, dynamic>>[] : bars;
    return ListView(padding: const EdgeInsets.all(12), children: [
      const ExactFindBox(),
      TextField(
        controller: q,
        decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: t('نام، مہارت یا پورا موبائل نمبر', 'Name, expertise or full mobile number')),
        onSubmitted: (_) => search(),
      ),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: DropdownButtonFormField<String>(
            initialValue: land,
            isExpanded: true,
            decoration: InputDecoration(labelText: t('ملک', 'Country')),
            items: [
              DropdownMenuItem(value: '', child: Text(t('سب ملک', 'All countries'))),
              for (final c in sortedCountries()) DropdownMenuItem(value: c.code, child: Text(countryName(c), overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) {
              land = v ?? '';
              barId = null;
              bars = Store.I.barsOf(land);
              search();
            },
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: DropdownButtonFormField<String>(
            initialValue: field,
            isExpanded: true,
            decoration: InputDecoration(labelText: t('شعبہ / کیس کی قسم', 'Field / case type')),
            items: [
              DropdownMenuItem(value: '', child: Text(t('سب', 'All'))),
              for (final k in practiceFields.keys) DropdownMenuItem(value: k, child: Text(fieldName(k), overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) {
              field = v ?? '';
              search();
            },
          ),
        ),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: TextField(
            controller: city,
            decoration: InputDecoration(labelText: t('شہر یا ضلع', 'City or district')),
            onChanged: typed,
            onSubmitted: (_) => search(),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: DropdownButtonFormField<String>(
            key: ValueKey('bar-$land'),
            initialValue: barId ?? '',
            isExpanded: true,
            decoration: InputDecoration(labelText: t('بار کونسل / ایسوسی ایشن', 'Bar council / association')),
            items: [
              DropdownMenuItem(value: '', child: Text(t('سب', 'All'))),
              for (final b in barItems)
                DropdownMenuItem(value: '${b['id']}', child: Text(Store.I.barName(b), overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) {
              barId = (v == null || v.isEmpty) ? null : v;
              search();
            },
          ),
        ),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: TextField(
            controller: court,
            decoration: InputDecoration(labelText: t('عدالت (مثلاً سیشن کورٹ لاہور)', 'Court (e.g. Sessions Court Lahore)')),
            onSubmitted: (_) => search(),
          ),
        ),
        const SizedBox(width: 8),
        IconButton.filled(onPressed: search, icon: const Icon(Icons.search)),
      ]),
      const SizedBox(height: 8),
      FutureBuilder<List<Map<String, dynamic>>>(
        future: rows,
        builder: (context, snap) {
          if (snap.hasError) return Empty(_missing(snap.error!));
          if (!snap.hasData) return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
          final list = snap.data!;
          // AI Team Service (training) accounts sit in their own section, below the real lawyers
          final real = list.where((l) => l['is_demo'] != true).toList();
          final ai = list.where((l) => l['is_demo'] == true).toList();
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (real.isEmpty) Empty(t('کوئی وکیل نہیں ملا۔', 'No lawyer found.')),
            for (final l in real) LawyerCard(l),
            if (ai.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.only(top: 16, bottom: 4),
                child: Text(t('اے آئی ٹیم سروس (تربیتی اکاؤنٹس)', 'AI Team Service (training accounts)'),
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              ),
              Text(t('یہ ایپ ٹیم کے تربیتی اکاؤنٹس ہیں، اصل وکیل نہیں۔', 'These are the app team\'s training accounts, not real lawyers.'),
                  style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
              for (final l in ai) LawyerCard(l),
            ],
          ]);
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

/// The open web page of a lawyer who allowed it (made daily for Google, Facebook and WhatsApp previews).
String lawyerWebPage(String id) => '${webBase}l/$id/';

/// Round profile photo, or the first letter of the name when there is none.
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.path, required this.name, this.radius = 24});
  final String path, name;
  final double radius;
  @override
  Widget build(BuildContext context) {
    final url = serverMode ? Store.I.photoUrl(path) : '';
    final letter = name.trim().isEmpty ? '?' : name.trim().substring(0, 1);
    return CircleAvatar(
      radius: radius,
      backgroundColor: brand.withValues(alpha: 0.12),
      foregroundImage: url.isEmpty ? null : NetworkImage(url),
      child: Text(letter, style: TextStyle(fontSize: radius * 0.8, color: brand, fontWeight: FontWeight.bold)),
    );
  }
}

/// My own photo with buttons to change or remove it (every account).
class MyPhotoEditor extends StatefulWidget {
  const MyPhotoEditor({super.key, this.radius = 36});
  final double radius;
  @override
  State<MyPhotoEditor> createState() => _MyPhotoEditorState();
}

class _MyPhotoEditorState extends State<MyPhotoEditor> {
  bool busy = false;

  Future<void> pick() async {
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 600, maxHeight: 600, imageQuality: 80);
      if (x == null) return;
      final bytes = await x.readAsBytes();
      if (bytes.length > 1024 * 1024) {
        if (mounted) toast(context, t('تصویر 1 MB سے بڑی ہے، کوئی اور تصویر چنیں۔', 'The photo is over 1 MB, pick another.'));
        return;
      }
      setState(() => busy = true);
      final name = x.name.toLowerCase();
      await Store.I.setMyPhoto(bytes, name.endsWith('.png') ? 'png' : (name.endsWith('.webp') ? 'webp' : 'jpg'));
      if (mounted) toast(context, t('تصویر لگ گئی', 'Photo saved'));
    } catch (e) {
      if (mounted) toast(context, _missing(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> remove() async {
    setState(() => busy = true);
    try {
      await Store.I.removeMyPhoto();
    } catch (e) {
      if (mounted) toast(context, _missing(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = Store.I;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => Row(children: [
        Avatar(path: s.myPhoto, name: s.me?.name ?? '', radius: widget.radius),
        const SizedBox(width: 12),
        Expanded(
          child: Wrap(spacing: 8, runSpacing: 4, children: [
            OutlinedButton.icon(
              onPressed: busy ? null : pick,
              icon: busy
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.photo_camera_outlined),
              label: Text(s.myPhoto.isEmpty ? t('تصویر لگائیں', 'Add photo') : t('تصویر بدلیں', 'Change photo')),
            ),
            if (s.myPhoto.isNotEmpty)
              TextButton(onPressed: busy ? null : remove, child: Text(t('تصویر ہٹائیں', 'Remove photo'))),
          ]),
        ),
      ]),
    );
  }
}

class LawyerCard extends StatelessWidget {
  const LawyerCard(this.l, {super.key});
  final Map<String, dynamic> l;
  @override
  Widget build(BuildContext context) {
    final fields = (l['fields'] as List? ?? []).cast<String>();
    final since = l['since'];
    final pinned = (l['pinned'] ?? '').toString();
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => LawyerProfilePage(l: l))),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Avatar(path: l['photo'] ?? '', name: l['name'] ?? '', radius: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(l['name'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                if (l['is_demo'] == true) const DemoBadge(),
                Text([
                  if ((l['bar'] ?? '').toString().isNotEmpty) l['bar'],
                  if ((l['city'] ?? '').toString().isNotEmpty) l['city'],
                  if (since != null) t('$since سے وکالت', 'Practising since $since'),
                ].join('  ·  ')),
                if (pinned.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('📌 $pinned', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: brand)),
                  ),
                if (fields.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Wrap(spacing: 6, runSpacing: 4, children: [for (final f in fields) Tag(fieldName(f))]),
                  ),
                if (l['is_demo'] != true) ...[
                const SizedBox(height: 6),
                Row(children: [
                  Icon(Icons.emoji_events_outlined, size: 18, color: Colors.green.shade700),
                  Text(' ${t('جیتے', 'Won')} ${l['won']}   '),
                  Icon(Icons.remove_circle_outline, size: 18, color: Colors.red.shade700),
                  Text(' ${t('ہارے', 'Lost')} ${l['lost']}'),
                ]),
                ],
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// A lawyer's full page: photo, pinned message, bio, courts, fields, results, and connect / send my case.
class LawyerProfilePage extends StatelessWidget {
  const LawyerProfilePage({super.key, required this.l});
  final Map<String, dynamic> l;

  Future<void> connect(BuildContext context) async {
    final s = Store.I;
    final code = (l['code'] ?? '').toString();
    if (code.isEmpty) return;
    if (s.me?.role == Role.lawyer) return handleShareCode(context, 'lawyer', code);
    if (s.me?.role != Role.client) {
      return toast(context, t('یہ عوام یا وکیل کے اکاؤنٹ سے ہو سکتا ہے۔', 'This works from a public or lawyer account.'));
    }
    final follows = s.myFollows();
    // value: '' = connect only, otherwise the id of my case to send
    final pick = await showDialog<String>(
      context: context,
      builder: (d) {
        String chosen = '';
        return StatefulBuilder(
          builder: (d, set) => AlertDialog(
            title: Text(t('${l['name']} سے رابطہ', 'Connect with ${l['name']}')),
            content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t('آپ کا نام، نمبر اور شناختی کارڈ وکیل کو جائے گا۔ چاہیں تو اپنا ایک مقدمہ بھی ساتھ بھیجیں، وکیل ایک بٹن سے اسے اپنی ڈائری میں لے سکے گا۔',
                    'Your name, number and CNIC go to the lawyer. You can also send one of your cases; the lawyer can add it to their diary with one tap.')),
                const DealingsNotice(),
                const SizedBox(height: 8),
                RadioGroup<String>(
                  groupValue: chosen,
                  onChanged: (v) => set(() => chosen = v ?? ''),
                  child: Column(children: [
                    RadioListTile<String>(value: '', title: Text(t('صرف رابطہ', 'Connect only')), contentPadding: EdgeInsets.zero),
                    for (final f in follows)
                      RadioListTile<String>(
                        value: f.id,
                        contentPadding: EdgeInsets.zero,
                        title: Text(f.title.isNotEmpty ? f.title : '${f.shownNo}/${f.caseYear}'),
                        subtitle: Text([f.courtName, '${f.shownNo}/${f.caseYear}'].where((x) => x.trim().isNotEmpty).join('  ·  ')),
                      ),
                  ]),
                ),
                if (follows.isEmpty)
                  Text(t('مقدمہ بھیجنے کے لیے پہلے "میرے مقدمات" میں اپنا مقدمہ درج کریں۔', 'To send a case, first add it under your cases.'),
                      style: TextStyle(color: Colors.grey.shade700)),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(d), child: Text(t('واپس', 'Back'))),
              FilledButton(onPressed: () => Navigator.pop(d, chosen), child: Text(t('بھیجیں', 'Send'))),
            ],
          ),
        );
      },
    );
    if (pick == null) return;
    try {
      await s.connectLawyer(code, followId: pick.isEmpty ? null : pick);
      if (context.mounted) {
        toast(context, pick.isEmpty ? t('درخواست وکیل کو چلی گئی', 'Request sent to the lawyer') : t('درخواست اور مقدمہ وکیل کو چلے گئے', 'Request and case sent to the lawyer'));
      }
    } catch (e) {
      if (context.mounted) toast(context, _missing(e));
    }
  }

  Future<void> reportPhoto(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(t('غلط تصویر کی شکایت', 'Report this photo')),
        content: Text(t('ایپ ٹیم تصویر دیکھ کر ہٹا سکتی ہے۔', 'The app team will review and can remove it.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t('شکایت بھیجیں', 'Report'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await Store.I.reportContent('photo', l['id'], 'photo');
      if (context.mounted) toast(context, t('شکایت بھیج دی گئی', 'Reported'));
    } catch (e) {
      if (context.mounted) toast(context, _missing(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final fields = (l['fields'] as List? ?? []).cast<String>();
    final courts = (l['courts'] as List? ?? []).cast<String>();
    final since = l['since'];
    final pinned = (l['pinned'] ?? '').toString();
    final bio = (l['bio'] ?? '').toString();
    final phone = (l['phone'] ?? '').toString();
    final mine = l['id'] == Store.I.currentId;
    final hasPhoto = (l['photo'] ?? '').toString().isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: Text(l['name'] ?? ''), actions: [
        if (hasPhoto && !mine)
          PopupMenuButton<String>(
            onSelected: (_) => reportPhoto(context),
            itemBuilder: (_) => [PopupMenuItem(value: 'r', child: Text(t('تصویر کی شکایت', 'Report photo')))],
          ),
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Center(child: Avatar(path: l['photo'] ?? '', name: l['name'] ?? '', radius: 56)),
        const SizedBox(height: 10),
        Center(child: Text(l['name'] ?? '', style: Theme.of(context).textTheme.titleLarge)),
        if (!mine && l['is_demo'] != true && '${l['id'] ?? ''}'.isNotEmpty)
          Padding(padding: const EdgeInsets.only(top: 8), child: PersonActions(userId: '${l['id']}', name: '${l['name'] ?? ''}')),
        if (l['is_demo'] == true)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Center(
              child: Column(children: [
                const DemoBadge(),
                const SizedBox(height: 4),
                Text(t('یہ ٹیم کا اے آئی رہبر اکاؤنٹ ہے۔ اس کا مواد تعلیم اور تربیت کے لیے ہے، کسی خاص مقدمے کے لیے قانونی مشورہ نہیں۔ اپنے مقدمے کے لیے فہرست میں سے کسی وکیل سے رابطہ کریں۔',
                        'This is the team\'s AI guide account. Its content is for education and training, not legal advice for a specific case. For your case, contact a lawyer from the list.'),
                    textAlign: TextAlign.center, style: TextStyle(color: Colors.grey.shade700)),
              ]),
            ),
          ),
        Center(
          child: Text(
            [
              if ((l['bar'] ?? '').toString().isNotEmpty) l['bar'],
              if ((l['city'] ?? '').toString().isNotEmpty) l['city'],
              if (since != null) t('$since سے وکالت', 'Practising since $since'),
            ].join('  ·  '),
            textAlign: TextAlign.center,
          ),
        ),
        if (pinned.isNotEmpty)
          Card(
            color: brand.withValues(alpha: 0.08),
            margin: const EdgeInsets.only(top: 12),
            child: Padding(padding: const EdgeInsets.all(12), child: Text('📌 $pinned', style: const TextStyle(fontWeight: FontWeight.w600))),
          ),
        const SizedBox(height: 12),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(Icons.emoji_events_outlined, color: Colors.green.shade700),
          Text(' ${t('جیتے', 'Won')} ${l['won']}     '),
          Icon(Icons.remove_circle_outline, color: Colors.red.shade700),
          Text(' ${t('ہارے', 'Lost')} ${l['lost']}'),
        ]),
        const SizedBox(height: 12),
        if (!mine && Store.I.me?.role == Role.client) const DealingsNotice(),
        if (!mine)
          Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 6, children: [
            if ((l['code'] ?? '').toString().isNotEmpty && Store.I.me?.role != Role.court)
              FilledButton.icon(
                onPressed: () => connect(context),
                icon: const Icon(Icons.person_add_alt),
                label: Text(Store.I.me?.role == Role.client ? t('رابطہ کریں / مقدمہ بھیجیں', 'Connect / send my case') : t('رابطہ کریں', 'Connect')),
              ),
            if (phone.isNotEmpty) OutlinedButton.icon(onPressed: () => callNumber(phone), icon: const Icon(Icons.call), label: Text(phone)),
          ]),
        if (bio.isNotEmpty) ...[
          const Divider(height: 28),
          Text(t('تعارف', 'About'), style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 4),
          SelectableText(bio),
        ],
        if (fields.isNotEmpty) ...[
          const Divider(height: 28),
          Text(t('شعبے', 'Fields'), style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 4),
          Wrap(spacing: 6, runSpacing: 4, children: [for (final f in fields) Tag(fieldName(f))]),
        ],
        if (courts.isNotEmpty) ...[
          const Divider(height: 28),
          Text(t('عدالتیں جہاں پیش ہوتے ہیں', 'Courts where they appear'), style: Theme.of(context).textTheme.titleSmall),
          for (final c in courts) Text('•  $c'),
        ],
        if ((l['office_address'] ?? '').toString().isNotEmpty || (l['office_photos'] as List? ?? []).isNotEmpty) ...[
          const Divider(height: 28),
          Text(t('دفتر', 'Office'), style: Theme.of(context).textTheme.titleSmall),
          if ((l['office_address'] ?? '').toString().isNotEmpty) Text('📍 ${l['office_address']}'),
          const SizedBox(height: 6),
          OfficePhotos(paths: (l['office_photos'] as List? ?? []).cast<String>()),
        ],
        if ((l['id'] ?? '').toString().isNotEmpty) StatusBox(userId: l['id']),
        const Divider(height: 28),
        Text(
            t('جیت اور ہار صرف وہ مقدمات ہیں جن کا فیصلہ وکیل نے خود اسکین کر کے شمار کروایا۔',
                'Won and lost count only cases whose judgment the lawyer scanned and counted.'),
            style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
      ]),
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
  final pinned = TextEditingController();
  final courts = TextEditingController();
  final fields = <String>{};
  bool listed = true, showPhone = false, web = false, loading = true, busy = false;
  String myId = '', officeAddress = '';
  List<String> officePhotos = [];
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
      web = p['web_listed'] ?? false;
      pinned.text = p['pinned'] ?? '';
      courts.text = (p['courts'] as List? ?? []).cast<String>().join('\n');
      myId = Store.I.currentId ?? '';
      officeAddress = p['office_address'] ?? '';
      officePhotos = (p['office_photos'] as List? ?? []).cast<String>();
    } catch (e) {
      error = _missing(e);
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> save() async {
    setState(() => busy = true);
    try {
      await Store.I.saveMyProfile(
          bio: bio.text.trim(),
          fields: fields.toList(),
          since: int.tryParse(since.text.trim()),
          listed: listed,
          showPhone: showPhone,
          city: city.text.trim(),
          pinned: pinned.text.trim(),
          courts: courts.text.split(RegExp(r'[\n،,]')).map((c) => c.trim()).where((c) => c.isNotEmpty).take(10).toList(),
          web: web);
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
                  const MyPhotoEditor(),
                  const SizedBox(height: 12),
                  TextField(
                    controller: pinned,
                    maxLength: 300,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: t('مستقل پیغام (آپ کے صفحے پر سب سے اوپر)', 'Pinned message (top of your page)'),
                      hintText: t('مثلاً: پہلی مشاورت مفت، دفتر کچہری روڈ', 'e.g. First consultation free, office on Kutchery Road'),
                    ),
                  ),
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
                        decoration: InputDecoration(labelText: t('وکالت کب سے', 'Since (year)')),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: city, decoration: InputDecoration(labelText: t('شہر', 'City')))),
                  ]),
                  const SizedBox(height: 8),
                  TextField(
                    controller: courts,
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText: t('عدالتیں جہاں پیش ہوتے ہیں', 'Courts you appear in'),
                      helperText: t('ہر عدالت نئی لائن میں، زیادہ سے زیادہ 10', 'One per line, up to 10'),
                    ),
                  ),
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
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: web && listed,
                    title: Text(t('میرا صفحہ Google اور Facebook پر بھی دکھائیں', 'Show my page on Google and Facebook too')),
                    subtitle: Text(t('آپ کی تصویر، نام، بار، شہر، شعبے، تعارف اور مستقل پیغام کا کھلا web صفحہ بنے گا جو کوئی بھی دیکھ سکے گا۔ نمبر صرف اوپر والی اجازت ہو تو۔ صفحہ روزانہ ایک بار اپڈیٹ ہوتا ہے۔',
                        'An open web page with your photo, name, bar, city, fields, bio and pinned message that anyone can see. Number only if allowed above. Updated once a day.')),
                    onChanged: listed ? (v) => setState(() => web = v) : null,
                  ),
                  if (web && listed && myId.isNotEmpty)
                    Row(children: [
                      Expanded(child: SelectableText(lawyerWebPage(myId), style: const TextStyle(fontSize: 12))),
                      IconButton(
                        tooltip: t('link کاپی کریں', 'Copy link'),
                        icon: const Icon(Icons.copy),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: lawyerWebPage(myId)));
                          toast(context, t('link کاپی ہو گیا', 'Link copied'));
                        },
                      ),
                    ]),
                  FilledButton(onPressed: busy ? null : save, child: Text(t('محفوظ کریں', 'Save'))),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ShareCardPage())),
                    icon: const Icon(Icons.share),
                    label: Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(t('اپنا تصویری کارڈ Facebook / TikTok / WhatsApp پر شیئر کریں', 'Share my picture card on Facebook / TikTok / WhatsApp'))),
                  ),
                  OfficeEditor(address: officeAddress, photos: officePhotos),
                  StatusBox(userId: myId),
                  const Divider(height: 32),
                  Text('${t('شمار شدہ فیصلے', 'Counted judgments')}: ${t('جیتے', 'won')} $won${t('، ', ', ')}${t('ہارے', 'lost')} ${results.length - won}',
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
  late String kind = Store.I.me?.role == Role.lawyer || Store.I.isDemo ? 'article' : 'question';
  final video = TextEditingController();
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
      final v = video.text.trim();
      if (v.isNotEmpty && videoLinks(v).isEmpty) {
        throw t('ویڈیو لنک YouTube، Facebook، TikTok یا Instagram کا https لنک ہو', 'The video link must be an https YouTube, Facebook, TikTok or Instagram link');
      }
      await Store.I.addPost(kind, field, title.text, v.isEmpty ? body.text : '${body.text.trim()}\n\n🎬 $v');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) toast(context, _missing(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lawyer = Store.I.me?.role == Role.lawyer || Store.I.isDemo;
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
        if (Store.I.isDemo)
          TextField(
            controller: video,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(
                labelText: t('ویڈیو لنک (YouTube، Facebook، TikTok)', 'Video link (YouTube, Facebook, TikTok)'), prefixIcon: const Icon(Icons.smart_display)),
          ),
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
    if (p['author'] == Store.I.currentId && Store.I.me?.role == Role.lawyer) {
      Navigator.push(context, MaterialPageRoute(
          builder: (_) => ShareCardPage(postTitle: '${p['title'] ?? ''}', postBody: '${p['body'] ?? ''}', postId: widget.postId)));
      return;
    }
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
                  for (final v in videoLinks('${p['body'] ?? ''}'))
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: FilledButton.tonalIcon(
                        onPressed: () => launchUrl(Uri.parse(v), mode: LaunchMode.externalApplication),
                        icon: const Icon(Icons.smart_display),
                        label: Text(t('ویڈیو دیکھیں', 'Watch video')),
                      ),
                    ),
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

