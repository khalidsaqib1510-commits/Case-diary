import 'package:material_ui/material_ui.dart';

import 'common.dart';
import 'store.dart';

/// Which side of the case a person (or a lawyer's client) is on.
const caseSides = {
  'plaintiff': ['مدعی / درخواست گزار', 'Plaintiff / petitioner'],
  'defendant': ['مدعا علیہ / مسئول علیہ', 'Defendant / respondent'],
  'other': ['دیگر (گواہ، ضامن، وارث وغیرہ)', 'Other (witness, surety, heir...)'],
};

class SideField extends StatelessWidget {
  const SideField({super.key, required this.value, required this.onChanged, this.lawyer = false});
  final String value;
  final ValueChanged<String> onChanged;
  final bool lawyer;
  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
        initialValue: caseSides.containsKey(value) ? value : '',
        isExpanded: true,
        decoration: InputDecoration(labelText: lawyer ? t('ہمارا کلائنٹ کس طرف ہے', 'Our client\'s side') : t('آپ کس طرف ہیں', 'Your side')),
        items: [
          DropdownMenuItem(value: '', child: Text(t('معلوم نہیں / بعد میں', 'Not sure / later'))),
          for (final e in caseSides.entries) DropdownMenuItem(value: e.key, child: Text(t(e.value[0], e.value[1]))),
        ],
        onChanged: (v) => onChanged(v ?? ''),
      );
}

/// The case's shared official record: one hearing date for everyone who has the case, from the official source.
class OfficialBox extends StatelessWidget {
  const OfficialBox({super.key, required this.kind, required this.rowId, required this.officialId, required this.myNext,
      required this.off, this.canChange = true, this.onCheck});
  final String kind; // 'case' or 'follow'
  final String rowId, officialId, myNext;
  final bool off, canChange;
  final VoidCallback? onCheck; // "Check online" on the official site

  Widget _checkButton() => onCheck == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 6),
          child: FilledButton.tonalIcon(
              onPressed: onCheck, icon: const Icon(Icons.travel_explore), label: Text(t('آن لائن چیک کریں (پنجاب)', 'Check online (Punjab)'))),
        );

  Future<void> _set(BuildContext context, bool join) async {
    try {
      await Store.I.setShared(kind, rowId, join);
      if (context.mounted) Navigator.pop(context);
    } catch (e) {
      if (context.mounted) toast(context, '$e'.contains('unlink_case') ? t('server پر phase40-shared-cases.sql چلانا باقی ہے', 'Run phase40-shared-cases.sql on the server first') : '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!serverMode) return const SizedBox.shrink();
    if (off) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.link_off),
          title: Text(t('یہ کیس مشترکہ سرکاری ریکارڈ سے الگ ہے', 'This case is off the shared official record')),
          trailing: canChange ? TextButton(onPressed: () => _set(context, true), child: Text(t('دوبارہ جوڑیں', 'Join again'))) : null,
        ),
      );
    }
    if (officialId.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _checkButton(),
          Text(
            t('عدالت اور کیس نمبر لکھیں تو یہ کیس اپنے مشترکہ سرکاری ریکارڈ سے جڑ جائے گا، اور اس کیس کے سب لوگوں کو ایک ہی درست تاریخ ملے گی۔',
                'Add the court and case number and this case joins its shared official record: one correct date for everyone in the case.'),
            style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
        ]),
      );
    }
    final o = Store.I.officials[officialId];
    final next = '${o?['next_date'] ?? ''}';
    final differs = next.isNotEmpty && myNext.isNotEmpty && myNext != next;
    final by = '${o?['updated_by_kind'] ?? ''}' == 'court' ? t('عدالت کے عملے سے', 'from the court staff') : t('سرکاری سائٹ سے', 'from the official site');
    return Card(
      color: Colors.green.shade50,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.verified_outlined, color: Colors.green.shade800),
            const SizedBox(width: 8),
            Expanded(child: Text(t('مشترکہ سرکاری ریکارڈ', 'Shared official record'), style: const TextStyle(fontWeight: FontWeight.bold))),
            if (canChange) TextButton(onPressed: () => _set(context, false), child: Text(t('الگ کریں', 'Take off'))),
          ]),
          if (next.isEmpty)
            Text(t('ابھی سرکاری تاریخ نہیں آئی۔ سرکاری سائٹ یا عدالت کے عملے سے اپڈیٹ آتے ہی یہاں نظر آئے گی اور آپ کی تاریخ بھی خود بدل جائے گی۔',
                'No official date yet. When the official site or the court staff update it, it shows here and your date moves with it.'))
          else ...[
            Text('${t('سرکاری اگلی پیشی', 'Official next hearing')}: ${dayName(next)} ${showDate(next)}  ($by)'),
            if ('${o?['stage'] ?? ''}'.isNotEmpty) Text('${t('مرحلہ', 'Stage')}: ${o?['stage']}'),
            if ('${o?['last_proc'] ?? ''}'.isNotEmpty) Text('${t('پچھلی کاروائی', 'Last proceedings')}: ${o?['last_proc']}'),
            if ('${o?['judge'] ?? ''}'.isNotEmpty) Text('${t('جج', 'Judge')}: ${o?['judge']}'),
          ],
          if (differs)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(8),
              color: Colors.amber.shade100,
              child: Text(t('آپ کی لکھی ہوئی تاریخ (${showDate(myNext)}) سرکاری تاریخ سے مختلف ہے۔', 'Your own date (${showDate(myNext)}) differs from the official date.')),
            ),
          _checkButton(),
          const SizedBox(height: 4),
          Text(t('اس کیس کے سب وکیلوں اور فریقوں کے لیے یہ ایک ہی ریکارڈ ہے۔ کوئی دوسرے کا نام یا نمبر نہیں دیکھ سکتا۔',
                  'One record for all lawyers and parties of this case. Nobody sees anyone else\'s name or number.'),
              style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
        ]),
      ),
    );
  }
}


/// Red card: the official record shows absence, an ex-parte order or dismissal (only the facts, as written there).
class OfficialWarningCard extends StatelessWidget {
  const OfficialWarningCard({super.key, required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => Card(
        color: Colors.red.shade50,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Colors.red.shade300)),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.warning_amber_rounded, color: Colors.red.shade700),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(t('سرکاری ریکارڈ میں انتباہ', 'Warning in the official record'),
                      style: TextStyle(fontWeight: FontWeight.bold, color: Colors.red.shade800))),
            ]),
            const SizedBox(height: 6),
            Text(text),
            const SizedBox(height: 6),
            Text(
                t('یہ سرکاری ویب سائٹ پر لکھا ہے۔ اپنے وکیل سے فوراً بات کریں، اور اگلی پیشی پر خود عدالت جانے کا سوچیں۔',
                    'This is what the official site shows. Talk to your lawyer at once, and think about going to court yourself on the next date.'),
                style: TextStyle(fontSize: 12, color: Colors.red.shade900)),
          ]),
        ),
      );
}
