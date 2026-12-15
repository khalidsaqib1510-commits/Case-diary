import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'models.dart';
import 'i18n.dart';
import 'store.dart';

/// Picks the Urdu or English text for the current language.
/// Text in the user's language: Urdu, English, or another language from assets/i18n/<code>.json
/// (keyed by the English text; a missing line shows in English).
String t(String ur, String en) => switch (Store.I.lang) { 'ur' => ur, 'en' => en, _ => extraText(en) };

const brand = Color(0xFF1F3A5F);

String showDate(String s) {
  if (s.length < 10) return '—';
  final p = s.split('-');
  return '\u2066${p[2]}-${p[1]}-${p[0]}\u2069';
}

const _daysUr = ['پیر', 'منگل', 'بدھ', 'جمعرات', 'جمعہ', 'ہفتہ', 'اتوار'];
const _daysEn = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
String dayName(String s) {
  if (s.length < 10) return '';
  final w = parseYmd(s).weekday - 1;
  return Store.I.en ? _daysEn[w] : _daysUr[w];
}

String courtName(String key) => Store.I.en ? courtOf(key).en : courtOf(key).ur;

String courtText(CaseRec c) {
  final parts = [
    if (c.courtName.isNotEmpty) c.courtName,
    courtName(c.courtType),
    if (c.district.isNotEmpty) c.district,
  ];
  return parts.join('، ');
}

String caseNoText(CaseRec c) =>
    [if (c.caseCategory.isNotEmpty) c.caseCategory, c.caseNo.isEmpty ? '—' : c.caseNo, if (c.caseYear.isNotEmpty) c.caseYear]
        .join(' / ');

String statusText(String s) {
  switch (s) {
    case 'decided':
      return t('فیصلہ شدہ', 'Decided');
    case 'disposed':
      return t('نمٹا دیا گیا', 'Disposed of');
    case 'transferred':
      return t('منتقل شدہ', 'Transferred');
    default:
      return t('زیر سماعت', 'Pending');
  }
}

String defaultMsg(CaseRec c, String lawyer) => Store.I.en
    ? 'Dear ${c.clientName}, the next hearing of your case ${c.title} (Case No. ${caseNoText(c)}) is on ${showDate(c.next).replaceAll(RegExp('[\u2066\u2069]'), '')} at ${courtText(c)}. Please be on time. $lawyer'
    : 'السلام علیکم ${c.clientName} صاحب، آپ کے مقدمہ ${c.title} (کیس نمبر ${caseNoText(c)}) کی اگلی پیشی ${showDate(c.next).replaceAll(RegExp('[\u2066\u2069]'), '')} کو ${courtText(c)} میں ہے۔ براہ کرم وقت پر تشریف لائیں۔ $lawyer';

Future<void> openUri(String u) async {
  try {
    await launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication);
  } catch (_) {}
}

void callNumber(String phone) => openUri('tel:$phone');
void whatsapp(String phone, String text) => openUri('https://wa.me/${waPhone(phone)}?text=${Uri.encodeComponent(text)}');
void smsTo(String phone, String text) => openUri('sms:$phone?body=${Uri.encodeComponent(text)}');

void toast(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 2)));
}

Future<String?> pickDate(BuildContext context, String current) async {
  final now = DateTime.now();
  final init = current.length == 10 ? parseYmd(current) : now;
  final d = await showDatePicker(
    context: context,
    initialDate: init,
    firstDate: DateTime(now.year - 30),
    lastDate: DateTime(now.year + 10),
  );
  return d == null ? null : ymd(d);
}

/// Small coloured label.
class Tag extends StatelessWidget {
  final String text;
  final Color color;
  const Tag(this.text, {super.key, this.color = brand});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(20)),
        child: Text(text, style: TextStyle(color: color, fontSize: 12.5)),
      );
}

/// A case in a list: title, number, court, client, next date and last proceedings.
class CaseCard extends StatelessWidget {
  final CaseRec c;
  final VoidCallback onTap;
  final bool showDate_;
  final bool full;
  const CaseCard(this.c, {super.key, required this.onTap, this.showDate_ = true, this.full = false});

  @override
  Widget build(BuildContext context) {
    final td = today();
    Widget? tag;
    if (c.closed || c.status != 'pending') {
      tag = Tag(statusText(c.status == 'pending' ? 'disposed' : c.status), color: Colors.green.shade700);
    } else if (c.next.isEmpty) {
      tag = Tag(t('تاریخ درج نہیں', 'No date'), color: Colors.red.shade700);
    } else if (c.next.compareTo(td) < 0) {
      tag = Tag(t('کاروائی درج کریں', 'Update proceedings'), color: Colors.red.shade700);
    } else if (showDate_) {
      tag = Tag(showDate(c.next));
    }
    final muted = TextStyle(color: Colors.grey.shade700, fontSize: 13.5);
    final lh = c.lastHearing;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                  child: Text(c.title.isEmpty ? t('بغیر عنوان', 'Untitled') : c.title,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
              ?tag,
            ]),
            const SizedBox(height: 4),
            Text('${t('کیس نمبر', 'Case No.')} ${caseNoText(c)}  ·  ${courtText(c)}', style: muted),
            Text('${t('کلائنٹ', 'Client')} ${c.clientName.isEmpty ? '—' : c.clientName}${c.stage.isNotEmpty ? '  ·  ${c.stage}' : ''}', style: muted),
            if (full && !c.closed && c.next.isNotEmpty)
              Text('${t('اگلی پیشی', 'Next hearing')} ${dayName(c.next)} ${showDate(c.next)}',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            if (full && lh != null)
              Text('${t('آخری پیشی', 'Last hearing')} ${showDate(lh.date)}${lh.proceedings.isNotEmpty ? '  ·  ${lh.proceedings}' : ''}',
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: muted),
          ]),
        ),
      ),
    );
  }
}

class Empty extends StatelessWidget {
  final String text;
  const Empty(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 16),
        child: Center(child: Text(text, textAlign: TextAlign.center, style: TextStyle(color: Colors.grey.shade600))),
      );
}

/// Language switch button for app bars.
class LangButton extends StatelessWidget {
  const LangButton({super.key});
  @override
  Widget build(BuildContext context) {
    final langs = availableLanguages();
    if (langs.length <= 2) {
      return TextButton(
        onPressed: () => Store.I.setLang(Store.I.lang == 'ur' ? 'en' : 'ur'),
        child: Text(Store.I.lang == 'ur' ? 'English' : 'اردو', style: const TextStyle(color: Colors.white)),
      );
    }
    return PopupMenuButton<String>(
      tooltip: t('زبان', 'Language'),
      icon: const Icon(Icons.translate, color: Colors.white),
      onSelected: Store.I.setLang,
      itemBuilder: (_) => [for (final l in langs) PopupMenuItem(value: l, child: Text(languageName(l)))],
    );
  }
}
