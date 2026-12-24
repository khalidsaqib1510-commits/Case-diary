import 'place_names.dart';

/// Search that works whatever language is typed: Urdu and English spellings of one place match each other
/// (تونسہ finds Taunsa Sharif, DG Khan finds ڈیرہ غازی خان). Same rules as place_norm / place_hit in phase42 SQL.

const _letters = {
  'ي': 'ی',
  'ى': 'ی',
  'ك': 'ک',
  'ة': 'ہ',
  'ه': 'ہ',
  'ۃ': 'ہ',
  'ھ': 'ہ',
  'ؤ': 'و',
  'أ': 'ا',
  'آ': 'ا',
  'إ': 'ا',
  'ئ': 'ی',
  'ے': 'ی',
  'ۓ': 'ی',
};
final _marks = RegExp('[\u064B-\u065F\u0670]');
final _other = RegExp('[^a-z0-9\u0600-\u06FF]');

/// Lower case, one form for Urdu letters typed in more than one way, no diacritics, spaces or dots.
String placeNorm(String s) {
  final b = StringBuffer();
  for (final ch in s.toLowerCase().split('')) {
    b.write(_letters[ch] ?? ch);
  }
  return b.toString().replaceAll(_marks, '').replaceAll(_other, '');
}

final _cache = <String, List<String>>{};

/// Every spelling of every place whose name starts with what was typed.
List<String> _spellings(String k) => _cache.putIfAbsent(k, () {
  final out = <String>{};
  for (final names in placeNames) {
    if (names.any((n) => n == k || (k.length >= 3 && n.startsWith(k)))) out.addAll(names);
  }
  return out.toList();
});

/// True when the text in a record matches what was typed, also when one is in Urdu and the other in English.
bool placeHit(String stored, String q) {
  final typed = q.trim();
  if (typed.isEmpty) return true;
  if (stored.toLowerCase().contains(typed.toLowerCase())) return true;
  final s = placeNorm(stored), k = placeNorm(typed);
  if (k.isEmpty) return false;
  if (s.contains(k)) return true;
  return _spellings(k).any((n) => s == n || (n.length >= 3 && s.contains(n)));
}

/// True when any of the fields matches what was typed (in any spelling).
bool anyHit(Iterable<String> fields, String q) => q.trim().isEmpty || fields.any((f) => placeHit(f, q));
