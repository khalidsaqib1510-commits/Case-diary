import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'models.dart';
import 'reminder_queue.dart';
import 'store.dart';

/// Free hearing alarms made by the phone itself: no internet, SMS or call needed.
/// The evening before each hearing day (and two evenings before, per the reminder setting) at 7 PM,
/// and on the morning of the hearing at 7 AM, the phone shows that day's hearings.
final _plugin = FlutterLocalNotificationsPlugin();
bool _ready = false;
String _last = '';
Timer? _debounce;

/// Opens the reminder list page when the lawyer taps its alarm (set by main.dart).
void Function()? onOpenQueue;

/// Forces the next scheduling run (after the reminder list or its settings change).
void rescheduleAlarms() {
  _last = '';
  scheduleAlarms();
}

bool get _supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

Future<void> initAlarms() async {
  if (!_supported) return;
  try {
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Karachi'));
    await _plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
      onDidReceiveNotificationResponse: (r) {
        if (r.payload == 'queue') onOpenQueue?.call();
      },
    );
    _ready = true;
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp == true && launch?.notificationResponse?.payload == 'queue') {
      Timer(const Duration(seconds: 3), () => onOpenQueue?.call());
    }
    Store.I.addListener(() {
      _debounce?.cancel();
      _debounce = Timer(const Duration(seconds: 2), scheduleAlarms);
    });
  } catch (e) {
    debugPrint('alarms off: $e');
  }
}

/// Hearing day (YYYY-MM-DD) -> titles of the cases heard that day, for the signed-in person.
Map<String, List<String>> _hearings() {
  final s = Store.I;
  final out = <String, List<String>>{};
  void add(String day, String title) {
    if (day.isEmpty || day.compareTo(today()) < 0) return;
    out.putIfAbsent(day, () => []).add(title);
  }

  final me = s.me;
  if (me == null) return out;
  if (me.role == Role.lawyer) {
    for (final c in [...s.myCases(), ...s.sharedWithMe()]) {
      if (!c.closed) add(c.next, c.title.isEmpty ? c.caseNo : c.title);
    }
  } else if (me.role == Role.client) {
    for (final f in s.myFollows()) {
      final c = s.visibleCase(f);
      if (c != null) {
        if (!c.closed) add(c.next, c.title.isEmpty ? c.caseNo : c.title);
      } else {
        add(f.next, f.title.isEmpty ? '${f.shownNo}/${f.caseYear}' : f.title);
      }
    }
    // cases a lawyer allowed me to see, even when I did not add them myself
    for (final c in s.sharedNotLinked()) {
      if (!c.closed) add(c.next, c.title.isEmpty ? c.caseNo : c.title);
    }
  }
  return out;
}

Future<void> scheduleAlarms() async {
  if (!_ready) return;
  final days = _hearings();
  final before = switch (Store.I.remindDays) { 1 => [1], 2 => [2], _ => [2, 1] };
  // the lawyer's own reminder list: day -> clients still to remind
  final queue = <String, int>{};
  if (Store.I.me?.role == Role.lawyer && queueOn) {
    for (var o = 0; o < 7; o++) {
      final d = DateTime.now().add(Duration(days: o));
      if (!queueDays.contains(d.weekday)) continue;
      final n = queueFor(offset: o).where((i) => !isDone(i)).length;
      if (n > 0) queue['${d.year}-${d.month}-${d.day}'] = n;
    }
  }
  final sig = 'q:$queue|$queueTime|$queueHourly|${Store.I.me?.id}|$before|${(days.entries.toList()..sort((a, b) => a.key.compareTo(b.key))).map((e) => '${e.key}:${e.value.join(',')}').join(';')}';
  if (sig == _last) return;
  _last = sig;
  try {
    await _plugin.cancelAllPendingNotifications(); // keep alerts already shown (new dates, warnings)
    if (days.isEmpty && queue.isEmpty) return;
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await android?.requestNotificationsPermission();
    final now = tz.TZDateTime.now(tz.local);
    var id = 1;
    final sorted = days.keys.toList()..sort();
    for (final day in sorted.take(40)) {
      final d = DateTime.parse(day);
      final titles = days[day]!;
      final list = titles.take(8).join('، ') + (titles.length > 8 ? ' …' : '');
      final times = <(tz.TZDateTime, String)>[
        for (final b in before)
          (
            tz.TZDateTime(tz.local, d.year, d.month, d.day - b, 19),
            Store.I.en
                ? '${b == 1 ? 'Tomorrow' : 'Day after tomorrow'}: ${titles.length} hearing(s)'
                : '${b == 1 ? 'کل' : 'پرسوں'} ${titles.length} پیشی',
          ),
        (tz.TZDateTime(tz.local, d.year, d.month, d.day, 7), Store.I.en ? 'Today: ${titles.length} hearing(s)' : 'آج ${titles.length} پیشی'),
      ];
      for (final (at, title) in times) {
        if (!at.isAfter(now)) continue;
        await _plugin.zonedSchedule(
          id: id++,
          scheduledDate: at,
          title: title,
          body: list,
          notificationDetails: NotificationDetails(
            android: AndroidNotificationDetails(
              'hearings',
              Store.I.en ? 'Hearing alarms' : 'پیشی کے الارم',
              importance: Importance.high,
              priority: Priority.high,
              styleInformation: BigTextStyleInformation(list),
            ),
          ),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
    }
    var qid = 5000;
    final hm = queueTime.split(':');
    for (final e in queue.entries) {
      final p = e.key.split('-').map(int.parse).toList();
      var at = tz.TZDateTime(tz.local, p[0], p[1], p[2], int.parse(hm[0]), int.parse(hm[1]));
      final end = tz.TZDateTime(tz.local, p[0], p[1], p[2], 21);
      var first = true;
      while ((first || queueHourly) && !at.isAfter(end)) {
        if (at.isAfter(now)) {
          final title = Store.I.en ? 'Send today\'s reminders: ${e.value} client(s)' : 'آج کی یاد دہانی بھیجیں: ${e.value} کلائنٹ';
          final body = Store.I.en ? 'Tap to open the list and send by WhatsApp, SMS or call.' : 'لسٹ کھولیں اور WhatsApp، SMS یا کال سے بھیجیں۔';
          await _plugin.zonedSchedule(
            id: qid++,
            scheduledDate: at,
            title: title,
            body: body,
            payload: 'queue',
            notificationDetails: NotificationDetails(
              android: AndroidNotificationDetails(
                'reminder_list',
                Store.I.en ? 'Client reminder list' : 'کلائنٹ یاد دہانی لسٹ',
                importance: Importance.high,
                priority: Priority.high,
              ),
            ),
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          );
        }
        first = false;
        at = at.add(const Duration(hours: 1));
      }
    }
  } catch (e) {
    debugPrint('alarms: $e');
  }
}
