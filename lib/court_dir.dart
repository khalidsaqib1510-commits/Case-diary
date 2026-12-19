import 'package:material_ui/material_ui.dart';

import 'common.dart';
import 'store.dart';

/// Court directory: district > tehsil > courts. A district-level court that sits at a tehsil
/// (outstation court or branch) lists that tehsil in `serves`, so it shows under the tehsil too.

const courtKindNames = <String, List<String>>{
  'sc': ['سپریم کورٹ', 'Supreme Court'],
  'fsc': ['وفاقی شرعی عدالت', 'Federal Shariat Court'],
  'hc': ['ہائی کورٹ', 'High Court'],
  'sessions': ['ڈسٹرکٹ اینڈ سیشن جج', 'District & Sessions Judge'],
  'addl_sessions': ['ایڈیشنل سیشن جج', 'Additional Sessions Judge'],
  'scj_civil': ['سینئر سول جج (سول)', 'Senior Civil Judge (Civil)'],
  'scj_family': ['سینئر سول جج (فیملی)', 'Senior Civil Judge (Family)'],
  'scj_criminal': ['سینئر سول جج (فوجداری)', 'Senior Civil Judge (Criminal)'],
  'scj_jsc': ['سینئر سول جج (JSC و MOC)', 'Senior Civil Judge (JSC & MOC)'],
  'civil': ['سول جج / جوڈیشل مجسٹریٹ', 'Civil Judge / Judicial Magistrate'],
  'family': ['فیملی اور گارڈین کورٹ', 'Family & Guardian Court'],
  'atc': ['انسداد دہشت گردی عدالت', 'Anti-Terrorism Court'],
  'banking': ['بینکنگ کورٹ', 'Banking Court'],
  'anticorruption': ['اسپیشل جج اینٹی کرپشن', 'Special Judge Anti-Corruption'],
  'consumer': ['صارف عدالت', 'Consumer Court'],
  'accountability': ['احتساب عدالت', 'Accountability Court'],
  'central': ['اسپیشل جج سینٹرل', 'Special Judge Central'],
  'other': ['دیگر عدالت', 'Other court'],
};

const courtLevelNames = <String, List<String>>{
  'high': ['ہائی کورٹ', 'High Court'],
  'district': ['ضلعی سطح', 'District level'],
  'tehsil': ['تحصیل سطح', 'Tehsil level'],
  'special': ['خصوصی عدالت', 'Special court'],
};

String _n(Map<String, List<String>> m, String k) => m[k] == null ? k : t(m[k]![0], m[k]![1]);

/// Where the court sits: its tehsil, else its district.
String courtPlace(Map c) {
  final te = '${c['tehsil'] ?? ''}'.trim(), d = '${c['district'] ?? ''}'.trim();
  if (te.isEmpty || te.toLowerCase() == d.toLowerCase()) return d;
  return d.isEmpty ? te : '$te, $d';
}

/// A readable name in the chosen language. Preloaded courts carry a type; courts people added keep their own name.
String courtLabel(Map c) {
  final k = '${c['kind'] ?? ''}';
  if (c['preloaded'] != true || !courtKindNames.containsKey(k)) return '${c['name']}';
  if (k == 'hc' || k == 'sc' || k == 'fsc') return '${c['name']}';
  return '${_n(courtKindNames, k)} · ${courtPlace(c)}';
}

String judgeLine(Map c) {
  final j = '${c['judge_name'] ?? ''}'.trim();
  return j.isEmpty ? '' : '${t('جج', 'Judge')}: $j';
}

bool courtSitsIn(Map c, String tehsil) {
  final w = tehsil.trim().toLowerCase();
  if (w.isEmpty) return false;
  return '${c['tehsil'] ?? ''}'.toLowerCase() == w ||
      ((c['serves'] as List?) ?? const []).any((s) => '$s'.toLowerCase() == w) ||
      '${c['district'] ?? ''}'.toLowerCase() == w && '${c['tehsil'] ?? ''}'.isEmpty;
}

/// Districts made out of an older district in recent years. People still look for their tehsil under the old
/// district, so the old district shows these tehsils and courts too (and the new district has its own name).
const newDistrictParent = {
  'Jampur': 'Rajanpur',
  'Kot Addu': 'Muzaffargarh',
  'Murree': 'Rawalpindi',
  'Talagang': 'Chakwal',
  'Taunsa': 'Dera Ghazi Khan',
  'Wazirabad': 'Gujranwala',
};

/// The district itself and the newer districts carved out of it (lower case).
Set<String> districtFamily(String district) {
  final d = district.trim().toLowerCase();
  return {d, for (final e in newDistrictParent.entries) if (e.value.toLowerCase() == d) e.key.toLowerCase()};
}

List<String> tehsilsOf(List<Map<String, dynamic>> courts, String district) {
  final fam = districtFamily(district);
  final out = <String>{};
  for (final c in courts) {
    if (!fam.contains('${c['district'] ?? ''}'.toLowerCase())) continue;
    final te = '${c['tehsil'] ?? ''}'.trim();
    if (te.isNotEmpty) out.add(te);
    for (final s in (c['serves'] as List?) ?? const []) {
      if ('$s'.trim().isNotEmpty) out.add('$s'.trim());
    }
  }
  return out.toList()..sort();
}

int _rank(Map c) => switch ('${c['level']}') { 'tehsil' => 0, 'district' => 1, 'special' => 2, 'high' => 3, _ => 1 };

/// Courts for a place. With a tehsil: those sitting there first (tehsil courts, then outstation district courts),
/// then the district's own courts at its headquarters. Returns (sitting here, rest of the district).
(List<Map<String, dynamic>>, List<Map<String, dynamic>>) courtsFor(
    List<Map<String, dynamic>> courts, String district, String tehsil) {
  final d = district.trim().toLowerCase();
  final fam = districtFamily(district);
  var inDistrict = d.isEmpty
      ? courts
      : courts.where((c) => '${c['district'] ?? ''}'.toLowerCase() == d || '${c['district'] ?? ''}'.toLowerCase().contains(d)).toList();
  if (fam.length > 1 && tehsil.trim().isNotEmpty) {
    // a tehsil of a newer district picked under the old one: that new district's courts, then the old district's
    final te = tehsil.trim().toLowerCase();
    final child = courts.where((c) => fam.contains('${c['district'] ?? ''}'.toLowerCase()) && '${c['district']}'.toLowerCase() != d &&
        ('${c['tehsil'] ?? ''}'.toLowerCase() == te)).map((c) => '${c['district']}'.toLowerCase()).toSet();
    if (child.isNotEmpty) {
      inDistrict = courts.where((c) => child.contains('${c['district'] ?? ''}'.toLowerCase()) || '${c['district'] ?? ''}'.toLowerCase() == d).toList();
    }
  }
  int cmp(Map a, Map b) {
    final r = _rank(a).compareTo(_rank(b));
    return r != 0 ? r : courtLabel(a).compareTo(courtLabel(b));
  }

  if (tehsil.trim().isEmpty) return (inDistrict..sort(cmp), <Map<String, dynamic>>[]);
  final here = inDistrict.where((c) => courtSitsIn(c, tehsil)).toList()..sort(cmp);
  final rest = inDistrict.where((c) => !courtSitsIn(c, tehsil) && '${c['level']}' != 'tehsil').toList()..sort(cmp);
  return (here, rest);
}

/// Which official roster belongs to a court type (civil judges also sit as family and guardian judges).
String rosterKind(String kind) => kind == 'family' ? 'civil' : kind;

/// The judges the official district list shows for this court's district and type.
class RosterBox extends StatelessWidget {
  const RosterBox({super.key, required this.court});
  final Map<String, dynamic> court;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Map<String, dynamic>>>(
        future: Store.I.judgeRosters(),
        builder: (context, snap) {
          final d = '${court['district'] ?? ''}'.toLowerCase(), k = rosterKind('${court['kind'] ?? ''}');
          final r = (snap.data ?? const []).where((x) => '${x['district']}'.toLowerCase() == d && x['kind'] == k).firstOrNull;
          if (r == null) return const SizedBox.shrink();
          final names = ((r['names'] as List?) ?? const []).map((e) => '$e').toList();
          final when = '${r['fetched_at'] ?? ''}'.split('T').first;
          return Card(
            child: ExpansionTile(
              leading: const Icon(Icons.groups_outlined),
              title: Text(t('اس ضلع میں تعینات ایسے جج: ${names.length}', 'Such judges posted in this district: ${names.length}')),
              subtitle: Text(t('سرکاری ضلعی فہرست، $when کو پڑھی گئی۔ کون کس عدالت میں ہے، یہ فہرست میں نہیں۔',
                  'Official district list, read on $when. It does not say who sits in which court.')),
              children: [
                for (final n in names) ListTile(dense: true, title: Text(n)),
                if ('${r['source_url'] ?? ''}'.isNotEmpty)
                  TextButton(onPressed: () => openUri('${r['source_url']}'), child: Text(t('سرکاری صفحہ کھولیں', 'Open the official page'))),
              ],
            ),
          );
        },
      );
}

const courtListNote = [
  'یہ فہرست سرکاری عدالتی ڈھانچے سے بنی ہے۔ جج صاحبان کے تبادلے ہوتے رہتے ہیں، اس لیے جج کا نام عدالت کا اپنا جج یا ایپ ٹیم اپڈیٹ کرتی ہے۔ کوئی عدالت غلط یا غائب ہو تو "کیس ڈائری ٹیم" کو بتائیں۔',
  'This list follows the official court structure. Judges get transferred, so the judge name is updated by the court\'s own judge or the app team. If a court is wrong or missing, tell the Case Diary team.',
];

/// App team: add or edit a court. Returns true when saved.
Future<bool> editCourtDialog(BuildContext context, Map<String, dynamic>? court) async {
  final c = Map<String, dynamic>.from(court ?? {'province': 'Punjab', 'level': 'tehsil', 'kind': 'civil'});
  final name = TextEditingController(text: '${c['name'] ?? ''}');
  final district = TextEditingController(text: '${c['district'] ?? ''}');
  final tehsil = TextEditingController(text: '${c['tehsil'] ?? ''}');
  final province = TextEditingController(text: '${c['province'] ?? ''}');
  final judge = TextEditingController(text: '${c['judge_name'] ?? ''}');
  final serves = TextEditingController(text: ((c['serves'] as List?) ?? const []).join(', '));
  String level = '${c['level'] ?? ''}', kind = '${c['kind'] ?? ''}';
  bool hidden = c['hidden'] == true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (dc) => StatefulBuilder(
      builder: (dc, set) => AlertDialog(
        title: Text(court == null ? t('نئی عدالت', 'New court') : t('عدالت کی تفصیل', 'Court details')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, decoration: InputDecoration(labelText: t('عدالت کا نام (انگریزی)', 'Court name'))),
            TextField(controller: province, decoration: InputDecoration(labelText: t('صوبہ', 'Province'))),
            TextField(controller: district, decoration: InputDecoration(labelText: t('ضلع', 'District'))),
            TextField(controller: tehsil, decoration: InputDecoration(labelText: t('تحصیل (جہاں عدالت بیٹھتی ہے)', 'Tehsil (where it sits)'))),
            TextField(
                controller: serves,
                decoration: InputDecoration(
                    labelText: t('ان تحصیلوں میں بھی دکھائیں', 'Also show under tehsils'),
                    hintText: t('کاما سے الگ کریں', 'Separate with commas'))),
            DropdownButtonFormField<String>(
              initialValue: courtLevelNames.containsKey(level) ? level : null,
              decoration: InputDecoration(labelText: t('سطح', 'Level')),
              items: [for (final k in courtLevelNames.keys) DropdownMenuItem(value: k, child: Text(_n(courtLevelNames, k)))],
              onChanged: (v) => set(() => level = v ?? ''),
            ),
            DropdownButtonFormField<String>(
              initialValue: courtKindNames.containsKey(kind) ? kind : null,
              isExpanded: true,
              decoration: InputDecoration(labelText: t('قسم', 'Type')),
              items: [for (final k in courtKindNames.keys) DropdownMenuItem(value: k, child: Text(_n(courtKindNames, k)))],
              onChanged: (v) => set(() => kind = v ?? ''),
            ),
            TextField(controller: judge, decoration: InputDecoration(labelText: t('جج کا نام (اگر معلوم ہو)', 'Judge name (if known)'))),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(t('فہرست سے چھپائیں', 'Hide from the list')),
              value: hidden,
              onChanged: (v) => set(() => hidden = v),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc, false), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(dc, true), child: Text(t('محفوظ کریں', 'Save'))),
        ],
      ),
    ),
  );
  if (ok != true) return false;
  try {
    await Store.I.courtSave({
      'id': c['id'],
      'name': name.text.trim(),
      'district': district.text.trim(),
      'tehsil': tehsil.text.trim(),
      'province': province.text.trim(),
      'level': level,
      'kind': kind,
      'serves': serves.text.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList(),
      'judge_name': judge.text.trim(),
      'hidden': hidden,
    });
    return true;
  } catch (e) {
    if (context.mounted) toast(context, '$e');
    return false;
  }
}

/// The court's own judge keeps the public judge name right after a transfer.
class JudgeNameTile extends StatefulWidget {
  const JudgeNameTile({super.key, required this.court, this.judge = false});
  final Map<String, dynamic> court;
  final bool judge;
  @override
  State<JudgeNameTile> createState() => _JudgeNameTileState();
}

class _JudgeNameTileState extends State<JudgeNameTile> {
  late String name = '${widget.court['judge_name'] ?? ''}';

  Future<void> _edit() async {
    final c = TextEditingController(text: name);
    final ok = await showDialog<bool>(
      context: context,
      builder: (dc) => AlertDialog(
        title: Text(t('عدالت کی فہرست میں جج کا نام', 'Judge name on the court list')),
        content: TextField(controller: c, decoration: InputDecoration(hintText: t('مثلاً جناب فلاں صاحب', 'e.g. Mr. Justice ...'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc, false), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(dc, true), child: Text(t('محفوظ کریں', 'Save'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final r = await Store.I.courtSetJudgeName(widget.court['id'], c.text.trim());
      if (r == 'changed') {
        setState(() => name = c.text.trim());
      } else if (mounted) {
        toast(context, t('تجویز ایپ ٹیم کو بھیج دی گئی۔ منظوری کے بعد نام بدل جائے گا، یا جج صاحب خود بدل سکتے ہیں۔',
            'Sent to the app team. The name changes once they approve, or the judge can change it.'));
      }
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) => Card(
        child: ListTile(
          leading: const Icon(Icons.badge_outlined),
          title: Text(t('فہرست میں جج کا نام', 'Judge name on the list')),
          subtitle: Text([
            name.isEmpty ? t('ابھی خالی ہے: تبادلے کے بعد یہاں اپڈیٹ کریں', 'Empty: update it here after a transfer') : name,
            if (!widget.judge) t('آپ کی تبدیلی ایپ ٹیم کی منظوری کے بعد لگے گی', 'Your change applies after the app team approves'),
          ].join('\n')),
          trailing: const Icon(Icons.edit),
          onTap: _edit,
        ),
      );
}
