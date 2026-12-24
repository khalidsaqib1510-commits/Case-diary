import 'package:case_diary/places.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Urdu and English spellings of a place match', () {
    expect(placeHit('Taunsa Sharif', 'تونسہ'), isTrue);
    expect(placeHit('تونسہ شریف', 'taunsa'), isTrue);
    expect(placeHit('Dera Ghazi Khan', 'ڈی جی خان'), isTrue);
    expect(placeHit('لاہور', 'Lahore'), isTrue);
    expect(placeHit('Hub', 'حب'), isTrue);
    expect(placeHit('Multan', 'لاہور'), isFalse);
    expect(anyHit(['Muhammad irfan', 'taunsa'], 'تونسا'), isTrue);
  });
  test('words in any order and Urdu digits', () {
    expect(allWords('دعویٰ تعمیل معاہدہ مخصوص Specific performance suit', 'معاہدہ تعمیل'), isTrue);
    expect(wordsFound('اجرا ڈگری Execution of decree', 'ڈگری تعمیل معاہدہ'), 1);
    expect(enDigits('۱۲۳/۲۰۲۵'), '123/2025');
  });
}
