import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'countries.dart';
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
  return parts.join(t('، ', ', '));
}

String caseNoText(CaseRec c) =>
    [if (c.caseCategory.isNotEmpty) c.caseCategory, c.caseNo.isEmpty || c.caseNo.startsWith('?') ? '—' : c.caseNo, if (c.caseYear.isNotEmpty) c.caseYear]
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

/// [name]: the client to greet; '' greets everyone (one message to all clients).
String defaultMsg(CaseRec c, String lawyer, {String? name}) => Store.I.en
    ? '${(name ?? c.clientName).isEmpty ? 'Dear all' : 'Dear ${name ?? c.clientName}'}, the next hearing of your case ${c.title} (Case No. ${caseNoText(c)}) is on ${showDate(c.next).replaceAll(RegExp('[\u2066\u2069]'), '')} at ${courtText(c)}. Please be on time. $lawyer'
    : '${(name ?? c.clientName).isEmpty ? 'السلام علیکم' : 'السلام علیکم ${name ?? c.clientName} صاحب'}، آپ کے مقدمہ ${c.title} (کیس نمبر ${caseNoText(c)}) کی اگلی پیشی ${showDate(c.next).replaceAll(RegExp('[\u2066\u2069]'), '')} کو ${courtText(c)} میں ہے۔ براہ کرم وقت پر تشریف لائیں۔ $lawyer';

Future<void> openUri(String u) async {
  try {
    await launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication);
  } catch (_) {}
}

void callNumber(String phone) => openUri('tel:${dialPhone(phone)}');
void whatsapp(String phone, String text) => openUri('https://wa.me/${waPhone(phone)}?text=${Uri.encodeComponent(text)}');
/// One SMS to several numbers at once (the phone's SMS app opens with all of them).
void smsToMany(List<String> phones, String text) =>
    openUri('sms:${phones.map(dialPhone).join(',')}?body=${Uri.encodeComponent(text)}');

void smsTo(String phone, String text) => openUri('sms:${dialPhone(phone)}?body=${Uri.encodeComponent(text)}');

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
  final bool isToday; // hearing today: a coloured strip and label, so it stands out in any list
  const CaseCard(this.c, {super.key, required this.onTap, this.showDate_ = true, this.full = false, this.isToday = false});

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
    if (isToday) tag = Tag(t('آج پیشی', 'Hearing today'), color: Colors.orange.shade800);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: isToday ? Colors.orange.shade50 : null,
      shape: isToday
          ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Colors.orange.shade400, width: 2))
          : null,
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
/// The "Language" button: opens the list of languages. Only this changes the language (never the country).
class LangButton extends StatelessWidget {
  const LangButton({super.key, this.onBar = true});
  final bool onBar;
  @override
  Widget build(BuildContext context) {
    final color = onBar ? Colors.white : brand;
    return PopupMenuButton<String>(
      tooltip: 'Language',
      onSelected: Store.I.setLang,
      itemBuilder: (_) => [
        for (final l in availableLanguages())
          CheckedPopupMenuItem(value: l, checked: l == Store.I.lang, child: Text(languageName(l))),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.translate, color: color, size: 20),
          const SizedBox(width: 4),
          Text(onBar ? 'Language' : 'Language: ${languageName(Store.I.lang)}', style: TextStyle(color: color)),
          Icon(Icons.arrow_drop_down, color: color),
        ]),
      ),
    );
  }
}

/// Shows the selected country; tapping opens the list. Country changes the court system and bar list only.
class CountryTile extends StatelessWidget {
  const CountryTile({super.key, this.onChanged});
  final VoidCallback? onChanged;
  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.public),
        title: Text('${t('ملک', 'Country')}: ${countryName(activeCountry)}'),
        subtitle: Text(t('عدالتی نظام اور بار کونسل کی فہرست اسی ملک کی ہوگی', 'Courts and bar councils of this country only')),
        trailing: const Icon(Icons.chevron_right),
        onTap: () async {
          final c = await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => const CountryPickerPage()));
          if (c == null || c == Store.I.country) return;
          await Store.I.setCountry(c);
          onChanged?.call();
          if (context.mounted) toast(context, '${t('ملک', 'Country')}: ${countryName(activeCountry)}');
        },
      );
}

class CountryPickerPage extends StatefulWidget {
  const CountryPickerPage({super.key});
  @override
  State<CountryPickerPage> createState() => _CountryPickerPageState();
}

class _CountryPickerPageState extends State<CountryPickerPage> {
  String q = '';
  @override
  Widget build(BuildContext context) {
    final list = sortedCountries()
        .where((c) => q.isEmpty || '${c.nameEn} ${c.nameUr} ${c.code}'.toLowerCase().contains(q.toLowerCase()))
        .toList();
    return Scaffold(
      appBar: AppBar(title: Text(t('ملک چنیں', 'Choose country'))),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            autofocus: false,
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: t('ملک کا نام', 'Country name')),
            onChanged: (v) => setState(() => q = v.trim()),
          ),
        ),
        Expanded(
          child: ListView(children: [
            for (final c in list)
              ListTile(
                leading: Text(c.code, style: const TextStyle(fontWeight: FontWeight.bold, color: brand)),
                title: Text(countryName(c)),
                subtitle: c.ready
                    ? null
                    : Text(t('عدالتوں کی مکمل فہرست جلد، ابھی عام عدالتیں', 'Full court list coming; general court types for now')),
                trailing: c.code == Store.I.country ? const Icon(Icons.check, color: brand) : null,
                onTap: () => Navigator.pop(context, c.code),
              ),
          ]),
        ),
      ]),
    );
  }
}

String phoneHint() => activeCountry.code == 'PK' ? '03001234567' : '+${activeCountry.dial} ...';
String idHint() => activeCountry.code == 'PK' ? '35202-1234567-1' : (activeCountry.idDigits > 0 ? '1' * activeCountry.idDigits : '');
