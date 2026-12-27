import 'package:flutter_test/flutter_test.dart';
import 'package:case_diary/online_case.dart';

void main() {
  test('dates', () {
    expect(datesIn('Next 05-01-2027 and 2/3/2027 and 7-Feb-2027'), ['2027-01-05', '2027-03-02', '2027-02-07']);
  });
  test('table rows', () {
    final page = {
      'tables': [
        [
          ['Sr', 'Case No', 'Case Title', 'Next Date', 'Purpose'],
          ['1', '1234/2025', 'Ahmad vs Aslam', '05-01-2027', 'Evidence'],
          ['2', '99/2024', 'Zahid vs Town', '06-01-2027', 'Arguments'],
        ]
      ]
    };
    final h = readHits(page);
    rank(h, OnlineCaseQuery(kind: 'case', rowId: 'x', caseNo: '99', caseYear: '2024', title: 'zahid'));
    expect(h.first.caseNo, '99/2024');
    expect(h.first.next, '2027-01-06');
    expect(h.first.stage, 'Arguments');
  });
  test('detail table', () {
    final h = readHits({'tables': [
      [['Case No', '1234/2025'], ['Title', 'A vs B'], ['Next Hearing Date', '10/02/2027'], ['Last Proceeding', 'Witness absent']]
    ]});
    expect(h.single.next, '2027-02-10');
    expect(h.single.proc, 'Witness absent');
  });

  test('which official site a case goes to', () {
    String? p(String type, String name, String prov, String dist) => portalFor(courtType: type, courtName: name, province: prov, district: dist, country: 'PK');
    expect(p('dist', 'Civil Judge, Taunsa', 'punjab', 'Taunsa'), '');
    expect(p('hc', 'Lahore High Court, Multan Bench', 'punjab', 'Multan'), 'lhc');
    expect(p('dist', 'Senior Civil Judge, Karachi South', 'punjab', 'Karachi South'), 'sindh_dc');
    expect(p('hc', 'Sindh High Court, Sukkur Bench', '', 'Sukkur'), 'shc');
    expect(p('dist', 'Civil Judge, Mardan', 'kp', 'Mardan'), 'kp_dc');
    expect(p('hc', 'Islamabad High Court', 'isb', 'Islamabad'), 'ihc');
    expect(p('dist', 'Civil Judge, Kotli', 'ajk', 'Kotli'), null);
    expect(p('hc', 'Chief Court Gilgit-Baltistan', 'gb', 'Gilgit'), 'gbcc');
    expect(p('dist', 'Sessions Judge, Quetta', 'balochistan', 'Quetta'), 'bhc');
  });

  test('other countries never open a Pakistani site', () {
    String? p(String cc, String type) => portalFor(courtType: type, courtName: 'Court', province: '', district: '', country: cc);
    expect(p('IN', 'sc'), 'x:https://www.sci.gov.in');
    expect(p('IN', 'dist')!.startsWith('x:https://services.ecourts.gov.in'), true);
    expect(p('LK', 'dist'), null);
    expect(p('SG', 'hc'), 'x:https://www.judiciary.gov.sg/hearing-list');
    for (final cc in ['IN', 'BD', 'LK', 'NP', 'MY', 'SG', 'AE', 'SA', 'QA', 'KW', 'BH', 'OM']) {
      for (final k in ['sc', 'hc', 'dist', 'teh']) {
        final v = p(cc, k);
        expect(v == null || v.startsWith('x:https://'), true, reason: '$cc $k');
        expect(portalByKey(v ?? 'none')?.domain.contains('.pk') ?? false, false);
      }
    }
    expect(portalByKey('x:https://www.dc.gov.ae/')?.domain, 'dc.gov.ae');
    expect(portalByKey('x:https://www.dc.gov.ae/')!.owns('https://eservices.dc.gov.ae/x'), true);
    expect(portalByKey('x:https://www.dc.gov.ae/')!.owns('https://evil.ae/x'), false);
  });
}
