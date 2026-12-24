import 'package:case_diary/cause_list.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads an Urdu cause list and finds the case by institution date and names', () {
    final page = {
      'tables': [
        [
          ['نمبر شمار', 'کیس نمبر', 'مرجوعہ تاریخ', 'عنوان', 'نوعیت', 'آئندہ تاریخ پیشی', 'آئندہ کاروائی'],
          ['شہادت مدعی'],
          ['15', '1296626', '24.12.2025', 'احمد بنام اکبر وغیرہ', 'دعویٰ استقرار حق', '', ''],
          ['جرح بر گواہان'],
          ['16', '119301125', '25.03.2025', 'محمد عثمان بنام محمد نواز', 'تعمیل مختص', '', ''],
          ['فہرست مقدمات (فوجداری) مورخہ 18-01-2027'],
          ['وارنٹ گرفتاری گواہان'],
          ['37', '287293123', '22.11.2023', 'سرکار بنام خلیل احمد وغیرہ', 'درجہ اول مقدمات', '', ''],
        ]
      ],
      'links': [
        ['', '', 'https://dsj.punjab.gov.pk/a', '', 'https://dsj.punjab.gov.pk/case/119301125', '', '', 'https://dsj.punjab.gov.pk/c']
      ],
    };
    final rows = parseCauseList(page);
    expect(rows.length, 3);
    expect(rows[1].stage, 'جرح بر گواہان');
    expect(rows[2].stage, 'وارنٹ گرفتاری گواہان');
    rankCauseList(rows, CauseListQuery(district: 'Taunsa', courtExtId: '1', courtLabel: '', date: '2027-01-18',
        partyA: 'Muhammad Usman', partyB: 'Muhammad nawaz', instituted: '2025-03-25'));
    expect(rows.first.caseNo, '119301125');
    expect(rows.first.link, 'https://dsj.punjab.gov.pk/case/119301125');
    // names alone (no date) still put it first
    rankCauseList(rows, CauseListQuery(district: 'Taunsa', courtExtId: '1', courtLabel: '', date: '2027-01-18', partyA: 'usman', partyB: 'nawaz'));
    expect(rows.first.caseNo, '119301125');
  });

  test('reads a case page with its proceeding history', () {
    final page = {
      'url': 'https://dsj.punjab.gov.pk/case/119301125',
      'heads': ['muhammad usman VS muhammad nawaz', 'محمد عثمان بنام محمد نواز', 'Proceeding History'],
      'tables': [
        [
          ['Case Status', 'Case No.', 'Institution No. & Date', 'Case Category'],
          ['Pending', '119301125', '0 / 25-03-2025', 'Regular Civil Suit/Suit for Specific Performance'],
          ['FIR No', 'FIR Year', 'Police Station', 'Offence'],
          ['', '', '', ''],
        ],
        [
          ['Mr. Muhammad Adnan Qamar, Civil Judge Ist Class, Taunsa Sharif, D.G.Khan'],
          ['Sr. #', 'Proceeding Date', 'Stage', 'Short Order'],
          ['19', '18-01-2099', 'Cross Examination of Witnesses', ''],
          ['18', '25-11-2026', 'Evidence', ''],
          ['12', '28-11-2025', 'Evidence', 'Now to come up for evidence of plaintiff'],
        ]
      ],
    };
    final p = parseCaseDetail(page)!;
    expect(p.caseNo, '119301125');
    expect(p.instituted, '2025-03-25');
    expect(p.year, '2025');
    expect(p.nature, contains('Specific Performance'));
    expect(p.next, '2099-01-18');
    expect(p.stage, 'Cross Examination of Witnesses');
    expect(p.hearings.length, 2);
    expect(p.hearings.first.proceedings, contains('evidence of plaintiff'));
    expect(p.hearings.first.next, '2026-11-25');
    expect(p.judge, contains('Adnan Qamar'));
    expect(p.titleUr, contains('بنام'));
  });
}
