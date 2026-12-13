import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// Demo OTP until a real SMS provider is connected.
const demoOtp = '123456';

/// Team (admin) sign-up is locked behind this code; on the server version the
/// admin role is set only in the database and cannot be chosen in the app.
const adminCode = '7860';

String today() => ymd(DateTime.now());
String ymd(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
DateTime parseYmd(String s) {
  final p = s.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1], p[2]);
}

String addDays(String s, int n) => ymd(parseYmd(s).add(Duration(days: n)));

String _id() =>
    DateTime.now().microsecondsSinceEpoch.toRadixString(36) + Random().nextInt(1 << 20).toRadixString(36);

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

/// All app data. In this first version it is kept on the device (demo mode);
/// the next step moves the same operations to the server.
class Store extends ChangeNotifier {
  static final Store I = Store._();
  Store._();

  late SharedPreferences _p;
  String lang = 'ur';
  List<AppUser> users = [];
  List<CaseRec> cases = [];
  List<Follow> follows = [];
  String? currentId;
  int remindDays = 1; // 1, 2, or 12 (= both)

  bool get en => lang == 'en';
  AppUser? get me => currentId == null ? null : users.where((u) => u.id == currentId).firstOrNull;

  Future<void> load() async {
    _p = await SharedPreferences.getInstance();
    lang = _p.getString('lang') ?? 'ur';
    currentId = _p.getString('me');
    remindDays = _p.getInt('remindDays') ?? 1;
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

  Future<void> _save() async {
    await _p.setString('db', jsonEncode({
      'users': users.map((u) => u.toJson()).toList(),
      'cases': cases.map((c) => c.toJson()).toList(),
      'follows': follows.map((f) => f.toJson()).toList(),
    }));
    notifyListeners();
  }

  Future<void> setLang(String l) async {
    lang = l;
    await _p.setString('lang', l);
    notifyListeners();
  }

  Future<void> setRemindDays(int d) async {
    remindDays = d;
    await _p.setInt('remindDays', d);
    notifyListeners();
  }

  // ---------------- accounts ----------------

  /// Step 1 of sign-in: checks the number exists, then an OTP is "sent".
  void requestLogin(String phone) {
    final p = cleanPhone(phone);
    if (p.isEmpty) throw AuthError('درست موبائل نمبر لکھیں', 'Enter a valid mobile number');
    if (!users.any((u) => u.phone == p)) {
      throw AuthError('اس نمبر پر کوئی اکاؤنٹ نہیں، پہلے اکاؤنٹ بنائیں', 'No account on this number, please sign up first');
    }
  }

  Future<AppUser> verifyLogin(String phone, String otp) async {
    if (otp.trim() != demoOtp) throw AuthError('OTP غلط ہے', 'Wrong OTP');
    final u = users.firstWhere((u) => u.phone == cleanPhone(phone));
    currentId = u.id;
    await _p.setString('me', u.id);
    notifyListeners();
    return u;
  }

  /// Validates a new account before the OTP step. One account per CNIC and per number.
  void checkSignup({required Role role, required String name, required String phone, required String cnic, String license = '', String code = ''}) {
    if (name.trim().length < 3) throw AuthError('پورا نام لکھیں', 'Enter your full name');
    if (cleanPhone(phone).isEmpty) throw AuthError('درست موبائل نمبر لکھیں، جیسے 03001234567', 'Enter a valid mobile number, e.g. 03001234567');
    if (cleanCnic(cnic).isEmpty) throw AuthError('شناختی کارڈ کے 13 ہندسے لکھیں', 'Enter the 13 digit CNIC');
    if (role == Role.lawyer && license.trim().isEmpty) throw AuthError('بار لائسنس نمبر لکھیں', 'Enter your bar licence number');
    if (role == Role.admin && code.trim() != adminCode) throw AuthError('ٹیم کوڈ غلط ہے', 'Wrong team code');
    if (users.any((u) => u.cnic == cleanCnic(cnic))) {
      throw AuthError('اس شناختی کارڈ پر پہلے سے اکاؤنٹ موجود ہے', 'An account already exists for this CNIC');
    }
    if (users.any((u) => u.phone == cleanPhone(phone))) {
      throw AuthError('اس نمبر پر پہلے سے اکاؤنٹ موجود ہے', 'An account already exists on this number');
    }
  }

  Future<AppUser> signup({required Role role, required String name, required String phone, required String cnic,
      String license = '', String barCouncil = '', required String otp}) async {
    if (otp.trim() != demoOtp) throw AuthError('OTP غلط ہے', 'Wrong OTP');
    final u = AppUser(
      id: _id(), role: role, name: name.trim(), phone: cleanPhone(phone), cnic: cleanCnic(cnic),
      license: license.trim(), barCouncil: barCouncil.trim(), approved: role != Role.lawyer, created: today(),
    );
    users.add(u);
    currentId = u.id;
    await _p.setString('me', u.id);
    await _save();
    return u;
  }

  Future<void> logout() async {
    currentId = null;
    await _p.remove('me');
    notifyListeners();
  }

  // ---------------- admin ----------------

  List<AppUser> get lawyers => users.where((u) => u.role == Role.lawyer).toList();
  List<AppUser> get clients => users.where((u) => u.role == Role.client).toList();

  Future<void> setApproved(String userId, bool v) async {
    users.firstWhere((u) => u.id == userId).approved = v;
    await _save();
  }

  // ---------------- lawyer cases ----------------

  List<CaseRec> myCases() => cases.where((c) => c.lawyerId == currentId).toList();

  CaseRec? caseById(String id) => cases.where((c) => c.id == id).firstOrNull;

  CaseRec newCase() => CaseRec(id: _id(), lawyerId: currentId!, created: today());

  Future<void> saveCase(CaseRec c) async {
    if (!cases.contains(c)) cases.add(c);
    await _save();
  }

  Future<void> deleteCase(CaseRec c) async {
    cases.remove(c);
    await _save();
  }

  Future<void> addHearing(CaseRec c, Hearing h, {required bool closed}) async {
    c.history.add(h);
    c.history.sort((a, b) => a.date.compareTo(b.date));
    if (h.stage.isNotEmpty) c.stage = h.stage;
    c.next = closed ? '' : h.next;
    c.closed = closed;
    await _save();
  }

  /// Clients who asked to follow one of this lawyer's cases but are not yet allowed.
  List<(CaseRec, AppUser)> accessRequests() {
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

  Future<void> allowClient(CaseRec c, String cnic, bool allow) async {
    c.allowedCnics.remove(cnic);
    if (allow) c.allowedCnics.add(cnic);
    await _save();
  }

  // ---------------- public / client ----------------

  List<Follow> myFollows() => follows.where((f) => f.clientId == currentId).toList();

  Future<void> follow(String courtType, String caseNo, String caseYear) async {
    if (caseNo.trim().isEmpty) throw AuthError('کیس نمبر لکھیں', 'Enter the case number');
    if (myFollows().any((f) => sameCase(f.courtType, f.caseNo, f.caseYear, courtType, caseNo, caseYear))) {
      throw AuthError('یہ مقدمہ پہلے سے آپ کی لسٹ میں ہے', 'This case is already in your list');
    }
    follows.add(Follow(
        id: _id(), clientId: currentId!, courtType: courtType, caseNo: caseNo.trim(), caseYear: caseYear.trim(), created: today()));
    await _save();
  }

  Future<void> unfollow(Follow f) async {
    follows.remove(f);
    await _save();
  }

  /// The case behind a follow, only when its lawyer has allowed this client.
  CaseRec? visibleCase(Follow f) {
    final cnic = me?.cnic ?? '';
    for (final c in cases) {
      if (sameCase(c.courtType, c.caseNo, c.caseYear, f.courtType, f.caseNo, f.caseYear) && c.allowedCnics.contains(cnic)) {
        return c;
      }
    }
    return null;
  }

  bool caseExists(Follow f) =>
      cases.any((c) => sameCase(c.courtType, c.caseNo, c.caseYear, f.courtType, f.caseNo, f.caseYear));
}
