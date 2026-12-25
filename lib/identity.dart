import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:crypto/crypto.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';

import 'common.dart';
import 'places.dart' show enDigits;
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
    if (!kIsWeb) {
      // the phone's screen went off: lock at once (Android tells us; see MainActivity)
      const MethodChannel('casediary/screen').setMethodCallHandler((call) async {
        if (call.method == 'screenOff' && on && !locked) {
          locked = true;
          notifyListeners();
        }
      });
    }
  }

  /// Offered once to everyone whose phone has a fingerprint, face or screen lock.
  Future<void> offerOnce(BuildContext context) async {
    final p = Store.I.prefs;
    if (!supported || on || (p.getBool('app_lock_offered') ?? false) || Store.I.me == null) return;
    try {
      if (!await _auth.isDeviceSupported()) return;
    } catch (_) {
      return;
    }
    await p.setBool('app_lock_offered', true);
    if (!context.mounted) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(t('ایپ لاک لگائیں؟', 'Turn on the app lock?')),
        content: Text(t('فون کی سکرین بند ہوتے ہی کیس ڈائری لاک ہو جائے گی، اور فنگر پرنٹ، چہرے یا فون کے PIN سے ہی کھلے گی۔ اس طرح فون کسی اور کے ہاتھ میں ہو تو بھی آپ کے کیس محفوظ رہیں گے۔ پیشی کے الارم اور اطلاعات پھر بھی آتی رہیں گی۔ بعد میں سیٹنگز سے بند یا آن کر سکتے ہیں۔',
            'Case Diary locks as soon as the phone screen goes off, and opens only with your fingerprint, face or phone PIN. So your cases stay safe even if someone else holds the phone. Hearing alarms and notices still come. You can change this later in settings.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('ابھی نہیں', 'Not now'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t('ہاں، لاک لگائیں', 'Yes, turn it on'))),
        ],
      ),
    );
    if (yes == true) await turnOn(true);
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
      subtitle: Text(t('سکرین بند ہوتے ہی ایپ لاک ہو جاتی ہے، کوئی اور آپ کا موبائل کھول کر بھی ایپ نہیں دیکھ سکے گا', 'Locks as soon as the screen goes off; nobody else can open the app on your phone')),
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
  'complaint': ['شکایت', 'Complaint'],
  'contact': ['ٹیم سے رابطہ', 'Contact the team'],
};

/// The only way to reach the app team: no personal name, number or email of the team is shown anywhere.
class TeamContactPage extends StatefulWidget {
  const TeamContactPage({super.key});
  @override
  State<TeamContactPage> createState() => _TeamContactPageState();
}

class _TeamContactPageState extends State<TeamContactPage> {
  late Future<List<Map<String, dynamic>>> mine = Store.I.mySuggestions();

  Future<void> open(String kind) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => SuggestionPage(kind: kind)));
    if (mounted) setState(() => mine = Store.I.mySuggestions());
  }

  @override
  Widget build(BuildContext context) {
    Widget card(String kind, IconData icon, String title, String sub) => Card(
          child: ListTile(leading: Icon(icon, color: brand), title: Text(title), subtitle: Text(sub), onTap: () => open(kind)),
        );
    return Scaffold(
      appBar: AppBar(title: Text(t('کیس ڈائری ٹیم', 'Case Diary team'))),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        card('suggestion', Icons.lightbulb_outline, t('تجویز دیں', 'Give a suggestion'),
            t('ایپ یا اپنے ملک کے عدالتی نظام کے بارے میں', 'About the app or your country\'s court system')),
        card('complaint', Icons.report_outlined, t('شکایت درج کریں', 'Make a complaint'),
            t('کسی خرابی، غلط اکاؤنٹ یا مسئلے کی شکایت', 'A fault, a fake account or any problem')),
        card('contact', Icons.support_agent, t('ٹیم سے رابطہ', 'Contact the team'),
            t('کوئی سوال یا مدد، جواب یہیں آئے گا', 'A question or help; the answer comes here')),
        const SizedBox(height: 12),
        Text(t('میرے پیغامات اور ٹیم کے جواب', 'My messages and the team\'s answers'), style: const TextStyle(fontWeight: FontWeight.bold)),
        FutureBuilder<List<Map<String, dynamic>>>(
          future: mine,
          builder: (context, snap) {
            if (snap.hasError) return Empty(_err(snap.error!));
            if (!snap.hasData) return const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()));
            if (snap.data!.isEmpty) return Empty(t('ابھی کوئی پیغام نہیں۔', 'No messages yet.'));
            return Column(children: [
              for (final m in snap.data!)
                Card(
                  child: ListTile(
                    title: Text(t(suggestionTopics[m['topic']]?[0] ?? '', suggestionTopics[m['topic']]?[1] ?? '')),
                    subtitle: Text('${m['body']}'
                        '${(m['reply'] ?? '').toString().isEmpty ? '\n${t('جواب کا انتظار', 'Waiting for an answer')}' : '\n\n${t('ٹیم', 'Team')}: ${m['reply']}'}'),
                  ),
                ),
            ]);
          },
        ),
      ]),
    );
  }
}

class SuggestionPage extends StatefulWidget {
  const SuggestionPage({super.key, this.kind = 'suggestion'});
  final String kind; // suggestion, complaint, contact
  @override
  State<SuggestionPage> createState() => _SuggestionPageState();
}

class _SuggestionPageState extends State<SuggestionPage> {
  final country = TextEditingController(text: Store.I.country == 'PK' ? 'Pakistan' : Store.I.country);
  final body = TextEditingController();
  late String topic = widget.kind == 'suggestion' ? 'courts' : widget.kind;
  bool busy = false;

  Future<void> send() async {
    if (body.text.trim().length < 5) return;
    setState(() => busy = true);
    try {
      await Store.I.sendSuggestion(country.text.trim(), topic, body.text.trim());
      if (mounted) {
        toast(context, t('شکریہ! آپ کا پیغام ٹیم کو مل گیا', 'Thank you! The team got your message'));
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
        appBar: AppBar(title: Text(t(suggestionTopics[widget.kind]?[0] ?? 'تجویز دیں', suggestionTopics[widget.kind]?[1] ?? 'Give a suggestion'))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          if (widget.kind == 'suggestion') Text(
              t('آپ کے ملک میں عدالت اور وکالت کا نظام کیسا ہے، اور یہ ایپ وہاں کیسے مدد کر سکتی ہے؟ آپ کی تجویز سیدھی ٹیم کو جائے گی۔',
                  'How do courts and law practice work in your country, and how can this app help there? Your suggestion goes straight to the team.'),
              style: TextStyle(color: Colors.grey.shade700)),
          const SizedBox(height: 12),
          TextField(controller: country, decoration: InputDecoration(labelText: t('ملک', 'Country'))),
          const SizedBox(height: 8),
          if (widget.kind == 'suggestion') DropdownButtonFormField<String>(
            initialValue: topic,
            decoration: InputDecoration(labelText: t('موضوع', 'Topic')),
            items: [
              for (final e in suggestionTopics.entries)
                if (e.key != 'complaint' && e.key != 'contact') DropdownMenuItem(value: e.key, child: Text(t(e.value[0], e.value[1]))),
            ],
            onChanged: (v) => topic = v ?? 'other',
          ),
          const SizedBox(height: 8),
          TextField(controller: body, maxLines: 8, maxLength: 4000, decoration: InputDecoration(labelText: t('آپ کا پیغام', 'Your message'))),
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
        appBar: AppBar(title: Text(t('تجاویز، شکایات اور رابطے', 'Suggestions, complaints and contacts'))),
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
                    subtitle: Text('${s['body']}\n— ${s['name']} (${s['role']})  ${s['phone']}  ${s['city'] ?? ''}'
                        '${(s['reply'] ?? '').toString().isEmpty ? '' : '\n${t('جواب', 'Answer')}: ${s['reply']}'}'),
                    isThreeLine: true,
                    onTap: () async {
                      final c = TextEditingController(text: s['reply'] ?? '');
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (d) => AlertDialog(
                          title: Text(t('ٹیم کی طرف سے جواب', 'Answer from the team')),
                          content: TextField(controller: c, maxLines: 5, maxLength: 2000),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('واپس', 'Back'))),
                            FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t('بھیجیں', 'Send'))),
                          ],
                        ),
                      );
                      if (ok != true) return;
                      try {
                        await Store.I.replySuggestion(s['id'], c.text.trim());
                        if (mounted) setState(() => rows = Store.I.suggestionList());
                      } catch (e) {
                        if (context.mounted) toast(context, _err(e));
                      }
                    },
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


// ---------------- confirm it is the owner (before sending a case file or deleting a case) ----------------

String _pinHash(String pin) => sha256.convert(utf8.encode('casediary-pin:${Store.I.me?.id ?? ''}:$pin')).toString();

/// Fingerprint, face or the phone's own screen lock. A phone with none of these gets a short app PIN instead
/// (made the first time; signing out and in again resets a forgotten one), so nobody is locked out of their cases.
Future<bool> confirmOwner(BuildContext context, String reason) async {
  if (kIsWeb) return true;
  final auth = LocalAuthentication();
  var deviceLock = false;
  try {
    deviceLock = await auth.isDeviceSupported();
  } catch (_) {}
  if (deviceLock) {
    try {
      return await auth.authenticate(localizedReason: reason);
    } catch (_) {
      // no fingerprint and no screen lock set up after all: use the app PIN below
    }
  }
  if (!context.mounted) return false;
  return _askPin(context, reason);
}

Future<bool> _askPin(BuildContext context, String reason) async {
  final saved = Store.I.prefs.getString('case_pin') ?? '';
  final a = TextEditingController(), b = TextEditingController();
  String err = '';
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (d) => StatefulBuilder(
      builder: (d, set) => AlertDialog(
        title: Text(saved.isEmpty ? t('چھوٹا PIN بنائیں', 'Make a short PIN') : t('اپنا PIN لکھیں', 'Enter your PIN')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(reason),
          if (saved.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(t('اس فون میں فنگر پرنٹ یا سکرین لاک نہیں لگا، اس لیے 4 سے 6 ہندسوں کا PIN بنا لیں۔',
                  'This phone has no fingerprint or screen lock, so make a PIN of 4 to 6 digits.'), style: const TextStyle(fontSize: 12)),
            ),
          TextField(controller: a, autofocus: true, obscureText: true, keyboardType: TextInputType.number, maxLength: 6,
              decoration: InputDecoration(labelText: 'PIN')),
          if (saved.isEmpty)
            TextField(controller: b, obscureText: true, keyboardType: TextInputType.number, maxLength: 6,
                decoration: InputDecoration(labelText: t('دوبارہ PIN', 'PIN again'))),
          if (err.isNotEmpty) Text(err, style: TextStyle(color: Colors.red.shade700)),
          if (saved.isNotEmpty)
            Text(t('PIN بھول گئے؟ اکاؤنٹ سے لاگ آؤٹ کر کے دوبارہ لاگ ان کریں، نیا PIN بن جائے گا۔',
                'Forgot the PIN? Sign out and sign in again, then make a new one.'), style: const TextStyle(fontSize: 12)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('واپس', 'Back'))),
          FilledButton(
            onPressed: () async {
              final p = enDigits(a.text.trim());
              if (!RegExp(r'^\d{4,6}$').hasMatch(p)) return set(() => err = t('4 سے 6 ہندسے', '4 to 6 digits'));
              if (saved.isEmpty) {
                if (p != enDigits(b.text.trim())) return set(() => err = t('دونوں PIN ایک جیسے نہیں', 'The two PINs differ'));
                await Store.I.prefs.setString('case_pin', _pinHash(p));
                if (d.mounted) Navigator.pop(d, true);
                return;
              }
              if (_pinHash(p) != saved) return set(() => err = t('PIN غلط ہے', 'Wrong PIN'));
              Navigator.pop(d, true);
            },
            child: Text(t('ٹھیک ہے', 'OK')),
          ),
        ],
      ),
    ),
  );
  return ok == true;
}
