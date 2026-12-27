// Data models for Case Diary. Kept as plain maps-in/maps-out so the same
// shapes can be stored locally (demo mode) or in the server database later.

import 'places.dart';
import 'countries.dart';

enum Role { lawyer, client, admin, court, clerk }

Role roleFrom(String s) => Role.values.firstWhere((r) => r.name == s, orElse: () => Role.client);

class AppUser {
  String id;
  Role role;
  String name;
  String phone;
  String cnic;
  String license; // bar licence number (lawyers only)
  String barCouncil;
  String city;
  String profession;
  bool approved; // lawyers need admin approval
  String created;
  String barId; // the lawyer's bar association (server mode)
  String status; // active, suspended or blocked (set by the app team)
  String statusNote;
  String reviewState; // lawyers: '', pending or rejected (licence check by the team)
  String reviewReason; // no_licence, licence_problem, duplicate
  String reviewNote;
  String reviewContact;
  String reviewReply;

  AppUser({
    required this.id,
    required this.role,
    required this.name,
    required this.phone,
    required this.cnic,
    this.license = '',
    this.barCouncil = '',
    this.city = '',
    this.profession = '',
    this.approved = false,
    this.created = '',
    this.barId = '',
    this.status = 'active',
    this.statusNote = '',
    this.reviewState = '',
    this.reviewReason = '',
    this.reviewNote = '',
    this.reviewContact = '',
    this.reviewReply = '',
  });

  Map<String, dynamic> toJson() => {
        'id': id, 'role': role.name, 'name': name, 'phone': phone, 'cnic': cnic,
        'license': license, 'barCouncil': barCouncil, 'city': city, 'profession': profession, 'approved': approved, 'created': created,
        'barId': barId, 'status': status, 'statusNote': statusNote,
        'reviewState': reviewState, 'reviewReason': reviewReason, 'reviewNote': reviewNote,
        'reviewContact': reviewContact, 'reviewReply': reviewReply,
      };

  factory AppUser.fromJson(Map<String, dynamic> j) => AppUser(
        id: j['id'] ?? '', role: roleFrom(j['role'] ?? ''), name: j['name'] ?? '',
        phone: j['phone'] ?? '', cnic: j['cnic'] ?? '', license: j['license'] ?? '',
        barCouncil: j['barCouncil'] ?? '', city: j['city'] ?? '', profession: j['profession'] ?? '', approved: j['approved'] == true, created: j['created'] ?? '',
        barId: j['barId'] ?? '', status: j['status'] ?? 'active', statusNote: j['statusNote'] ?? '',
        reviewState: j['reviewState'] ?? '', reviewReason: j['reviewReason'] ?? '', reviewNote: j['reviewNote'] ?? '',
        reviewContact: j['reviewContact'] ?? '', reviewReply: j['reviewReply'] ?? '',
      );
}

/// One hearing. Fields mirror what court portals publish per hearing:
/// date, purpose/stage, the order or proceedings, the judge, and the next date.
class Hearing {
  String date; // yyyy-MM-dd
  String proceedings; // order / short order text
  String stage; // purpose of hearing
  String next;
  String judge;
  String source; // 'manual' or 'online'

  String by; // who recorded it, when not the case's own lawyer
  Hearing({required this.date, this.proceedings = '', this.stage = '', this.next = '', this.judge = '', this.source = 'manual', this.by = ''});

  Map<String, dynamic> toJson() =>
      {'date': date, 'proc': proceedings, 'stage': stage, 'next': next, 'judge': judge, 'source': source, if (by.isNotEmpty) 'by': by};
  factory Hearing.fromJson(Map<String, dynamic> j) => Hearing(
      date: j['date'] ?? '', proceedings: j['proc'] ?? '', stage: j['stage'] ?? '', next: j['next'] ?? '',
      judge: j['judge'] ?? '', source: j['source'] ?? 'manual', by: j['by'] ?? '');
}

/// Case status values used by Pakistani court portals.
const caseStatuses = ['pending', 'decided', 'disposed', 'transferred'];

/// A case. The identity fields follow the court portals so online updates can
/// be matched exactly: court system + district/bench + case category + number + year
/// (or police station + FIR number + year for criminal matters).
class CaseRec {
  String id;
  String lawyerId;
  String title;
  String caseNo;
  String caseYear;
  String caseCategory; // e.g. Civil Suit, Writ Petition, Bail, Family Suit
  String courtType;
  String province; // punjab, sindh, kp, balochistan, isb, ajk
  String district; // or High Court bench (Lahore, Rawalpindi, Multan, Bahawalpur)
  String courtName; // court / judge as the portal names it
  String partyA; // petitioner / plaintiff / complainant
  String partyB; // respondent / defendant / accused
  String firNo;
  String firYear;
  String policeStation;
  String institutionDate;
  String status; // pending / decided / disposed / transferred
  String lastFetched; // when the online record was last checked
  String portalId; // the portal's own case id, once found
  String courtId; // the court in the app's court list (server mode), '' when not linked
  String clientName;
  String clientPhone;
  String clientCnic;
  String next;
  String stage;
  String notes;
  bool closed;
  List<Hearing> history;
  List<String> allowedCnics; // clients the lawyer allowed to view this case
  String created;
  String officialCaseId = ''; // the shared official record of this case (phase40), '' when not linked
  String side = ''; // which side our client is on: plaintiff, defendant, other
  bool sharedOff = false; // the lawyer took this case off the shared record
  List<Map<String, String>> moreClients = []; // more clients on the same case: name, phone, cnic
  bool hadMoreClients = false; // the server row had some (so an empty list must be saved too)
  List<String> labels = []; // the lawyer's own classes this case is in (names only)
  bool hadLabels = false;
  String lawyerLine = ''; // only for a public user's own case shown as a record: their lawyer's name and number

  /// Every client of the case with a name or phone: the main one first.
  List<({String name, String phone, String cnic})> get allClients => [
        if (clientName.isNotEmpty || clientPhone.isNotEmpty) (name: clientName, phone: clientPhone, cnic: clientCnic),
        for (final m in moreClients) (name: m['name'] ?? '', phone: m['phone'] ?? '', cnic: m['cnic'] ?? ''),
      ];

  CaseRec({
    required this.id,
    required this.lawyerId,
    this.title = '',
    this.caseNo = '',
    this.caseYear = '',
    this.caseCategory = '',
    this.courtType = 'dist',
    this.province = 'punjab',
    this.district = '',
    this.courtName = '',
    this.partyA = '',
    this.partyB = '',
    this.firNo = '',
    this.firYear = '',
    this.policeStation = '',
    this.institutionDate = '',
    this.status = 'pending',
    this.lastFetched = '',
    this.portalId = '',
    this.courtId = '',
    this.clientName = '',
    this.clientPhone = '',
    this.clientCnic = '',
    this.next = '',
    this.stage = '',
    this.notes = '',
    this.closed = false,
    List<Hearing>? history,
    List<String>? allowedCnics,
    this.created = '',
  })  : history = history ?? [],
        allowedCnics = allowedCnics ?? [];

  Hearing? get lastHearing => history.isEmpty ? null : history.last;

  Map<String, dynamic> toJson() => {
        'id': id, 'lawyerId': lawyerId, 'title': title, 'caseNo': caseNo, 'caseYear': caseYear,
        'caseCategory': caseCategory, 'courtType': courtType, 'province': province, 'district': district, 'courtName': courtName,
        'partyA': partyA, 'partyB': partyB, 'firNo': firNo, 'firYear': firYear, 'policeStation': policeStation,
        'institutionDate': institutionDate, 'status': status, 'lastFetched': lastFetched, 'portalId': portalId, 'courtId': courtId, 'clientName': clientName, 'clientPhone': clientPhone, 'clientCnic': clientCnic,
        'next': next, 'stage': stage, 'notes': notes, 'closed': closed,
        'history': history.map((h) => h.toJson()).toList(), 'allowedCnics': allowedCnics, 'created': created,
        'moreClients': moreClients, 'labels': labels,
      };

  factory CaseRec.fromJson(Map<String, dynamic> j) => CaseRec(
        id: j['id'] ?? '', lawyerId: j['lawyerId'] ?? '', title: j['title'] ?? '', caseNo: j['caseNo'] ?? '',
        caseYear: j['caseYear'] ?? '', caseCategory: j['caseCategory'] ?? '', province: j['province'] ?? 'punjab', district: j['district'] ?? '',
        partyA: j['partyA'] ?? '', partyB: j['partyB'] ?? '', firNo: j['firNo'] ?? '', firYear: j['firYear'] ?? '',
        policeStation: j['policeStation'] ?? '', institutionDate: j['institutionDate'] ?? '',
        status: j['status'] ?? 'pending', lastFetched: j['lastFetched'] ?? '', portalId: j['portalId'] ?? '', courtId: j['courtId'] ?? '',
        courtType: j['courtType'] ?? 'dist', courtName: j['courtName'] ?? '', clientName: j['clientName'] ?? '',
        clientPhone: j['clientPhone'] ?? '', clientCnic: j['clientCnic'] ?? '', next: j['next'] ?? '',
        stage: j['stage'] ?? '', notes: j['notes'] ?? '', closed: j['closed'] == true,
        history: ((j['history'] ?? []) as List).map((e) => Hearing.fromJson(Map<String, dynamic>.from(e))).toList(),
        allowedCnics: List<String>.from(j['allowedCnics'] ?? []), created: j['created'] ?? '',
      )
        ..moreClients = clientList(j['moreClients'])
        ..labels = List<String>.from(j['labels'] ?? []);
}

/// The more_clients list as stored (JSON array of {name, phone, cnic}).
List<Map<String, String>> clientList(dynamic v) => [
      if (v is List)
        for (final e in v)
          if (e is Map) {'name': '${e['name'] ?? ''}', 'phone': '${e['phone'] ?? ''}', 'cnic': '${e['cnic'] ?? ''}'},
    ];

/// A client's request to follow a case (by court + case number).
class Follow {
  String id;
  String clientId;
  String courtType;
  String caseNo;
  String caseYear;
  String created;
  // the client's own record, for when the lawyer is not on the app
  String title, courtName, district, courtId, lawyerName, lawyerPhone, next, stage, notes, invitedAt;
  String caseKind, province; // case type (civil, criminal, ... or '' = not known) and province / state
  String caseNature; // the shape of the case, e.g. specific performance suit, execution (family court)
  String officialCaseId = ''; // the shared official record of this case (phase40), '' when not linked
  String side = ''; // which side I am on: plaintiff, defendant, other
  String linkedCase = ''; // the lawyer's case this record is linked to by the client, '' when none
  bool sharedOff = false; // I took this case off the shared record
  List<Hearing> history;
  Follow({
    required this.id,
    required this.clientId,
    required this.courtType,
    required this.caseNo,
    this.caseYear = '',
    this.created = '',
    this.title = '',
    this.courtName = '',
    this.district = '',
    this.courtId = '',
    this.lawyerName = '',
    this.lawyerPhone = '',
    this.next = '',
    this.stage = '',
    this.notes = '',
    this.invitedAt = '',
    this.caseKind = '',
    this.province = '',
    this.caseNature = '',
    List<Hearing>? history,
  }) : history = history ?? [];

  /// The case number, or '' when the client did not know it (stored as a private placeholder).
  String get shownNo => caseNo.startsWith('?') ? '' : caseNo;
  Map<String, dynamic> toJson() => {
        'id': id, 'clientId': clientId, 'courtType': courtType, 'caseNo': caseNo, 'caseYear': caseYear, 'created': created,
        'title': title, 'courtName': courtName, 'district': district, 'courtId': courtId, 'lawyerName': lawyerName,
        'lawyerPhone': lawyerPhone, 'next': next, 'stage': stage, 'notes': notes, 'invitedAt': invitedAt,
        'caseKind': caseKind, 'province': province, 'caseNature': caseNature, 'linkedCase': linkedCase,
        'history': history.map((h) => h.toJson()).toList(),
      };
  factory Follow.fromJson(Map<String, dynamic> j) => Follow(
      id: j['id'] ?? '', clientId: j['clientId'] ?? '', courtType: j['courtType'] ?? '', caseNo: j['caseNo'] ?? '',
      caseYear: j['caseYear'] ?? '', created: j['created'] ?? '', title: j['title'] ?? '', courtName: j['courtName'] ?? '',
      district: j['district'] ?? '', courtId: j['courtId'] ?? '', lawyerName: j['lawyerName'] ?? '',
      lawyerPhone: j['lawyerPhone'] ?? '', next: j['next'] ?? '', stage: j['stage'] ?? '', notes: j['notes'] ?? '',
      invitedAt: j['invitedAt'] ?? '', caseKind: j['caseKind'] ?? '', province: j['province'] ?? '', caseNature: j['caseNature'] ?? '',
      history: [for (final h in (j['history'] as List? ?? [])) Hearing.fromJson(Map<String, dynamic>.from(h))])
    ..linkedCase = '${j['linkedCase'] ?? ''}';
}

/// Court systems and the public portal each one publishes case status on.
class Court {
  final String key, ur, en, url;
  const Court(this.key, this.ur, this.en, [this.url = '']);
}

/// Where the later auto-fetch will read each court system from.
const portals = {
  'dist_punjab': 'https://dsj.punjab.gov.pk',
  'lhc': 'https://data.lhc.gov.pk/case_management/last_hearing_status',
  'dist_sindh': 'https://cases.districtcourtssindh.gos.pk',
  'dist_kp': 'https://cfmisdcportal.peshawarhighcourt.gov.pk/public/case-search',
  'dist_isb': 'https://mis.ihc.gov.pk/dcpanel/case',
  'bhc': 'https://portal.bhc.gov.pk/case-status/',
};

const pakistanCourts = <Court>[
  Court('sc', 'سپریم کورٹ آف پاکستان', 'Supreme Court of Pakistan', 'https://www.supremecourt.gov.pk'),
  Court('lhc', 'لاہور ہائی کورٹ', 'Lahore High Court', 'https://www.lhc.gov.pk'),
  Court('shc', 'سندھ ہائی کورٹ', 'Sindh High Court', 'https://sindhhighcourt.gov.pk'),
  Court('ihc', 'اسلام آباد ہائی کورٹ', 'Islamabad High Court', 'https://www.ihc.gov.pk'),
  Court('phc', 'پشاور ہائی کورٹ', 'Peshawar High Court', 'https://www.peshawarhighcourt.gov.pk'),
  Court('bhc', 'بلوچستان ہائی کورٹ', 'Balochistan High Court', 'https://bhc.gov.pk'),
  Court('dist', 'ضلعی عدالت سیشن / سول', 'District Court (Sessions / Civil)'),
  Court('teh', 'تحصیل عدالت', 'Tehsil Court'),
  Court('fam', 'فیملی کورٹ', 'Family Court'),
  Court('bank', 'بینکنگ یا خصوصی عدالت', 'Banking / Special Court'),
  Court('rev', 'ریونیو یا کمشنر عدالت', 'Revenue / Commissioner Court'),
  Court('oth', 'دیگر', 'Other'),
];

/// Court list of the selected country (see countries.dart).
List<Court> get courts => activeCountry.courts;

Court courtOf(String k) => courts.firstWhere((c) => c.key == k, orElse: () => courts.last);

const pakistanProvinces = <String, List<String>>{
  'punjab': ['پنجاب', 'Punjab'],
  'sindh': ['سندھ', 'Sindh'],
  'kp': ['خیبر پختونخوا', 'Khyber Pakhtunkhwa'],
  'balochistan': ['بلوچستان', 'Balochistan'],
  'isb': ['اسلام آباد', 'Islamabad'],
  'ajk': ['آزاد کشمیر', 'Azad Kashmir'],
  'gb': ['گلگت بلتستان', 'Gilgit-Baltistan'],
};

/// Provinces / states of the selected country.
Map<String, List<String>> get provinces => activeCountry.provinces;

const stagesUr = ['ابتدائی سماعت', 'نوٹس / طلبی', 'جواب دعویٰ', 'تنقیحات', 'شہادت مدعی', 'شہادت مدعا علیہ', 'بحث', 'فرد جرم', 'ضمانت', 'حکم / فیصلہ'];
const stagesEn = ['Preliminary hearing', 'Notice / Summons', 'Written statement', 'Framing of issues', 'Plaintiff evidence', 'Defendant evidence', 'Arguments', 'Charge framing', 'Bail', 'Order / Judgment'];

/// Normalises a CNIC to 13 digits, or '' when invalid.
/// ID card number: Pakistan's CNIC is 13 digits; other countries keep 5 to 20 letters/digits (Aadhaar, NID, ...).
String cleanCnic(String s) {
  s = enDigits(s);
  if (activeCountry.code == 'PK') {
    final d = s.replaceAll(RegExp(r'[^0-9]'), '');
    return d.length == 13 ? d : '';
  }
  final d = s.toUpperCase().replaceAll(RegExp(r'[^0-9A-Z]'), '');
  final n = activeCountry.idDigits;
  if (n > 0 && RegExp(r'^\d+$').hasMatch(d)) return d.length == n ? d : '';
  return d.length >= 5 && d.length <= 20 ? d : '';
}

String showCnic(String d) => d.length == 13 && activeCountry.code == 'PK' ? '\u2066${d.substring(0, 5)}-${d.substring(5, 12)}-${d.substring(12)}\u2069' : d;

/// Normalises a mobile number. Pakistan: 03XXXXXXXXX (as before). Other countries: 00 + country code + number,
/// e.g. 00919876543210 for India, so numbers of different countries never clash.
String cleanPhone(String s) {
  s = enDigits(s);
  var d = s.replaceAll(RegExp(r'[^0-9]'), '');
  if (d.startsWith('0092') || (d.startsWith('92') && d.length == 12)) {
    d = d.startsWith('0092') ? d.substring(4) : d.substring(2);
    if (d.length == 10 && d.startsWith('3')) d = '0$d';
    return RegExp(r'^03\d{9}$').hasMatch(d) ? d : '';
  }
  if (RegExp(r'^03\d{9}$').hasMatch(d) && activeCountry.code == 'PK') return d;
  if (d.startsWith('00')) {
    // already international: keep a known country code
    final x = d.substring(2);
    for (final c in countries) {
      if (c.code != 'PK' && x.startsWith(c.dial) && x.length - c.dial.length >= 6 && x.length - c.dial.length <= 12) return d;
    }
    return '';
  }
  final c = activeCountry;
  if (c.code == 'PK') {
    if (d.length == 10 && d.startsWith('3')) d = '0$d';
    return RegExp(r'^03\d{9}$').hasMatch(d) ? d : '';
  }
  if (d.startsWith(c.dial) && d.length - c.dial.length >= 8) d = d.substring(c.dial.length);
  d = d.replaceFirst(RegExp(r'^0+'), '');
  return d.length >= 6 && d.length <= 12 ? '00${c.dial}$d' : '';
}

/// A number ready for the phone's dialer: + country code + number for international ones.
String dialPhone(String p) => p.startsWith('00') ? '+${p.substring(2)}' : p;

String waPhone(String p) {
  if (p.startsWith('00')) return p.substring(2);
  final d = cleanPhone(p);
  return d.isEmpty ? p.replaceAll(RegExp(r'[^0-9]'), '') : '92${d.substring(1)}';
}
