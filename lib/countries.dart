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
  CountryConfig.basic('AF', 'Afghanistan', 'افغانستان', '93', idEn: 'Tazkira', idUr: 'تذکرہ'),
  CountryConfig.basic('AU', 'Australia', 'آسٹریلیا', '61'),
  CountryConfig.basic('BH', 'Bahrain', 'بحرین', '973', idEn: 'CPR', idUr: 'سی پی آر'),
  CountryConfig.basic('BD', 'Bangladesh', 'بنگلہ دیش', '880', idEn: 'NID', idUr: 'این آئی ڈی'),
  CountryConfig.basic('CA', 'Canada', 'کینیڈا', '1'),
  CountryConfig.basic('EG', 'Egypt', 'مصر', '20'),
  CountryConfig.basic('FR', 'France', 'فرانس', '33'),
  CountryConfig.basic('DE', 'Germany', 'جرمنی', '49'),
  CountryConfig.basic('IN', 'India', 'بھارت', '91', idEn: 'Aadhaar', idUr: 'آدھار'),
  CountryConfig.basic('ID', 'Indonesia', 'انڈونیشیا', '62', idEn: 'KTP', idUr: 'کے ٹی پی'),
  CountryConfig.basic('IR', 'Iran', 'ایران', '98'),
  CountryConfig.basic('IQ', 'Iraq', 'عراق', '964'),
  CountryConfig.basic('IE', 'Ireland', 'آئرلینڈ', '353'),
  CountryConfig.basic('IT', 'Italy', 'اٹلی', '39'),
  CountryConfig.basic('JO', 'Jordan', 'اردن', '962'),
  CountryConfig.basic('KE', 'Kenya', 'کینیا', '254'),
  CountryConfig.basic('KW', 'Kuwait', 'کویت', '965', idEn: 'Civil ID', idUr: 'سول آئی ڈی'),
  CountryConfig.basic('MY', 'Malaysia', 'ملائیشیا', '60', idEn: 'MyKad', idUr: 'مائی کارڈ'),
  CountryConfig.basic('NP', 'Nepal', 'نیپال', '977'),
  CountryConfig.basic('NL', 'Netherlands', 'نیدرلینڈز', '31'),
  CountryConfig.basic('NZ', 'New Zealand', 'نیوزی لینڈ', '64'),
  CountryConfig.basic('NG', 'Nigeria', 'نائجیریا', '234', idEn: 'NIN', idUr: 'این آئی این'),
  CountryConfig.basic('NO', 'Norway', 'ناروے', '47'),
  CountryConfig.basic('OM', 'Oman', 'عمان', '968'),
  CountryConfig.basic('QA', 'Qatar', 'قطر', '974', idEn: 'QID', idUr: 'قطر آئی ڈی'),
  CountryConfig.basic('SA', 'Saudi Arabia', 'سعودی عرب', '966', idEn: 'Iqama / National ID', idUr: 'اقامہ / شناختی کارڈ'),
  CountryConfig.basic('SG', 'Singapore', 'سنگاپور', '65', idEn: 'NRIC', idUr: 'این آر آئی سی'),
  CountryConfig.basic('ZA', 'South Africa', 'جنوبی افریقہ', '27'),
  CountryConfig.basic('ES', 'Spain', 'اسپین', '34'),
  CountryConfig.basic('LK', 'Sri Lanka', 'سری لنکا', '94', idEn: 'NIC', idUr: 'این آئی سی'),
  CountryConfig.basic('SE', 'Sweden', 'سویڈن', '46'),
  CountryConfig.basic('TR', 'Turkey', 'ترکی', '90'),
  CountryConfig.basic('AE', 'United Arab Emirates', 'متحدہ عرب امارات', '971', idEn: 'Emirates ID', idUr: 'امارات آئی ڈی'),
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
