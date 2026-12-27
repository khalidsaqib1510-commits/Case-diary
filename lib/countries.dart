import 'models.dart';
import 'store.dart';

/// Everything that changes from one country to another. Pakistan is complete; other countries are added
/// one at a time with their own court hierarchy, provinces/states, ID card, phone format and whether the
/// server's call/SMS service works there (if not, lawyers use the reminder list from their own phone).
class CountryConfig {
  const CountryConfig({
    required this.code,
    required this.nameUr,
    required this.nameEn,
    required this.dial,
    required this.languages,
    required this.courts,
    required this.provinces,
    required this.idUr,
    required this.idEn,
    required this.idDigits,
    this.serverCalls = false,
    this.ready = true,
  });

  /// A country whose own court list is not filled in yet: lawyers, public and bars work fully,
  /// cases use the general court types below until the country's courts are added.
  const CountryConfig.basic(this.code, this.nameEn, this.nameUr, this.dial, {this.idEn = 'National ID', this.idUr = 'قومی شناختی کارڈ'})
      : languages = const ['en'],
        courts = genericCourts,
        provinces = const {},
        idDigits = 0,
        serverCalls = false,
        ready = false;
  final String code, nameUr, nameEn, dial;
  final List<String> languages; // first one is the default
  final List<Court> courts;
  final Map<String, List<String>> provinces;
  final String idUr, idEn; // national ID card name
  final int idDigits;
  final bool serverCalls; // the server's reminder calls/SMS work in this country
  final bool ready; // court system filled in
}

const countries = <CountryConfig>[
  CountryConfig(
    code: 'PK',
    nameUr: 'پاکستان',
    nameEn: 'Pakistan',
    dial: '92',
    languages: ['ur', 'en'],
    courts: pakistanCourts,
    provinces: pakistanProvinces,
    idUr: 'شناختی کارڈ',
    idEn: 'CNIC',
    idDigits: 13,
    serverCalls: true,
  ),
  CountryConfig(
    code: 'IN',
    nameUr: 'بھارت',
    nameEn: 'India',
    dial: '91',
    languages: ['en'],
    courts: indiaCourts,
    provinces: indiaStates,
    idUr: 'آدھار',
    idEn: 'Aadhaar',
    idDigits: 12,
  ),
  CountryConfig(
    code: 'BD', nameUr: 'بنگلہ دیش', nameEn: 'Bangladesh', dial: '880', languages: ['en'],
    courts: bangladeshCourts, provinces: bangladeshDivisions, idUr: 'قومی شناختی کارڈ (NID)', idEn: 'NID', idDigits: 0,
  ),
  CountryConfig(
    code: 'LK', nameUr: 'سری لنکا', nameEn: 'Sri Lanka', dial: '94', languages: ['en'],
    courts: sriLankaCourts, provinces: sriLankaProvinces, idUr: 'قومی شناختی کارڈ (NIC)', idEn: 'NIC', idDigits: 0,
  ),
  CountryConfig(
    code: 'NP', nameUr: 'نیپال', nameEn: 'Nepal', dial: '977', languages: ['en'],
    courts: nepalCourts, provinces: nepalProvinces, idUr: 'شہریت سرٹیفکیٹ / قومی شناختی کارڈ', idEn: 'Citizenship / National ID', idDigits: 0,
  ),
  CountryConfig(
    code: 'MY', nameUr: 'ملائیشیا', nameEn: 'Malaysia', dial: '60', languages: ['en'],
    courts: malaysiaCourts, provinces: malaysiaStates, idUr: 'مائی کارڈ', idEn: 'MyKad', idDigits: 0,
  ),
  CountryConfig(
    code: 'SG', nameUr: 'سنگاپور', nameEn: 'Singapore', dial: '65', languages: ['en'],
    courts: singaporeCourts, provinces: singaporeDistricts, idUr: 'این آر آئی سی', idEn: 'NRIC', idDigits: 0,
  ),
  CountryConfig(
    code: 'AE', nameUr: 'متحدہ عرب امارات', nameEn: 'United Arab Emirates', dial: '971', languages: ['en'],
    courts: uaeCourts, provinces: uaeEmirates, idUr: 'امارات آئی ڈی', idEn: 'Emirates ID', idDigits: 0,
  ),
  CountryConfig(
    code: 'SA', nameUr: 'سعودی عرب', nameEn: 'Saudi Arabia', dial: '966', languages: ['en'],
    courts: saudiCourts, provinces: saudiRegions, idUr: 'اقامہ / شناختی کارڈ', idEn: 'Iqama / National ID', idDigits: 0,
  ),
  CountryConfig(
    code: 'QA', nameUr: 'قطر', nameEn: 'Qatar', dial: '974', languages: ['en'],
    courts: qatarCourts, provinces: qatarMunicipalities, idUr: 'قطر آئی ڈی', idEn: 'QID', idDigits: 0,
  ),
  CountryConfig(
    code: 'KW', nameUr: 'کویت', nameEn: 'Kuwait', dial: '965', languages: ['en'],
    courts: kuwaitCourts, provinces: kuwaitGovernorates, idUr: 'سول آئی ڈی', idEn: 'Civil ID', idDigits: 0,
  ),
  CountryConfig(
    code: 'BH', nameUr: 'بحرین', nameEn: 'Bahrain', dial: '973', languages: ['en'],
    courts: bahrainCourts, provinces: bahrainGovernorates, idUr: 'سی پی آر', idEn: 'CPR', idDigits: 0,
  ),
  CountryConfig(
    code: 'OM', nameUr: 'عمان', nameEn: 'Oman', dial: '968', languages: ['en'],
    courts: omanCourts, provinces: omanGovernorates, idUr: 'شہری کارڈ / رہائشی کارڈ', idEn: 'Civil ID / Resident card', idDigits: 0,
  ),
  CountryConfig.basic('AF', 'Afghanistan', 'افغانستان', '93', idEn: 'Tazkira', idUr: 'تذکرہ'),
  CountryConfig.basic('AU', 'Australia', 'آسٹریلیا', '61'),
  CountryConfig.basic('CA', 'Canada', 'کینیڈا', '1'),
  CountryConfig.basic('EG', 'Egypt', 'مصر', '20'),
  CountryConfig.basic('FR', 'France', 'فرانس', '33'),
  CountryConfig.basic('DE', 'Germany', 'جرمنی', '49'),
  CountryConfig.basic('ID', 'Indonesia', 'انڈونیشیا', '62', idEn: 'KTP', idUr: 'کے ٹی پی'),
  CountryConfig.basic('IR', 'Iran', 'ایران', '98'),
  CountryConfig.basic('IQ', 'Iraq', 'عراق', '964'),
  CountryConfig.basic('IE', 'Ireland', 'آئرلینڈ', '353'),
  CountryConfig.basic('IT', 'Italy', 'اٹلی', '39'),
  CountryConfig.basic('JO', 'Jordan', 'اردن', '962'),
  CountryConfig.basic('KE', 'Kenya', 'کینیا', '254'),
  CountryConfig.basic('NL', 'Netherlands', 'نیدرلینڈز', '31'),
  CountryConfig.basic('NZ', 'New Zealand', 'نیوزی لینڈ', '64'),
  CountryConfig.basic('NG', 'Nigeria', 'نائجیریا', '234', idEn: 'NIN', idUr: 'این آئی این'),
  CountryConfig.basic('NO', 'Norway', 'ناروے', '47'),
  CountryConfig.basic('ZA', 'South Africa', 'جنوبی افریقہ', '27'),
  CountryConfig.basic('ES', 'Spain', 'اسپین', '34'),
  CountryConfig.basic('SE', 'Sweden', 'سویڈن', '46'),
  CountryConfig.basic('TR', 'Turkey', 'ترکی', '90'),
  CountryConfig.basic('GB', 'United Kingdom', 'برطانیہ', '44'),
  CountryConfig.basic('US', 'United States', 'امریکہ', '1'),
];

/// Court types for a country whose own court list is not added yet.
const genericCourts = <Court>[
  Court('sc', 'سپریم کورٹ', 'Supreme Court'),
  Court('hc', 'ہائی کورٹ / اپیل کورٹ', 'High Court / Court of Appeal'),
  Court('dist', 'ضلعی / سیشن عدالت', 'District / Sessions Court'),
  Court('teh', 'مجسٹریٹ / نچلی عدالت', 'Magistrate / Lower Court'),
  Court('fam', 'فیملی کورٹ', 'Family Court'),
  Court('bank', 'لیبر / خصوصی عدالت', 'Labour / Special Court'),
  Court('oth', 'دیگر', 'Other'),
];

String countryName(CountryConfig c) => Store.I.en ? c.nameEn : c.nameUr;

CountryConfig countryOf(String code) => countries.firstWhere((c) => c.code == code, orElse: () => countries.first);

CountryConfig get activeCountry => countryOf(Store.I.country);

/// The selected country first, then the rest by name.
List<CountryConfig> sortedCountries() {
  final rest = countries.where((c) => c.code != Store.I.country).toList()..sort((a, b) => countryName(a).compareTo(countryName(b)));
  return [activeCountry, ...rest];
}

/// India: Supreme Court, the 25 High Courts and the subordinate courts (eCourts).
const indiaCourts = <Court>[
  Court('sc', 'سپریم کورٹ آف انڈیا', 'Supreme Court of India', 'https://www.sci.gov.in'),
  Court('alld', 'Allahabad ہائی کورٹ', 'Allahabad High Court', 'https://hcservices.ecourts.gov.in'),
  Court('aphc', 'Andhra Pradesh ہائی کورٹ', 'Andhra Pradesh High Court', 'https://hcservices.ecourts.gov.in'),
  Court('bom', 'Bombay ہائی کورٹ', 'Bombay High Court', 'https://hcservices.ecourts.gov.in'),
  Court('cal', 'Calcutta ہائی کورٹ', 'Calcutta High Court', 'https://hcservices.ecourts.gov.in'),
  Court('cghc', 'Chhattisgarh ہائی کورٹ', 'Chhattisgarh High Court', 'https://hcservices.ecourts.gov.in'),
  Court('dhc', 'Delhi ہائی کورٹ', 'Delhi High Court', 'https://hcservices.ecourts.gov.in'),
  Court('gau', 'Gauhati ہائی کورٹ', 'Gauhati High Court', 'https://hcservices.ecourts.gov.in'),
  Court('guj', 'Gujarat ہائی کورٹ', 'Gujarat High Court', 'https://hcservices.ecourts.gov.in'),
  Court('hphc', 'Himachal Pradesh ہائی کورٹ', 'Himachal Pradesh High Court', 'https://hcservices.ecourts.gov.in'),
  Court('jkl', 'Jammu & Kashmir and Ladakh ہائی کورٹ', 'Jammu & Kashmir and Ladakh High Court', 'https://hcservices.ecourts.gov.in'),
  Court('jhhc', 'Jharkhand ہائی کورٹ', 'Jharkhand High Court', 'https://hcservices.ecourts.gov.in'),
  Court('kar', 'Karnataka ہائی کورٹ', 'Karnataka High Court', 'https://hcservices.ecourts.gov.in'),
  Court('ker', 'Kerala ہائی کورٹ', 'Kerala High Court', 'https://hcservices.ecourts.gov.in'),
  Court('mphc', 'Madhya Pradesh ہائی کورٹ', 'Madhya Pradesh High Court', 'https://hcservices.ecourts.gov.in'),
  Court('mad', 'Madras ہائی کورٹ', 'Madras High Court', 'https://hcservices.ecourts.gov.in'),
  Court('mani', 'Manipur ہائی کورٹ', 'Manipur High Court', 'https://hcservices.ecourts.gov.in'),
  Court('megh', 'Meghalaya ہائی کورٹ', 'Meghalaya High Court', 'https://hcservices.ecourts.gov.in'),
  Court('ori', 'Orissa ہائی کورٹ', 'Orissa High Court', 'https://hcservices.ecourts.gov.in'),
  Court('pat', 'Patna ہائی کورٹ', 'Patna High Court', 'https://hcservices.ecourts.gov.in'),
  Court('phhc', 'Punjab & Haryana ہائی کورٹ', 'Punjab & Haryana High Court', 'https://hcservices.ecourts.gov.in'),
  Court('raj', 'Rajasthan ہائی کورٹ', 'Rajasthan High Court', 'https://hcservices.ecourts.gov.in'),
  Court('sik', 'Sikkim ہائی کورٹ', 'Sikkim High Court', 'https://hcservices.ecourts.gov.in'),
  Court('tshc', 'Telangana ہائی کورٹ', 'Telangana High Court', 'https://hcservices.ecourts.gov.in'),
  Court('tri', 'Tripura ہائی کورٹ', 'Tripura High Court', 'https://hcservices.ecourts.gov.in'),
  Court('ukhc', 'Uttarakhand ہائی کورٹ', 'Uttarakhand High Court', 'https://hcservices.ecourts.gov.in'),
  Court('dist', 'ضلعی و سیشن عدالت', 'District & Sessions Court', 'https://services.ecourts.gov.in'),
  Court('teh', 'سول جج / مجسٹریٹ عدالت', 'Civil Judge / Magistrate Court', 'https://services.ecourts.gov.in'),
  Court('fam', 'فیملی کورٹ', 'Family Court', 'https://services.ecourts.gov.in'),
  Court('cons', 'کنزیومر کمیشن', 'Consumer Commission', 'https://e-jagriti.gov.in'),
  Court('bank', 'ٹریبونل (NCLT، DRT، ITAT وغیرہ)', 'Tribunal (NCLT, DRT, ITAT, etc.)'),
  Court('oth', 'دیگر', 'Other'),
];

const indiaStates = <String, List<String>>{
  'in_ap': ['Andhra Pradesh', 'Andhra Pradesh'],
  'in_ar': ['Arunachal Pradesh', 'Arunachal Pradesh'],
  'in_as': ['Assam', 'Assam'],
  'in_br': ['Bihar', 'Bihar'],
  'in_cg': ['Chhattisgarh', 'Chhattisgarh'],
  'in_ga': ['Goa', 'Goa'],
  'in_gj': ['Gujarat', 'Gujarat'],
  'in_hr': ['Haryana', 'Haryana'],
  'in_hp': ['Himachal Pradesh', 'Himachal Pradesh'],
  'in_jh': ['Jharkhand', 'Jharkhand'],
  'in_ka': ['Karnataka', 'Karnataka'],
  'in_kl': ['Kerala', 'Kerala'],
  'in_mp': ['Madhya Pradesh', 'Madhya Pradesh'],
  'in_mh': ['Maharashtra', 'Maharashtra'],
  'in_mn': ['Manipur', 'Manipur'],
  'in_ml': ['Meghalaya', 'Meghalaya'],
  'in_mz': ['Mizoram', 'Mizoram'],
  'in_nl': ['Nagaland', 'Nagaland'],
  'in_od': ['Odisha', 'Odisha'],
  'in_pb': ['Punjab', 'Punjab'],
  'in_rj': ['Rajasthan', 'Rajasthan'],
  'in_sk': ['Sikkim', 'Sikkim'],
  'in_tn': ['Tamil Nadu', 'Tamil Nadu'],
  'in_ts': ['Telangana', 'Telangana'],
  'in_tr': ['Tripura', 'Tripura'],
  'in_up': ['Uttar Pradesh', 'Uttar Pradesh'],
  'in_uk': ['Uttarakhand', 'Uttarakhand'],
  'in_wb': ['West Bengal', 'West Bengal'],
  'in_an': ['Andaman & Nicobar', 'Andaman & Nicobar'],
  'in_ch': ['Chandigarh', 'Chandigarh'],
  'in_dn': ['Dadra Nagar Haveli & Daman Diu', 'Dadra Nagar Haveli & Daman Diu'],
  'in_dl': ['Delhi', 'Delhi'],
  'in_jk': ['Jammu & Kashmir', 'Jammu & Kashmir'],
  'in_la': ['Ladakh', 'Ladakh'],
  'in_ld': ['Lakshadweep', 'Lakshadweep'],
  'in_py': ['Puducherry', 'Puducherry'],
};

/// Bangladesh: Supreme Court (Appellate and High Court Divisions) and subordinate courts.
const bangladeshCourts = <Court>[
  Court('sc', 'سپریم کورٹ، اپیلیٹ ڈویژن', 'Supreme Court, Appellate Division', 'https://www.supremecourt.gov.bd'),
  Court('hcd', 'سپریم کورٹ، ہائی کورٹ ڈویژن', 'Supreme Court, High Court Division', 'https://www.supremecourt.gov.bd'),
  Court('dist', 'ضلعی و سیشن جج عدالت', 'District & Sessions Judge Court'),
  Court('teh', 'جوڈیشل / میٹروپولیٹن مجسٹریٹ عدالت', 'Judicial / Metropolitan Magistrate Court'),
  Court('civ', 'سول عدالت (جوائنٹ / سینئر اسسٹنٹ جج)', 'Civil Court (Joint / Senior Assistant Judge)'),
  Court('fam', 'فیملی کورٹ', 'Family Court'),
  Court('nst', 'خواتین و بچوں پر تشدد ٹریبونل', 'Nari-o-Shishu Nirjatan Daman Tribunal'),
  Court('bank', 'لیبر کورٹ / خصوصی ٹریبونل', 'Labour Court / Special Tribunal'),
  Court('oth', 'دیگر', 'Other'),
];
const bangladeshDivisions = <String, List<String>>{
  'bd_dha': ['ڈھاکہ', 'Dhaka'],
  'bd_ctg': ['چٹاگانگ', 'Chattogram'],
  'bd_raj': ['راج شاہی', 'Rajshahi'],
  'bd_khu': ['کھلنا', 'Khulna'],
  'bd_bar': ['باریسال', 'Barishal'],
  'bd_syl': ['سلہٹ', 'Sylhet'],
  'bd_ran': ['رنگپور', 'Rangpur'],
  'bd_mym': ['میمن سنگھ', 'Mymensingh'],
};

/// Sri Lanka: Supreme Court, Court of Appeal and the courts of first instance.
const sriLankaCourts = <Court>[
  Court('sc', 'سپریم کورٹ آف سری لنکا', 'Supreme Court of Sri Lanka', 'https://supremecourt.lk'),
  Court('ca', 'کورٹ آف اپیل', 'Court of Appeal', 'https://courtofappeal.lk'),
  Court('phc', 'صوبائی ہائی کورٹ', 'Provincial High Court'),
  Court('dist', 'ڈسٹرکٹ کورٹ', 'District Court'),
  Court('teh', 'مجسٹریٹ کورٹ', 'Magistrate\'s Court'),
  Court('pc', 'پرائمری کورٹ', 'Primary Court'),
  Court('fam', 'فیملی / قاضی عدالت', 'Family / Quazi Court'),
  Court('bank', 'لیبر ٹریبونل / تجارتی ہائی کورٹ', 'Labour Tribunal / Commercial High Court'),
  Court('oth', 'دیگر', 'Other'),
];
const sriLankaProvinces = <String, List<String>>{
  'lk_w': ['مغربی', 'Western'],
  'lk_c': ['وسطی', 'Central'],
  'lk_s': ['جنوبی', 'Southern'],
  'lk_n': ['شمالی', 'Northern'],
  'lk_e': ['مشرقی', 'Eastern'],
  'lk_nw': ['شمال مغربی', 'North Western'],
  'lk_nc': ['شمال وسطی', 'North Central'],
  'lk_u': ['اووا', 'Uva'],
  'lk_sb': ['سبارگامووا', 'Sabaragamuwa'],
};

/// Nepal: Supreme Court, the 7 High Courts and District Courts.
const nepalCourts = <Court>[
  Court('sc', 'سپریم کورٹ آف نیپال', 'Supreme Court of Nepal', 'https://supremecourt.gov.np'),
  Court('hc', 'ہائی کورٹ', 'High Court'),
  Court('dist', 'ضلعی عدالت', 'District Court'),
  Court('spc', 'خصوصی عدالت', 'Special Court'),
  Court('fam', 'فیملی / بچوں کی عدالت', 'Family / Juvenile Bench'),
  Court('bank', 'لیبر / انتظامی / قرض وصولی ٹریبونل', 'Labour / Administrative / Debt Recovery Tribunal'),
  Court('oth', 'دیگر', 'Other'),
];
const nepalProvinces = <String, List<String>>{
  'np_1': ['کوشی', 'Koshi'],
  'np_2': ['مدھیش', 'Madhesh'],
  'np_3': ['باگمتی', 'Bagmati'],
  'np_4': ['گنڈکی', 'Gandaki'],
  'np_5': ['لمبنی', 'Lumbini'],
  'np_6': ['کرنالی', 'Karnali'],
  'np_7': ['سدور پشچم', 'Sudurpashchim'],
};

/// The country's own word for its first-level regions (Urdu, English): province, state, division...
(String, String) regionWord(CountryConfig c) => switch (c.code) {
      'IN' || 'MY' || 'US' => ('ریاست', 'state'),
      'BD' => ('ڈویژن', 'division'),
      'AE' => ('امارت', 'emirate'),
      'SA' => ('منطقہ', 'region'),
      'QA' => ('بلدیہ', 'municipality'),
      'KW' || 'BH' || 'OM' => ('محافظہ', 'governorate'),
      'SG' => ('علاقہ', 'district'),
      _ => ('صوبہ', 'province'),
    };

/// Malaysia: Federal Court, Court of Appeal, the two High Courts and the subordinate courts.
const malaysiaCourts = <Court>[
  Court('sc', 'وفاقی عدالت', 'Federal Court', 'https://www.kehakiman.gov.my/'),
  Court('ca', 'کورٹ آف اپیل', 'Court of Appeal', 'https://www.kehakiman.gov.my/'),
  Court('hc', 'ہائی کورٹ (ملایا / صباح و سراواک)', 'High Court (Malaya / Sabah and Sarawak)', 'https://www.kehakiman.gov.my/'),
  Court('dist', 'سیشن کورٹ', 'Sessions Court'),
  Court('teh', 'مجسٹریٹ کورٹ', "Magistrates' Court"),
  Court('syr', 'شرعی عدالت', 'Syariah Court'),
  Court('ind', 'صنعتی عدالت', 'Industrial Court'),
  Court('nat', 'نیٹو کورٹ (صباح / سراواک)', 'Native Court (Sabah / Sarawak)'),
  Court('oth', 'دیگر', 'Other'),
];
const malaysiaStates = <String, List<String>>{
  'my_jhr': ['جوہر', 'Johor'], 'my_kdh': ['کیدح', 'Kedah'], 'my_ktn': ['کلنتن', 'Kelantan'], 'my_mlk': ['ملاکا', 'Melaka'],
  'my_nsn': ['نگری سمبیلان', 'Negeri Sembilan'], 'my_phg': ['پاہانگ', 'Pahang'], 'my_png': ['پینانگ', 'Penang'], 'my_prk': ['پیراک', 'Perak'],
  'my_pls': ['پرلس', 'Perlis'], 'my_sbh': ['صباح', 'Sabah'], 'my_swk': ['سراواک', 'Sarawak'], 'my_sgr': ['سلانگور', 'Selangor'],
  'my_trg': ['ترینگانو', 'Terengganu'], 'my_kul': ['کوالالمپور', 'Kuala Lumpur'], 'my_lbn': ['لابوان', 'Labuan'], 'my_pjy': ['پتراجایا', 'Putrajaya'],
};

/// Singapore: Supreme Court, State Courts and Family Justice Courts (one public hearing list for all).
const singaporeCourts = <Court>[
  Court('sc', 'کورٹ آف اپیل', 'Court of Appeal'),
  Court('hc', 'ہائی کورٹ (جنرل / اپیلیٹ ڈویژن)', 'High Court (General / Appellate Division)'),
  Court('sicc', 'سنگاپور انٹرنیشنل کمرشل کورٹ', 'Singapore International Commercial Court'),
  Court('dist', 'ڈسٹرکٹ کورٹ', 'District Court'),
  Court('teh', 'مجسٹریٹ کورٹ', "Magistrates' Court"),
  Court('fam', 'فیملی جسٹس کورٹس', 'Family Justice Courts'),
  Court('syr', 'شرعی عدالت', 'Syariah Court'),
  Court('smc', 'سمال کلیمز ٹریبونل', 'Small Claims Tribunal'),
  Court('oth', 'دیگر', 'Other'),
];
const singaporeDistricts = <String, List<String>>{
  'sg_c': ['وسطی', 'Central'], 'sg_ne': ['شمال مشرقی', 'North East'], 'sg_nw': ['شمال مغربی', 'North West'],
  'sg_se': ['جنوب مشرقی', 'South East'], 'sg_sw': ['جنوب مغربی', 'South West'],
};

/// UAE: federal courts, and the emirates with their own courts (Dubai, Abu Dhabi, Ras Al Khaimah) and free zones.
const uaeCourts = <Court>[
  Court('sc', 'وفاقی سپریم کورٹ', 'Federal Supreme Court', 'https://www.moj.gov.ae/'),
  Court('fed', 'وفاقی عدالتیں (شارجہ، عجمان، فجیرہ، ام القیوین)', 'Federal courts (Sharjah, Ajman, Fujairah, Umm Al Quwain)', 'https://www.moj.gov.ae/'),
  Court('dxb', 'دبئی کورٹس', 'Dubai Courts', 'https://www.dc.gov.ae/'),
  Court('adjd', 'ابوظہبی عدالتی محکمہ', 'Abu Dhabi Judicial Department', 'https://www.adjd.gov.ae/'),
  Court('rak', 'راس الخیمہ عدالتیں', 'Ras Al Khaimah Courts'),
  Court('difc', 'ڈی آئی ایف سی کورٹس', 'DIFC Courts', 'https://www.difccourts.ae/'),
  Court('adgm', 'اے ڈی جی ایم کورٹس', 'ADGM Courts'),
  Court('oth', 'دیگر', 'Other'),
];
const uaeEmirates = <String, List<String>>{
  'ae_ad': ['ابوظہبی', 'Abu Dhabi'], 'ae_dxb': ['دبئی', 'Dubai'], 'ae_shj': ['شارجہ', 'Sharjah'], 'ae_ajm': ['عجمان', 'Ajman'],
  'ae_uaq': ['ام القیوین', 'Umm Al Quwain'], 'ae_rak': ['راس الخیمہ', 'Ras Al Khaimah'], 'ae_fuj': ['فجیرہ', 'Fujairah'],
};

/// Saudi Arabia: courts under the Ministry of Justice (case lookup through Najiz) and the Board of Grievances.
const saudiCourts = <Court>[
  Court('sc', 'سپریم کورٹ', 'Supreme Court'),
  Court('hc', 'اپیل کورٹ', 'Court of Appeal'),
  Court('dist', 'جنرل کورٹ', 'General Court'),
  Court('crim', 'فوجداری عدالت', 'Criminal Court'),
  Court('fam', 'عائلی (پرسنل اسٹیٹس) عدالت', 'Personal Status Court'),
  Court('com', 'تجارتی عدالت', 'Commercial Court'),
  Court('lab', 'لیبر کورٹ', 'Labour Court'),
  Court('bog', 'دیوان المظالم (انتظامی عدالتیں)', 'Board of Grievances (administrative courts)', 'https://www.bog.gov.sa/'),
  Court('oth', 'دیگر', 'Other'),
];
const saudiRegions = <String, List<String>>{
  'sa_riy': ['ریاض', 'Riyadh'], 'sa_mak': ['مکہ مکرمہ', 'Makkah'], 'sa_mad': ['مدینہ منورہ', 'Madinah'], 'sa_east': ['مشرقی صوبہ', 'Eastern Province'],
  'sa_qas': ['قصیم', 'Qassim'], 'sa_asr': ['عسیر', 'Asir'], 'sa_tab': ['تبوک', 'Tabuk'], 'sa_hai': ['حائل', 'Hail'],
  'sa_nb': ['حدود شمالیہ', 'Northern Borders'], 'sa_jaz': ['جازان', 'Jazan'], 'sa_naj': ['نجران', 'Najran'], 'sa_bah': ['الباحہ', 'Al Bahah'],
  'sa_jwf': ['الجوف', 'Al Jawf'],
};

/// Qatar: Court of Cassation, Court of Appeal, Court of First Instance and the specialised courts.
const qatarCourts = <Court>[
  Court('sc', 'محکمہ تمییز', 'Court of Cassation'),
  Court('hc', 'اپیل کورٹ', 'Court of Appeal'),
  Court('dist', 'ابتدائی عدالت', 'Court of First Instance'),
  Court('fam', 'فیملی کورٹ', 'Family Court'),
  Court('inv', 'سرمایہ کاری و تجارت عدالت', 'Investment and Trade Court'),
  Court('qfc', 'قطر فنانشل سینٹر عدالت', 'QFC Civil and Commercial Court'),
  Court('oth', 'دیگر', 'Other'),
];
const qatarMunicipalities = <String, List<String>>{
  'qa_doh': ['دوحہ', 'Doha'], 'qa_ray': ['الریان', 'Al Rayyan'], 'qa_wak': ['الوکرہ', 'Al Wakrah'], 'qa_kho': ['الخور', 'Al Khor'],
  'qa_sha': ['الشمال', 'Al Shamal'], 'qa_ums': ['ام صلال', 'Umm Salal'], 'qa_dai': ['الضعاین', 'Al Daayen'], 'qa_shh': ['الشحانیہ', 'Al Shahaniya'],
};

/// Kuwait: Constitutional Court, Court of Cassation, Court of Appeal and Court of First Instance.
const kuwaitCourts = <Court>[
  Court('cc', 'آئینی عدالت', 'Constitutional Court'),
  Court('sc', 'محکمہ تمییز', 'Court of Cassation'),
  Court('hc', 'اپیل کورٹ', 'Court of Appeal'),
  Court('dist', 'ابتدائی عدالت', 'Court of First Instance'),
  Court('fam', 'فیملی کورٹ', 'Family Court'),
  Court('oth', 'دیگر', 'Other'),
];
const kuwaitGovernorates = <String, List<String>>{
  'kw_cap': ['العاصمہ', 'Capital'], 'kw_haw': ['حولی', 'Hawalli'], 'kw_far': ['الفروانیہ', 'Farwaniya'],
  'kw_mub': ['مبارک الکبیر', 'Mubarak Al-Kabeer'], 'kw_ahm': ['الاحمدی', 'Ahmadi'], 'kw_jah': ['الجہراء', 'Jahra'],
};

/// Bahrain: civil and Sharia courts under the Supreme Judicial Council.
const bahrainCourts = <Court>[
  Court('cc', 'آئینی عدالت', 'Constitutional Court'),
  Court('sc', 'محکمہ تمییز', 'Court of Cassation'),
  Court('hc', 'ہائی سول اپیل کورٹ', 'High Civil Court of Appeal'),
  Court('dist', 'ہائی سول کورٹ', 'High Civil Court'),
  Court('teh', 'لوئر سول کورٹ', 'Lower Civil Court'),
  Court('shar', 'شرعی عدالت', 'Sharia Court'),
  Court('oth', 'دیگر', 'Other'),
];
const bahrainGovernorates = <String, List<String>>{
  'bh_cap': ['دارالحکومت', 'Capital'], 'bh_muh': ['المحرق', 'Muharraq'], 'bh_nor': ['شمالی', 'Northern'], 'bh_sou': ['جنوبی', 'Southern'],
};

/// Oman: Supreme Court, Courts of Appeal, Primary Courts and the Administrative Court.
const omanCourts = <Court>[
  Court('sc', 'سپریم کورٹ', 'Supreme Court'),
  Court('hc', 'اپیل کورٹ', 'Court of Appeal'),
  Court('dist', 'ابتدائی عدالت', 'Primary Court'),
  Court('adm', 'انتظامی عدالت', 'Administrative Court'),
  Court('oth', 'دیگر', 'Other'),
];
const omanGovernorates = <String, List<String>>{
  'om_mus': ['مسقط', 'Muscat'], 'om_dho': ['ظفار', 'Dhofar'], 'om_msn': ['مسندم', 'Musandam'], 'om_bur': ['البریمی', 'Al Buraimi'],
  'om_dak': ['الداخلیہ', 'Ad Dakhiliyah'], 'om_nbt': ['شمالی الباطنہ', 'North Al Batinah'], 'om_sbt': ['جنوبی الباطنہ', 'South Al Batinah'],
  'om_ssh': ['جنوبی الشرقیہ', 'South Ash Sharqiyah'], 'om_nsh': ['شمالی الشرقیہ', 'North Ash Sharqiyah'], 'om_dha': ['الظاہرہ', 'Ad Dhahirah'],
  'om_wus': ['الوسطیٰ', 'Al Wusta'],
};
