import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FunctionException;

import 'common.dart';
import 'store.dart';

/// The five classes of AI Team Service accounts and their sub-classes (Irfan, Dec 19 2026).
const aiClasses = {
  'lawyer': ['وکیل', 'Lawyer'],
  'public': ['عوام', 'Public'],
  'judge': ['جج', 'Judge'],
  'staff': ['عدالتی عملہ', 'Court staff'],
  'clerk': ['منشی / کلرک', 'Clerk'],
};

const aiSubs = {
  'lawyer': {
    'civil': ['دیوانی', 'Civil'], 'criminal': ['فوجداری', 'Criminal'], 'family': ['عائلی (فیملی)', 'Family'],
    'property': ['جائیداد', 'Property'], 'revenue': ['ریونیو', 'Revenue'], 'rent': ['کرایہ داری', 'Rent'],
    'banking': ['بینکنگ', 'Banking'], 'tax': ['ٹیکس', 'Tax'], 'labour': ['لیبر', 'Labour'], 'service': ['سروس', 'Service'],
    'constitutional': ['آئینی (رٹ)', 'Constitutional (writ)'], 'corporate': ['کارپوریٹ', 'Corporate'], 'cyber': ['سائبر', 'Cyber'],
    'bar_president': ['بار کونسل رہبر', 'Bar council guide'],
  },
  'public': {
    'civil': ['دیوانی کیس والا', 'Civil case'], 'criminal': ['فوجداری کیس والا', 'Criminal case'],
    'family': ['فیملی کیس والا', 'Family case'], 'property': ['جائیداد کیس والا', 'Property case'],
    'rent': ['کرایہ داری کیس والا', 'Rent case'], 'labour': ['لیبر کیس والا', 'Labour case'], 'general': ['عام رہبر', 'General guide'],
  },
  'judge': {
    'civil_judge': ['سول جج', 'Civil judge'], 'senior_civil_judge': ['سینئر سول جج', 'Senior civil judge'],
    'family_judge': ['فیملی جج', 'Family judge'], 'sessions_judge': ['سیشن جج', 'Sessions judge'],
    'addl_sessions_judge': ['ایڈیشنل سیشن جج', 'Additional sessions judge'], 'magistrate': ['مجسٹریٹ', 'Magistrate'],
    'high_court': ['ہائی کورٹ جج', 'High Court judge'],
  },
  'staff': {
    'reader': ['ریڈر', 'Reader'], 'ahlmad': ['اہلمد', 'Ahlmad'], 'stenographer': ['سٹینو', 'Stenographer'],
    'naib_qasid': ['نائب قاصد', 'Naib qasid'],
  },
  'clerk': {'civil': ['دیوانی منشی', 'Civil clerk'], 'criminal': ['فوجداری منشی', 'Criminal clerk'], 'general': ['عام منشی', 'General clerk']},
};

String aiClassName(String c) => t(aiClasses[c]?[0] ?? c, aiClasses[c]?[1] ?? c);
String aiSubName(String c, String s) => t(aiSubs[c]?[s]?[0] ?? s, aiSubs[c]?[s]?[1] ?? s);

String _err(Object e) {
  final m = e is FunctionException ? '${e.details ?? e.reasonPhrase ?? e}' : e is AuthError ? t(e.ur, e.en) : '$e';
  if (m.contains('demo_list') || m.contains('ai_account') || m.contains('PGRST202') || m.contains('phase38')) {
    return t('server پر phase38-ai-accounts.sql چلانا باقی ہے', 'Run phase38-ai-accounts.sql on the server first');
  }
  if (m.contains('NOT_FOUND') || m.contains('404')) {
    return t('server پر ai-account function ابھی نہیں پہنچا، چند منٹ بعد دوبارہ کوشش کریں', 'The ai-account server function is not there yet, try again in a few minutes');
  }
  return m;
}

/// AI Team Service: the team's own training accounts, in a folder of their own, apart from every real account.
/// The owner makes new ones (name, class, sub-class, voice) and locks their persona; the owner and team members
/// with the 'ai' permission open them to post and delete content.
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

  Future<void> form({Map<String, dynamic>? d}) async {
    final res = await Navigator.push<Map<String, String>>(context, MaterialPageRoute(builder: (_) => AiAccountForm(edit: d)));
    if (res == null) return;
    if (d == null) {
      await run(() => Store.I.aiMake(name: res['name']!, cls: res['class']!, sub: res['sub']!, voice: res['voice']!),
          t('نیا AI اکاؤنٹ بن گیا', 'New AI account made'));
    } else {
      await run(() => Store.I.aiEdit(d['user_id'], name: res['name'], sub: res['sub'], voice: res['voice']), t('محفوظ ہو گیا', 'Saved'));
    }
  }

  Widget card(Map<String, dynamic> d) {
    final owner = Store.I.isOwner;
    final locked = d['locked'] == true;
    final cls = '${d['ai_class'] ?? ''}';
    final photo = Store.I.photoUrl('${d['photo'] ?? ''}');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            CircleAvatar(
                backgroundImage: photo.isEmpty ? null : NetworkImage(photo), child: photo.isEmpty ? const Icon(Icons.smart_toy_outlined) : null),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${d['name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                Text('${aiClassName(cls)} › ${aiSubName(cls, '${d['ai_sub'] ?? ''}')}'),
                if ('${d['ai_voice'] ?? ''}'.isNotEmpty) Text('${t('آواز', 'Voice')}: ${d['ai_voice']}', style: TextStyle(color: Colors.grey.shade700)),
              ]),
            ),
            Icon(locked ? Icons.lock : Icons.lock_open, color: locked ? Colors.green.shade700 : Colors.orange.shade800),
          ]),
          const SizedBox(height: 4),
          Text(
              locked
                  ? t('پروفائل لاک ہے: نام، شکل، آواز اور فیلڈ نہیں بدلیں گے۔ نئی پوسٹ اور ویڈیو لگ سکتی ہیں۔',
                      'Profile locked: name, face, voice and field stay. New posts and videos can be added.')
                  : t('پروفائل ابھی کھلا ہے: اکاؤنٹ کھول کر تصویر لگائیں، پھر لاک کر دیں۔', 'Profile still open: open the account, add the photo, then lock it.'),
              style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
          Wrap(spacing: 8, children: [
            FilledButton.tonalIcon(
                onPressed: busy ? null : () => open(d), icon: const Icon(Icons.login), label: Text(t('کھولیں اور مواد لگائیں', 'Open and add content'))),
            if (owner && !locked)
              TextButton.icon(onPressed: busy ? null : () => form(d: d), icon: const Icon(Icons.edit), label: Text(t('بدلیں', 'Edit'))),
            if (owner)
              TextButton.icon(
                onPressed: busy
                    ? null
                    : () => run(() => Store.I.aiEdit(d['user_id'], locked: !locked),
                        locked ? t('پروفائل کھل گئی', 'Profile unlocked') : t('پروفائل لاک ہو گئی', 'Profile locked')),
                icon: Icon(locked ? Icons.lock_open : Icons.lock),
                label: Text(locked ? t('لاک کھولیں', 'Unlock') : t('لاک کریں', 'Lock')),
              ),
          ]),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('AI Team Service اکاؤنٹس', 'AI Team Service accounts'))),
        floatingActionButton: Store.I.isOwner
            ? FloatingActionButton.extended(
                onPressed: busy ? null : () => form(), icon: const Icon(Icons.person_add), label: Text(t('نیا AI اکاؤنٹ', 'New AI account')))
            : null,
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: rows,
          builder: (context, snap) {
            final list = snap.data ?? [];
            return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 96), children: [
              Text(
                  t('یہ ٹیم کے اپنے تربیتی اکاؤنٹ ہیں، اصل وکیلوں، عوام، ججوں اور عملے کی فہرستوں اور گنتی سے بالکل الگ۔ ہر اکاؤنٹ میں اپنی قسم کے سارے اصل فیچر ہیں تاکہ ٹیم ہر فیچر خود چیک کر سکے۔ نیا اکاؤنٹ صرف مالک بنا سکتا ہے، اس پر شناختی کارڈ، لائسنس یا captcha کی شرط نہیں۔ "کھولیں" سے اکاؤنٹ کھلتا ہے، وہاں پوسٹ یا ویڈیو لنک لگائیں یا ہٹائیں، اور اوپر کی پیلی پٹی سے واپس آئیں۔',
                      'The team\'s own training accounts, kept apart from every real lawyer, public, judge and staff list and count. Each has all real features of its type so the team can check every feature. Only the owner makes new ones, with no ID card, licence or captcha. "Open" signs into the account: add or delete posts and video links there, and come back with the yellow strip at the top.'),
                  style: TextStyle(color: Colors.grey.shade700)),
              const SizedBox(height: 12),
              if (snap.hasError) Text(_err(snap.error!), style: const TextStyle(color: Colors.red)),
              if (!snap.hasData && !snap.hasError) const Center(child: CircularProgressIndicator()),
              if (snap.hasData && list.isEmpty) Empty(t('ابھی کوئی AI اکاؤنٹ نہیں۔', 'No AI accounts yet.')),
              for (final c in aiClasses.keys)
                if (list.any((d) => d['ai_class'] == c)) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 12, bottom: 4),
                    child: Text('${aiClassName(c)} (${list.where((d) => d['ai_class'] == c).length})',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
                  ),
                  for (final d in list.where((d) => d['ai_class'] == c)) card(d),
                ],
              for (final d in list.where((d) => !aiClasses.containsKey(d['ai_class']))) card(d),
              if (list.any((d) => '${d['label']}'.length < 10) && Store.I.isOwner) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: busy ? null : () => run(Store.I.seedDemo, t('مثالی ڈیٹا نئے سرے سے بھر دیا گیا', 'Example data refilled')),
                  icon: const Icon(Icons.refresh),
                  label: Text(t('پہلے پانچ اکاؤنٹس کا مثالی ڈیٹا نئے سرے سے بھریں', 'Refill example data of the first five accounts')),
                ),
              ],
              if (busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
            ]);
          },
        ),
      );
}

/// New AI account (or edit of one that is not locked): name, class, sub-class, voice.
class AiAccountForm extends StatefulWidget {
  const AiAccountForm({super.key, this.edit});
  final Map<String, dynamic>? edit;
  @override
  State<AiAccountForm> createState() => _AiAccountFormState();
}

class _AiAccountFormState extends State<AiAccountForm> {
  late final name = TextEditingController(text: '${widget.edit?['name'] ?? ''}');
  late final voice = TextEditingController(text: '${widget.edit?['ai_voice'] ?? ''}');
  late String cls = aiClasses.containsKey(widget.edit?['ai_class']) ? widget.edit!['ai_class'] : 'lawyer';
  late String sub = '${widget.edit?['ai_sub'] ?? ''}';

  @override
  Widget build(BuildContext context) {
    final subs = aiSubs[cls]!;
    if (!subs.containsKey(sub)) sub = subs.keys.first;
    final editing = widget.edit != null;
    return Scaffold(
      appBar: AppBar(title: Text(editing ? t('AI اکاؤنٹ بدلیں', 'Edit AI account') : t('نیا AI اکاؤنٹ', 'New AI account'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(controller: name, decoration: InputDecoration(labelText: t('کردار کا نام (انسانی نام)', 'Character name (a human name)'))),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: cls,
          decoration: InputDecoration(labelText: t('کلاس', 'Class')),
          items: [for (final c in aiClasses.keys) DropdownMenuItem(value: c, child: Text(aiClassName(c)))],
          onChanged: editing ? null : (v) => setState(() => cls = v ?? cls),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          key: ValueKey(cls),
          initialValue: sub,
          decoration: InputDecoration(labelText: t('سب کلاس / فیلڈ', 'Sub-class / field')),
          items: [for (final s in subs.keys) DropdownMenuItem(value: s, child: Text(aiSubName(cls, s)))],
          onChanged: (v) => setState(() => sub = v ?? sub),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: voice,
          decoration: InputDecoration(
              labelText: t('آواز (نام یا تفصیل، ویڈیو میں یہی آواز رہے گی)', 'Voice (name or description, kept the same in every video)'),
              hintText: 'ur-PK-AsadNeural'),
        ),
        const SizedBox(height: 8),
        Text(
            t('اکاؤنٹ بننے کے بعد اسے کھول کر شکل (تصویر) لگائیں، پھر یہاں لاک کر دیں۔ لاک کے بعد نام، شکل، آواز اور فیلڈ نہیں بدلیں گے۔',
                'After it is made, open it and add the face (photo), then lock it here. Once locked, name, face, voice and field stay the same.'),
            style: TextStyle(color: Colors.grey.shade700)),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () {
            if (name.text.trim().length < 3) return toast(context, t('نام لکھیں', 'Write a name'));
            Navigator.pop(context, {'name': name.text.trim(), 'class': cls, 'sub': sub, 'voice': voice.text.trim()});
          },
          child: Text(editing ? t('محفوظ کریں', 'Save') : t('اکاؤنٹ بنائیں', 'Make account')),
        ),
      ]),
    );
  }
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
