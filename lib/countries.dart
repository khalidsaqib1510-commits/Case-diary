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
];

CountryConfig countryOf(String code) => countries.firstWhere((c) => c.code == code, orElse: () => countries.first);

CountryConfig get activeCountry => countryOf(Store.I.country);
