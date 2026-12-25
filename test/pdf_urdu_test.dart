import 'dart:io';

import 'package:case_diary/case_record.dart';
import 'package:case_diary/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('case record pdf with Urdu and English', () async {
    final c = CaseRec(id: 'x', lawyerId: 'l', title: 'دعویٰ تعمیل معاہدہ مختص', caseNo: '119301125', caseYear: '2025',
        partyA: 'محمد عثمان', partyB: 'محمد نواز', courtName: 'Mr. Muhammad Adnan Qamar, CJ-I, Taunsa Sharif', clientName: 'Muhammad Usman',
        next: '2027-01-18', history: [
          Hearing(date: '2025-04-14', stage: 'Summon', judge: 'Mr. Muhammad Adnan Qamar', next: '2025-05-19'),
          Hearing(date: '2025-05-19', stage: 'جواب دعویٰ', proceedings: 'مدعا علیہ حاضر، جواب کے لیے مہلت', next: '2025-06-20'),
        ]);
    final b = await casePdf(c);
    File('/tmp/case.pdf').writeAsBytesSync(b);
    expect(b.length, greaterThan(1000));
  });
}
