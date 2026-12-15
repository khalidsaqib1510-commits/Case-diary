import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'models.dart';
import 'store.dart';

/// Free hearing alarms made by the phone itself: no internet, SMS or call needed.
/// The evening before each hearing day (and two evenings before, per the reminder setting) at 7 PM,
/// and on the morning of the hearing at 7 AM, the phone shows that day's hearings.
final _plugin = FlutterLocalNotificationsPlugin();
bool _ready = false;
String _last = '';
Timer? _debounce;

bool get _supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

Future<void> initAlarms() async {
  if (!_supported) return;
  try {
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Karachi'));
    await _plugin.initialize(settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
    _ready = true;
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
        add(f.next, f.title.isEmpty ? '${f.caseNo}/${f.caseYear}' : f.title);
      }
    }
  }
  return out;
}

Future<void> scheduleAlarms() async {
  if (!_ready) return;
  final days = _hearings();
  final before = switch (Store.I.remindDays) { 1 => [1], 2 => [2], _ => [2, 1] };
  final sig = '${Store.I.me?.id}|$before|${(days.entries.toList()..sort((a, b) => a.key.compareTo(b.key))).map((e) => '${e.key}:${e.value.join(',')}').join(';')}';
  if (sig == _last) return;
  _last = sig;
  try {
    await _plugin.cancelAll();
    if (days.isEmpty) return;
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
  } catch (e) {
    debugPrint('alarms: $e');
  }
}
