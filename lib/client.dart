import 'package:material_ui/material_ui.dart';

import 'auth.dart';
import 'common.dart';
import 'community.dart';
import 'court.dart';
import 'lawyer.dart';
import 'messages.dart';
import 'models.dart';
import 'scan.dart';
import 'share.dart';
import 'status.dart';
import 'store.dart';

/// Public / client interface: follow your own case by court + number + year.
/// The case is shown only after its lawyer allows this client's CNIC.
class ClientHome extends StatelessWidget {
  const ClientHome({super.key});

  @override
  Widget build(BuildContext context) {
    final follows = Store.I.myFollows();
    return Scaffold(
      appBar: AppBar(title: Text(t('میرے مقدمات', 'My cases')), actions: [
        if (serverMode) const CommunityButton(),
        if (serverMode) const InboxButton(),
        if (serverMode)
          IconButton(
            tooltip: t('وکیل یا مقدمے کا QR اسکین کریں', 'Scan a lawyer or case QR'),
            icon: const Icon(Icons.qr_code_scanner),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const QrScanPage())),
          ),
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
        if (follows.isEmpty)
          Empty(t('اپنے مقدمے کی عدالت، کیس نمبر اور سال ڈال کر اسے شامل کریں۔ آپ کے وکیل کی اجازت کے بعد اس کی پیشیاں یہاں نظر آئیں گی۔',
              'Add your case by court, case number and year. Its hearings appear here once your lawyer allows it.')),
        for (final f in follows) _FollowCard(f),
        const SizedBox(height: 12),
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
    if (c != null) return CaseCard(c, full: true, onTap: () => openCase(context, c));
    final exists = Store.I.caseExists(f);
    final court = Store.I.courtDates[f.id];
    final head = f.title.isNotEmpty ? f.title : '${courtName(f.courtType)}  ·  ${f.caseNo}${f.caseYear.isNotEmpty ? ' / ${f.caseYear}' : ''}';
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
            if (f.title.isNotEmpty) Text('${courtName(f.courtType)} ${f.courtName}  ·  ${f.caseNo}${f.caseYear.isNotEmpty ? ' / ${f.caseYear}' : ''}'),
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
      'السلام علیکم ${f.lawyerName}، میں اپنے مقدمہ ${f.caseNo}/${f.caseYear} کی پیشیاں "کیس ڈائری" ایپ میں دیکھتا ہوں۔ آپ بھی یہ مفت ایپ استعمال کریں، آپ کے درج کرتے ہی مقدمہ میرے اکاؤنٹ سے جڑ جائے گا: $webBase',
      'Hello ${f.lawyerName}, I follow my case ${f.caseNo}/${f.caseYear} in the "Case Diary" app. Please use this free app too; when you enter the case it links to my account: $webBase');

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
                if (ok != true) return;
                await Store.I.unfollow(f);
                if (context.mounted) Navigator.pop(context);
              },
            ),
          ]),
          body: ListView(padding: const EdgeInsets.all(12), children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  row(t('کیس نمبر', 'Case No.'), '${f.caseNo}${f.caseYear.isNotEmpty ? ' / ${f.caseYear}' : ''}'),
                  row(t('عدالت', 'Court'), '${courtName(f.courtType)} ${f.courtName} ${f.district}'),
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
  late String court = e?.courtType ?? 'dist';
  late final no = TextEditingController(text: e?.caseNo ?? '');
  late final year = TextEditingController(text: e?.caseYear ?? '');
  late final title = TextEditingController(text: e?.title ?? '');
  late final courtNameC = TextEditingController(text: e?.courtName ?? '');
  late final district = TextEditingController(text: e?.district ?? '');
  late final lawyerName = TextEditingController(text: e?.lawyerName ?? '');
  late final lawyerPhone = TextEditingController(text: e?.lawyerPhone ?? '');
  late final notes = TextEditingController(text: e?.notes ?? '');
  late String next = e?.next ?? '';
  late String courtId = e?.courtId ?? '';
  List<Map<String, dynamic>> appCourts = [];
  bool busy = false;

  @override
  void initState() {
    super.initState();
    if (serverMode) {
      Store.I.listCourts().then((r) {
        if (mounted) setState(() => appCourts = r);
      }).catchError((_) {});
    }
  }

  Follow _details() => Follow(
        id: e?.id ?? '',
        clientId: e?.clientId ?? '',
        courtType: court,
        caseNo: no.text,
        caseYear: year.text,
        title: title.text,
        courtName: courtNameC.text,
        district: district.text,
        courtId: courtId,
        lawyerName: lawyerName.text,
        lawyerPhone: lawyerPhone.text,
        next: next,
        stage: e?.stage ?? '',
        notes: notes.text,
        history: e?.history,
      );

  Future<void> _save() async {
    setState(() => busy = true);
    try {
      if (e == null) {
        await Store.I.follow(court, no.text, year.text, details: _details());
      } else {
        final d = _details();
        e!
          ..title = d.title
          ..courtName = d.courtName
          ..district = d.district
          ..courtId = d.courtId
          ..lawyerName = d.lawyerName
          ..lawyerPhone = d.lawyerPhone
          ..next = d.next
          ..notes = d.notes;
        await Store.I.saveFollowDetails(e!);
      }
      if (mounted) Navigator.pop(context);
    } on AuthError catch (err) {
      if (mounted) toast(context, t(err.ur, err.en));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final picked = appCourts.where((c) => c['id'] == courtId).firstOrNull;
    return Scaffold(
      appBar: AppBar(title: Text(e == null ? t('مقدمہ شامل کریں', 'Add case') : t('مقدمے کی تفصیل', 'Case details'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (e == null) ...[
          DropdownButtonFormField<String>(
            initialValue: courts.any((k) => k.key == court) ? court : null,
            isExpanded: true,
            decoration: InputDecoration(labelText: t('عدالت کی قسم', 'Court type')),
            items: [for (final k in courts) DropdownMenuItem(value: k.key, child: Text(Store.I.en ? k.en : k.ur))],
            onChanged: (v) => setState(() => court = v!),
          ),
          const SizedBox(height: 12),
          TextField(controller: no, textDirection: TextDirection.ltr, decoration: InputDecoration(labelText: t('کیس نمبر', 'Case number'))),
          const SizedBox(height: 12),
          TextField(
              controller: year,
              keyboardType: TextInputType.number,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: t('سال', 'Year'), hintText: '2026')),
          const SizedBox(height: 8),
          Text(
              t('اگر آپ کا وکیل ایپ پر ہے تو اتنا کافی ہے، باقی خانے خالی چھوڑ دیں۔ اگر نہیں ہے تو نیچے اپنی تفصیل لکھیں، آپ کو اگلی تاریخ پر الارم آئے گا۔',
                  'If your lawyer uses the app, this is enough. If not, fill in the rest and you get an alarm before the next date.'),
              style: TextStyle(color: Colors.grey.shade700)),
          const Divider(height: 24),
        ],
        TextField(controller: title, decoration: InputDecoration(labelText: t('مقدمے کا عنوان (مثلاً احمد بنام سرکار)', 'Case title'))),
        const SizedBox(height: 12),
        TextField(controller: courtNameC, decoration: InputDecoration(labelText: t('عدالت / جج کا نام', 'Court / judge'))),
        const SizedBox(height: 12),
        TextField(controller: district, decoration: InputDecoration(labelText: t('ضلع / شہر', 'District / city'))),
        if (appCourts.isNotEmpty) ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: picked == null ? '' : courtId,
            isExpanded: true,
            decoration: InputDecoration(labelText: t('اگر عدالت ایپ پر ہے تو چنیں (اختیاری)', 'If the court uses the app, pick it (optional)')),
            items: [
              DropdownMenuItem(value: '', child: Text(t('کوئی نہیں', 'None'))),
              for (final c in appCourts) DropdownMenuItem(value: c['id'] as String, child: Text('${c['name']} · ${c['district']}')),
            ],
            onChanged: (v) => setState(() => courtId = v ?? ''),
          ),
        ],
        const SizedBox(height: 12),
        TextField(controller: lawyerName, decoration: InputDecoration(labelText: t('وکیل کا نام', "Lawyer's name"))),
        const SizedBox(height: 12),
        TextField(
            controller: lawyerPhone,
            keyboardType: TextInputType.phone,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(labelText: t('وکیل کا موبائل نمبر', "Lawyer's mobile number"))),
        const SizedBox(height: 12),
        DateField(label: t('اگلی پیشی', 'Next hearing'), value: next, onChanged: (v) => setState(() => next = v)),
        const SizedBox(height: 12),
        TextField(controller: notes, maxLines: 3, decoration: InputDecoration(labelText: t('نوٹس', 'Notes'))),
        const SizedBox(height: 16),
        FilledButton(onPressed: busy ? null : _save, child: Text(e == null ? t('شامل کریں', 'Add') : t('محفوظ کریں', 'Save'))),
      ]),
    );
  }
}
