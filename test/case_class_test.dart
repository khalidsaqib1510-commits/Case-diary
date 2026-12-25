import 'package:case_diary/case_types.dart';
import 'package:case_diary/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('case class from nature, FIR and court', () {
    CaseRec c({String cat = '', String title = '', String fir = '', String court = 'dist'}) =>
        CaseRec(id: '1', lawyerId: 'l', caseCategory: cat, title: title, firNo: fir, courtType: court);
    expect(caseClass(c(cat: 'دعویٰ تعمیل معاہدہ مختص')), 'civil');
    expect(caseClass(c(cat: 'Regular Civil Suit/Suit for Specific Performance')), 'civil');
    expect(caseClass(c(fir: '123')), 'criminal');
    expect(caseClass(c(court: 'fam')), 'family');
    expect(caseClass(c(title: 'درخواست ضمانت')), 'criminal');
    expect(caseClass(c()), 'other');
  });
}
