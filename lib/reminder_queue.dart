import 'dart:async';

import 'package:flutter_phone_direct_caller/flutter_phone_direct_caller.dart';
import 'package:material_ui/material_ui.dart';

import 'alarms.dart';
import 'common.dart';
import 'models.dart';
import 'store.dart';

/// Reminders sent from the lawyer's own phone, for places where the server's call/SMS service is not
/// available. Every day the app lists the clients whose hearing is in 1 or 2 days (per the reminder
/// setting). The lawyer presses Start once; the app opens WhatsApp, SMS or the dialer for the first client
/// with the message ready, and when the lawyer comes back it moves on to the next by itself until the list
/// is done. Android and WhatsApp do not let an app send by itself, so each send is one tap in that app.
/// Until the list is done, the phone reminds the lawyer at the chosen time and then every hour.

class QueueItem {
  QueueItem(this.c, this.day, {String? name, String? phone})
      : name = name ?? c.clientName,
        phone = phone ?? c.clientPhone;
  final CaseRec c;
  final String day, name, phone;
  // the main client keeps the old key, so reminders already marked done stay done
  String get key => phone == c.clientPhone ? '${c.id}|$day' : '${c.id}|$day|$phone';
}

String _addDays(int n) {
  final d = DateTime.now().add(Duration(days: n));
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

/// Cases whose clients should be reminded on [onDay] (default today).
List<QueueItem> queueFor({int offset = 0}) {
  final s = Store.I;
  if (s.me?.role != Role.lawyer) return [];
  final before = switch (s.remindDays) { 1 => [1], 2 => [2], _ => [2, 1] };
  final days = {for (final b in before) _addDays(offset + b)};
  return [
    for (final c in s.myCases())
      if (!c.closed && days.contains(c.next))
        for (final k in c.allClients)
          if (k.phone.trim().isNotEmpty) QueueItem(c, c.next, name: k.name, phone: k.phone),
  ];
}

Set<String> _done() => (Store.I.prefs.getStringList('rq_done') ?? []).toSet();

bool isDone(QueueItem i) => _done().contains(i.key);

Future<void> markDone(QueueItem i) async {
  final keep = _done().where((k) => k.split('|').last.compareTo(today()) >= 0).toSet()..add(i.key);
  await Store.I.prefs.setStringList('rq_done', keep.toList());
}

int pendingToday() => queueFor().where((i) => !isDone(i)).length;

/// Time of the daily reminder ("HH:mm"), the weekdays it is on (1 = Monday), and hourly repeat.
String get queueTime => Store.I.prefs.getString('rq_time') ?? '10:00';
Set<int> get queueDays => (Store.I.prefs.getStringList('rq_days') ?? ['1', '2', '3', '4', '5', '6', '7']).map(int.parse).toSet();
bool get queueHourly => Store.I.prefs.getBool('rq_hourly') ?? true;
bool get queueOn => Store.I.prefs.getBool('rq_on') ?? true;

String _plainDate(String d) {
  final p = d.split('-');
  return p.length == 3 ? '${p[2]}-${p[1]}-${p[0]}' : d;
}

String queueMessage(QueueItem i) {
  final me = Store.I.me;
  final c = i.c;
  final court = c.courtName.isNotEmpty ? c.courtName : courtName(c.courtType);
  final title = c.title.isNotEmpty ? c.title : '${c.caseNo}/${c.caseYear}';
  return Store.I.en
      ? 'Assalam o Alaikum ${i.name}. Your case "$title" is fixed for hearing on ${_plainDate(i.day)} in $court. Please be on time. ${me?.name ?? ''}, Advocate'
      : 'السلام علیکم ${i.name}۔ آپ کے مقدمہ "$title" کی پیشی ${_plainDate(i.day)} کو $court میں ہے۔ براہ کرم وقت پر پہنچیں۔ ${me?.name ?? ''}، ایڈووکیٹ';
}

class ReminderQueuePage extends StatefulWidget {
  const ReminderQueuePage({super.key});
  @override
  State<ReminderQueuePage> createState() => _ReminderQueuePageState();
}

class _ReminderQueuePageState extends State<ReminderQueuePage> with WidgetsBindingObserver {
  String channel = 'whatsapp';
  QueueItem? current; // the one opened in WhatsApp / SMS / dialer
  bool wentAway = false;
  bool running = false;
  Timer? next;
  int countdown = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    channel = Store.I.prefs.getString('rq_channel') ?? 'whatsapp';
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    next?.cancel();
    super.dispose();
  }

  List<QueueItem> get pending => queueFor().where((i) => !isDone(i)).toList();

  void send(QueueItem i) {
    current = i;
    wentAway = false;
    final phone = i.phone;
    switch (channel) {
      case 'sms':
        smsTo(phone, queueMessage(i));
      case 'call':
        // direct call (the lawyer allowed calls once); falls back to the dialer
        FlutterPhoneDirectCaller.callNumber(dialPhone(phone)).then((ok) {
          if (ok != true) callNumber(phone);
        }).catchError((_) => callNumber(phone));
      default:
        whatsapp(phone, queueMessage(i));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) async {
    // only count a client as done after the app really went to WhatsApp / SMS / the call and came back
    // (a permission dialog makes the app inactive, not paused)
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) wentAway = true;
    if (state != AppLifecycleState.resumed || current == null || !wentAway) return;
    wentAway = false;
    await markDone(current!);
    current = null;
    if (!mounted) return;
    setState(() {});
    if (running) startCountdown();
  }

  void startCountdown() {
    if (pending.isEmpty) {
      setState(() => running = false);
      toast(context, t('آج کی لسٹ مکمل ہو گئی', 'Today\'s list is done'));
      rescheduleAlarms();
      return;
    }
    setState(() => countdown = 3);
    next?.cancel();
    next = Timer.periodic(const Duration(seconds: 1), (tm) {
      if (!mounted || !running) return tm.cancel();
      if (countdown <= 1) {
        tm.cancel();
        setState(() => countdown = 0);
        final list = pending;
        if (list.isNotEmpty) send(list.first);
      } else {
        setState(() => countdown--);
      }
    });
  }

  void start() {
    Store.I.prefs.setString('rq_channel', channel);
    setState(() => running = true);
    final list = pending;
    if (list.isNotEmpty) send(list.first);
  }

  void stop() {
    next?.cancel();
    setState(() {
      running = false;
      countdown = 0;
    });
  }

  Future<void> pickTime() async {
    final p = queueTime.split(':');
    final t0 = await showTimePicker(context: context, initialTime: TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1])));
    if (t0 == null) return;
    await Store.I.prefs.setString('rq_time', '${t0.hour.toString().padLeft(2, '0')}:${t0.minute.toString().padLeft(2, '0')}');
    setState(() {});
    rescheduleAlarms();
  }

  Future<void> setPref(Future<bool> Function() f) async {
    await f();
    setState(() {});
    rescheduleAlarms();
  }

  @override
  Widget build(BuildContext context) {
    final all = queueFor();
    final left = all.where((i) => !isDone(i)).toList();
    final dayNames = Store.I.en ? ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'] : ['پیر', 'منگل', 'بدھ', 'جمعرات', 'جمعہ', 'ہفتہ', 'اتوار'];
    return Scaffold(
      appBar: AppBar(title: Text(t('آج کی یاد دہانی لسٹ', 'Today\'s reminder list'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(
            t('یہ وہ کلائنٹ ہیں جن کی پیشی ${Store.I.remindDays == 1 ? 'کل' : Store.I.remindDays == 2 ? 'پرسوں' : 'کل یا پرسوں'} ہے۔ "شروع کریں" دبائیں، ایپ ہر کلائنٹ کے لیے پیغام تیار کر کے کھولے گی، آپ بھیج کر واپس آئیں تو اگلا خود کھل جائے گا۔',
                'Clients with a hearing ${Store.I.remindDays == 1 ? 'tomorrow' : Store.I.remindDays == 2 ? 'the day after tomorrow' : 'in 1 or 2 days'}. Press Start: the app opens a ready message for each client; send it and come back, and the next one opens by itself.'),
            style: TextStyle(color: Colors.grey.shade700)),
        const SizedBox(height: 12),
        SegmentedButton<String>(
          segments: [
            const ButtonSegment(value: 'whatsapp', label: Text('WhatsApp'), icon: Icon(Icons.chat_outlined)),
            const ButtonSegment(value: 'sms', label: Text('SMS'), icon: Icon(Icons.sms_outlined)),
            ButtonSegment(value: 'call', label: Text(t('کال', 'Call')), icon: const Icon(Icons.call_outlined)),
          ],
          selected: {channel},
          onSelectionChanged: running ? null : (v) => setState(() => channel = v.first),
        ),
        const SizedBox(height: 12),
        Text('${t('کل', 'Total')} ${all.length}  ·  ${t('باقی', 'Left')} ${left.length}',
            style: const TextStyle(fontWeight: FontWeight.bold, color: brand)),
        const SizedBox(height: 8),
        if (all.isEmpty) Empty(t('آج کسی کلائنٹ کو یاد دہانی نہیں بھیجنی۔', 'No client to remind today.')),
        if (left.isNotEmpty && !running)
          FilledButton.icon(
            onPressed: start,
            icon: const Icon(Icons.play_arrow),
            label: Text(channel == 'call'
                ? t('سب کو باری باری کال کریں (${left.length})', 'Call everyone in turn (${left.length})')
                : t('شروع کریں', 'Start')),
          ),
        if (channel == 'call' && !running && left.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
                t('ایک بار کال کی اجازت دیں۔ پھر ایپ خود پہلے کلائنٹ کو کال ملائے گی، کال ختم ہوتے ہی 3 سیکنڈ بعد اگلے کو، یہاں تک کہ لسٹ ختم ہو جائے۔ آپ بات کریں یا کال کاٹ دیں، اگلی خود لگے گی۔ "روکیں" سے کسی بھی وقت رک سکتے ہیں۔',
                    'Allow calls once. The app then calls the first client, and 3 seconds after each call ends it calls the next, until the list is done. Talk or hang up; the next call starts by itself. Press Stop any time.'),
                style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
          ),
        if (channel != 'call' && !running && left.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
                t('Android اور WhatsApp کسی ایپ کو خود پیغام بھیجنے نہیں دیتے، اس لیے ہر کلائنٹ کا پیغام تیار کھلے گا، آپ صرف بھیجیں دبائیں اور واپس آئیں، اگلا خود کھل جائے گا۔',
                    'Android and WhatsApp do not let an app send by itself, so each message opens ready; just press send and come back, and the next opens by itself.'),
                style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
          ),
        if (running)
          Card(
            color: brand.withValues(alpha: 0.08),
            child: ListTile(
              title: Text(countdown > 0
                  ? t('اگلا کلائنٹ $countdown سیکنڈ میں کھلے گا', 'Next client opens in $countdown s')
                  : t('بھیج کر ایپ میں واپس آئیں', 'Send, then come back to the app')),
              trailing: TextButton(onPressed: stop, child: Text(t('روکیں', 'Stop'))),
            ),
          ),
        for (final i in all)
          Card(
            child: ListTile(
              leading: Icon(isDone(i) ? Icons.check_circle : Icons.radio_button_unchecked, color: isDone(i) ? Colors.green : Colors.grey),
              title: Text('${i.name}  ·  ${i.phone}'),
              subtitle: Text('${i.c.title.isNotEmpty ? i.c.title : i.c.caseNo}  ·  ${showDate(i.day)}'),
              trailing: IconButton(
                tooltip: t('ابھی بھیجیں', 'Send now'),
                icon: const Icon(Icons.send),
                onPressed: running ? null : () => send(i),
              ),
            ),
          ),
        const Divider(height: 32),
        Text(t('یاد دہانی کا الارم', 'Reminder alarm'), style: Theme.of(context).textTheme.titleSmall),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: queueOn,
          title: Text(t('لسٹ مکمل ہونے تک مجھے یاد کرائیں', 'Remind me until the list is done')),
          onChanged: (v) => setPref(() => Store.I.prefs.setBool('rq_on', v)),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.alarm),
          title: Text(t('روزانہ وقت', 'Daily time')),
          trailing: Text(queueTime, style: const TextStyle(fontWeight: FontWeight.bold)),
          onTap: pickTime,
        ),
        Wrap(spacing: 6, children: [
          for (var d = 1; d <= 7; d++)
            FilterChip(
              label: Text(dayNames[d - 1]),
              selected: queueDays.contains(d),
              onSelected: (v) {
                final set = queueDays..removeWhere((x) => x == d);
                if (v) set.add(d);
                setPref(() => Store.I.prefs.setStringList('rq_days', set.map((x) => '$x').toList()));
              },
            ),
        ]),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: queueHourly,
          title: Text(t('جب تک مکمل نہ ہو، ہر گھنٹے دوبارہ (رات 9 بجے تک)', 'Repeat every hour until done (till 9 PM)')),
          onChanged: (v) => setPref(() => Store.I.prefs.setBool('rq_hourly', v)),
        ),
      ]),
    );
  }
}
