import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'i18n.dart';
import 'local_files.dart';
import 'auto_check.dart';
import 'captcha.dart';
import 'countries.dart';
import 'models.dart';
import 'places.dart' show enDigits, placeHit, placeNorm;

/// Server settings come from the build (--dart-define). Without them the app
/// runs in demo mode and keeps everything on the device.
const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const supabaseKey = String.fromEnvironment('SUPABASE_ANON_KEY');
/// The GitHub build number, shown in the account card so everyone can see which version is installed.
const appBuild = String.fromEnvironment('BUILD');

/// Google sign-in (public value; the secret stays in Supabase only).
const googleWebClientId = '330684898467-g6r13ks7ragf3unqgvoc6ucnh2c79jgb.apps.googleusercontent.com';
bool get serverMode => supabaseUrl.isNotEmpty && supabaseKey.isNotEmpty;

/// Demo OTP for demo mode only.
const demoOtp = '123456';

/// Demo-mode team code. In server mode the admin role is set only in the database.
const adminCode = '7860';

String today() => ymd(DateTime.now());
String ymd(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
DateTime parseYmd(String s) {
  final p = s.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1], p[2]);
}

String addDays(String s, int n) => ymd(parseYmd(s).add(Duration(days: n)));

String uuid() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

String normCaseNo(String s) => s.toLowerCase().replaceAll(RegExp(r'\s+'), '');

/// Same court system, same number, and same year when both sides give one.
bool sameCase(String courtA, String noA, String yearA, String courtB, String noB, String yearB) =>
    courtA == courtB &&
    normCaseNo(noA) == normCaseNo(noB) &&
    (yearA.isEmpty || yearB.isEmpty || yearA == yearB);

class AuthError implements Exception {
  final String ur, en;
  AuthError(this.ur, this.en);
}

/// Sign-in identity used with Supabase Auth until SMS OTP is connected:
/// the mobile number as a login name, and a 6 digit PIN the person chooses.
String _loginEmail(String phone) => '${cleanPhone(phone)}@phone.casediary.app';

/// Sign-in addresses to try: the number as the phone's country setting reads it, and, when it looks like a Pakistani
/// mobile number (03xx..., 92..., 0092...), as that too. A phone left on another country used to turn
/// 03xxxxxxxxx into a foreign number, so a correct PIN or password was refused.
List<String> _loginEmails(String phone) {
  final out = <String>[];
  final a = cleanPhone(phone);
  if (a.isNotEmpty) out.add('$a@phone.casediary.app');
  var d = enDigits(phone).replaceAll(RegExp(r'[^0-9]'), '');
  if (d.startsWith('0092')) d = '0${d.substring(4)}';
  if (d.startsWith('92') && d.length == 12) d = '0${d.substring(2)}';
  if (d.length == 10 && d.startsWith('3')) d = '0$d';
  if (RegExp(r'^03\d{9}$').hasMatch(d) && !out.contains('$d@phone.casediary.app')) out.insert(0, '$d@phone.casediary.app');
  return out;
}

Map<String, dynamic> _caseToRow(CaseRec c) => {
      'id': c.id, 'lawyer_id': c.lawyerId, 'title': c.title, 'case_no': c.caseNo, 'case_year': c.caseYear,
      'case_category': c.caseCategory, 'court_type': c.courtType, 'province': c.province, 'district': c.district,
      'court_name': c.courtName, 'party_a': c.partyA, 'party_b': c.partyB, 'fir_no': c.firNo, 'fir_year': c.firYear,
      'police_station': c.policeStation, 'institution_date': c.institutionDate, 'client_name': c.clientName,
      'client_phone': c.clientPhone, 'client_cnic': c.clientCnic, 'next_date': c.next, 'stage': c.stage, 'notes': c.notes,
      'status': c.status, 'closed': c.closed, 'history': c.history.map((h) => h.toJson()).toList(),
      'allowed_cnics': c.allowedCnics, 'portal_id': c.portalId,
      if (c.moreClients.isNotEmpty || c.hadMoreClients) 'more_clients': c.moreClients,
      if (c.labels.isNotEmpty || c.hadLabels) 'labels': c.labels,
      if (c.courtId.isNotEmpty) 'court_id': c.courtId else 'court_id': null,
    };

CaseRec _caseFromRow(Map<String, dynamic> r) => _caseFromRow0(r)
  ..officialCaseId = '${r['official_case_id'] ?? ''}'
  ..side = '${r['our_side'] ?? ''}'
  ..sharedOff = r['official_unlinked'] == true
  ..moreClients = clientList(r['more_clients'])
  ..hadMoreClients = clientList(r['more_clients']).isNotEmpty
  ..labels = List<String>.from(r['labels'] ?? [])
  ..hadLabels = (r['labels'] as List? ?? []).isNotEmpty;

CaseRec _caseFromRow0(Map<String, dynamic> r) => CaseRec.fromJson({
      'id': r['id'], 'lawyerId': r['lawyer_id'], 'title': r['title'], 'caseNo': r['case_no'], 'caseYear': r['case_year'],
      'caseCategory': r['case_category'], 'courtType': r['court_type'], 'province': r['province'], 'district': r['district'],
      'courtName': r['court_name'], 'partyA': r['party_a'], 'partyB': r['party_b'], 'firNo': r['fir_no'], 'firYear': r['fir_year'],
      'policeStation': r['police_station'], 'institutionDate': r['institution_date'], 'clientName': r['client_name'],
      'clientPhone': r['client_phone'], 'clientCnic': r['client_cnic'], 'next': r['next_date'], 'stage': r['stage'],
      'notes': r['notes'], 'status': r['status'], 'closed': r['closed'], 'history': r['history'] ?? [],
      'allowedCnics': r['allowed_cnics'] ?? [], 'portalId': r['portal_id'], 'courtId': r['court_id'] ?? '',
      'lastFetched': r['last_fetched'] ?? '', 'created': (r['created_at'] ?? '').toString().split('T').first,
    });

AppUser _userFromRow(Map<String, dynamic> r) => AppUser.fromJson({
      'id': r['id'], 'role': r['role'], 'name': r['name'], 'phone': r['phone'], 'cnic': r['cnic'],
      'license': r['license'] ?? '', 'barCouncil': r['bar_council'] ?? '',
      'city': r['city'] ?? '', 'profession': r['profession'] ?? '', 'approved': r['approved'] == true,
      'created': (r['created_at'] ?? '').toString().split('T').first,
      'barId': r['bar_id'] ?? '', 'status': r['status'] ?? 'active', 'statusNote': r['status_note'] ?? '',
      'reviewState': r['review_state'] ?? '', 'reviewReason': r['review_reason'] ?? '', 'reviewNote': r['review_note'] ?? '',
      'reviewContact': r['review_contact'] ?? '', 'reviewReply': r['review_reply'] ?? '',
    });

/// All app data. Demo mode keeps it on the device; server mode reads and writes
/// the Supabase database, with the same screens and the same calls.
class Store extends ChangeNotifier {
  static final Store I = Store._();
  Store._();

  late SharedPreferences _p;
  SharedPreferences get prefs => _p;
  String lang = 'en';
  List<AppUser> users = [];
  List<CaseRec> cases = [];
  List<Follow> follows = [];
  String? currentId;
  int remindDays = 1; // 1, 2, or 12 (= both)
  bool loading = false;

  // server-mode caches
  List<(CaseRec, AppUser)> _requests = [];
  final Map<String, bool> _exists = {};

  /// Any language other than Urdu falls back to the English text (see i18n.dart).
  bool get en => lang != 'ur';

  /// Country code (PK, ...): decides the court system, ID card and phone format.
  String country = 'PK';

  /// Changes only the court system and the bar list; never the language.
  Future<void> setCountry(String c) async {
    country = c;
    await _p.setString('country', c);
    if (serverMode && currentId != null) {
      try {
        await _db.rpc('set_my_country', params: {'p_country': c});
      } catch (_) {} // phase18/19 SQL not run yet
      await refresh();
    }
    notifyListeners();
  }
  AppUser? get me => currentId == null ? null : users.where((u) => u.id == currentId).firstOrNull;
  SupabaseClient get _db => Supabase.instance.client;

  Future<void> load() async {
    _p = await SharedPreferences.getInstance();
    lang = _p.getString('lang') ?? 'en';
    country = _p.getString('country') ?? 'PK';
    await loadLanguage(lang);
    remindDays = _p.getInt('remindDays') ?? 1;
    if (serverMode) {
      await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseKey);
      // a Google sign-in on the web finishes after the page reloads
      _db.auth.onAuthStateChange.listen((d) {
        if (d.event == AuthChangeEvent.signedIn && me == null) refresh().catchError((_) {});
      });
      if (_db.auth.currentUser != null) {
        try {
          await refresh();
        } catch (_) {}
      }
      return;
    }
    currentId = _p.getString('me');
    try {
      final raw = _p.getString('db');
      if (raw != null) {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        users = (j['users'] as List).map((e) => AppUser.fromJson(Map<String, dynamic>.from(e))).toList();
        cases = (j['cases'] as List).map((e) => CaseRec.fromJson(Map<String, dynamic>.from(e))).toList();
        follows = ((j['follows'] ?? []) as List).map((e) => Follow.fromJson(Map<String, dynamic>.from(e))).toList();
      }
    } catch (_) {}
  }

  /// Server mode: reloads everything the signed-in person may see.
  Future<void> refresh() async {
    if (!serverMode) return notifyListeners();
    final uid = _db.auth.currentUser?.id;
    if (uid == null) {
      currentId = null;
      users = [];
      cases = [];
      follows = [];
      return notifyListeners();
    }
    loading = true;
    final profs = await _db.from('profiles').select();
    // AI Team Service accounts stay out of the real lists and counts; they have their own page.
    // Inside an AI account the other AI accounts are its world, so they stay.
    final meDemo = (profs as List).any((r) => r['id'] == uid && r['is_demo'] == true);
    users = profs
        .where((r) => meDemo || r['is_demo'] != true || r['id'] == uid)
        .map((r) => _userFromRow(Map<String, dynamic>.from(r)))
        .toList();
    currentId = users.any((u) => u.id == uid) ? uid : null;
    final mine = (profs as List).where((r) => r['id'] == uid).firstOrNull;
    if (mine != null && mine['remind_days'] is int) remindDays = mine['remind_days'];
    if (mine != null && mine['country'] is String && (mine['country'] as String).length == 2 && mine['country'] != country) {
      country = mine['country'];
      await _p.setString('country', country);
    }
    if (currentId == null) {
      loading = false;
      return notifyListeners();
    }
    try {
      await listBars(force: _bars.isEmpty);
    } catch (_) {} // the bar tables exist once phase7.sql has run
    final cs = await _db.from('cases').select().order('next_date');
    cases = (cs as List).map((r) => _caseFromRow(Map<String, dynamic>.from(r))).toList();
    final fs = await _db.from('follows').select();
    follows = (fs as List)
        .map((r) => Follow(
            id: r['id'], clientId: r['client_id'], courtType: r['court_type'], caseNo: r['case_no'],
            caseYear: r['case_year'] ?? '', created: (r['created_at'] ?? '').toString().split('T').first,
            title: r['title'] ?? '', courtName: r['court_name'] ?? '', district: r['district'] ?? '',
            courtId: r['court_id'] ?? '', lawyerName: r['lawyer_name'] ?? '', lawyerPhone: r['lawyer_phone'] ?? '',
            next: r['next_date'] ?? '', stage: r['stage'] ?? '', notes: r['notes'] ?? '',
            invitedAt: (r['invited_at'] ?? '').toString(),
            caseKind: r['case_kind'] ?? '', province: r['province'] ?? '', caseNature: r['case_nature'] ?? '',
            history: [for (final h in (r['history'] as List? ?? [])) Hearing.fromJson(Map<String, dynamic>.from(h))])
          ..officialCaseId = '${r['official_case_id'] ?? ''}'
          ..side = '${r['party_side'] ?? ''}'
          ..linkedCase = '${r['linked_case'] ?? ''}'
          ..sharedOff = r['official_unlinked'] == true)
        .toList();
    await loadMyTeam();
    await loadMyPhoto();
    await loadOfficials();
    await loadShares();
    await loadThreads();
    await loadCaseLinks();
    final role = me!.role;
    clerkLawyerId = null;
    clerkLinks = [];
    if (role == Role.clerk || role == Role.lawyer) {
      try {
        clerkLinks = List<Map<String, dynamic>>.from(await _db.rpc('my_clerk_links') as List);
        if (role == Role.clerk) clerkLawyerId = await _db.rpc('clerk_lawyer') as String?;
      } catch (_) {} // the clerk tables exist once phase30 has run
    }
    if (role == Role.court) {
      try {
        await loadMyCourt();
      } catch (_) {}
    }
    if (role == Role.lawyer && me!.approved) {
      final rq = await _db.rpc('access_requests') as List;
      final cnics = <String>{for (final c in myCases()) ...c.allowedCnics};
      final people = cnics.isEmpty ? [] : await _db.rpc('people_by_cnic', params: {'p_cnics': cnics.toList()}) as List;
      for (final p in people) {
        _addUser(AppUser(id: p['id'], role: Role.client, name: p['name'], phone: p['phone'], cnic: p['cnic'], approved: true));
      }
      _requests = [];
      for (final r in rq) {
        final c = cases.where((c) => c.id == r['case_id']).firstOrNull;
        if (c == null) continue;
        final u = AppUser(id: r['client_id'], role: Role.client, name: r['client_name'], phone: r['client_phone'], cnic: r['client_cnic'], approved: true);
        _addUser(u);
        _requests.add((c, u));
      }
    }
    if (role == Role.client) {
      await _loadCourtDates();
      for (final f in myFollows()) {
        _exists[f.id] = await _db.rpc('case_exists', params: {'p_court': f.courtType, 'p_no': f.caseNo, 'p_year': f.caseYear}) == true;
      }
      for (final lid in {for (final c in cases) if (c.allowedCnics.contains(me!.cnic)) c.lawyerId}) {
        final r = await _db.rpc('lawyer_contact', params: {'p_lawyer': lid}) as List;
        if (r.isNotEmpty) _addUser(AppUser(id: lid, role: Role.lawyer, name: r[0]['name'], phone: r[0]['phone'], cnic: '', approved: true));
      }
    }
    loading = false;
    notifyListeners();
    // cases whose hearing date has passed refresh themselves from their saved official page
    AutoCheck.run().catchError((_) {});
  }

  void _addUser(AppUser u) {
    if (!users.any((x) => x.id == u.id)) users.add(u);
  }

  Future<void> _save() async {
    if (serverMode) return notifyListeners();
    await _p.setString('db', jsonEncode({
      'users': users.map((u) => u.toJson()).toList(),
      'cases': cases.map((c) => c.toJson()).toList(),
      'follows': follows.map((f) => f.toJson()).toList(),
    }));
    notifyListeners();
  }

  Future<void> setLang(String l) async {
    await loadLanguage(l);
    lang = l;
    await _p.setString('lang', l);
    notifyListeners();
  }

  Future<void> setRemindDays(int d) async {
    remindDays = d;
    await _p.setInt('remindDays', d);
    notifyListeners();
    if (serverMode && currentId != null) {
      try {
        await _db.from('profiles').update({'remind_days': d}).eq('id', currentId!);
      } catch (_) {
        // the column exists only after phase2.sql has been run
      }
    }
  }

  // ---------------- sender accounts (admin, server mode) ----------------

  Future<List<Map<String, dynamic>>> listSenders() async {
    if (!serverMode) return [];
    final rows = await _db.from('senders').select().order('kind').order('priority');
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> saveSender(Map<String, dynamic> row) async {
    if (row['id'] == null) row.remove('id');
    await _db.from('senders').upsert(row);
  }

  Future<void> deleteSender(String id) async => _db.from('senders').delete().eq('id', id);

  // ---------------- bar councils (server mode) ----------------

  List<Map<String, dynamic>> _bars = [];

  /// Approved bars of every country, plus any the signed-in person added. Readable before sign-in.
  Future<List<Map<String, dynamic>>> allBars({bool force = false}) async {
    if (!serverMode) return [];
    if (_bars.isEmpty || force) {
      const cols = 'id,name_en,name_ur,province,district,kind,approved,monthly_free';
      List rows;
      try {
        rows = await _db.from('bars').select('$cols,country').order('kind').order('name_en');
      } catch (_) {
        rows = await _db.from('bars').select(cols).order('kind').order('name_en'); // before phase19: all are Pakistani
      }
      _bars = [for (final r in rows) {...Map<String, dynamic>.from(r), 'country': r['country'] ?? 'PK'}];
    }
    return _bars;
  }

  /// Bars of one country only (the selected one by default): a bar never shows in another country.
  List<Map<String, dynamic>> barsOf([String? c]) => _bars.where((b) => b['country'] == (c ?? country)).toList();

  Future<List<Map<String, dynamic>>> listBars({bool force = false}) async {
    await allBars(force: force);
    return barsOf();
  }

  Map<String, dynamic>? barById(String id) => _bars.where((b) => b['id'] == id).firstOrNull;
  String barName(Map<String, dynamic>? b) => b == null ? '' : (en ? b['name_en'] : (b['name_ur'] ?? b['name_en'])).toString();

  Future<String> addBar(String name, String district, String province) async {
    final id = await _db.rpc('add_bar', params: {'p_name': name, 'p_district': district, 'p_province': province}) as String;
    await listBars(force: true);
    return id;
  }

  Future<void> setMyBar(String barId) async {
    final b = barById(barId);
    await _db.from('profiles').update({'bar_id': barId, 'bar_council': b?['name_en'] ?? ''}).eq('id', currentId!);
    await refresh();
  }

  /// My posts and requests in bars (president, GS, office-bearer).
  Future<List<Map<String, dynamic>>> myBarRoles() async {
    if (!serverMode || currentId == null) return [];
    final rows = await _db.from('bar_roles').select().eq('user_id', currentId!).inFilter('status', ['pending', 'approved'])
        .order('created_at');
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<String> uploadLetter(Uint8List bytes, String ext) async {
    final path = '$currentId/${DateTime.now().millisecondsSinceEpoch}.$ext';
    await _db.storage.from('bar-letters').uploadBinary(path, bytes);
    return path;
  }

  Future<void> applyBarRole(String barId, String role, String letterPath, String note) =>
      _db.rpc('apply_bar_role', params: {'p_bar': barId, 'p_role': role, 'p_letter': letterPath, 'p_note': note});

  Future<List<Map<String, dynamic>>> barMembers(String barId) async =>
      List<Map<String, dynamic>>.from(await _db.rpc('bar_member_names', params: {'p_bar': barId}) as List);

  Future<List<Map<String, dynamic>>> barOfficers(String barId) async => List<Map<String, dynamic>>.from(
      await _db.from('bar_roles').select().eq('bar_id', barId).eq('status', 'approved').order('created_at'));

  Future<void> addBarOfficer(String barId, String phone, String role, String title) => _db.rpc('add_bar_officer',
      params: {'p_bar': barId, 'p_phone': cleanPhone(phone), 'p_role': role, 'p_title': title});

  Future<void> removeBarRole(String id) => _db.rpc('remove_bar_role', params: {'p_id': id});

  Future<Map<String, dynamic>> barAudience(String barId, {String day = ''}) async =>
      Map<String, dynamic>.from(await _db.rpc('bar_audience', params: {'p_bar': barId, 'p_day': day}) as Map);

  Future<void> barSend(String barId, String msg, {required bool sms, required bool call}) =>
      _db.rpc('bar_send', params: {'p_bar': barId, 'msg': msg, 'want_sms': sms, 'want_call': call});

  Future<void> barStrike(String barId, String day, String msg, {required bool cancel, bool call = false}) => _db.rpc('bar_strike',
      params: {'p_bar': barId, 'p_day': day, 'msg': msg, 'p_cancel': cancel, 'want_call': call});

  Future<List<Map<String, dynamic>>> listStrikes(String barId) async => List<Map<String, dynamic>>.from(await _db
      .from('strikes').select().eq('bar_id', barId).gte('day', addDays(today(), -30)).order('day', ascending: false));

  Future<void> reportAccount(String barId, String userId, String reason) =>
      _db.rpc('report_account', params: {'p_bar': barId, 'p_user': userId, 'p_reason': reason});

  Future<List<Map<String, dynamic>>> myReports() async => List<Map<String, dynamic>>.from(
      await _db.from('account_reports').select().eq('reported_by', currentId!).order('created_at', ascending: false));

  Future<void> withdrawReport(String id) => _db.rpc('withdraw_report', params: {'p_id': id});

  // app team
  Future<List<Map<String, dynamic>>> barRoleRequests() async => List<Map<String, dynamic>>.from(
      await _db.from('bar_roles').select().eq('status', 'pending').order('created_at'));

  Future<List<Map<String, dynamic>>> allBarHeads() async => List<Map<String, dynamic>>.from(await _db
      .from('bar_roles').select().eq('status', 'approved').inFilter('role', ['president', 'gs']).order('created_at'));

  Future<String> letterUrl(String path) => _db.storage.from('bar-letters').createSignedUrl(path, 600);

  Future<void> decideBarRole(String id, bool ok) async {
    await _db.rpc('decide_bar_role', params: {'p_id': id, 'p_ok': ok});
    await refresh();
  }

  Future<List<Map<String, dynamic>>> openReports() async => List<Map<String, dynamic>>.from(
      await _db.from('account_reports').select().eq('status', 'open').order('created_at'));

  Future<List<Map<String, dynamic>>> suspiciousAccounts() async =>
      List<Map<String, dynamic>>.from(await _db.rpc('suspicious_accounts') as List);
  Future<void> botFlagClear(String id) => _db.rpc('bot_flag_clear', params: {'p_id': id});

  Future<void> setAccountStatus(String userId, String status, {int days = 0, String note = ''}) async {
    await _db.rpc('set_account_status', params: {'p_user': userId, 'p_status': status, 'p_days': days, 'p_note': note});
    await refresh();
  }

  Future<List<Map<String, dynamic>>> unapprovedBars() async =>
      List<Map<String, dynamic>>.from(await _db.from('bars').select().eq('approved', false).order('created_at'));

  Future<void> approveBar(String id, bool ok) async {
    if (ok) {
      await _db.from('bars').update({'approved': true}).eq('id', id);
    } else {
      await _db.from('bars').delete().eq('id', id);
    }
    await listBars(force: true);
  }

  // ---------------- courts (server mode) ----------------

  Map<String, dynamic>? myCourt; // my court membership row, with the court inside under 'courts'

  Future<Map<String, dynamic>?> loadMyCourt() async {
    if (!serverMode || currentId == null) return null;
    final r = await _db.from('court_members').select('*, courts(*)').eq('user_id', currentId!)
        .inFilter('status', ['pending', 'approved']).maybeSingle();
    myCourt = r == null ? null : Map<String, dynamic>.from(r);
    return myCourt;
  }

  /// Courts of the selected country only.
  /// Hidden courts are left out, except for the app team. Read in pages: the server gives at most 1000 rows at once.
  Future<List<Map<String, dynamic>>> listCourts({bool withHidden = false}) async {
    final out = <Map<String, dynamic>>[];
    for (var from = 0;; from += 1000) {
      final page = List<Map<String, dynamic>>.from(
          await _db.from('courts').select().order('district').order('name').range(from, from + 999));
      out.addAll(page);
      if (page.length < 1000) break;
    }
    return out
        .where((c) => (c['country'] ?? 'PK') == country)
        .where((c) => c['hidden'] != true || (withHidden && can('courts')))
        .toList();
  }

  List<Map<String, dynamic>>? _rosters;

  /// Official judge lists per district and designation (phase32); empty before that SQL has run.
  Future<List<Map<String, dynamic>>> judgeRosters({bool force = false}) async {
    if (_rosters != null && !force) return _rosters!;
    try {
      _rosters = List<Map<String, dynamic>>.from(await _db.from('judge_rosters').select().eq('country', country).limit(2000));
    } catch (_) {
      _rosters = [];
    }
    return _rosters!;
  }

  List<Map<String, dynamic>>? _official;

  /// Official court lists (Punjab case management site), read by the team's phone; active courts of this country.
  Future<List<Map<String, dynamic>>> officialCourts({bool force = false}) async {
    if (_official != null && !force) return _official!;
    final out = <Map<String, dynamic>>[];
    try {
      for (var from = 0;; from += 1000) {
        final page = List<Map<String, dynamic>>.from(await _db
            .from('official_courts')
            .select('id, district, label, judge, designation, station, kind, ext_id, fetched_at')
            .eq('country', country)
            .eq('active', true)
            .order('district')
            .order('label')
            .range(from, from + 999));
        out.addAll(page);
        if (page.length < 1000) break;
      }
    } catch (_) {}
    return _official = out;
  }

  Future<int> officialCourtsSave(String source, String sourceDistrict, List<Map<String, dynamic>> rows) async =>
      (await _db.rpc('official_courts_save', params: {'p_source': source, 'p_source_district': sourceDistrict, 'p_rows': rows}) as num)
          .toInt();

  Future<List<Map<String, dynamic>>> officialCourtChanges() async {
    try {
      return List<Map<String, dynamic>>.from(
          await _db.from('official_court_changes').select().eq('seen', false).order('at', ascending: false).limit(300));
    } catch (_) {
      return [];
    }
  }

  Future<void> officialCourtChangeSeen(String id) => _db.from('official_court_changes').update({'seen': true}).eq('id', id);

  Future<void> saveRoster(String province, String district, String kind, List<String> names, String source) =>
      _db.rpc('roster_save', params: {'p_province': province, 'p_district': district, 'p_kind': kind, 'p_names': names, 'p_source': source});

  Future<String> courtSave(Map<String, dynamic> c) async => await _db.rpc('court_save', params: {
        'p_id': c['id'], 'p_name': c['name'], 'p_district': c['district'] ?? '', 'p_tehsil': c['tehsil'] ?? '',
        'p_province': c['province'] ?? '', 'p_level': c['level'] ?? '', 'p_kind': c['kind'] ?? '',
        'p_serves': c['serves'] ?? <String>[], 'p_judge': c['judge_name'] ?? '', 'p_hidden': c['hidden'] == true,
      }) as String;

  /// Returns 'changed' (judge or team) or 'proposed' (reader, ahlmad, staff: waits for the team).
  Future<String> courtSetJudgeName(String courtId, String name) async =>
      '${await _db.rpc('court_set_judge_name', params: {'p_court': courtId, 'p_name': name})}';

  Future<void> courtDecideJudgeName(String courtId, bool ok) =>
      _db.rpc('court_decide_judge_name', params: {'p_court': courtId, 'p_ok': ok});

  Future<String> createCourt(String name, String district, String province, String? barId) async =>
      await _db.rpc('create_court', params: {'p_name': name, 'p_district': district, 'p_province': province, 'p_bar': barId}) as String;

  Future<String> uploadCourtDoc(Uint8List bytes, String ext) async {
    final path = '$currentId/${DateTime.now().millisecondsSinceEpoch}.$ext';
    await _db.storage.from('court-docs').uploadBinary(path, bytes);
    return path;
  }

  Future<void> joinCourt(String courtId, String post, String title, String doc) async {
    await _db.rpc('join_court', params: {'p_court': courtId, 'p_post': post, 'p_title': title, 'p_doc': doc});
    await loadMyCourt();
    notifyListeners();
  }

  Future<List<Map<String, dynamic>>> courtPeople(String courtId) async =>
      List<Map<String, dynamic>>.from(await _db.rpc('court_people', params: {'p_court': courtId}) as List);

  Future<void> decideCourtMember(String id, bool ok) => _db.rpc('decide_court_member', params: {'p_id': id, 'p_ok': ok});

  Future<void> removeCourtMember(String id, {bool self = false}) async {
    await _db.rpc('remove_court_member', params: {'p_id': id});
    if (self) {
      await loadMyCourt();
      notifyListeners();
    }
  }

  Future<void> setStaffCap(String courtId, int n) async {
    await _db.rpc('set_court_staff_cap', params: {'p_court': courtId, 'p_cap': n});
    await loadMyCourt();
  }

  Future<List<Map<String, dynamic>>> causeList(String courtId, String from, String to) async => List<Map<String, dynamic>>.from(
      await _db.rpc('court_cause_list', params: {'p_court': courtId, 'p_from': from, 'p_to': to}) as List);

  Future<void> addEntry(String courtId, Map<String, dynamic> row) =>
      _db.from('court_entries').insert({...row, 'court_id': courtId, 'created_by': currentId});

  Future<void> deleteEntry(String id) => _db.from('court_entries').delete().eq('id', id);

  Future<List<Map<String, dynamic>>> remarks(String courtId, String key) async => List<Map<String, dynamic>>.from(await _db
      .from('court_remarks').select().eq('court_id', courtId).eq('case_key', key).order('created_at'));

  Future<void> addRemark(String courtId, String key, String body) =>
      _db.from('court_remarks').insert({'court_id': courtId, 'case_key': key, 'body': body.trim(), 'created_by': currentId});

  Future<void> markRemark(String id, bool done) =>
      _db.from('court_remarks').update({'done': done, 'done_by': done ? currentId : null}).eq('id', id);

  Future<List<Map<String, dynamic>>> drafts(String courtId, String key) async => List<Map<String, dynamic>>.from(await _db
      .from('court_drafts').select().eq('court_id', courtId).eq('case_key', key).order('created_at'));

  Future<void> saveDraft(String? id, String courtId, String key, String body) =>
      _db.rpc('save_draft', params: {'p_id': id, 'p_court': courtId, 'p_key': key, 'p_body': body});

  Future<void> decideDraft(String id, String status) => _db.rpc('decide_draft', params: {'p_id': id, 'p_status': status});

  Future<List<Map<String, dynamic>>> courtMessages(String courtId) async => List<Map<String, dynamic>>.from(await _db
      .from('court_messages').select().eq('court_id', courtId).order('created_at', ascending: false).limit(200));

  Future<void> sendCourtMessage(String courtId, String body, {Uint8List? bytes, String fileName = ''}) async {
    var path = '';
    if (bytes != null) {
      final safe = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
      path = '$courtId/${DateTime.now().millisecondsSinceEpoch}_$safe';
      await _db.storage.from('court-files').uploadBinary(path, bytes);
    }
    await _db.from('court_messages').insert({'court_id': courtId, 'user_id': currentId, 'body': body.trim(), 'file_path': path, 'file_name': fileName});
  }

  Future<String> courtFileUrl(String path) => _db.storage.from('court-files').createSignedUrl(path, 600);

  Future<void> courtNotice(String courtId, String kind, String? day, String msg, {bool sms = false}) => _db.rpc('court_notice',
      params: {'p_court': courtId, 'p_kind': kind, 'p_day': day, 'p_msg': msg, 'want_sms': sms});

  Future<List<Map<String, dynamic>>> courtNotices(String courtId) async => List<Map<String, dynamic>>.from(await _db
      .from('notices').select().eq('court_id', courtId).order('created_at', ascending: false).limit(100));

  Future<List<Map<String, dynamic>>> myNotices() async {
    if (!serverMode) return [];
    return List<Map<String, dynamic>>.from(await _db.rpc('my_notices') as List);
  }

  // app team
  Future<void> setJudgeSeats(String courtId, int n) => _db.rpc('set_judge_seats', params: {'p_court': courtId, 'p_seats': n});
  Future<void> verifyCourtMember(String memberId, bool ok) => _db.rpc('verify_court_member', params: {'p_id': memberId, 'p_ok': ok});
  Future<String> courtDocUrl(String path) => _db.storage.from('court-docs').createSignedUrl(path, 600);
  Future<List<Map<String, dynamic>>> courtMemberRows(String courtId) async =>
      List<Map<String, dynamic>>.from(await _db.from('court_members').select().eq('court_id', courtId).inFilter('status', ['pending', 'approved']));

  // ---------------- announcements (admin, server mode) ----------------

  Future<int> audienceCount(Map<String, dynamic> audience) async =>
      (await _db.rpc('audience_count', params: {'aud': audience}) as num).toInt();

  Future<void> sendBroadcast(Map<String, dynamic> audience, String message, {required bool sms, required bool call, bool app = false}) async {
    await _db.rpc('send_broadcast', params: {'aud': audience, 'msg': message, 'want_sms': sms, 'want_call': call, 'want_app': app});
  }

  Future<List<Map<String, dynamic>>> listBroadcasts() async {
    if (!serverMode) return [];
    try {
      // phase42: SMS / call broadcasts and in-app-only announcements together
      final rows = await _db.rpc('team_announcements');
      return List<Map<String, dynamic>>.from(rows as List);
    } catch (_) {
      final rows = await _db.from('broadcasts').select().order('created_at', ascending: false).limit(50);
      return List<Map<String, dynamic>>.from(rows);
    }
  }

  /// All reminders of the last [days] days (admin report). Empty in demo mode.
  Future<List<Map<String, dynamic>>> reminderReport({int days = 30}) async {
    if (!serverMode) return [];
    final since = DateTime.now().subtract(Duration(days: days)).toUtc().toIso8601String();
    final rows = await _db.from('reminders').select('kind,status,sender_name,to_phone,created_at')
        .gte('created_at', since).order('created_at', ascending: false).limit(10000);
    return List<Map<String, dynamic>>.from(rows);
  }

  /// Reminders the server sent for my clients (newest first). Empty in demo mode.
  Future<List<Map<String, dynamic>>> recentReminders() async {
    if (!serverMode) return [];
    try {
      final rows = await _db.from('reminders').select().order('created_at', ascending: false).limit(100);
      return List<Map<String, dynamic>>.from(rows);
    } catch (_) {
      return [];
    }
  }

  AuthError _netError(Object e) =>
      AuthError('server سے رابطہ نہیں ہو سکا، انٹرنیٹ چیک کریں ($e)', 'Could not reach the server, check the internet ($e)');

  // ---------------- accounts ----------------

  /// Step 1 of sign-in (demo mode: checks the number, then an OTP is "sent").
  void requestLogin(String phone) {
    final p = cleanPhone(phone);
    if (p.isEmpty) throw AuthError('درست موبائل نمبر لکھیں', 'Enter a valid mobile number');
    if (!serverMode && !users.any((u) => u.phone == p)) {
      throw AuthError('اس نمبر پر کوئی اکاؤنٹ نہیں، پہلے اکاؤنٹ بنائیں', 'No account on this number, please sign up first');
    }
  }

  /// [code] is the OTP in demo mode, the PIN in server mode.
  Future<AppUser> verifyLogin(String phone, String code) async {
    if (serverMode) {
      try {
        final emails = _loginEmails(phone);
        if (emails.isEmpty) throw AuthError('درست موبائل نمبر لکھیں', 'Enter a valid mobile number');
        for (var i = 0; i < emails.length; i++) {
          try {
            await _db.auth.signInWithPassword(email: emails[i], password: code.trim(), captchaToken: i == 0 ? Captcha.take() : null);
            break;
          } on AuthException catch (e) {
            final m = e.message.toLowerCase();
            final wrong = m.contains('invalid login') || m.contains('invalid credentials');
            if (!wrong) rethrow;
            if (i < emails.length - 1) continue;
            // the account may sign in with another address (made with Gmail, or sharing a number): the server
            // looks up its real address and tries it, without showing it to the app
            if (!await _loginByServer(emails.first.split('@').first, code.trim())) rethrow;
          }
        }
      } on AuthError {
        rethrow;
      } on AuthException catch (e) {
        final m = e.message.toLowerCase();
        if (m.contains('captcha')) throw AuthError('پہلے "میں انسان ہوں" والا خانہ مکمل کریں', 'Complete the "I am human" check first');
        if (m.contains('invalid login') || m.contains('invalid credentials')) {
          throw AuthError('موبائل نمبر یا پاس ورڈ غلط ہے۔ اگر اکاؤنٹ Gmail سے بنایا تھا تو نیچے Google والا بٹن دبائیں۔',
              'Wrong mobile number or password. If you made the account with Gmail, tap the Google button below.');
        }
        if (m.contains('rate limit') || m.contains('too many')) {
          throw AuthError('بہت زیادہ کوششیں ہو گئیں، چند منٹ بعد دوبارہ کوشش کریں', 'Too many tries, wait a few minutes and try again');
        }
        throw AuthError('لاگ ان نہیں ہو سکا: ${e.message}', 'Could not sign in: ${e.message}');
      } catch (e) {
        throw _netError(e);
      }
      await refresh();
      if (me == null) {
        await _db.auth.signOut();
        throw AuthError('اکاؤنٹ نامکمل ہے۔ نیا اکاؤنٹ بنائیں پر جا کر یہی نمبر اور یہی PIN دوبارہ لکھیں',
            'Account incomplete. Go to Create account and enter the same number and PIN again');
      }
      return me!;
    }
    if (code.trim() != demoOtp) throw AuthError('OTP غلط ہے', 'Wrong OTP');
    final u = users.firstWhere((u) => u.phone == cleanPhone(phone));
    currentId = u.id;
    await _p.setString('me', u.id);
    notifyListeners();
    return u;
  }

  /// Signed in with Google but the account form is not filled in yet.
  bool get needsProfile => serverMode && _db.auth.currentUser != null && me == null && !loading && isGoogleUser;
  bool get isGoogleUser => !(_db.auth.currentUser?.email ?? '').endsWith('@phone.casediary.app') && _db.auth.currentUser != null;
  String get googleName => '${_db.auth.currentUser?.userMetadata?['full_name'] ?? _db.auth.currentUser?.userMetadata?['name'] ?? ''}';
  String get googleEmail => _db.auth.currentUser?.email ?? '';

  /// Changes the sign-in secret (old 6 digit PIN) to a strong password.
  Future<void> changePassword(String password) async {
    final weak = passwordProblem(password);
    if (weak != null) throw weak;
    try {
      await _db.auth.updateUser(UserAttributes(password: password.trim(), data: {'pw': true}));
    } on AuthException catch (e) {
      throw AuthError('پاس ورڈ نہیں بدلا: ${e.message}', 'Password not changed: ${e.message}');
    }
  }

  /// Forgot password: a request to the app team (works signed out; always answers "received").
  Future<void> resetRequest(String phone, String cnic, String contact, String note) async {
    final p = cleanPhone(phone), c = cleanCnic(cnic);
    if (p.isEmpty) throw AuthError('درست موبائل نمبر لکھیں', 'Enter a valid mobile number');
    if (c.isEmpty) throw AuthError('درست شناختی کارڈ نمبر لکھیں', 'Enter a valid ID card number');
    try {
      await _db.rpc('reset_request', params: {'p_phone': p, 'p_cnic': c, 'p_contact': contact.trim(), 'p_note': note.trim()});
    } on PostgrestException catch (e) {
      if (e.message.contains('too many')) throw AuthError('آج بہت درخواستیں ہو چکیں، کل دوبارہ کوشش کریں', 'Too many requests today, try tomorrow');
      throw AuthError('درخواست نہیں گئی: ${e.message}', 'Request not sent: ${e.message}');
    } catch (e) {
      throw _netError(e);
    }
  }

  Future<List<Map<String, dynamic>>> resetRequests() async => List<Map<String, dynamic>>.from(await _db.rpc('reset_requests') as List);
  Future<void> resetReject(String id) => _db.rpc('reset_decide', params: {'p_id': id, 'p_status': 'rejected'});

  /// Team: gives a one-time temporary password; returns it to tell the person by phone.
  Future<String> teamReset(String id) async {
    final r = await _db.functions.invoke('team-reset', body: {'id': id});
    final d = r.data;
    if (d is Map && d['password'] != null) return '${d['password']}';
    throw AuthError('نہیں ہو سکا: ${d is Map ? d['error'] : d}', 'Could not do it: ${d is Map ? d['error'] : d}');
  }

  /// Still signing in with an old 6 digit PIN (not Gmail, password never changed).
  bool get usesOldPin =>
      serverMode && _db.auth.currentUser != null && !isGoogleUser && _db.auth.currentUser?.userMetadata?['pw'] != true;

  /// Gmail sign-in. Android: the phone's own Google account picker; web: Google's page, then back to the site.
  Future<void> signInWithGoogle() async {
    try {
      if (kIsWeb) {
        await _db.auth.signInWithOAuth(OAuthProvider.google, redirectTo: 'https://khalidsaqib1510-commits.github.io/Case-diary/');
        return;
      }
      final g = GoogleSignIn.instance;
      await g.initialize(serverClientId: googleWebClientId);
      final acc = await g.authenticate();
      final idToken = acc.authentication.idToken;
      if (idToken == null) throw AuthError('Google سے تصدیق نہیں ملی', 'Google did not confirm the account');
      await _db.auth.signInWithIdToken(provider: OAuthProvider.google, idToken: idToken, captchaToken: Captcha.take());
      await refresh();
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) throw AuthError('Google لاگ ان روک دیا گیا', 'Google sign-in was cancelled');
      throw AuthError('Google لاگ ان نہیں ہو سکا (${e.code.name})', 'Google sign-in failed (${e.code.name})');
    } on AuthException catch (e) {
      throw AuthError('Google لاگ ان نہیں ہو سکا: ${e.message}', 'Google sign-in failed: ${e.message}');
    }
  }

  /// Validates a new account before the OTP / PIN step. One account per CNIC and per number.
  Future<void> checkSignup({required Role role, required String name, required String phone, required String cnic, String license = '', String code = '',
      bool noLicence = false}) async {
    if (name.trim().length < 3) throw AuthError('پورا نام لکھیں', 'Enter your full name');
    if (cleanPhone(phone).isEmpty) throw AuthError('درست موبائل نمبر لکھیں، جیسے 03001234567', 'Enter a valid mobile number, e.g. 03001234567');
    if (cleanCnic(cnic).isEmpty) throw activeCountry.code == 'PK' ? AuthError('شناختی کارڈ کے 13 ہندسے لکھیں', 'Enter the 13 digit CNIC') : AuthError('${activeCountry.idUr} کا درست نمبر لکھیں', 'Enter a valid ${activeCountry.idEn} number');
    if (role == Role.lawyer && license.trim().isEmpty && !noLicence) throw AuthError('بار لائسنس نمبر لکھیں', 'Enter your bar licence number');
    if (role == Role.admin && (serverMode || code.trim() != adminCode)) throw AuthError('ٹیم کوڈ غلط ہے', 'Wrong team code');
    String? taken;
    if (serverMode) {
      try {
        taken = await _db.rpc('account_exists', params: {'p_cnic': cleanCnic(cnic), 'p_phone': cleanPhone(phone)}) as String?;
      } catch (e) {
        throw _netError(e);
      }
    } else {
      taken = users.any((u) => u.cnic == cleanCnic(cnic)) ? 'cnic' : users.any((u) => u.phone == cleanPhone(phone)) ? 'phone' : null;
    }
    if (taken == 'cnic') throw AuthError('اس شناختی کارڈ پر پہلے سے اکاؤنٹ موجود ہے', 'An account already exists for this CNIC');
    if (taken == 'phone') throw AuthError('اس نمبر پر پہلے سے اکاؤنٹ موجود ہے', 'An account already exists on this number');
  }

  /// [code] is the OTP in demo mode, the new PIN in server mode.
  Future<AppUser> signup({required Role role, required String name, required String phone, required String cnic,
      String license = '', String barCouncil = '', String barId = '', String city = '', String profession = '', required String code,
      String reviewNote = '', String reviewContact = ''}) async {
    if (serverMode) {
      final google = isGoogleUser;
      if (!google) {
        final weak = passwordProblem(code);
        if (weak != null) throw weak;
      }
      try {
        String uid;
        if (google) {
          uid = _db.auth.currentUser!.id;
        } else try {
          final res = await _db.auth.signUp(email: _loginEmail(phone), password: code.trim(), captchaToken: Captcha.take(), data: {'pw': true});
          if (res.session == null) {
            throw AuthError('server پر Confirm email بند کرنا باقی ہے', 'Confirm email must be turned off on the server');
          }
          uid = res.user!.id;
        } on AuthException catch (e) {
          // A half-made account (login made, profile not saved) is finished here with the same PIN.
          if (!e.message.toLowerCase().contains('already')) rethrow;
          try {
            final r = await _db.auth.signInWithPassword(email: _loginEmail(phone), password: code.trim(), captchaToken: Captcha.take());
            uid = r.user!.id;
          } on AuthException {
            throw AuthError('اس نمبر پر پہلے سے اکاؤنٹ ہے۔ پچھلی بار والا پاس ورڈ لکھیں یا لاگ ان کریں',
                'This number already has an account. Use the password you chose before, or sign in');
          }
          final have = await _db.from('profiles').select('id').eq('id', uid).maybeSingle();
          if (have != null) {
            await refresh();
            return me!;
          }
        }
        await _db.from('profiles').insert({
          'id': uid, 'role': role.name, 'name': name.trim(), 'phone': cleanPhone(phone), 'cnic': cleanCnic(cnic),
          'license': license.trim(), 'bar_council': barCouncil.trim(),
          'terms_accepted_at': DateTime.now().toUtc().toIso8601String(),
          'city': city.trim(), 'profession': profession.trim(),
          if (barId.isNotEmpty) 'bar_id': barId,
          if (role == Role.lawyer && (reviewNote.trim().isNotEmpty || license.trim().isEmpty)) ...{
            'review_reason': 'licence_problem', 'review_note': reviewNote.trim(), 'review_contact': reviewContact.trim(),
          },
        });
        try {
          await _db.rpc('set_my_country', params: {'p_country': country});
        } catch (_) {}
      } on AuthError {
        rethrow;
      } on AuthException catch (e) {
        throw AuthError('اکاؤنٹ نہیں بن سکا: ${e.message}', 'Could not create the account: ${e.message}');
      } on PostgrestException catch (e) {
        throw AuthError('اکاؤنٹ محفوظ نہیں ہو سکا: ${e.message}', 'Could not save the account: ${e.message}');
      } catch (e) {
        throw _netError(e);
      }
      await refresh();
      return me!;
    }
    if (code.trim() != demoOtp) throw AuthError('OTP غلط ہے', 'Wrong OTP');
    final u = AppUser(
      id: uuid(), role: role, name: name.trim(), phone: cleanPhone(phone), cnic: cleanCnic(cnic),
      license: license.trim(), barCouncil: barCouncil.trim(), city: city.trim(), profession: profession.trim(),
      approved: true, created: today(), barId: barId,
    );
    users.add(u);
    currentId = u.id;
    await _p.setString('me', u.id);
    await _save();
    return u;
  }

  Future<void> logout() async {
    if (serverMode) await _p.remove('admin_return');
    await _p.remove('case_pin'); // a forgotten short PIN is reset by signing in again
    if (serverMode && !kIsWeb && isGoogleUser) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {}
    }
    isDemo = false;
    currentId = null;
    personalView = false;
    shares = [];
    threads = [];
    teamPerms = {};
    if (serverMode) {
      await _db.auth.signOut();
      users = [];
      cases = [];
      follows = [];
    } else {
      await _p.remove('me');
    }
    notifyListeners();
  }

  // ---------------- scanned documents and files of a case ----------------

  Future<List<Map<String, dynamic>>> caseFiles(String caseId) async => List<Map<String, dynamic>>.from(
      await _db.from('case_files').select().eq('case_id', caseId).order('created_at', ascending: false));

  /// {'used': bytes, 'cap': bytes} for the signed-in account.
  Future<Map<String, dynamic>> fileQuota() async => Map<String, dynamic>.from(await _db.rpc('file_quota') as Map);

  Future<String> uploadCaseFile(String caseId, Uint8List bytes, String name, String ext,
      {int pages = 0, String kind = 'scan'}) async {
    final e = ext.toLowerCase();
    final mime = e == 'pdf' ? 'application/pdf' : (e == 'png' ? 'image/png' : 'image/jpeg');
    final path = '$currentId/$caseId/${DateTime.now().millisecondsSinceEpoch}.$e';
    await _db.storage.from('case-files').uploadBinary(path, bytes, fileOptions: FileOptions(contentType: mime));
    try {
      final r = await _db
          .from('case_files')
          .insert({'case_id': caseId, 'name': name, 'path': path, 'size': bytes.length, 'pages': pages, 'kind': kind})
          .select('id')
          .single();
      return r['id'] as String;
    } catch (_) {
      await _db.storage.from('case-files').remove([path]);
      rethrow;
    }
  }

  Future<Uint8List> downloadCaseFile(String path) => _db.storage.from('case-files').download(path);

  Future<String> caseFileUrl(String path) => _db.storage.from('case-files').createSignedUrl(path, 600);

  Future<void> renameCaseFile(String id, String name) => _db.from('case_files').update({'name': name}).eq('id', id);

  Future<void> deleteCaseFile(Map<String, dynamic> f) async {
    await _db.storage.from('case-files').remove([f['path'] as String]);
    await _db.from('case_files').delete().eq('id', f['id']);
  }

  // ---------------- QR codes and sharing ----------------

  /// Shares of my cases and cases shared with me (pending and approved), from case_share_list.
  List<Map<String, dynamic>> shares = [];

  Future<void> loadShares() async {
    shares = [];
    if (!serverMode || me?.role != Role.lawyer) return;
    try {
      shares = List<Map<String, dynamic>>.from(await _db.rpc('case_share_list') as List);
    } catch (_) {} // exists once phase11-share.sql has run
  }

  /// The approved share that lets me see someone else's case, if any.
  Map<String, dynamic>? myShareOf(String caseId) =>
      shares.where((s) => s['case_id'] == caseId && s['lawyer_id'] == currentId && s['status'] == 'approved').firstOrNull;

  List<CaseRec> sharedWithMe() => cases.where((c) => c.lawyerId != currentId && myShareOf(c.id) != null).toList();

  List<Map<String, dynamic>> sharesOfCase(String caseId) =>
      shares.where((s) => s['case_id'] == caseId && s['lawyer_id'] != currentId).toList();

  List<Map<String, dynamic>> pendingShareRequests() =>
      shares.where((s) => s['status'] == 'pending' && s['lawyer_id'] != currentId).toList();

  Future<String> myShareCode() async =>
      (await _db.from('profiles').select('share_code').eq('id', currentId!).single())['share_code'] ?? '';

  Future<String> caseShareCode(String caseId) async =>
      (await _db.from('cases').select('share_code').eq('id', caseId).single())['share_code'] ?? '';

  Future<String> renewMyCode() async => await _db.rpc('renew_my_code') as String;
  Future<String> renewCaseCode(String caseId) async => await _db.rpc('renew_case_code', params: {'p_case': caseId}) as String;

  Future<Map<String, dynamic>?> caseByCode(String code) async {
    final r = await _db.rpc('case_by_code', params: {'p_code': code}) as List;
    return r.isEmpty ? null : Map<String, dynamic>.from(r.first);
  }

  Future<Map<String, dynamic>?> lawyerByCode(String code) async {
    final r = await _db.rpc('lawyer_by_code', params: {'p_code': code}) as List;
    return r.isEmpty ? null : Map<String, dynamic>.from(r.first);
  }

  Future<void> requestCaseShare(String code, String level) async {
    await _db.rpc('request_case_share', params: {'p_code': code, 'p_level': level});
    await loadShares();
    notifyListeners();
  }

  Future<void> decideCaseShare(String id, String status, String level) async {
    await _db.rpc('decide_case_share', params: {'p_id': id, 'p_status': status, 'p_level': level});
    await refresh();
  }

  Future<void> leaveCaseShare(String caseId) async {
    await _db.rpc('leave_case_share', params: {'p_case': caseId});
    await refresh();
  }

  Future<String> connectLawyer(String code, {String? followId}) async {
    final name = await _db.rpc('connect_lawyer', params: {'p_code': code, 'p_follow': followId}) as String;
    if (followId != null) await refresh();
    return name;
  }

  Future<String> followByCode(String code) async {
    final title = await _db.rpc('follow_by_code', params: {'p_code': code}) as String;
    await refresh();
    return title;
  }

  Future<List<Map<String, dynamic>>> myLawyerRequests() async {
    try {
      return List<Map<String, dynamic>>.from(await _db.rpc('my_lawyer_requests') as List);
    } catch (_) {
      return [];
    }
  }

  Future<void> decideLawyerRequest(String id, bool ok, List<String> caseIds) async {
    await _db.rpc('decide_lawyer_request', params: {'p_id': id, 'p_ok': ok, 'p_cases': caseIds});
    await refresh();
  }

  // ---------------- messages ----------------

  /// Inbox rows from my_threads (case threads and direct lawyer threads), newest first.
  List<Map<String, dynamic>> threads = [];

  static String threadKey(Map<String, dynamic> r) =>
      r['kind'] == 'direct' ? 'd:${r['link_id']}' : 'c:${r['case_id']}:${r['client_id'] ?? 'team'}';

  String _seenKey(String k) => 'seen:$currentId:$k';
  bool isUnread(Map<String, dynamic> r) {
    if (r['last_mine'] == true) return false;
    final seen = DateTime.tryParse(_p.getString(_seenKey(threadKey(r))) ?? '');
    final last = DateTime.tryParse('${r['last_at']}');
    return last != null && (seen == null || last.isAfter(seen));
  }

  int get unreadCount => threads.where(isUnread).length;

  Future<void> markSeen(String key) async {
    await _p.setString(_seenKey(key), DateTime.now().toUtc().toIso8601String());
    notifyListeners();
  }

  Future<void> loadThreads() async {
    threads = [];
    if (!serverMode || me == null) return;
    try {
      threads = List<Map<String, dynamic>>.from(await _db.rpc('my_threads') as List);
    } catch (_) {} // exists once phase12-messages.sql has run
  }

  Future<void> reloadThreads() async {
    await loadThreads();
    notifyListeners();
  }

  Future<List<Map<String, dynamic>>> caseMessages(String caseId, String? clientId) async {
    var q = _db.from('case_messages').select().eq('case_id', caseId);
    q = clientId == null ? q.isFilter('client_id', null) : q.eq('client_id', clientId);
    final rows = await q.order('created_at', ascending: false).limit(300);
    return List<Map<String, dynamic>>.from(rows).reversed.toList();
  }

  Future<void> sendCaseMessage(String caseId, String? clientId, String body) =>
      _db.from('case_messages').insert({'case_id': caseId, 'client_id': clientId, 'body': body.trim()});

  Future<Map<String, String>> threadNames(String caseId, String? clientId) async {
    final r = await _db.rpc('thread_names', params: {'p_case': caseId, 'p_client': clientId}) as List;
    return {for (final x in r) x['id'] as String: (x['name'] ?? '') as String};
  }

  Future<List<Map<String, dynamic>>> directMessages(String linkId) async {
    final rows = await _db.from('direct_messages').select().eq('link_id', linkId).order('created_at', ascending: false).limit(300);
    return List<Map<String, dynamic>>.from(rows).reversed.toList();
  }

  Future<void> sendDirect(String linkId, String body) => _db.from('direct_messages').insert({'link_id': linkId, 'body': body.trim()});

  Future<List<Map<String, dynamic>>> myLinks() async => List<Map<String, dynamic>>.from(await _db.rpc('my_links') as List);

  Future<String> linkLawyer({String? code, String? phone}) async =>
      await _db.rpc('link_lawyer', params: {'p_code': code, 'p_phone': phone == null ? null : cleanPhone(phone)}) as String;

  Future<void> decideLink(String id, String action) => _db.rpc('decide_link', params: {'p_id': id, 'p_action': action});

  Future<void> reportMessage(String kind, String id, String reason) =>
      _db.rpc('report_message', params: {'p_kind': kind, 'p_id': id, 'p_reason': reason});

  Future<List<Map<String, dynamic>>> openMessageReports() async =>
      List<Map<String, dynamic>>.from(await _db.rpc('open_message_reports') as List);

  Future<void> closeMessageReport(String id) => _db.rpc('close_message_report', params: {'p_id': id});

  // ---------------- directory, results, posts ----------------

  Future<Map<String, dynamic>> myPublicProfile() async {
    const base = 'bio,fields,practice_since,listed,show_phone,city,pinned,courts,photo_path,web_listed,office_address,office_photos,address,show_address';
    try {
      return Map<String, dynamic>.from(await _db.from('profiles')
          .select('$base,public_profile,bio_public,contact_email,pub_phone,pub_email,pub_address,pub_photo,pub_status')
          .eq('id', currentId!).single());
    } on PostgrestException {
      return Map<String, dynamic>.from(await _db.from('profiles').select(base).eq('id', currentId!).single()); // before phase24
    }
  }

  Future<void> savePublicProfile({required bool public, required String bio, required String email, required bool phone,
          required bool showEmail, required bool address, required bool photo, required bool status}) =>
      _db.rpc('save_public_profile', params: {
        'p_public': public, 'p_bio': bio, 'p_email': email, 'p_pub_phone': phone, 'p_pub_email': showEmail,
        'p_pub_address': address, 'p_pub_photo': photo, 'p_pub_status': status,
      });

  Future<List<Map<String, dynamic>>> peopleSearch({String q = '', String countryCode = '', String city = '', String role = ''}) async =>
      List<Map<String, dynamic>>.from(await _db.rpc('people_search',
          params: {'p_q': q, 'p_country': countryCode, 'p_city': city, 'p_role': role}) as List);

  Future<void> saveMyProfile({required String bio, required List<String> fields, int? since, required bool listed,
          required bool showPhone, required String city, String pinned = '', List<String> courts = const [], bool web = false}) =>
      _db.rpc('save_my_profile', params: {
        'p_bio': bio, 'p_fields': fields, 'p_since': since, 'p_listed': listed, 'p_show_phone': showPhone, 'p_city': city,
        'p_pinned': pinned, 'p_courts': courts, 'p_web': web,
      });

  // ---------------- profile photo (DP) ----------------

  /// Storage path of my photo in the public "avatars" bucket, '' when none.
  String myPhoto = '';

  Future<void> loadMyPhoto() async {
    try {
      final r = await _db.from('profiles').select('photo_path').eq('id', currentId!).single();
      myPhoto = r['photo_path'] ?? '';
    } catch (_) {
      myPhoto = '';
    }
    try {
      final r = await _db.from('profiles').select('is_demo').eq('id', currentId!).single();
      isDemo = r['is_demo'] == true;
    } catch (_) {
      isDemo = false;
    }
  }

  // ---------------- login by ID card, ID copies, suggestions ----------------

  /// Signs in with an ID card number and PIN through the login-id server function.
  /// Mobile number sign-in through the server function, which knows each account's real login address.
  Future<bool> _loginByServer(String phone, String pw) async {
    try {
      final r = await _db.functions.invoke('login-id', body: {'phone': phone, 'pin': pw, 'captcha': ''});
      final token = (r.data as Map?)?['refresh_token'] as String?;
      if (token == null) return false;
      await _db.auth.setSession(token);
      return true;
    } on FunctionException catch (e) {
      if (e.status == 429) throw AuthError('بہت زیادہ غلط کوششیں، 15 منٹ بعد دوبارہ کوشش کریں', 'Too many wrong tries, try again in 15 minutes');
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<void> loginWithId(String cnic, String pin) async {
    // old accounts: the 6 digit PIN; new and reset accounts: a password (the server takes 6 to 72 characters)
    final pw = pin.trim();
    if (pw.length < 6 || pw.length > 72) {
      throw AuthError('پاس ورڈ لکھیں (پرانے اکاؤنٹ میں 6 ہندسوں کا PIN)', 'Enter your password (old accounts: the 6 digit PIN)');
    }
    final id = cnic.toUpperCase().replaceAll(RegExp(r'[^0-9A-Z]'), '');
    if (id.length < 5) throw AuthError('شناختی کارڈ نمبر لکھیں', 'Enter the ID card number');
    try {
      final r = await _db.functions.invoke('login-id', body: {'cnic': id, 'pin': pw, 'captcha': Captcha.take() ?? ''});
      final token = (r.data as Map?)?['refresh_token'] as String?;
      if (token == null) throw AuthError('شناختی کارڈ نمبر یا پاس ورڈ غلط ہے۔ اگر اکاؤنٹ Gmail سے بنایا تھا تو Google والا بٹن دبائیں۔', 'Wrong ID card number or password. If you made the account with Gmail, tap the Google button.');
      await _db.auth.setSession(token);
    } on FunctionException catch (e) {
      if (e.status == 429) throw AuthError('بہت زیادہ غلط کوششیں، 15 منٹ بعد دوبارہ کوشش کریں', 'Too many wrong tries, try again in 15 minutes');
      if (e.status == 404) throw AuthError('یہ سہولت ابھی سرور پر شروع نہیں ہوئی', 'This is not switched on on the server yet');
      throw AuthError('شناختی کارڈ نمبر یا پاس ورڈ غلط ہے۔ اگر اکاؤنٹ Gmail سے بنایا تھا تو Google والا بٹن دبائیں۔', 'Wrong ID card number or password. If you made the account with Gmail, tap the Google button.');
    } on AuthError {
      rethrow;
    } catch (e) {
      throw _netError(e);
    }
    await refresh();
  }

  Future<Map<String, dynamic>?> myIdDocs() async {
    final r = await _db.rpc('id_docs_of', params: {'p_user': currentId}) as List;
    return r.isEmpty ? null : Map<String, dynamic>.from(r.first);
  }

  Future<Map<String, dynamic>?> idDocsOf(String userId) async {
    final r = await _db.rpc('id_docs_of', params: {'p_user': userId}) as List;
    return r.isEmpty ? null : Map<String, dynamic>.from(r.first);
  }

  Future<String> uploadIdDoc(Uint8List bytes, String side) async {
    final path = '$currentId/$side-${DateTime.now().millisecondsSinceEpoch}.jpg';
    await _db.storage.from('id-docs').uploadBinary(path, bytes, fileOptions: const FileOptions(contentType: 'image/jpeg'));
    return path;
  }

  Future<void> setIdDocs(String front, String back) => _db.rpc('set_my_id_docs', params: {'p_front': front, 'p_back': back});

  Future<void> deleteIdDoc(String path) async {
    try {
      await _db.storage.from('id-docs').remove([path]);
    } catch (_) {}
  }

  Future<String> idDocUrl(String path) => _db.storage.from('id-docs').createSignedUrl(path, 300);

  Future<void> sendSuggestion(String country, String topic, String body) =>
      _db.from('suggestions').insert({'country': country, 'topic': topic, 'body': body});

  Future<List<Map<String, dynamic>>> suggestionList([String country = '']) async =>
      List<Map<String, dynamic>>.from(await _db.rpc('suggestion_list', params: {'p_country': country}) as List);

  Future<void> replySuggestion(String id, String reply) => _db.rpc('reply_suggestion', params: {'p_id': id, 'p_reply': reply});

  Future<List<Map<String, dynamic>>> mySuggestions() async => List<Map<String, dynamic>>.from(await _db
      .from('suggestions').select().eq('author', currentId!).order('created_at', ascending: false).limit(50));

  Future<void> setSuggestionStatus(String id, String status) =>
      _db.rpc('set_suggestion_status', params: {'p_id': id, 'p_status': status});

  // ---------------- AI Team Service (demo / training) accounts ----------------

  /// This account is a demo account (made-up names, no contact allowed).
  bool isDemo = false;

  /// The owner opened a demo account and can come back without the PIN.
  bool get canReturnToAdmin => (_p.getString('admin_return') ?? '').isNotEmpty;

  Future<List<Map<String, dynamic>>> demoList() async => List<Map<String, dynamic>>.from(await _db.rpc('demo_list') as List);

  Future<void> seedDemo() => _db.rpc('seed_demo');

  /// Makes the missing demo accounts (each with its own random PIN), comes back to the owner's
  /// session, marks them as demo and fills them with example data.
  /// The owner makes a new AI Team Service account (server function ai-account: no ID card, licence or captcha).
  Future<void> aiMake({required String name, required String cls, required String sub, required String voice}) async {
    final r = await _db.functions.invoke('ai-account', body: {'action': 'make', 'name': name, 'class': cls, 'sub': sub, 'voice': voice});
    final d = r.data;
    if (d is Map && d['error'] != null) throw AuthError('${d['error']}', '${d['error']}');
  }

  /// The owner changes an AI persona, or locks / unlocks it.
  Future<void> aiEdit(String id, {String? name, String? sub, String? voice, bool? locked}) =>
      _db.rpc('ai_account_edit', params: {'p_user': id, 'p_name': name, 'p_sub': sub, 'p_voice': voice, 'p_locked': locked});

  /// The owner, or a team member with the 'ai' permission, opens an AI account; their own sign-in is kept on
  /// this phone to come back.
  Future<void> openDemo(Map<String, dynamic> d) async {
    final r = await _db.functions.invoke('ai-account', body: {'action': 'open', 'id': d['user_id']});
    final data = r.data;
    final hash = data is Map ? '${data['token_hash'] ?? ''}' : '';
    if (hash.isEmpty) throw AuthError('کھول نہیں سکے', data is Map ? '${data['error'] ?? 'Could not open'}' : 'Could not open');
    final token = _db.auth.currentSession?.refreshToken;
    if (token != null && !isDemo) await _p.setString('admin_return', token);
    personalView = false;
    await _db.auth.verifyOTP(type: OtpType.magiclink, tokenHash: hash);
    await refresh();
  }

  Future<void> backToAdmin() async {
    final token = _p.getString('admin_return') ?? '';
    if (token.isEmpty) return;
    await _p.remove('admin_return');
    await _db.auth.setSession(token);
    await refresh();
  }

  String photoUrl(String path) => path.isEmpty ? '' : _db.storage.from('avatars').getPublicUrl(path);

  Future<void> setMyPhoto(Uint8List bytes, String ext) async {
    final e = ext.toLowerCase() == 'png' ? 'png' : (ext.toLowerCase() == 'webp' ? 'webp' : 'jpg');
    final mime = e == 'png' ? 'image/png' : (e == 'webp' ? 'image/webp' : 'image/jpeg');
    final path = '$currentId/${DateTime.now().millisecondsSinceEpoch}.$e';
    await _db.storage.from('avatars').uploadBinary(path, bytes, fileOptions: FileOptions(contentType: mime));
    await _db.rpc('set_my_photo', params: {'p_path': path});
    final old = myPhoto;
    myPhoto = path;
    if (old.isNotEmpty) {
      try {
        await _db.storage.from('avatars').remove([old]);
      } catch (_) {}
    }
    notifyListeners();
  }

  /// Uploads one office photo to the public avatars bucket and returns its path.
  Future<String> uploadOfficePhoto(Uint8List bytes, String ext) async {
    final e = ext.toLowerCase() == 'png' ? 'png' : 'jpg';
    final path = '$currentId/office-${DateTime.now().millisecondsSinceEpoch}.$e';
    await _db.storage.from('avatars').uploadBinary(path, bytes, fileOptions: FileOptions(contentType: e == 'png' ? 'image/png' : 'image/jpeg'));
    return path;
  }

  Future<void> removeAvatarFile(String path) async {
    try {
      await _db.storage.from('avatars').remove([path]);
    } catch (_) {}
  }

  Future<void> saveOffice(String address, List<String> photos) =>
      _db.rpc('save_office', params: {'p_address': address, 'p_photos': photos});

  Future<void> saveMyContact(String address, bool showAddress, bool showPhone) =>
      _db.rpc('save_my_contact', params: {'p_address': address, 'p_show_address': showAddress, 'p_show_phone': showPhone});

  Future<Map<String, dynamic>?> personCard(String id) async {
    final r = await _db.rpc('person_card', params: {'p_id': id}) as List;
    return r.isEmpty ? null : Map<String, dynamic>.from(r.first);
  }

  // ---------------- 24-hour status ----------------
  Future<List<Map<String, dynamic>>> statusesOf(String userId) async =>
      List<Map<String, dynamic>>.from(await _db.rpc('statuses_of', params: {'p_user': userId}) as List);
  Future<void> addStatus(String body) => _db.rpc('add_status', params: {'p_body': body});
  Future<void> deleteStatus(String id) => _db.rpc('delete_status', params: {'p_id': id});

  Future<void> removeMyPhoto() async {
    final old = myPhoto;
    await _db.rpc('set_my_photo', params: {'p_path': ''});
    myPhoto = '';
    if (old.isNotEmpty) {
      try {
        await _db.storage.from('avatars').remove([old]);
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<List<Map<String, dynamic>>> directory(
      {String q = '', String field = '', String? barId, String city = '', String court = '', String countryCode = ''}) async {
    final p = {'p_q': q, 'p_field': field, 'p_bar': barId, 'p_city': city, 'p_court': court};
    try {
      return List<Map<String, dynamic>>.from(await _db.rpc('directory', params: {...p, 'p_country': countryCode}) as List);
    } on PostgrestException {
      if (countryCode.isNotEmpty && countryCode != 'PK') return []; // before phase19 every lawyer is Pakistani
      return List<Map<String, dynamic>>.from(await _db.rpc('directory', params: p) as List);
    }
  }

  Future<void> countResult(String caseId, String fileId, String result) =>
      _db.rpc('count_result', params: {'p_case': caseId, 'p_file': fileId, 'p_result': result});

  Future<List<Map<String, dynamic>>> myResults() async => List<Map<String, dynamic>>.from(
      await _db.from('lawyer_results').select('id,case_id,result,created_at').eq('lawyer_id', currentId!).order('created_at', ascending: false));

  Future<void> uncountResult(String id) => _db.rpc('uncount_result', params: {'p_id': id});

  Future<List<Map<String, dynamic>>> postFeed({String kind = '', String field = '', String q = '', String? before}) async =>
      List<Map<String, dynamic>>.from(
          await _db.rpc('post_feed', params: {'p_kind': kind, 'p_field': field, 'p_q': q, 'p_before': before}) as List);

  Future<Map<String, dynamic>?> postById(String id) async {
    final r = await _db.rpc('post_feed', params: {'p_kind': '', 'p_field': '', 'p_q': '', 'p_before': null}) as List;
    final hit = r.where((x) => x['id'] == id).firstOrNull;
    if (hit != null) return Map<String, dynamic>.from(hit);
    final p = await _db.rpc('public_post', params: {'p_id': id}) as List;
    return p.isEmpty ? null : {...Map<String, dynamic>.from(p.first), 'id': id};
  }

  Future<Map<String, dynamic>?> publicPost(String id) async {
    final p = await _db.rpc('public_post', params: {'p_id': id}) as List;
    return p.isEmpty ? null : Map<String, dynamic>.from(p.first);
  }

  Future<void> addPost(String kind, String field, String title, String body) =>
      _db.from('posts').insert({'kind': kind, 'field': field, 'title': title.trim(), 'body': body.trim()});

  Future<void> deletePost(String id) => _db.from('posts').delete().eq('id', id);

  Future<List<Map<String, dynamic>>> postComments(String postId) async =>
      List<Map<String, dynamic>>.from(await _db.rpc('post_comments_of', params: {'p_post': postId}) as List);

  Future<void> addComment(String postId, String body) => _db.from('post_comments').insert({'post_id': postId, 'body': body.trim()});

  Future<void> deleteComment(String id) => _db.from('post_comments').delete().eq('id', id);

  Future<void> vote(String postId, int? value) async {
    if (value == null) {
      await _db.from('post_votes').delete().eq('post_id', postId).eq('user_id', currentId!);
    } else {
      await _db.from('post_votes').upsert({'post_id': postId, 'user_id': currentId, 'value': value});
    }
  }

  Future<void> reportContent(String kind, String id, String reason) =>
      _db.rpc('report_content', params: {'p_kind': kind, 'p_id': id, 'p_reason': reason});

  Future<void> hideContent(String kind, String id, bool hidden) =>
      _db.rpc('hide_content', params: {'p_kind': kind, 'p_id': id, 'p_hidden': hidden});

  // ---------------- app team (owner + employees) ----------------

  /// Sections this user may open in the team page; the owner (role admin) has all of them.
  Set<String> teamPerms = {};
  bool teamSuspended = false;
  String teamTitle = '';

  /// A team member who switched to their own lawyer/client/court screen.
  bool personalView = false;

  bool get isOwner => me?.role == Role.admin;
  bool get isTeam => isOwner || teamPerms.isNotEmpty;
  bool can(String perm) => isOwner || teamPerms.contains(perm);

  static const allPerms = ['lawyers', 'public', 'search', 'report', 'bars', 'courts', 'broadcast', 'posts', 'ai'];

  Future<void> loadMyTeam() async {
    teamPerms = {};
    teamSuspended = false;
    teamTitle = '';
    if (!serverMode || me == null || me!.role == Role.admin) return;
    try {
      final r = await _db.rpc('my_team');
      if (r is Map) {
        teamPerms = {for (final p in (r['perms'] as List? ?? [])) p.toString()};
        teamSuspended = r['status'] == 'suspended';
        teamTitle = (r['title'] ?? '').toString();
      }
    } catch (_) {} // my_team exists once phase9.sql has run
  }

  void setPersonalView(bool v) {
    personalView = v;
    notifyListeners();
  }

  Future<List<Map<String, dynamic>>> teamList() async =>
      List<Map<String, dynamic>>.from(await _db.rpc('team_list') as List);

  Future<void> teamAdd(String phone, List<String> perms, String preset, String title) => _db.rpc('team_add',
      params: {'p_phone': cleanPhone(phone), 'p_perms': perms, 'p_preset': preset, 'p_title': title});

  Future<void> teamUpdate(String userId, List<String> perms, String preset, String title, bool active) => _db.rpc('team_update',
      params: {'p_user': userId, 'p_perms': perms, 'p_preset': preset, 'p_title': title, 'p_status': active ? 'active' : 'suspended'});

  Future<void> teamRemove(String userId) => _db.rpc('team_remove', params: {'p_user': userId});

  Future<List<Map<String, dynamic>>> teamLog({String? actor}) async {
    var q = _db.from('team_log').select();
    if (actor != null) q = q.eq('actor', actor);
    return List<Map<String, dynamic>>.from(await q.order('created_at', ascending: false).limit(300));
  }

  // ---------------- admin ----------------

  List<AppUser> get lawyers => users.where((u) => u.role == Role.lawyer).toList();
  List<AppUser> get clients => users.where((u) => u.role == Role.client || u.role == Role.clerk).toList();

  // ---------------- licence review and clerks (phase30) ----------------

  Future<List<Map<String, dynamic>>> lawyerReviews() async =>
      List<Map<String, dynamic>>.from(await _db.rpc('lawyer_reviews') as List);

  Future<void> lawyerReviewDecide(String userId, String decision, String reply) async {
    await _db.rpc('lawyer_review_decide', params: {'p_user': userId, 'p_decision': decision, 'p_reply': reply});
    await refresh();
  }

  Future<void> lawyerReviewRequest({required String note, required String contact, required String license}) async {
    await _db.rpc('lawyer_review_request', params: {'p_reason': 'licence_problem', 'p_note': note, 'p_contact': contact, 'p_license': license});
    await refresh();
  }

  /// Team only: every lawyer account on a licence number.
  Future<List<Map<String, dynamic>>> lawyersByLicence(String licence) async =>
      List<Map<String, dynamic>>.from(await _db.rpc('lawyers_by_licence', params: {'p_license': licence}) as List);

  Future<void> lawyerExplain(String note, String contact) async {
    await _db.rpc('lawyer_explain', params: {'p_note': note, 'p_contact': contact});
    await refresh();
  }

  Future<void> becomeClerk(bool on) async {
    await _db.rpc('become_clerk', params: {'p_on': on});
    await refresh();
  }

  /// Returns the lawyer's name.
  Future<String> clerkRequest(String lawyerPhoneOrCode) async {
    final v = lawyerPhoneOrCode.trim();
    final phone = cleanPhone(v);
    final n = '${await _db.rpc('clerk_request', params: {'p_lawyer': phone.isEmpty ? v : phone})}';
    await refresh();
    return n;
  }

  Future<void> clerkDecide(String linkId, String status) async {
    await _db.rpc('clerk_decide', params: {'p_link': linkId, 'p_status': status});
    await refresh();
  }

  Future<void> setApproved(String userId, bool v) async {
    if (serverMode) {
      try {
        await _db.rpc('set_lawyer_approved', params: {'p_user': userId, 'p_ok': v});
      } catch (_) {
        // before phase9.sql the owner changes the profile directly
        await _db.from('profiles').update({'approved': v}).eq('id', userId);
      }
      return refresh();
    }
    users.firstWhere((u) => u.id == userId).approved = v;
    await _save();
  }

  // ---------------- lawyer cases ----------------

  /// Whose case diary this account works on: the lawyer's own, or for a clerk the linked lawyer's.
  String? get diaryOwnerId => me?.role == Role.clerk ? clerkLawyerId : currentId;
  bool get isClerk => me?.role == Role.clerk;
  String? clerkLawyerId;
  List<Map<String, dynamic>> clerkLinks = [];

  List<CaseRec> myCases() => cases.where((c) => c.lawyerId == diaryOwnerId).toList();

  CaseRec? caseById(String id) => cases.where((c) => c.id == id).firstOrNull;

  CaseRec newCase() => CaseRec(id: uuid(), lawyerId: diaryOwnerId!, created: today());

  Future<void> saveCase(CaseRec c) async {
    if (serverMode) {
      try {
        await _db.from('cases').upsert({..._caseToRow(c), if (_shared) 'our_side': c.side});
      } catch (e) {
        if (!_shared || !'$e'.contains('our_side')) rethrow;
        _shared = false;
        await _db.from('cases').upsert(_caseToRow(c));
      }
      return refresh();
    }
    if (!cases.contains(c)) cases.add(c);
    await _save();
  }

  /// The lawyer's own classes: names used on cases, plus new ones not used yet (kept on this phone).
  List<String> myLabels() {
    final s = <String>{...(_p.getStringList('case_labels') ?? [])};
    for (final c in myCases()) {
      s.addAll(c.labels);
    }
    return s.toList()..sort();
  }

  Future<void> addLabel(String name) async {
    final l = _p.getStringList('case_labels') ?? [];
    if (!l.contains(name)) await _p.setStringList('case_labels', [...l, name]);
    notifyListeners();
  }

  /// Puts a case in or out of classes. Only the names change; the case stays as it is.
  Future<void> setLabels(CaseRec c, List<String> labels, {bool quiet = false}) async {
    c.labels = labels.toSet().toList();
    if (serverMode) {
      await _db.from('cases').update({'labels': c.labels}).eq('id', c.id);
      c.hadLabels = true;
    } else {
      await _save();
    }
    if (!quiet) notifyListeners();
  }

  /// Renames or deletes a class (newName null): only the name leaves the cases; no case is ever deleted.
  Future<void> renameLabel(String name, String? newName) async {
    final l = (_p.getStringList('case_labels') ?? [])..remove(name);
    if (newName != null && newName.isNotEmpty && !l.contains(newName)) l.add(newName);
    await _p.setStringList('case_labels', l);
    for (final c in myCases().where((c) => c.labels.contains(name)).toList()) {
      final next = [...c.labels]..remove(name);
      if (newName != null && newName.isNotEmpty) next.add(newName);
      await setLabels(c, next, quiet: true);
    }
    notifyListeners();
  }

  Future<void> deleteCase(CaseRec c) async {
    if (LocalFiles.supported) {
      try {
        await LocalFiles.I.deleteCase(c.id);
      } catch (_) {}
    }
    if (serverMode) {
      try {
        final files = await caseFiles(c.id);
        if (files.isNotEmpty) await _db.storage.from('case-files').remove([for (final f in files) f['path'] as String]);
      } catch (_) {} // the files table exists once phase10-files.sql has run
      await _db.from('cases').delete().eq('id', c.id);
      return refresh();
    }
    cases.remove(c);
    await _save();
  }

  Future<void> addHearing(CaseRec c, Hearing h, {required bool closed}) async {
    if (serverMode && c.lawyerId != diaryOwnerId) {
      // a lawyer this case was shared with ("record hearings" access)
      await _db.rpc('shared_add_hearing', params: {'p_case': c.id, 'p_hearing': h.toJson(), 'p_closed': closed});
      return refresh();
    }
    c.history.add(h);
    c.history.sort((a, b) => a.date.compareTo(b.date));
    if (h.stage.isNotEmpty) c.stage = h.stage;
    c.next = closed ? '' : h.next;
    c.closed = closed;
    await saveCase(c);
  }

  /// Clients who asked to follow one of this lawyer's cases but are not yet allowed.
  List<(CaseRec, AppUser)> accessRequests() {
    if (serverMode) return _requests;
    final out = <(CaseRec, AppUser)>[];
    for (final c in myCases()) {
      for (final f in follows) {
        if (sameCase(f.courtType, f.caseNo, f.caseYear, c.courtType, c.caseNo, c.caseYear)) {
          final u = users.where((u) => u.id == f.clientId).firstOrNull;
          if (u != null && !c.allowedCnics.contains(u.cnic)) out.add((c, u));
        }
      }
    }
    return out;
  }

  /// Allow: sends the client a link request (the server turns the number into a request the client must accept).
  /// Revoke: ends the link; the client keeps their own record.
  Future<void> allowClient(CaseRec c, String cnic, bool allow) async {
    if (!serverMode) {
      c.allowedCnics.remove(cnic);
      if (allow) c.allowedCnics.add(cnic);
      return saveCase(c);
    }
    if (allow) {
      if (!c.allowedCnics.contains(cnic)) c.allowedCnics.add(cnic);
      await saveCase(c);
    } else {
      final u = users.where((u) => u.cnic == cnic).firstOrNull;
      for (final l in caseLinks.where((l) => l['case_id'] == c.id && (u == null || l['other_id'] == u.id))) {
        await linkEnd('${l['id']}');
      }
    }
    await refresh();
  }

  // ---------------- two-sided lawyer and client links (phase51) ----------------

  /// My links and requests both ways: id, status (pending/active), mine_started, case_id, follow_id, other_id,
  /// other_name, other_phone (when active), title, lawyer_next, lawyer_stage, official_next.
  List<Map<String, dynamic>> caseLinks = [];
  bool linksReady = false; // false until phase51 is on the server

  Future<void> loadCaseLinks() async {
    try {
      caseLinks = [for (final x in await _db.rpc('my_case_links') as List) Map<String, dynamic>.from(x as Map)];
      linksReady = true;
    } catch (_) {
      caseLinks = [];
      linksReady = false;
    }
  }

  List<Map<String, dynamic>> linkRequestsToMe() => [for (final l in caseLinks) if (l['status'] == 'pending' && l['mine_started'] != true) l];
  List<Map<String, dynamic>> linksOfFollow(String followId) => [for (final l in caseLinks) if (l['follow_id'] == followId) l];
  List<Map<String, dynamic>> linksOfCase(String caseId) => [for (final l in caseLinks) if (l['case_id'] == caseId) l];

  Future<T> _linkCall<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on PostgrestException catch (e) {
      final m = e.message;
      if (m.contains('my_case_links') || m.contains('link_') && m.contains('does not exist')) {
        throw AuthError('server پر phase51 چلانا باقی ہے', 'Run phase51 on the server first');
      }
      if (m.contains('too many')) throw AuthError('آج کی حد پوری ہو گئی، کل دوبارہ کوشش کریں', 'Today\'s limit is reached, try again tomorrow');
      if (m.contains('already linked')) {
        throw AuthError('یہ مقدمہ پہلے سے کسی اور وکیل سے جڑا ہے، پہلے وہ تعلق ختم کریں', 'This case is already linked to another lawyer; end that link first');
      }
      throw AuthError(m, m);
    } catch (e) {
      if (e is AuthError) rethrow;
      throw _netError(e);
    }
  }

  /// Finds a lawyer or a public account by the full ID card number: only name, type and city come back.
  Future<Map<String, dynamic>?> findPerson(String cnic, String want) => _linkCall(() async {
        final r = await _db.rpc('link_find_person', params: {'p_cnic': cnic, 'p_want': want}) as List;
        return r.isEmpty ? null : Map<String, dynamic>.from(r.first as Map);
      });

  Future<void> linkRequest({String? caseId, String? followId, required String otherId}) async {
    await _linkCall(() => _db.rpc('link_request', params: {'p_case': caseId, 'p_follow': followId, 'p_other': otherId}));
    await refresh();
  }

  Future<void> linkAccept(String id, String? target) async {
    await _linkCall(() => _db.rpc('link_accept', params: {'p_id': id, 'p_target': target}));
    await refresh();
  }

  Future<void> linkDecline(String id) async {
    await _linkCall(() => _db.rpc('link_decline', params: {'p_id': id}));
    await refresh();
  }

  Future<void> linkEnd(String id) async {
    await _linkCall(() => _db.rpc('link_end', params: {'p_id': id}));
    await loadCaseLinks();
    notifyListeners();
  }

  // ---------------- public / client ----------------

  List<Follow> myFollows() => follows.where((f) => f.clientId == currentId).toList();

  bool _followKind = true; // false until phase27 has added case_kind / province
  bool _followNature = true; // false until phase39 has added case_nature
  bool _shared = true; // false until phase40 has added the shared official records

  /// Shared official records of my cases (phase40), by id.
  Map<String, Map<String, dynamic>> officials = {};

  Future<void> loadOfficials() async {
    if (!_shared) return;
    try {
      final r = await _db.rpc('my_official_cases') as List;
      officials = {for (final o in r) '${o['id']}': Map<String, dynamic>.from(o)};
    } catch (e) {
      officials = {};
      if ('$e'.contains('my_official_cases') || '$e'.contains('PGRST202')) _shared = false;
    }
  }

  /// A date and proceedings read from the official page and confirmed by the person (phase41).
  Future<String> caseFromPortal(String kind, String rowId,
      {required String caseNo, required String next, required String stage, required String proc, required String judge,
      required String portalId, required String raw}) async {
    final r = await _db.rpc('case_from_portal', params: {
      'p_kind': kind, 'p_row': rowId, 'p_case_no': caseNo, 'p_next': next, 'p_stage': stage, 'p_proc': proc,
      'p_judge': judge, 'p_portal_id': portalId, 'p_raw': raw,
    });
    await refresh();
    return '$r';
  }

  Future<List<Map<String, dynamic>>> officialConflicts() async =>
      List<Map<String, dynamic>>.from(await _db.rpc('official_conflicts') as List);

  Future<void> officialSet(String id, String next, {String stage = '', String proc = ''}) =>
      _db.rpc('official_case_update', params: {'p_id': id, 'p_next': next, 'p_stage': stage, 'p_proc': proc, 'p_judge': ''});

  /// Take a case off the shared record (my own copy stays), or join it again.
  Future<void> setShared(String kind, String id, bool joined) async {
    await _db.rpc('unlink_case', params: {'p_kind': kind, 'p_id': id, 'p_unlink': !joined});
    await refresh();
  }

  Map<String, dynamic> _followDetails(Follow f) => {
        if (_followKind) 'case_kind': f.caseKind,
        if (_followKind) 'province': f.province,
        if (_followKind && _followNature) 'case_nature': f.caseNature,
        if (_followKind && _followNature && _shared) 'party_side': f.side,
        'title': f.title.trim(), 'court_name': f.courtName.trim(), 'district': f.district.trim(),
        'court_id': f.courtId.isEmpty ? null : f.courtId, 'lawyer_name': f.lawyerName.trim(),
        'lawyer_phone': f.lawyerPhone.trim().isEmpty ? '' : cleanPhone(f.lawyerPhone), 'next_date': f.next, 'stage': f.stage.trim(),
        'notes': f.notes.trim(), 'history': f.history.map((h) => h.toJson()).toList(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };

  /// Saves the client's own details of a followed case (title, court, lawyer, next date, own hearing notes).
  Future<void> saveFollowDetails(Follow f) async {
    if (serverMode) {
      try {
        try {
          await _db.from('follows').update(_followDetails(f)).eq('id', f.id);
        } catch (e) {
          if (_followNature && '$e'.contains('case_nature')) {
            _followNature = false;
            return await saveFollowDetails(f);
          }
          if (_shared && '$e'.contains('party_side')) {
            _shared = false;
            return await saveFollowDetails(f);
          }
          if (!_followKind || !'$e'.contains('case_kind') && !'$e'.contains('province')) rethrow;
          _followKind = false;
          await _db.from('follows').update(_followDetails(f)).eq('id', f.id);
        }
      } catch (e) {
        if ('$e'.contains('column') || '$e'.contains('PGRST204')) {
          throw AuthError('server پر phase13-own-cases.sql چلانا باقی ہے', 'Run phase13-own-cases.sql on the server first');
        }
        throw _netError(e);
      }
      return refresh();
    }
    await _save();
  }

  Future<void> addOwnHearing(Follow f, Hearing h) async {
    f.history.add(h);
    f.history.sort((a, b) => a.date.compareTo(b.date));
    if (h.stage.isNotEmpty) f.stage = h.stage;
    f.next = h.next;
    await saveFollowDetails(f);
  }

  Future<void> markInvited(Follow f) async {
    if (!serverMode) return;
    try {
      await _db.from('follows').update({'invited_at': DateTime.now().toUtc().toIso8601String()}).eq('id', f.id);
    } catch (_) {}
  }

  /// Next hearings from cause lists of courts on the app, per follow id: (day, stage, court).
  Map<String, (String, String, String)> courtDates = {};

  Future<void> _loadCourtDates() async {
    courtDates = {};
    try {
      final r = await _db.rpc('follow_court_dates') as List;
      for (final x in r) {
        courtDates[x['follow_id']] = ('${x['day']}', x['stage'] ?? '', x['court'] ?? '');
      }
      // the court's own list fills in the client's next date when theirs is empty or already past
      for (final f in myFollows()) {
        final d = courtDates[f.id];
        if (d != null && (f.next.isEmpty || f.next.compareTo(today()) < 0) && d.$1 != f.next) {
          await _db.from('follows').update({'next_date': d.$1}).eq('id', f.id);
          f.next = d.$1;
        }
      }
    } catch (_) {} // exists once phase13-own-cases.sql has run
  }

  Future<List<Map<String, dynamic>>> clientsWaitingForMe() async {
    try {
      return List<Map<String, dynamic>>.from(await _db.rpc('clients_waiting_for_me') as List);
    } catch (_) {
      return [];
    }
  }

  Future<void> adoptFollow(String followId) async {
    await _db.rpc('adopt_follow', params: {'p_follow': followId});
    await refresh();
  }

  Future<void> follow(String courtType, String caseNo, String caseYear, {Follow? details}) async {
    if (caseNo.trim().isEmpty) caseNo = '?${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}'; // number not known
    if (myFollows().any((f) => sameCase(f.courtType, f.caseNo, f.caseYear, courtType, caseNo, caseYear))) {
      throw AuthError('یہ مقدمہ پہلے سے آپ کی لسٹ میں ہے', 'This case is already in your list');
    }
    if (serverMode) {
      try {
        final row = {'client_id': currentId, 'court_type': courtType, 'case_no': caseNo.trim(), 'case_year': caseYear.trim()};
        if (details != null) {
          try {
            try {
              await _db.from('follows').insert({...row, ..._followDetails(details)});
            } catch (e) {
              if (_followNature && '$e'.contains('case_nature')) {
                _followNature = false;
              } else if (_shared && '$e'.contains('party_side')) {
                _shared = false;
              } else {
                if (!_followKind || !'$e'.contains('case_kind') && !'$e'.contains('province')) rethrow;
                _followKind = false;
              }
              await _db.from('follows').insert({...row, ..._followDetails(details)});
            }
            return await refresh();
          } catch (e) {
            if (!'$e'.contains('column') && !'$e'.contains('PGRST204')) rethrow;
            // before phase13-own-cases.sql only the case number can be kept
          }
        }
        await _db.from('follows').insert(row);
      } catch (e) {
        throw _netError(e);
      }
      return refresh();
    }
    final f = details ?? Follow(id: '', clientId: '', courtType: courtType, caseNo: caseNo);
    f
      ..id = uuid()
      ..clientId = currentId!
      ..courtType = courtType
      ..caseNo = caseNo.trim()
      ..caseYear = caseYear.trim()
      ..created = today();
    follows.add(f);
    await _save();
  }

  Future<void> unfollow(Follow f) async {
    if (LocalFiles.supported) {
      try {
        await LocalFiles.I.deleteCase(f.id); // its papers on the phone go with it
      } catch (_) {}
    }
    if (serverMode) {
      await _db.from('follows').delete().eq('id', f.id);
      return refresh();
    }
    follows.remove(f);
    await _save();
  }

  /// The case behind a follow, only when its lawyer has allowed this client: the one the client linked, else the
  /// same court and number, else the same shared official record.
  CaseRec? visibleCase(Follow f) {
    final shared = sharedToMe();
    if (f.linkedCase.isNotEmpty) {
      final c = shared.where((c) => c.id == f.linkedCase).firstOrNull;
      if (c != null) return c;
    }
    for (final c in shared) {
      if (sameCase(c.courtType, c.caseNo, c.caseYear, f.courtType, f.caseNo, f.caseYear)) return c;
    }
    if (f.officialCaseId.isNotEmpty) {
      for (final c in shared) {
        if (c.officialCaseId == f.officialCaseId) return c;
      }
    }
    return null;
  }

  /// Every lawyer's case that allows my ID card number, whether or not I added the case myself.
  List<CaseRec> sharedToMe() {
    final cnic = me?.cnic ?? '';
    if (cnic.isEmpty) return [];
    return [for (final c in cases) if (c.lawyerId != currentId && c.allowedCnics.contains(cnic)) c];
  }

  /// Shared cases that none of my own records points to: they show on my home by themselves.
  List<CaseRec> sharedNotLinked() {
    final linked = {for (final f in myFollows()) visibleCase(f)?.id};
    return [for (final c in sharedToMe()) if (!linked.contains(c.id)) c];
  }

  /// My own records (not yet linked) that look like a shared case: the client is asked whether they are the same.
  List<(CaseRec, Follow)> linkOffers() {
    final out = <(CaseRec, Follow)>[];
    final free = [for (final f in myFollows()) if (visibleCase(f) == null) f];
    for (final c in sharedNotLinked()) {
      for (final f in free) {
        if (_p.getBool('nolink_${c.id}_${f.id}') == true) continue;
        if (_looksSame(c, f)) out.add((c, f));
      }
    }
    return out;
  }

  static Set<String> _words(String s) => {
        for (final w in placeNorm(s).split(RegExp(r'[\s,./()-]+')))
          if (w.length >= 3 && !{'muhammad', 'محمد', 'vs', 'versus', 'بنام', 'others', 'وغیرہ', 'the', 'and'}.contains(w)) w
      };

  bool _looksSame(CaseRec c, Follow f) {
    final noF = f.caseNo.startsWith('?') ? '' : f.caseNo.trim(), noC = c.caseNo.trim();
    if (noF.isNotEmpty && noC.isNotEmpty && noF != noC) return false; // two different numbers
    final names = _words(c.title).intersection(_words(f.title)).length;
    final place = (c.district.isNotEmpty && placeHit(f.district, c.district)) || _words(c.courtName).intersection(_words(f.courtName)).length >= 2;
    return names >= 2 || (names >= 1 && place) || (noF.isNotEmpty && noF == noC);
  }

  Future<void> linkFollow(Follow f, CaseRec c) async {
    if (serverMode) {
      try {
        await _db.from('follows').update({'linked_case': c.id}).eq('id', f.id);
      } catch (e) {
        if ('$e'.contains('linked_case')) throw AuthError('server پر phase50 چلانا باقی ہے', 'Run phase50 on the server first');
        throw _netError(e);
      }
    }
    f.linkedCase = c.id;
    if (!serverMode) await _save();
    notifyListeners();
  }

  Future<void> declineLink(Follow f, CaseRec c) async {
    await _p.setBool('nolink_${c.id}_${f.id}', true);
    notifyListeners();
  }

  bool caseExists(Follow f) => serverMode
      ? (_exists[f.id] ?? false)
      : cases.any((c) => sameCase(c.courtType, c.caseNo, c.caseYear, f.courtType, f.caseNo, f.caseYear));
}


/// A strong password: at least 8 characters with letters and numbers. Returns the problem, or null when fine.
AuthError? passwordProblem(String p) {
  final s = p.trim();
  if (s.length < 8 || !RegExp(r'[A-Za-z]').hasMatch(s) || !RegExp(r'\d').hasMatch(s)) {
    return AuthError('مضبوط پاس ورڈ بنائیں: کم از کم 8 حروف، جن میں انگریزی حروف اور ہندسے دونوں ہوں',
        'Choose a strong password: at least 8 characters with both letters and numbers');
  }
  if (RegExp(r'^(.)\1+$').hasMatch(s) || ['password1', 'abcd1234', 'qwerty123', '12345678a'].contains(s.toLowerCase())) {
    return AuthError('یہ پاس ورڈ بہت آسان ہے، کوئی اور بنائیں', 'This password is too easy, choose another');
  }
  return null;
}
