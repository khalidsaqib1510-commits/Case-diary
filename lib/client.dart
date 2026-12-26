import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'auth.dart';
import 'clerk.dart';
import 'case_types.dart';
import 'auto_check.dart';
import 'case_record.dart';
import 'team_help.dart';
import 'cause_list.dart';
import 'identity.dart';
import 'online_case.dart';
import 'shared_case.dart';
import 'common.dart';
import 'community.dart';
import 'court.dart';
import 'court_dir.dart';
import 'lawyer.dart';
import 'local_files.dart';
import 'messages.dart';
import 'models.dart';
import 'scan.dart';
import 'share.dart';
import 'status.dart';
import 'places.dart';
import 'store.dart';

/// Public / client interface: follow your own case by court + number + year.
/// The case is shown only after its lawyer allows this client's CNIC.
class ClientHome extends StatelessWidget {
  const ClientHome({super.key});

  @override
  Widget build(BuildContext context) {
    final follows = Store.I.myFollows();
    final shared = Store.I.sharedNotLinked();
    final offers = Store.I.linkOffers();
    return Scaffold(
      appBar: AppBar(
          title: FittedBox(fit: BoxFit.scaleDown, child: Text(t('میرے مقدمات', 'My cases'))),
          titleSpacing: 8,
          actions: [
        if (serverMode) const CommunityButton(),
        if (serverMode) const InboxButton(),
        if (serverMode)
          IconButton(
            tooltip: t('اطلاعات', 'Notices'),
            icon: const Icon(Icons.notifications_outlined),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const NoticesPage())),
          ),
        const LangButton(),
      ]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FollowForm())),
        icon: const Icon(Icons.add),
        label: Text(t('مقدمہ شامل کریں', 'Add case')),
      ),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        // "is this the same case?": the client's own record and the case the lawyer shared
        for (final (c, f) in offers)
          Card(
            color: Colors.amber.shade50,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t('کیا یہ ایک ہی مقدمہ ہے؟', 'Is this the same case?'), style: const TextStyle(fontWeight: FontWeight.bold)),
                Text('${t('وکیل کا ریکارڈ', 'Lawyer\'s record')}  ${c.title.isEmpty ? c.caseNo : c.title}  ·  ${c.courtName}'),
                Text('${t('آپ کا اپنا ریکارڈ', 'Your own record')}  ${f.title.isEmpty ? f.shownNo : f.title}  ·  ${f.courtName}'),
                Text(t('جوڑنے سے یہ ایک ہی جگہ دکھے گا، آپ کے اپنے نوٹ اور کاغذات ویسے ہی رہیں گے۔', 'Linking shows them as one; your own notes and papers stay as they are.'),
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
                Wrap(spacing: 8, children: [
                  FilledButton(
                    onPressed: () async {
                      try {
                        await Store.I.linkFollow(f, c);
                      } on AuthError catch (e) {
                        if (context.mounted) toast(context, t(e.ur, e.en));
                      }
                    },
                    child: Text(t('ہاں، جوڑ دیں', 'Yes, link them')),
                  ),
                  OutlinedButton(onPressed: () => Store.I.declineLink(f, c), child: Text(t('نہیں، الگ ہیں', 'No, they differ'))),
                ]),
              ]),
            ),
          ),
        if (shared.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 4),
            child: Text(t('آپ کے وکیل نے آپ کو دکھائے', 'Shared with you by your lawyer'), style: const TextStyle(fontWeight: FontWeight.bold, color: brand)),
          ),
          for (final c in shared) CaseCard(c, full: true, onTap: () => openCase(context, c)),
          const SizedBox(height: 8),
        ],
        if (follows.isEmpty && shared.isEmpty)
          Empty(t('اپنے مقدمے کی عدالت، کیس نمبر اور سال ڈال کر اسے شامل کریں۔ آپ کے وکیل کی اجازت کے بعد اس کی پیشیاں یہاں نظر آئیں گی۔',
              'Add your case by court, case number and year. Its hearings appear here once your lawyer allows it.')),
        for (final f in follows) _FollowCard(f),
        const SizedBox(height: 12),
        if (serverMode)
          Card(
            child: ListTile(
              leading: const Icon(Icons.qr_code_scanner),
              title: Text(t('وکیل یا مقدمے کا QR اسکین کریں', 'Scan a lawyer or case QR')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const QrScanPage())),
            ),
          ),
        if (serverMode)
          Card(
            child: ListTile(
              leading: const Icon(Icons.account_circle_outlined),
              title: Text(t('میرا پروفائل اور اسٹیٹس', 'My profile and status')),
              subtitle: Text(t('تصویر، پتہ، 24 گھنٹے والا اسٹیٹس، شیئر', 'Photo, address, 24-hour status, share')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MyPersonPage())),
            ),
          ),
        const AccountCard(),
        if (serverMode) const BecomeClerkTile(),
        const SizedBox(height: 80),
      ]),
    );
  }
}

class _FollowCard extends StatelessWidget {
  final Follow f;
  const _FollowCard(this.f);
  @override
  Widget build(BuildContext context) {
    final c = Store.I.visibleCase(f);
    if (c != null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
        CaseCard(c, full: true, onTap: () => openCase(context, c)),
        TextButton.icon(
          icon: const Icon(Icons.edit_note, size: 18),
          label: Text(t('میرے اپنے نوٹ اور کاغذات', 'My own notes and papers')),
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => OwnCasePage(followId: f.id))),
        ),
      ]);
    }
    final exists = Store.I.caseExists(f);
    final court = Store.I.courtDates[f.id];
    final head = f.title.isNotEmpty ? f.title : '${courtName(f.courtType)}  ·  ${f.shownNo}${f.caseYear.isNotEmpty ? ' / ${f.caseYear}' : ''}';
    return Card(
      child: InkWell(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => OwnCasePage(followId: f.id))),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(exists ? Icons.lock_clock : Icons.edit_note, color: exists ? Colors.orange : brand),
              const SizedBox(width: 8),
              Expanded(child: Text(head, style: const TextStyle(fontWeight: FontWeight.bold))),
            ]),
            if (f.title.isNotEmpty) Text('${courtName(f.courtType)} ${f.courtName}  ·  ${f.shownNo}${f.caseYear.isNotEmpty ? ' / ${f.caseYear}' : ''}'),
            if (f.next.isNotEmpty)
              Text('${t('اگلی پیشی', 'Next hearing')}: ${dayName(f.next)} ${showDate(f.next)}', style: const TextStyle(color: brand)),
            if (court != null)
              Text('${t('عدالت کی cause list', 'Court cause list')} (${court.$3}): ${showDate(court.$1)} ${court.$2}',
                  style: TextStyle(color: Colors.green.shade800)),
            if (f.lawyerName.isNotEmpty || f.lawyerPhone.isNotEmpty) Text('${t('وکیل', 'Lawyer')}: ${f.lawyerName} ${f.lawyerPhone}'),
            const SizedBox(height: 4),
            Text(
                exists
                    ? t('یہ مقدمہ آپ کے وکیل نے ایپ میں درج کیا ہے۔ ان کی اجازت ملتے ہی ان کا ریکارڈ یہاں نظر آئے گا۔',
                        'Your lawyer has this case in the app. Their record shows here once they allow you.')
                    : t('آپ کا اپنا ریکارڈ۔ وکیل ایپ پر آ کر یہ مقدمہ درج کرے گا تو خود جڑ جائے گا۔',
                        'Your own record. When your lawyer joins and enters this case, it links by itself.'),
                style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
          ]),
        ),
      ),
    );
  }
}

/// The client's own record of a case: details, own hearing notes, invite the lawyer, remove.
class OwnCasePage extends StatelessWidget {
  const OwnCasePage({super.key, required this.followId});
  final String followId;

  String _invite(Follow f) => t(
      'السلام علیکم ${f.lawyerName}، میں اپنے مقدمہ ${f.shownNo}/${f.caseYear} کی پیشیاں "کیس ڈائری" ایپ میں دیکھتا ہوں۔ آپ بھی یہ مفت ایپ استعمال کریں، آپ کے درج کرتے ہی مقدمہ میرے اکاؤنٹ سے جڑ جائے گا: $webBase',
      'Hello ${f.lawyerName}, I follow my case ${f.shownNo}/${f.caseYear} in the "Case Diary" app. Please use this free app too; when you enter the case it links to my account: $webBase');

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Store.I,
      builder: (context, _) {
        final f = Store.I.myFollows().where((x) => x.id == followId).firstOrNull;
        if (f == null) return const Scaffold();
        final court = Store.I.courtDates[f.id];
        Widget row(String k, String v) => v.trim().isEmpty
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 110, child: Text(k, style: TextStyle(color: Colors.grey.shade700))),
                  Expanded(child: Text(v)),
                ]),
              );
        return Scaffold(
          appBar: AppBar(title: Text(f.title.isEmpty ? t('میرا مقدمہ', 'My case') : f.title), actions: [
            IconButton(
              icon: const Icon(Icons.edit),
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => FollowForm(existing: f))),
            ),
            IconButton(
              tooltip: t('لسٹ سے ہٹائیں', 'Remove'),
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (d) => AlertDialog(
                    title: Text(t('مقدمہ ہٹائیں؟', 'Remove case?')),
                    content: Text(t('آپ کا اپنا لکھا ریکارڈ بھی مٹ جائے گا۔', 'Your own notes are deleted too.')),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('واپس', 'Back'))),
                      FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t('ہٹائیں', 'Remove'))),
                    ],
                  ),
                );
                if (ok != true || !context.mounted) return;
                if (!await confirmOwner(context, t('مقدمہ ہٹانے کے لیے تصدیق کریں', 'Confirm to remove the case'))) return;
                if (await needsZipBeforeDelete(followAsCase(f)) && context.mounted) {
                  final go = await showDialog<String>(
                    context: context,
                    builder: (d) => AlertDialog(
                      title: Text(t('کاغذات بھی مٹ جائیں گے', 'The papers will be deleted too')),
                      content: Text(t('اس کیس کے کاغذات موبائل میں ہیں اور ان کی ZIP ابھی نہیں بنی۔ پہلے مکمل فائل ZIP بنا کر محفوظ کر لیں؟',
                          'This case has papers on the phone and no ZIP of them was made yet. Make and save the full file ZIP first?')),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(d, 'back'), child: Text(t('واپس', 'Back'))),
                        TextButton(onPressed: () => Navigator.pop(d, 'delete'), child: Text(t('ZIP کے بغیر ہٹائیں', 'Remove without ZIP'))),
                        FilledButton(onPressed: () => Navigator.pop(d, 'zip'), child: Text(t('پہلے ZIP', 'ZIP first'))),
                      ],
                    ),
                  );
                  if (!context.mounted || go == null || go == 'back') return;
                  if (go == 'zip') return shareCaseZip(context, followAsCase(f));
                }
                await Store.I.unfollow(f);
                if (context.mounted) Navigator.pop(context);
              },
            ),
          ]),
          body: ListView(padding: const EdgeInsets.all(12), children: [
            if (officialWarningFor(f.id, const []).isNotEmpty) OfficialWarningCard(text: officialWarningFor(f.id, const [])),
            OfficialBox(
              kind: 'follow', rowId: f.id, officialId: f.officialCaseId, myNext: f.next, off: f.sharedOff,
              onCheck: onlineCheckOn
                  ? () => f.caseNo.isEmpty || f.caseNo.startsWith('?')
                      ? toast(context, t('آن لائن تلاش کے لیے کیس نمبر لکھیں (ترمیم والے بٹن سے)', 'For the online search, add the case number (edit button)'))
                      : Navigator.push(context, MaterialPageRoute(builder: (_) => OnlineCasePage(
                      q: OnlineCaseQuery(kind: 'follow', rowId: f.id, district: f.district, caseNo: f.caseNo, caseYear: f.caseYear,
                          title: f.title, nature: f.caseNature, judge: f.courtName,
                          portalUrl: '${Store.I.officials[f.officialCaseId]?['portal_id'] ?? ''}'))))
                  : null,
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  row(t('آپ کی طرف', 'Your side'), caseSides[f.side] == null ? '' : t(caseSides[f.side]![0], caseSides[f.side]![1])),
                  row(t('کیس نمبر', 'Case No.'), '${f.shownNo}${f.caseYear.isNotEmpty ? ' / ${f.caseYear}' : ''}'),
                  row(t('عدالت', 'Court'), '${courtName(f.courtType)} ${f.courtName} ${f.district}'),
                  row(t('قسم', 'Type'), f.caseKind.isEmpty ? '' : fieldName(f.caseKind)),
                  row(t('کیس کی شکل', 'Nature of case'), f.caseNature),
                  row(t('صوبہ', 'Province'), provinces[f.province]?[Store.I.en ? 1 : 0] ?? ''),
                  row(t('وکیل', 'Lawyer'), '${f.lawyerName} ${f.lawyerPhone}'),
                  row(t('مرحلہ', 'Stage'), f.stage),
                  row(t('اگلی پیشی', 'Next hearing'), f.next.isEmpty ? '' : '${dayName(f.next)} ${showDate(f.next)}'),
                  if (court != null) row(t('عدالت کی cause list', 'Court cause list'), '${showDate(court.$1)} ${court.$2} (${court.$3})'),
                  row(t('نوٹس', 'Notes'), f.notes),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    if (f.lawyerPhone.isNotEmpty) ...[
                      FilledButton.icon(onPressed: () => callNumber(f.lawyerPhone), icon: const Icon(Icons.call), label: Text(t('وکیل کو کال', 'Call lawyer'))),
                      OutlinedButton.icon(
                        onPressed: () {
                          smsTo(f.lawyerPhone, _invite(f));
                          Store.I.markInvited(f);
                        },
                        icon: const Icon(Icons.sms_outlined),
                        label: Text(t('وکیل کو ایپ کی دعوت', 'Invite lawyer to the app')),
                      ),
                    ],
                    OutlinedButton.icon(
                      onPressed: () => openUri(courtOf(f.courtType).url.isNotEmpty
                          ? courtOf(f.courtType).url
                          : 'https://www.google.com/search?q=${Uri.encodeComponent('${f.courtName} ${courtOf(f.courtType).en} case status')}'),
                      icon: const Icon(Icons.public),
                      label: Text(t('عدالت کی ویب سائٹ', 'Court website')),
                    ),
                  ]),
                ]),
              ),
            ),
            const SizedBox(height: 4),
            if (LocalFiles.supported) ...[
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 4),
                child: Text(t('عدالتی کاغذات اور تصویریں (آپ کے موبائل میں)', 'Court papers and photos (on your phone)'),
                    style: const TextStyle(fontWeight: FontWeight.bold, color: brand)),
              ),
              CaseFiles(caseId: f.id),
              CaseRecordButtons(c: followAsCase(f)),
              HelpShareTile(f: f),
              const SizedBox(height: 8),
            ],
            FilledButton.tonalIcon(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => _OwnHearingForm(f: f))),
              icon: const Icon(Icons.edit_note),
              label: Text(t('پیشی کی کاروائی اور اگلی تاریخ لکھیں', 'Write hearing result and next date')),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 14, bottom: 6),
              child: Text('${t('پچھلی پیشیاں', 'Previous hearings')} (${f.history.length})',
                  style: const TextStyle(fontWeight: FontWeight.bold, color: brand)),
            ),
            if (f.history.isEmpty) Empty(t('ابھی کوئی ریکارڈ نہیں۔', 'No record yet.')),
            for (final h in f.history.reversed)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${dayName(h.date)} ${showDate(h.date)}', style: const TextStyle(fontWeight: FontWeight.bold)),
                    if (h.proceedings.isNotEmpty) Text(h.proceedings),
                    if (h.next.isNotEmpty) Text('${t('اگلی تاریخ', 'Next date')} ${showDate(h.next)}', style: TextStyle(color: Colors.grey.shade700)),
                    HearingDocs(key: ValueKey('hd${f.id}${h.date}'), caseId: f.id, date: h.date, label: h.stage),
                  ]),
                ),
              ),
          ]),
        );
      },
    );
  }
}

class _OwnHearingForm extends StatefulWidget {
  const _OwnHearingForm({required this.f});
  final Follow f;
  @override
  State<_OwnHearingForm> createState() => _OwnHearingFormState();
}

class _OwnHearingFormState extends State<_OwnHearingForm> {
  late String date = widget.f.next.isNotEmpty && widget.f.next.compareTo(today()) <= 0 ? widget.f.next : today();
  String next = '';
  final proc = TextEditingController();
  final stage = TextEditingController();
  bool busy = false;

  Future<void> save() async {
    setState(() => busy = true);
    try {
      await Store.I.addOwnHearing(widget.f, Hearing(date: date, proceedings: proc.text.trim(), stage: stage.text.trim(), next: next));
      if (mounted) Navigator.pop(context);
    } on AuthError catch (e) {
      if (mounted) toast(context, t(e.ur, e.en));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('پیشی کی کاروائی', 'Hearing result'))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          DateField(label: t('پیشی کی تاریخ', 'Hearing date'), value: date, onChanged: (v) => setState(() => date = v)),
          const SizedBox(height: 12),
          TextField(controller: proc, maxLines: 3, decoration: InputDecoration(labelText: t('کیا ہوا', 'What happened'))),
          const SizedBox(height: 12),
          TextField(controller: stage, decoration: InputDecoration(labelText: t('مرحلہ (اختیاری)', 'Stage (optional)'))),
          const SizedBox(height: 12),
          DateField(label: t('اگلی تاریخ', 'Next date'), value: next, onChanged: (v) => setState(() => next = v)),
          const SizedBox(height: 8),
          Text(t('اگلی تاریخ سے پہلے آپ کے فون پر الارم آئے گا۔', 'Your phone will remind you before the next date.'),
              style: TextStyle(color: Colors.grey.shade700)),
          const SizedBox(height: 16),
          FilledButton(onPressed: busy ? null : save, child: Text(t('محفوظ کریں', 'Save'))),
        ]),
      );
}

class FollowForm extends StatefulWidget {
  const FollowForm({super.key, this.existing});
  final Follow? existing;
  @override
  State<FollowForm> createState() => _FollowFormState();
}

class _FollowFormState extends State<FollowForm> {
  late final Follow? e = widget.existing;
  late String courtPick = e == null
      ? ''
      : (e!.courtId.isNotEmpty ? 'app:${e!.courtId}' : (e!.courtType.isEmpty ? '' : 'type:${e!.courtType}'));
  late String province = e?.province ?? '';
  late String kind = e?.caseKind ?? '';
  late final nature = TextEditingController(text: e?.caseNature ?? '');
  late String side = e?.side ?? '';
  late final no = TextEditingController(text: e?.shownNo ?? '');
  late final year = TextEditingController(text: e?.caseYear ?? '');
  late final title = TextEditingController(text: e?.title ?? '');
  late final courtNameC = TextEditingController(text: e?.courtName ?? '');
  late final district = TextEditingController(text: e?.district ?? '');
  late final lawyerName = TextEditingController(text: e?.lawyerName ?? '');
  late final lawyerPhone = TextEditingController(text: e?.lawyerPhone ?? '');
  late final notes = TextEditingController(text: e?.notes ?? '');
  late String next = e?.next ?? '';
  int _gen = 0; // rebuilds the nature field after the app fills it
  List<Map<String, dynamic>> appCourts = [];
  List<Map<String, dynamic>> official = [];
  String tehsil = '';
  final papers = <Uint8List>[];
  bool busy = false;

  @override
  void initState() {
    super.initState();
    if (serverMode) {
      Store.I.listCourts().then((r) {
        if (!mounted) return;
        setState(() {
          appCourts = r;
          final c = r.where((x) => x['id'] == courtId).firstOrNull;
          if (c != null) tehsil = '${c['tehsil'] ?? ''}';
        });
      }).catchError((_) {});
      Store.I.allBars().then((_) => mounted ? setState(() {}) : null).catchError((_) => null);
      Store.I.officialCourts().then((r) => mounted ? setState(() => official = r) : null).catchError((_) => null);
    }
  }

  String get courtType => courtPick.startsWith('type:')
      ? courtPick.substring(5)
      : (courtPick.startsWith('app:') || courtPick.startsWith('off:') ? 'dist' : 'oth');

  /// Official courts (Punjab case management list) of the chosen district: (sitting in the tehsil, the rest)
  (List<Map<String, dynamic>>, List<Map<String, dynamic>>) officialHere() {
    final d = district.text.trim().toLowerCase();
    if (d.isEmpty) return (<Map<String, dynamic>>[], <Map<String, dynamic>>[]);
    final fam = districtFamily(d);
    final all = official.where((c) => fam.contains('${c['district']}'.toLowerCase())).toList();
    if (tehsil.isEmpty) return (<Map<String, dynamic>>[], all);
    final te = tehsil.toLowerCase().replaceAll(' ', '');
    bool at(Map<String, dynamic> c) => '${c['station']}'.toLowerCase().replaceAll(' ', '').contains(te);
    return (all.where(at).toList(), all.where((c) => !at(c)).toList());
  }
  String get courtId => courtPick.startsWith('app:') ? courtPick.substring(4) : '';

  /// Districts / cities known from the bar list and the courts on the app, for the chosen province.
  List<String> districts() {
    final provEn = (provinces[province]?[1] ?? '').toLowerCase();
    final out = <String>{};
    for (final b in Store.I.barsOf()) {
      final d = '${b['district'] ?? ''}'.trim();
      if (d.isEmpty) continue;
      if (provEn.isNotEmpty && '${b['province'] ?? ''}'.toLowerCase() != provEn) continue;
      out.add(d);
    }
    for (final c in appCourts) {
      final d = '${c['district'] ?? ''}'.trim();
      if (d.isEmpty) continue;
      if (provEn.isNotEmpty && '${c['province'] ?? ''}'.isNotEmpty && '${c['province']}'.toLowerCase() != provEn) continue;
      out.add(d);
    }
    return out.toList()..sort();
  }

  /// (courts sitting in the chosen tehsil, other courts of the district)
  (List<Map<String, dynamic>>, List<Map<String, dynamic>>) courtsHere() {
    if (district.text.trim().isEmpty) return (<Map<String, dynamic>>[], <Map<String, dynamic>>[]);
    return courtsFor(appCourts, district.text, tehsil);
  }

  Follow _details(String caseNo) {
    final ttl = title.text.trim().isNotEmpty
        ? title.text.trim()
        : nature.text.trim().isNotEmpty
            ? nature.text.trim()
            : (kind.isNotEmpty ? '${fieldName(kind)} ${t('مقدمہ', 'case')}' : t('میرا مقدمہ', 'My case'));
    final picked = appCourts.where((c) => c['id'] == courtId).firstOrNull;
    return Follow(
      id: e?.id ?? '',
      clientId: e?.clientId ?? '',
      courtType: courtType,
      caseNo: caseNo,
      caseYear: year.text.trim(),
      title: ttl,
      courtName: courtNameC.text.trim().isNotEmpty
          ? courtNameC.text.trim()
          : courtPick.startsWith('off:')
              ? '${official.where((c) => c['id'] == courtPick.substring(4)).firstOrNull?['label'] ?? ''}'
              : (picked == null ? '' : courtLabel(picked)),
      district: district.text.trim(),
      courtId: courtId,
      lawyerName: lawyerName.text,
      lawyerPhone: lawyerPhone.text,
      next: next,
      stage: e?.stage ?? '',
      notes: notes.text,
      caseKind: kind,
      caseNature: nature.text.trim(),
      province: province,
      history: e?.history,
    )..side = side;
  }

  Future<void> addPaper(ImageSource src) async {
    try {
      final x = await ImagePicker().pickImage(source: src, imageQuality: 70, maxWidth: 2000);
      if (x == null) return;
      final b = await x.readAsBytes();
      setState(() => papers.add(b));
    } catch (err) {
      if (mounted) toast(context, '$err');
    }
  }

  /// The case number is usually not on the file: find it on the court's cause list of one day the case was fixed.
  Future<void> _findNumber() async {
    final court = courtPick.startsWith('off:') ? official.where((c) => c['id'] == courtPick.substring(4)).firstOrNull : null;
    if (court == null || '${court['ext_id'] ?? ''}'.isEmpty) {
      return toast(context, t('پہلے عدالت سرکاری فہرست والی عدالتوں میں سے چنیں', 'First choose the court from the official court list'));
    }
    final picked = await pickCauseListDate(context, next);
    if (picked == null || !mounted) return;
    final r = await Navigator.push<CauseListPick>(context, MaterialPageRoute(builder: (_) => CauseListPage(
        q: CauseListQuery(district: '${court['district'] ?? district.text}', courtExtId: '${court['ext_id']}', courtLabel: '${court['label']}',
            date: picked, partyA: title.text, nature: nature.text))));
    if (r == null || !mounted) return;
    found = r;
    final items = [
      FillItem(t('کیس نمبر', 'Case number'), r.caseNo, no.text),
      FillItem(t('سال', 'Year'), r.year, year.text),
      FillItem(t('مقدمے کا نام', 'Case name'), r.titleUr.isNotEmpty ? r.titleUr : r.titleEn, title.text),
      FillItem(t('کیس کی شکل', 'Nature of case'), r.nature, nature.text),
      FillItem(t('مرحلہ', 'Stage'), r.stage, ''),
      FillItem(t('اگلی پیشی', 'Next hearing'), r.next.isEmpty ? '' : showDate(r.next), next.isEmpty ? '' : showDate(next)),
    ];
    final how = await confirmFill(context, r, items);
    if (how == null || !mounted) return;
    bool put(String mine) => how == 'all' || mine.trim().isEmpty;
    setState(() {
      if (put(no.text)) no.text = r.caseNo;
      if (r.year.isNotEmpty && put(year.text)) year.text = r.year;
      final name = r.titleUr.isNotEmpty ? r.titleUr : r.titleEn;
      if (name.isNotEmpty && put(title.text)) title.text = name;
      if (r.nature.isNotEmpty && put(nature.text)) nature.text = r.nature;
      if (r.next.isNotEmpty && put(next)) next = r.next;
      _gen++;
    });
    await _save(); // everything is filled in: save it
  }

  /// One button at the end: with a number, open the case on the site; without it, find it on the court's cause list.
  Future<void> _saveAndFind() async {
    if (no.text.trim().isNotEmpty) return _save(online: true);
    if (!courtPick.startsWith('off:')) {
      return toast(context, t('کیس نمبر نہ ہو تو اوپر عدالت سرکاری فہرست والی عدالتوں میں سے چنیں، پھر یہ بٹن دبائیں',
          'Without a case number, choose the court from the official court list above, then press this again'));
    }
    await _findNumber();
  }

  CauseListPick? found; // what the official page said, sent to the shared record after saving

  Future<void> _save({bool online = false}) async {
    if (online && (no.text.trim().isEmpty || district.text.trim().isEmpty)) {
      return toast(context, t('آن لائن تلاش کے لیے ضلع اور کیس نمبر لکھیں۔ پنجاب کی سرکاری ویب سائٹ کیس نمبر کے بغیر نہیں ڈھونڈتی۔',
          'For the online search, fill in the district and the case number. The Punjab official site cannot find a case without its number.'));
    }
    if (e == null &&
        title.text.trim().isEmpty && no.text.trim().isEmpty && papers.isEmpty && district.text.trim().isEmpty &&
        lawyerPhone.text.trim().isEmpty && courtPick.isEmpty) {
      return toast(context, t('کم از کم ایک چیز لکھیں یا عدالتی کاغذ کی تصویر لیں', 'Fill in at least one thing, or take a photo of a court paper'));
    }
    setState(() => busy = true);
    try {
      if (e == null) {
        no.text = enDigits(no.text);
        year.text = enDigits(year.text);
        final caseNo = no.text.trim().isEmpty ? '?${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}' : no.text.trim();
        await Store.I.follow(courtType, caseNo, year.text, details: _details(caseNo));
        final r = found;
        if (serverMode && r != null && r.next.isNotEmpty && caseNo.replaceAll(RegExp(r'[^0-9]'), '') == r.caseNo) {
          // the date read from the official page also goes to the shared record of this case
          final nf = Store.I.myFollows().where((x) => x.caseNo == caseNo && x.courtType == courtType).firstOrNull;
          if (nf != null) {
            try {
              await Store.I.caseFromPortal('follow', nf.id,
                  caseNo: r.caseNo, next: r.next, stage: r.stage, proc: r.hearings.lastOrNull?.proceedings ?? '', judge: r.judge,
                  portalId: r.pageUrl, raw: 'add ${r.titleEn} ${r.caseNo} next ${r.next} ${r.stage}');
            } catch (_) {}
          }
        }
        if (papers.isNotEmpty && LocalFiles.supported) {
          final f = Store.I.myFollows().where((x) => x.caseNo == caseNo && x.courtType == courtType).firstOrNull;
          if (f != null) {
            var i = 1;
            for (final b in papers) {
              await LocalFiles.I.add(f.id, b, '${t('عدالتی کاغذ', 'Court paper')} $i', 'jpg', kind: 'photo');
              i++;
            }
          }
        }
      } else {
        final d = _details(e!.caseNo);
        e!
          ..title = d.title
          ..courtType = d.courtType
          ..courtName = d.courtName
          ..district = d.district
          ..courtId = d.courtId
          ..lawyerName = d.lawyerName
          ..lawyerPhone = d.lawyerPhone
          ..next = d.next
          ..notes = d.notes
          ..caseKind = d.caseKind
          ..caseNature = d.caseNature
          ..side = d.side
          ..province = d.province;
        await Store.I.saveFollowDetails(e!);
      }
      if (!mounted) return;
      final nav = Navigator.of(context);
      nav.pop();
      if (online) {
        final f = e ?? Store.I.myFollows().where((x) => x.caseNo == no.text.trim() && x.courtType == courtType).firstOrNull;
        if (f != null) {
          nav.push(MaterialPageRoute(builder: (_) => OnlineCasePage(
              q: OnlineCaseQuery(kind: 'follow', rowId: f.id, district: f.district, caseNo: f.caseNo, caseYear: f.caseYear,
                  title: f.title, nature: f.caseNature, judge: f.courtName))));
        }
      }
    } on AuthError catch (err) {
      if (mounted) toast(context, t(err.ur, err.en));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dk = t('معلوم نہیں', "Don't know");
    final (here, rest) = courtsHere();
    final tehsils = district.text.trim().isEmpty ? <String>[] : tehsilsOf(appCourts, district.text);
    if (tehsil.isNotEmpty && !tehsils.contains(tehsil)) tehsil = '';
    DropdownMenuItem<String> appItem(Map<String, dynamic> c) {
      final j = judgeLine(c);
      return DropdownMenuItem(
          value: 'app:${c['id']}', child: Text(j.isEmpty ? courtLabel(c) : '${courtLabel(c)} · $j', overflow: TextOverflow.ellipsis));
    }
    DropdownMenuItem<String> head(String s) => DropdownMenuItem(
        value: 'head:$s', enabled: false, child: Text(s, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.blueGrey)));
    final (offHere, offRest) = officialHere();
    DropdownMenuItem<String> offItem(Map<String, dynamic> c) =>
        DropdownMenuItem(value: 'off:${c['id']}', child: Text('${c['label']}', overflow: TextOverflow.ellipsis));
    final courtItems = <DropdownMenuItem<String>>[
      DropdownMenuItem(value: '', child: Text(dk)),
      if (offHere.isNotEmpty) head(t('$tehsil کی عدالتیں (سرکاری فہرست، جج کے ساتھ)', 'Courts at $tehsil (official list, with judge)')),
      for (final c in offHere) offItem(c),
      if (offRest.isNotEmpty) head(t('ضلع کی عدالتیں (سرکاری فہرست، جج کے ساتھ)', 'Courts of the district (official list, with judge)')),
      for (final c in offRest) offItem(c),
      if (offHere.isNotEmpty || offRest.isNotEmpty) head(t('ایپ کی عدالتوں کی فہرست', "App's court list")),
      if (here.isNotEmpty && tehsil.isNotEmpty) head(t('$tehsil میں بیٹھنے والی عدالتیں', 'Courts sitting in $tehsil')),
      for (final c in here) appItem(c),
      if (rest.isNotEmpty) head(t('ضلع کی عدالتیں (ضلعی ہیڈکوارٹر)', 'District courts (district headquarters)')),
      for (final c in rest) appItem(c),
      head(t('عدالت کی عام قسم', 'General court type')),
      for (final k in courts) DropdownMenuItem(value: 'type:${k.key}', child: Text(Store.I.en ? k.en : k.ur, overflow: TextOverflow.ellipsis)),
    ];
    if (!courtItems.any((i) => i.value == courtPick)) courtPick = '';
    Widget hint(String s) => Padding(
        padding: const EdgeInsets.only(top: 2, bottom: 10), child: Text(s, style: TextStyle(color: Colors.grey.shade700, fontSize: 12)));
    return Scaffold(
      appBar: AppBar(title: Text(e == null ? t('مقدمہ شامل کریں', 'Add case') : t('مقدمے کی تفصیل', 'Case details'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(
            t('جو معلوم ہو وہی لکھیں، باقی خالی چھوڑ دیں۔ عدالت کا کوئی کاغذ (سمن، تاریخ کی پرچی، حکم) ہو تو اس کی تصویر لے لیں، وکیل یا ٹیم بعد میں تفصیل مکمل کر سکتی ہے۔',
                'Fill in only what you know and leave the rest empty. If you have any court paper (summons, date slip, order), take a photo; your lawyer or the team can complete the details later.'),
            style: TextStyle(color: Colors.grey.shade800)),
        const SizedBox(height: 12),
        if (e == null && LocalFiles.supported) ...[
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                  onPressed: () => addPaper(ImageSource.camera),
                  icon: const Icon(Icons.photo_camera),
                  label: Text(t('کاغذ کی تصویر لیں', 'Photo of court paper'))),
            ),
            const SizedBox(width: 8),
            IconButton.outlined(onPressed: () => addPaper(ImageSource.gallery), icon: const Icon(Icons.photo_library_outlined)),
          ]),
          if (papers.isNotEmpty)
            SizedBox(
              height: 72,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (var i = 0; i < papers.length; i++)
                  Padding(
                    padding: const EdgeInsets.all(4),
                    child: Stack(children: [
                      Image.memory(papers[i], height: 64, width: 64, fit: BoxFit.cover),
                      Positioned(
                        right: 0,
                        top: 0,
                        child: InkWell(onTap: () => setState(() => papers.removeAt(i)), child: const Icon(Icons.cancel, color: Colors.red, size: 20)),
                      ),
                    ]),
                  ),
              ]),
            ),
          const SizedBox(height: 12),
        ],
        if (provinces.isNotEmpty) ...[
          DropdownButtonFormField<String>(
            initialValue: provinces.containsKey(province) ? province : '',
            isExpanded: true,
            decoration: InputDecoration(labelText: t('صوبہ', 'Province / state')),
            items: [
              DropdownMenuItem(value: '', child: Text(dk)),
              for (final p in provinces.entries) DropdownMenuItem(value: p.key, child: Text(Store.I.en ? p.value[1] : p.value[0])),
            ],
            onChanged: (v) => setState(() => province = v ?? ''),
          ),
          const SizedBox(height: 12),
        ],
        Autocomplete<String>(
          initialValue: TextEditingValue(text: district.text),
          optionsBuilder: (v) {
            final q = v.text.trim().toLowerCase();
            final all = districts();
            return q.isEmpty ? all.take(40) : all.where((d) => placeHit(d, q)).take(40);
          },
          onSelected: (v) => setState(() {
            district.text = v;
            tehsil = '';
          }),
          fieldViewBuilder: (context, c, focus, done) => TextField(
            controller: c,
            focusNode: focus,
            decoration: InputDecoration(labelText: t('ضلع / شہر', 'District / city'), hintText: t('لکھنا شروع کریں، فہرست آئے گی', 'Start typing to see the list')),
            onChanged: (v) => setState(() => district.text = v),
          ),
        ),
        const SizedBox(height: 12),
        if (tehsils.isNotEmpty) ...[
          DropdownButtonFormField<String>(
            key: ValueKey('tehsil-${district.text}'),
            initialValue: tehsil,
            isExpanded: true,
            decoration: InputDecoration(labelText: t('تحصیل', 'Tehsil')),
            items: [
              DropdownMenuItem(value: '', child: Text(dk)),
              for (final te in tehsils) DropdownMenuItem(value: te, child: Text(te)),
            ],
            onChanged: (v) => setState(() => tehsil = v ?? ''),
          ),
          const SizedBox(height: 12),
        ],
        DropdownButtonFormField<String>(
          key: ValueKey('court-${district.text}-$tehsil-${here.length}-${rest.length}-${offHere.length}-${offRest.length}'),
          initialValue: courtPick,
          isExpanded: true,
          decoration: InputDecoration(labelText: t('عدالت', 'Court')),
          items: courtItems,
          onChanged: (v) => setState(() => courtPick = v ?? ''),
        ),
        if (courtId.isNotEmpty && appCourts.any((c) => c['id'] == courtId))
          RosterBox(court: appCourts.firstWhere((c) => c['id'] == courtId)),
        hint(t('پہلے آپ کی تحصیل میں بیٹھنے والی عدالتیں (ضلعی عدالت کی تحصیل برانچ بھی)، پھر ضلع ہیڈکوارٹر کی عدالتیں، پھر عام اقسام۔ ${courtListNote[0]}',
            'First the courts sitting in your tehsil (including district courts that sit there), then the district headquarters courts, then general types. ${courtListNote[1]}')),
        TextField(controller: courtNameC, decoration: InputDecoration(labelText: t('جج یا عدالت کا نام (اگر معلوم ہو)', 'Judge or court name (if you know)'))),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: practiceFields.containsKey(kind) ? kind : '',
          isExpanded: true,
          decoration: InputDecoration(labelText: t('مقدمے کی قسم', 'Type of case')),
          items: [
            DropdownMenuItem(value: '', child: Text(dk)),
            for (final k in practiceFields.keys) DropdownMenuItem(value: k, child: Text(fieldName(k))),
          ],
          onChanged: (v) => setState(() => kind = v ?? ''),
        ),
        const SizedBox(height: 12),
        CaseNatureField(key: ValueKey('nat$_gen'), controller: nature, field: kind),
        const SizedBox(height: 12),
        SideField(value: side, onChanged: (v) => setState(() => side = v)),
        const SizedBox(height: 12),
        if (e == null) ...[
          Row(children: [
            Expanded(
              flex: 2,
              child: TextField(controller: no, textDirection: TextDirection.ltr, decoration: InputDecoration(labelText: t('کیس نمبر', 'Case number'))),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                  controller: year,
                  keyboardType: TextInputType.number,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(labelText: t('سال', 'Year'))),
            ),
          ]),
          hint(t('معلوم نہیں تو خالی چھوڑ دیں۔', 'Leave empty if you do not know.')),
          const SizedBox(height: 8),
        ],
        TextField(controller: title, decoration: InputDecoration(labelText: t('مقدمے کا نام (مثلاً احمد بنام سرکار)', 'Case name (e.g. Ahmed vs State)'))),
        hint(t('پورا نام نہیں آتا تو جو یاد ہو لکھ دیں، یا خالی چھوڑ دیں۔', 'Write whatever you remember, or leave it empty.')),
        TextField(controller: lawyerName, decoration: InputDecoration(labelText: t('وکیل کا نام', "Lawyer's name"))),
        const SizedBox(height: 12),
        TextField(
            controller: lawyerPhone,
            keyboardType: TextInputType.phone,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(labelText: t('وکیل کا موبائل نمبر', "Lawyer's mobile number"))),
        hint(t('وکیل کا نمبر ہو تو جب وہ ایپ پر آئے گا، ایک بٹن سے یہ مقدمہ مکمل کر کے آپ سے جوڑ سکے گا۔',
            'With the lawyer\'s number, when they join the app they can complete this case and link it to you in one tap.')),
        DateField(label: t('اگلی پیشی (اگر معلوم ہو)', 'Next hearing (if you know)'), value: next, onChanged: (v) => setState(() => next = v)),
        hint(t('یاد نہیں تو خالی چھوڑ دیں۔ آن لائن تلاش میں کسی بھی ایک پیشی کی تاریخ (پچھلی یا اگلی) کافی ہے، اور وہاں دن بدل کر بھی دیکھ سکتے ہیں۔',
            'Don\'t remember? Leave it empty. For the online search any one hearing date (last or next) is enough, and you can step day by day there.')),
        TextField(controller: notes, maxLines: 3, decoration: InputDecoration(labelText: t('نوٹس', 'Notes'))),
        const SizedBox(height: 16),
        if (onlineCheckOn && province == 'punjab') ...[
          FilledButton.tonalIcon(
            onPressed: busy ? null : _saveAndFind,
            icon: const Icon(Icons.travel_explore),
            label: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(e == null ? t('شامل کریں اور کیس آن لائن ڈھونڈیں', 'Add and find the case online') : t('محفوظ کریں اور کیس آن لائن ڈھونڈیں', 'Save and find the case online')),
            ),
          ),
          Text(t('کیس نمبر ہو تو ایپ سیدھا کیس کھولے گی۔ نمبر نہ ہو تو اوپر سرکاری فہرست سے عدالت چنیں اور مقدمے کا نام لکھیں، ایپ اس عدالت کی کاز لسٹ میں کیس ڈھونڈ کر نمبر اور تاریخ خود بھر دے گی۔ حساب والا سوال آپ خود حل کریں گے۔',
                  'With a case number the app opens the case directly. Without it, choose the court from the official list above and write the case name: the app finds it on that court\'s cause list and fills in the number and date. You solve the math question yourself.'),
              style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
          const SizedBox(height: 12),
        ],
        FilledButton(onPressed: busy ? null : _save, child: Text(e == null ? t('شامل کریں', 'Add') : t('محفوظ کریں', 'Save'))),
      ]),
    );
  }
}
