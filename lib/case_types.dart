import 'package:material_ui/material_ui.dart';

import 'common.dart';
import 'models.dart';
import 'places.dart';

/// The nature of a case ("case shape"), e.g. specific performance suit or execution in a family court.
/// Grouped by field (same keys as practiceFields). Used on Add case (public and lawyer) and, later, to pick the
/// right result when the official site's search returns several cases.
const caseNatures = <String, List<List<String>>>{
  'civil': [
    ['دعویٰ استقرار حق', 'Suit for declaration'],
    ['دعویٰ حکم امتناعی', 'Suit for permanent injunction'],
    ['دعویٰ استقرار حق مع حکم امتناعی', 'Suit for declaration with injunction'],
    ['دعویٰ تعمیل معاہدہ مختص', 'Suit for specific performance'],
    ['دعویٰ قبضہ', 'Suit for possession'],
    ['دعویٰ تقسیم', 'Suit for partition'],
    ['دعویٰ حق شفعہ', 'Suit for pre-emption'],
    ['دعویٰ تنسیخ دستاویز', 'Suit for cancellation of document'],
    ['دعویٰ واجب الادا رقم (ریکوری)', 'Suit for recovery of money'],
    ['دعویٰ ہرجانہ', 'Suit for damages'],
    ['دعویٰ حساب', 'Suit for rendition of accounts'],
    ['دعویٰ زیر آرڈر 37 (چیک / پرونوٹ)', 'Summary suit under Order XXXVII'],
    ['درخواست اجرا ڈگری (دیوانی)', 'Execution petition of decree (civil)'],
    ['درخواست وراثت سرٹیفکیٹ', 'Succession certificate petition'],
    ['درخواست حکم امتناعی عارضی', 'Application for temporary injunction'],
    ['اپیل دیوانی', 'Civil appeal'],
    ['نگرانی دیوانی', 'Civil revision'],
    ['متفرق درخواست دیوانی', 'Civil miscellaneous application'],
  ],
  'family': [
    ['دعویٰ تنسیخ نکاح / خلع', 'Suit for dissolution of marriage / khula'],
    ['دعویٰ نان نفقہ', 'Suit for maintenance'],
    ['دعویٰ حق مہر', 'Suit for dower'],
    ['دعویٰ واپسی جہیز', 'Suit for recovery of dowry articles'],
    ['دعویٰ اعادہ حقوق زوجیت', 'Suit for restitution of conjugal rights'],
    ['درخواست حوالگی / تحویل بچگان', 'Custody of minors (guardian petition)'],
    ['درخواست ملاقات بچگان', 'Visitation of minors'],
    ['درخواست سرپرستی (گارڈین)', 'Guardianship petition'],
    ['اجرا فیملی کورٹ', 'Execution (family court)'],
    ['فیملی اپیل', 'Family appeal'],
  ],
  'criminal': [
    ['ضمانت قبل از گرفتاری', 'Pre-arrest bail'],
    ['ضمانت بعد از گرفتاری', 'Post-arrest bail'],
    ['چالان / ٹرائل', 'Trial on police report (challan)'],
    ['استغاثہ (نجی شکایت)', 'Private complaint'],
    ['درخواست 22-A / 22-B (جسٹس آف پیس)', 'Petition 22-A / 22-B (justice of peace)'],
    ['درخواست سپرداری', 'Superdari application'],
    ['درخواست 249-A / 265-K (بریت)', 'Acquittal application 249-A / 265-K'],
    ['اپیل فوجداری', 'Criminal appeal'],
    ['نگرانی فوجداری', 'Criminal revision'],
    ['درخواست اخراج مقدمہ', 'Quashing / cancellation of FIR'],
  ],
  'property': [
    ['دعویٰ قبضہ (جائیداد)', 'Suit for possession (property)'],
    ['دعویٰ تقسیم (جائیداد)', 'Suit for partition (property)'],
    ['دعویٰ تعمیل معاہدہ مختص (جائیداد)', 'Specific performance (property)'],
    ['دعویٰ تنسیخ انتقال / رجسٹری', 'Cancellation of mutation / sale deed'],
    ['درخواست وراثت سرٹیفکیٹ / وراثتی انتقال', 'Succession / inheritance mutation'],
  ],
  'revenue': [
    ['درخواست انتقال', 'Mutation'],
    ['درخواست تقسیم (ریونیو)', 'Partition (revenue court)'],
    ['درخواست درستی ریکارڈ', 'Correction of revenue record'],
    ['اپیل / نگرانی ریونیو', 'Revenue appeal / revision'],
  ],
  'rent': [
    ['درخواست بے دخلی کرایہ دار', 'Ejectment petition'],
    ['درخواست تعین کرایہ', 'Fixation of fair rent'],
    ['رینٹ اپیل', 'Rent appeal'],
    ['اجرا رینٹ', 'Execution (rent)'],
  ],
  'banking': [
    ['دعویٰ ریکوری بینکنگ', 'Banking recovery suit'],
    ['درخواست رخصت دفاع (PLA)', 'Leave to defend application'],
    ['اجرا بینکنگ کورٹ', 'Execution (banking court)'],
  ],
  'tax': [['ٹیکس اپیل / ریفرنس', 'Tax appeal / reference']],
  'labour': [
    ['درخواست شکایت (گریوینس)', 'Grievance petition'],
    ['لیبر کورٹ مقدمہ / اپیل', 'Labour court case / appeal'],
  ],
  'service': [['سروس اپیل', 'Service appeal'], ['محکمانہ اپیل / نمائندگی', 'Departmental appeal / representation']],
  'constitutional': [
    ['رٹ پٹیشن', 'Writ petition'],
    ['آئینی درخواست', 'Constitutional petition'],
    ['حبس بے جا (Habeas corpus)', 'Habeas corpus petition'],
    ['انٹرا کورٹ اپیل', 'Intra court appeal'],
    ['ریگولر سیکنڈ اپیل', 'Regular second appeal'],
  ],
  'corporate': [['کمپنی پٹیشن', 'Company petition']],
  'cyber': [['سائبر کرائم شکایت / مقدمہ (پیکا)', 'Cyber crime complaint / case (PECA)']],
  'other': [['صارف عدالت شکایت', 'Consumer court complaint'], ['متفرق درخواست', 'Miscellaneous application']],
};

/// Every nature in one list (for a lawyer's free choice), optionally only one field's first.
List<List<String>> naturesFor(String field) => [
      ...?caseNatures[field],
      for (final e in caseNatures.entries)
        if (e.key != field) ...e.value,
    ];

/// Text field with the list of case natures: pick one or write your own.
class CaseNatureField extends StatelessWidget {
  const CaseNatureField({super.key, required this.controller, this.field = ''});
  final TextEditingController controller;
  final String field;

  @override
  Widget build(BuildContext context) => Autocomplete<String>(
        key: ValueKey('nature-$field'),
        initialValue: TextEditingValue(text: controller.text),
        optionsBuilder: (v) {
          final q = v.text.trim();
          final all = [for (final n in naturesFor(field)) t(n[0], n[1])];
          if (q.isEmpty) return all.take(field.isEmpty ? 60 : 30);
          // word by word, in any order, Urdu or English whatever the app language; best matches first.
          // Shown in the language that was typed.
          final urduTyped = RegExp('[\u0600-\u06FF]').hasMatch(q);
          final scored = <(int, String)>[];
          for (final n in naturesFor(field)) {
            final hit = wordsFound('${n[0]} ${n[1]}', q);
            if (hit > 0) scored.add((hit, urduTyped ? n[0] : n[1]));
          }
          scored.sort((a, b) => b.$1.compareTo(a.$1));
          return scored.map((e) => e.$2).toSet().take(30);
        },
        onSelected: (v) => controller.text = v,
        fieldViewBuilder: (context, c, focus, done) => TextField(
          controller: c,
          focusNode: focus,
          onChanged: (v) => controller.text = v,
          decoration: InputDecoration(
            labelText: t('کیس کی شکل (اختیاری)', 'Nature of case (optional)'),
            hintText: t('مثلاً تعمیل معاہدہ مختص، اجرا فیملی کورٹ، ضمانت', 'e.g. specific performance, execution family court, bail'),
            suffixIcon: const Icon(Icons.arrow_drop_down),
          ),
        ),
      );
}

/// The class (field) of a case, worked out by itself from its nature, title, FIR and court:
/// civil, criminal, family, rent, revenue, banking, constitutional ... or 'other'.
String caseClass(CaseRec c) {
  final n = placeNorm(c.caseCategory);
  if (n.isNotEmpty) {
    for (final e in caseNatures.entries) {
      for (final x in e.value) {
        if (placeNorm(x[0]) == n || placeNorm(x[1]) == n) return e.key;
      }
    }
  }
  final s = '${c.caseCategory} ${c.title} ${c.stage}'.toLowerCase();
  bool has(List<String> w) => w.any(s.contains);
  if (c.courtType == 'fam' || has(['family', 'عائلی', 'khula', 'خلع', 'maintenance', 'نان نفقہ', 'custody', 'حضانت', 'guardian', 'dowry', 'جہیز', 'نکاح', 'طلاق'])) {
    return 'family';
  }
  if (c.firNo.isNotEmpty || has(['criminal', 'فوجداری', 'bail', 'ضمانت', 'fir', 'challan', 'چالان', 'ppc', 'تعزیرات', 'state vs', 'سرکار بنام', 'استغاثہ'])) {
    return 'criminal';
  }
  if (has(['rent', 'کرایہ', 'ejectment', 'بے دخلی'])) return 'rent';
  if (has(['revenue', 'مال', 'mutation', 'انتقال', 'tehsildar', 'تحصیلدار', 'girdawari'])) return 'revenue';
  if (has(['bank', 'بینک', 'loan', 'قرضہ'])) return 'banking';
  if (has(['writ', 'رٹ', 'constitutional', 'آئینی'])) return 'constitutional';
  if (has(['civil', 'دیوانی', 'suit', 'دعوی', 'دعویٰ', 'execution', 'اجرا', 'specific performance', 'declaration', 'injunction'])) return 'civil';
  return 'other';
}
