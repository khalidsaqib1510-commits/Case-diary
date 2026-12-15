import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';

import 'common.dart';
import 'store.dart';

String _err(Object e) {
  final m = '$e';
  if (m.contains('id_docs_of') || m.contains('suggestion') || m.contains('PGRST202') || m.contains('Bucket not found')) {
    return t('server پر phase18-identity.sql چلانا باقی ہے', 'Run phase18-identity.sql on the server first');
  }
  return m;
}

// ---------------- app lock: fingerprint, face or the phone's own PIN / pattern ----------------

class AppLock extends ChangeNotifier with WidgetsBindingObserver {
  AppLock._();
  static final I = AppLock._();
  final _auth = LocalAuthentication();
  bool locked = false;
  DateTime? _away;

  bool get supported => !kIsWeb;
  bool get on => supported && (Store.I.prefs.getBool('app_lock') ?? false);

  void init() {
    WidgetsBinding.instance.addObserver(this);
    locked = on;
  }

  Future<bool> turnOn(bool v) async {
    if (v) {
      final ok = await _check(t('ایپ لاک آن کرنے کے لیے تصدیق کریں', 'Confirm to turn on the app lock'));
      if (!ok) return false;
    }
    await Store.I.prefs.setBool('app_lock', v);
    notifyListeners();
    return true;
  }

  Future<bool> _check(String reason) async {
    try {
      if (!await _auth.isDeviceSupported()) return false;
      return await _auth.authenticate(localizedReason: reason);
    } catch (_) {
      return false;
    }
  }

  Future<void> unlock() async {
    if (await _check(t('کیس ڈائری کھولنے کے لیے تصدیق کریں', 'Confirm to open Case Diary'))) {
      locked = false;
      notifyListeners();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!on) return;
    if (state == AppLifecycleState.paused) _away = DateTime.now();
    // lock again after 1 minute away
    if (state == AppLifecycleState.resumed && _away != null && DateTime.now().difference(_away!).inSeconds > 60) {
      locked = true;
      _away = null;
      notifyListeners();
    }
  }
}

/// Covers the app with a lock screen while the app lock is on and not yet passed.
class AppLockGate extends StatelessWidget {
  const AppLockGate({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: AppLock.I,
        builder: (context, _) {
          if (!AppLock.I.locked || Store.I.me == null) return child;
          return Scaffold(
            body: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.lock_outline, size: 64, color: brand),
                const SizedBox(height: 12),
                Text(t('کیس ڈائری لاک ہے', 'Case Diary is locked'), style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: AppLock.I.unlock,
                  icon: const Icon(Icons.fingerprint),
                  label: Text(t('فنگر پرنٹ یا فون کے PIN سے کھولیں', 'Open with fingerprint or phone PIN')),
                ),
              ]),
            ),
          );
        },
      );
}

class AppLockTile extends StatefulWidget {
  const AppLockTile({super.key});
  @override
  State<AppLockTile> createState() => _AppLockTileState();
}

class _AppLockTileState extends State<AppLockTile> {
  @override
  Widget build(BuildContext context) {
    if (!AppLock.I.supported) return const SizedBox.shrink();
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      secondary: const Icon(Icons.fingerprint),
      value: AppLock.I.on,
      title: Text(t('ایپ لاک (فنگر پرنٹ یا فون کا PIN)', 'App lock (fingerprint or phone PIN)')),
      subtitle: Text(t('کوئی اور آپ کا موبائل کھول کر بھی ایپ نہیں دیکھ سکے گا', 'Nobody else can open the app on your phone')),
      onChanged: (v) async {
        final ok = await AppLock.I.turnOn(v);
        if (!ok && context.mounted) {
          toast(context, t('اس فون پر فنگر پرنٹ یا اسکرین لاک نہیں لگا، پہلے فون کی سیٹنگ میں لگائیں', 'This phone has no fingerprint or screen lock; set one in phone settings first'));
        }
        if (mounted) setState(() {});
      },
    );
  }
}

// ---------------- ID card copies ----------------

class IdDocsPage extends StatefulWidget {
  const IdDocsPage({super.key, this.userId});
  /// another person's documents (app team); null = my own
  final String? userId;
  @override
  State<IdDocsPage> createState() => _IdDocsPageState();
}

class _IdDocsPageState extends State<IdDocsPage> {
  String front = '', back = '';
  bool loading = true, busy = false;
  String? error;
  bool get mine => widget.userId == null;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final d = mine ? await Store.I.myIdDocs() : await Store.I.idDocsOf(widget.userId!);
      front = d?['front'] ?? '';
      back = d?['back'] ?? '';
    } catch (e) {
      error = _err(e);
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> add(String side, ImageSource src) async {
    try {
      final x = await ImagePicker().pickImage(source: src, maxWidth: 1600, maxHeight: 1600, imageQuality: 80);
      if (x == null) return;
      setState(() => busy = true);
      final path = await Store.I.uploadIdDoc(await x.readAsBytes(), side);
      final old = side == 'front' ? front : back;
      if (side == 'front') {
        front = path;
      } else {
        back = path;
      }
      await Store.I.setIdDocs(front, back);
      if (old.isNotEmpty) await Store.I.deleteIdDoc(old);
    } catch (e) {
      if (mounted) toast(context, _err(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> remove(String side) async {
    setState(() => busy = true);
    try {
      final old = side == 'front' ? front : back;
      if (side == 'front') {
        front = '';
      } else {
        back = '';
      }
      await Store.I.setIdDocs(front, back);
      await Store.I.deleteIdDoc(old);
    } catch (e) {
      if (mounted) toast(context, _err(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget side(String label, String key, String path) => Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            if (path.isNotEmpty)
              FutureBuilder<String>(
                future: Store.I.idDocUrl(path),
                builder: (context, snap) => snap.hasData
                    ? ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.network(snap.data!, height: 180, fit: BoxFit.contain))
                    : const SizedBox(height: 60, child: Center(child: CircularProgressIndicator())),
              )
            else
              Text(t('ابھی نہیں لگائی', 'Not added yet'), style: TextStyle(color: Colors.grey.shade700)),
            if (mine)
              Wrap(spacing: 8, children: [
                if (!kIsWeb)
                  OutlinedButton.icon(
                    onPressed: busy ? null : () => add(key, ImageSource.camera),
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: Text(t('تصویر کھینچیں', 'Take photo')),
                  ),
                OutlinedButton.icon(
                  onPressed: busy ? null : () => add(key, ImageSource.gallery),
                  icon: const Icon(Icons.photo_outlined),
                  label: Text(t('گیلری سے', 'From gallery')),
                ),
                if (path.isNotEmpty) TextButton(onPressed: busy ? null : () => remove(key), child: Text(t('ہٹائیں', 'Remove'))),
              ]),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('شناختی کارڈ کی کاپی', 'ID card copy'))),
        body: loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.all(16), children: [
                if (error != null) Text(error!, style: const TextStyle(color: Colors.red)),
                if (mine)
                  Text(
                      t('آپ کے شناختی کارڈ کی تصویریں ایک محفوظ (private) جگہ پر رکھی جاتی ہیں جو صرف آپ اور ایپ ٹیم دیکھ سکتی ہے، تاکہ بعد میں اکاؤنٹ کی تصدیق ہو سکے۔ آپ انہیں کسی بھی وقت ہٹا سکتے ہیں۔',
                          'Your ID card photos are kept in a private place that only you and the app team can open, for verifying your account later. You can remove them any time.'),
                      style: TextStyle(color: Colors.grey.shade700)),
                const SizedBox(height: 8),
                side(t('سامنے کی طرف', 'Front side'), 'front', front),
                side(t('پیچھے کی طرف', 'Back side'), 'back', back),
                if (busy) const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator())),
              ]),
      );
}

// ---------------- suggestions for each country ----------------

const suggestionTopics = {
  'courts': ['عدالتی نظام', 'Court system'],
  'features': ['نئی سہولت', 'New feature'],
  'law': ['قانونی طریقہ کار', 'Legal procedure'],
  'other': ['دیگر', 'Other'],
};

class SuggestionPage extends StatefulWidget {
  const SuggestionPage({super.key});
  @override
  State<SuggestionPage> createState() => _SuggestionPageState();
}

class _SuggestionPageState extends State<SuggestionPage> {
  final country = TextEditingController(text: Store.I.country == 'PK' ? 'Pakistan' : Store.I.country);
  final body = TextEditingController();
  String topic = 'courts';
  bool busy = false;

  Future<void> send() async {
    if (body.text.trim().length < 5) return;
    setState(() => busy = true);
    try {
      await Store.I.sendSuggestion(country.text.trim(), topic, body.text.trim());
      if (mounted) {
        toast(context, t('شکریہ! آپ کی تجویز ٹیم کو مل گئی', 'Thank you! The team got your suggestion'));
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) toast(context, _err(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('اپنے ملک کے لیے تجویز دیں', 'Suggest for your country'))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Text(
              t('آپ کے ملک میں عدالت اور وکالت کا نظام کیسا ہے، اور یہ ایپ وہاں کیسے مدد کر سکتی ہے؟ آپ کی تجویز سیدھی ٹیم کو جائے گی۔',
                  'How do courts and law practice work in your country, and how can this app help there? Your suggestion goes straight to the team.'),
              style: TextStyle(color: Colors.grey.shade700)),
          const SizedBox(height: 12),
          TextField(controller: country, decoration: InputDecoration(labelText: t('ملک', 'Country'))),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: topic,
            decoration: InputDecoration(labelText: t('موضوع', 'Topic')),
            items: [for (final e in suggestionTopics.entries) DropdownMenuItem(value: e.key, child: Text(t(e.value[0], e.value[1])))],
            onChanged: (v) => topic = v ?? 'other',
          ),
          const SizedBox(height: 8),
          TextField(controller: body, maxLines: 8, maxLength: 4000, decoration: InputDecoration(labelText: t('آپ کی تجویز', 'Your suggestion'))),
          FilledButton(onPressed: busy ? null : send, child: Text(t('بھیجیں', 'Send'))),
        ]),
      );
}

class SuggestionsAdminPage extends StatefulWidget {
  const SuggestionsAdminPage({super.key});
  @override
  State<SuggestionsAdminPage> createState() => _SuggestionsAdminPageState();
}

class _SuggestionsAdminPageState extends State<SuggestionsAdminPage> {
  late Future<List<Map<String, dynamic>>> rows = Store.I.suggestionList();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('ملکوں سے تجاویز', 'Suggestions from countries'))),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: rows,
          builder: (context, snap) {
            if (snap.hasError) return Empty(_err(snap.error!));
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            if (snap.data!.isEmpty) return Empty(t('ابھی کوئی تجویز نہیں آئی۔', 'No suggestions yet.'));
            return ListView(padding: const EdgeInsets.all(12), children: [
              for (final s in snap.data!)
                Card(
                  child: ListTile(
                    title: Text('${s['country']}  ·  ${t(suggestionTopics[s['topic']]?[0] ?? '', suggestionTopics[s['topic']]?[1] ?? '')}'),
                    subtitle: Text('${s['body']}\n— ${s['name']} (${s['role']})  ${s['phone']}  ${s['city'] ?? ''}'),
                    isThreeLine: true,
                    trailing: PopupMenuButton<String>(
                      initialValue: s['status'],
                      onSelected: (v) async {
                        await Store.I.setSuggestionStatus(s['id'], v);
                        setState(() => rows = Store.I.suggestionList());
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(value: 'read', child: Text(t('پڑھ لی', 'Read'))),
                        PopupMenuItem(value: 'planned', child: Text(t('منصوبے میں', 'Planned'))),
                        PopupMenuItem(value: 'done', child: Text(t('ہو گئی', 'Done'))),
                      ],
                      child: Chip(label: Text('${s['status']}')),
                    ),
                  ),
                ),
            ]);
          },
        ),
      );
}
