import 'package:material_ui/material_ui.dart';

import 'auth.dart';
import 'bar.dart';
import 'court.dart';
import 'clerk.dart';
import 'case_types.dart';
import 'auto_check.dart';
import 'case_record.dart';
import 'identity.dart';
import 'cause_list.dart';
import 'online_case.dart';
import 'shared_case.dart';
import 'common.dart';
import 'community.dart';
import 'messages.dart';
import 'models.dart';
import 'reminder_queue.dart';
import 'scan.dart';
import 'share.dart';
import 'places.dart';
import 'store.dart';
import 'case_link.dart';

class LawyerHome extends StatefulWidget {
  const LawyerHome({super.key});
  @override
  State<LawyerHome> createState() => _LawyerHomeState();
}

class _LawyerHomeState extends State<LawyerHome> {
  int tab = 0;

  @override
  Widget build(BuildContext context) {
    final reqs = Store.I.accessRequests().length + Store.I.pendingShareRequests().length + Store.I.linkRequestsToMe().length;
    final pages = [const DailyList(), const AllCases(), const AccessRequests(), const LawyerSettings()];
    return Scaffold(
      appBar: AppBar(title: Text(t('کیس ڈائری', 'Case Diary')), actions: [
        if (queueFor().isNotEmpty)
          IconButton(
            tooltip: t('آج کی یاد دہانی لسٹ', 'Today\'s reminder list'),
            icon: Badge(
              isLabelVisible: pendingToday() > 0,
              label: Text('${pendingToday()}'),
              child: const Icon(Icons.campaign_outlined),
            ),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ReminderQueuePage()))
                .then((_) => setState(() {})),
          ),
        if (serverMode) const CommunityButton(),
        if (serverMode) const InboxButton(),
        IconButton(
          tooltip: t('QR / barcode اسکین', 'Scan QR / barcode'),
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
      body: Store.I.me?.reviewState == 'explain'
          ? Column(children: [const ExplainBanner(), Expanded(child: pages[tab])])
          : pages[tab],
      floatingActionButton: tab < 2
          ? FloatingActionButton.extended(
              onPressed: () => openCaseForm(context, null),
              icon: const Icon(Icons.add),
              label: Text(t('نیا مقدمہ', 'New case')),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: [
          NavigationDestination(icon: const Icon(Icons.today), label: t('روزانہ لسٹ', 'Daily list')),
          NavigationDestination(icon: const Icon(Icons.list_alt), label: t('تمام مقدمات', 'All cases')),
          NavigationDestination(
              icon: Badge(isLabelVisible: reqs > 0, label: Text('$reqs'), child: const Icon(Icons.how_to_reg)),
              label: t('درخواستیں', 'Requests')),
          NavigationDestination(icon: const Icon(Icons.settings), label: t('ترتیبات', 'Settings')),
        ],
      ),
    );
  }
}

void openCase(BuildContext context, CaseRec c) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => CaseDetail(caseId: c.id)));

void openCaseForm(BuildContext context, CaseRec? c) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => CaseForm(existing: c)));

// ---------------- daily cause list ----------------

class DailyList extends StatefulWidget {
  const DailyList({super.key});
  @override
  State<DailyList> createState() => _DailyListState();
}

class _DailyListState extends State<DailyList> {
  String date = today();

  @override
  Widget build(BuildContext context) {
    final td = today();
    final mine = Store.I.myCases();
    final list = mine.where((c) => !c.closed && c.next == date).toList()
      ..sort((a, b) => courtText(a).compareTo(courtText(b)));
    final overdue = mine.where((c) => !c.closed && c.next.isNotEmpty && c.next.compareTo(td) < 0).toList()
      ..sort((a, b) => a.next.compareTo(b.next));
    final label = date == td ? t('آج', 'Today') : date == addDays(td, 1) ? t('کل', 'Tomorrow') : dayName(date);

    final children = <Widget>[
      Row(children: [
        IconButton.filledTonal(onPressed: () => setState(() => date = addDays(date, -1)), icon: const Icon(Icons.chevron_left)),
        Expanded(
          child: TextButton(
            onPressed: () async {
              final d = await pickDate(context, date);
              if (d != null) setState(() => date = d);
            },
            child: Text('$label  ${showDate(date)}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          ),
        ),
        IconButton.filledTonal(onPressed: () => setState(() => date = addDays(date, 1)), icon: const Icon(Icons.chevron_right)),
      ]),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(t('اس دن کی پیشیاں (${list.length})', 'Hearings on this day (${list.length})'),
            style: const TextStyle(fontWeight: FontWeight.bold, color: brand)),
      ),
      if (list.isEmpty) Empty(t('اس دن کوئی پیشی نہیں۔', 'No hearings on this day.')),
    ];
    String? lastCourt;
    for (final c in list) {
      final ct = courtText(c);
      if (ct != lastCourt) {
        children.add(Padding(padding: const EdgeInsets.fromLTRB(4, 6, 4, 2), child: Text(ct, style: TextStyle(color: Colors.grey.shade700))));
        lastCourt = ct;
      }
      children.add(CaseCard(c, showDate_: false, onTap: () => openCase(context, c)));
    }
    if (date != td) {
      children.add(Center(child: TextButton(onPressed: () => setState(() => date = td), child: Text(t('آج پر واپس', 'Back to today')))));
    }
    if (overdue.isNotEmpty) {
      children.add(Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 6),
        child: Text(t('تاریخ گزر گئی، کاروائی درج نہیں (${overdue.length})', 'Date passed, proceedings not entered (${overdue.length})'),
            style: TextStyle(fontWeight: FontWeight.bold, color: Colors.red.shade700)),
      ));
      children.addAll(overdue.map((c) => CaseCard(c, onTap: () => openCase(context, c))));
    }
    children.add(const SizedBox(height: 80));
    return ListView(padding: const EdgeInsets.all(12), children: children);
  }
}

// ---------------- all cases on one page ----------------

class AllCases extends StatefulWidget {
  const AllCases({super.key});
  @override
  State<AllCases> createState() => _AllCasesState();
}

class _AllCasesState extends State<AllCases> {
  String q = '';
  String filter = 'open';
  String day = ''; // '' = any date, or today / tomorrow / yesterday
  String cls = ''; // '' = every class, or civil / criminal / family ...

  @override
  Widget build(BuildContext context) {
    final mine = Store.I.myCases();
    final open = mine.where((c) => !c.closed).length;
    final ql = q.trim().toLowerCase();
    final td = today(), tm = addDays(td, 1), yd = addDays(td, -1);
    // yesterday's cases: the hearing was yesterday, even when the next date has already been written in
    bool onDay(CaseRec c, String d) => c.next == d || c.history.any((h) => h.date == d);
    final days = {'today': td, 'tomorrow': tm, 'yesterday': yd};
    final classes = <String, int>{};
    for (final c in mine) {
      if (filter == 'open' && c.closed || filter == 'closed' && !c.closed) continue;
      final k = caseClass(c);
      classes[k] = (classes[k] ?? 0) + 1;
    }
    final list = mine.where((c) {
      if (filter == 'open' && c.closed) return false;
      if (filter == 'closed' && !c.closed) return false;
      if (day.isNotEmpty && !onDay(c, days[day]!)) return false;
      if (cls.startsWith('L:') && !c.labels.contains(cls.substring(2))) return false;
      if (cls.isNotEmpty && !cls.startsWith('L:') && caseClass(c) != cls) return false;
      if (ql.isEmpty) return true;
      return [c.title, c.caseNo, c.caseYear, c.clientName, c.clientPhone, c.partyA, c.partyB, courtText(c), c.stage]
          .join(' ')
          .toLowerCase()
          .contains(ql);
    }).toList()
      ..sort((a, b) {
        if (a.closed != b.closed) return a.closed ? 1 : -1;
        // today's hearings first, whatever their class
        if ((a.next == td) != (b.next == td)) return a.next == td ? -1 : 1;
        return (a.next.isEmpty ? '9' : a.next).compareTo(b.next.isEmpty ? '9' : b.next);
      });

    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        child: TextField(
          decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search), hintText: t('تلاش: عنوان، کیس نمبر، کلائنٹ، عدالت', 'Search title, case no., client, court')),
          onChanged: (v) => setState(() => q = v),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(children: [
          for (final f in [('open', t('زیر سماعت', 'Pending')), ('closed', t('نمٹ گئے', 'Disposed')), ('all', t('سب', 'All'))])
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: ChoiceChip(label: Text(f.$2), selected: filter == f.$1, onSelected: (_) => setState(() => filter = f.$1)),
            ),
          const Spacer(),
          IconButton(tooltip: t('پوری لسٹ بھیجیں', 'Share full list'), icon: const Icon(Icons.share), onPressed: () => _share(list)),
        ]),
      ),
      SizedBox(
        height: 44,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
          for (final d in [
            ('today', t('آج', 'Today'), Colors.orange.shade700),
            ('tomorrow', t('کل (آنے والا)', 'Tomorrow'), Colors.blue.shade700),
            ('yesterday', t('گزشتہ کل', 'Yesterday'), Colors.grey.shade700),
          ])
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: FilterChip(
                avatar: Icon(Icons.event, size: 18, color: d.$3),
                label: Text('${d.$2} (${mine.where((c) => onDay(c, days[d.$1]!)).length})'),
                selected: day == d.$1,
                onSelected: (v) => setState(() => day = v ? d.$1 : ''),
              ),
            ),
        ]),
      ),
      SizedBox(
          height: 44,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: ChoiceChip(label: Text(t('سب قسمیں', 'All types')), selected: cls.isEmpty, onSelected: (_) => setState(() => cls = '')),
            ),
            // the lawyer's own classes first (long press: rename or delete the class; the cases stay)
            for (final l in Store.I.myLabels())
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: GestureDetector(
                  onLongPress: () => _manageLabel(l),
                  child: ChoiceChip(
                      avatar: const Icon(Icons.bookmark, size: 16),
                      label: Text('$l (${mine.where((c) => c.labels.contains(l)).length})'),
                      selected: cls == 'L:$l',
                      onSelected: (v) => setState(() => cls = v ? 'L:$l' : '')),
                ),
              ),
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: ActionChip(
                  avatar: const Icon(Icons.add, size: 18), label: Text(t('نئی کلاس', 'New class')), onPressed: () => _newLabel()),
            ),
            for (final e in (classes.entries.toList()..sort((a, b) => b.value.compareTo(a.value))))
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: ChoiceChip(
                    label: Text('${e.key == 'other' ? t('دیگر', 'Other') : fieldName(e.key)} (${e.value})'),
                    selected: cls == e.key,
                    onSelected: (v) => setState(() => cls = v ? e.key : '')),
              ),
          ]),
        ),
      if (Store.I.sharedWithMe().isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Card(
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.folder_shared_outlined),
              title: Text('${t('مجھ سے شیئر کیے گئے مقدمات', 'Cases shared with me')} (${Store.I.sharedWithMe().length})'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SharedCasesPage(open: openCase))),
            ),
          ),
        ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(t('کل ${mine.length} ، زیر سماعت $open ، دکھائے جا رہے ${list.length}',
              'Total ${mine.length}, pending $open, showing ${list.length}')),
        ),
      ),
      Expanded(
        child: list.isEmpty
            ? Empty(mine.isEmpty
                ? t('ابھی کوئی مقدمہ درج نہیں۔ نیچے والے بٹن سے نیا مقدمہ شامل کریں۔', 'No cases yet. Add one with the button below.')
                : t('کچھ نہیں ملا۔', 'Nothing found.'))
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 90),
                itemCount: list.length,
                itemBuilder: (_, i) => GestureDetector(
                  onLongPress: () => editCaseLabels(context, list[i]),
                  child: CaseCard(list[i], full: true, isToday: list[i].next == td && !list[i].closed, onTap: () => openCase(context, list[i])),
                ),
              ),
      ),
    ]);
  }

  Future<void> _newLabel() async {
    final name = await askLabelName(context, '');
    if (name == null) return;
    await Store.I.addLabel(name);
    if (mounted) {
      setState(() => cls = 'L:$name');
      toast(context, t('کلاس بن گئی۔ کسی کیس کو دیر تک دبا کر اس کلاس میں ڈالیں۔', 'Class made. Long-press a case to put it in this class.'));
    }
  }

  Future<void> _manageLabel(String l) async {
    final what = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(l, style: const TextStyle(fontWeight: FontWeight.bold))),
          ListTile(leading: const Icon(Icons.edit), title: Text(t('نام بدلیں', 'Rename')), onTap: () => Navigator.pop(c, 'rename')),
          ListTile(
              leading: Icon(Icons.delete_outline, color: Colors.red.shade700),
              title: Text(t('کلاس حذف کریں (کیس رہیں گے)', 'Delete class (the cases stay)')),
              onTap: () => Navigator.pop(c, 'delete')),
        ]),
      ),
    );
    if (!mounted || what == null) return;
    if (what == 'rename') {
      final n = await askLabelName(context, l);
      if (n == null || n == l) return;
      await Store.I.renameLabel(l, n);
      if (mounted) setState(() => cls = 'L:$n');
    } else {
      await Store.I.renameLabel(l, null);
      if (mounted) {
        setState(() => cls = '');
        toast(context, t('کلاس حذف ہو گئی، اس کے سب کیس اپنی جگہ موجود ہیں۔', 'Class deleted; all its cases are still there.'));
      }
    }
  }

  void _share(List<CaseRec> list) {
    final b = StringBuffer('${t('تمام مقدمات کی لسٹ', 'All cases list')} ${showDate(today())}\n\n');
    for (var i = 0; i < list.length; i++) {
      final c = list[i];
      b.writeln('${i + 1}. ${c.title}');
      b.writeln('${t('کیس نمبر', 'Case No.')} ${caseNoText(c)} ، ${courtText(c)}');
      b.writeln('${t('کلائنٹ', 'Client')} ${c.clientName} ${c.clientPhone}');
      b.writeln(c.closed ? statusText(c.status) : '${t('اگلی پیشی', 'Next hearing')} ${showDate(c.next)}');
      b.writeln();
    }
    openUri('https://wa.me/?text=${Uri.encodeComponent(b.toString())}');
  }
}

// ---------------- case detail ----------------

class CaseDetail extends StatelessWidget {
  final String caseId;
  const CaseDetail({super.key, required this.caseId});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Store.I,
      builder: (context, _) {
        final c = Store.I.caseById(caseId);
        if (c == null) return const Scaffold();
        final me = Store.I.me!;
        final share = Store.I.myShareOf(c.id);
        final lawyer = Store.I.users.where((u) => u.id == c.lawyerId).firstOrNull ??
            (share == null ? null : AppUser(id: c.lawyerId, role: Role.lawyer, name: share['owner_name'] ?? '', phone: share['owner_phone'] ?? '', cnic: '', approved: true));
        final clerk = Store.I.isClerk;
        final isOwner = c.lawyerId == (clerk ? Store.I.diaryOwnerId : me.id);
        final canRecord = isOwner || share?['level'] == 'edit';
        final msg = defaultMsg(c, lawyer?.name ?? '');
        Widget row(String k, String v) => v.isEmpty
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 120, child: Text(k, style: TextStyle(color: Colors.grey.shade700))),
                  Expanded(child: Text(v)),
                ]),
              );
        final portal = courtOf(c.courtType).url;
        return Scaffold(
          appBar: AppBar(
            title: Text(c.title.isEmpty ? t('مقدمہ', 'Case') : c.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, height: 1.3)),
            actions: [
              if (isOwner && serverMode && !clerk)
                IconButton(
                  tooltip: t('QR اور شیئر', 'QR and sharing'),
                  icon: const Icon(Icons.qr_code_2),
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CaseSharePage(caseRec: c))),
                ),
              if (isOwner) IconButton(tooltip: t('ترمیم', 'Edit'), icon: const Icon(Icons.edit), onPressed: () => openCaseForm(context, c)),
              if (isOwner)
                IconButton(
                  tooltip: t('مقدمہ حذف کریں', 'Delete case'),
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (d) => AlertDialog(
                        title: Text(t('یہ مقدمہ حذف کریں؟', 'Delete this case?')),
                        content: Text(t('مقدمہ، اس کی پیشیاں اور نوٹس آپ کی ڈائری سے مکمل مٹ جائیں گے۔ یہ واپس نہیں ہو سکتا۔ دوسرے فریقین کا اپنا ریکارڈ نہیں مٹتا۔',
                            'The case, its hearings and notes are removed from your diary for good. This cannot be undone. Other parties keep their own records.')),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('واپس', 'Back'))),
                          FilledButton(
                              style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
                              onPressed: () => Navigator.pop(d, true),
                              child: Text(t('حذف کریں', 'Delete'))),
                        ],
                      ),
                    );
                    if (ok != true || !context.mounted) return;
                    if (!await confirmOwner(context, t('مقدمہ حذف کرنے کے لیے تصدیق کریں', 'Confirm to delete the case'))) return;
                    if (!context.mounted) return;
                    if (await needsZipBeforeDelete(c) && context.mounted) {
                      // the papers on the phone go with the case: offer the zip first
                      final go = await showDialog<String>(
                        context: context,
                        builder: (d) => AlertDialog(
                          title: Text(t('کاغذات بھی مٹ جائیں گے', 'The papers will be deleted too')),
                          content: Text(t('اس کیس کے کاغذات موبائل میں ہیں اور ان کی ZIP ابھی نہیں بنی۔ پہلے مکمل فائل ZIP بنا کر محفوظ کر لیں؟',
                              'This case has papers on the phone and no ZIP of them was made yet. Make and save the full file ZIP first?')),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(d, 'back'), child: Text(t('واپس', 'Back'))),
                            TextButton(onPressed: () => Navigator.pop(d, 'delete'), child: Text(t('ZIP کے بغیر حذف', 'Delete without ZIP'))),
                            FilledButton(onPressed: () => Navigator.pop(d, 'zip'), child: Text(t('پہلے ZIP', 'ZIP first'))),
                          ],
                        ),
                      );
                      if (!context.mounted || go == null || go == 'back') return;
                      if (go == 'zip') return shareCaseZip(context, c);
                    }
                    await Store.I.deleteCase(c);
                    if (context.mounted) Navigator.popUntil(context, (r) => r.isFirst);
                  },
                ),
              if (share != null)
                IconButton(
                  tooltip: t('یہ شیئر چھوڑ دیں', 'Leave this shared case'),
                  icon: const Icon(Icons.logout),
                  onPressed: () async {
                    await Store.I.leaveCaseShare(c.id);
                    if (context.mounted) Navigator.pop(context);
                  },
                ),
            ],
          ),
          body: ListView(padding: const EdgeInsets.all(12), children: [
            // red warning: the official record shows absence, ex-parte or dismissal
            if (officialWarningFor(c.id, c.history).isNotEmpty) OfficialWarningCard(text: officialWarningFor(c.id, c.history)),
            // the saved official page opens without a captcha: offer a refresh once the hearing date has passed
            if (isOwner && onlineCheckOn && c.portalId.startsWith(dsjHome) && !c.closed && (c.next.isEmpty || c.next.compareTo(today()) < 0))
              Card(
                color: Colors.amber.shade50,
                child: ListTile(
                  leading: const Icon(Icons.update),
                  title: Text(t('پیشی کی تاریخ گزر گئی، سرکاری ویب سائٹ سے نئی تاریخ لیں', 'The hearing date has passed: get the new date from the official site')),
                  subtitle: Text(t('محفوظ صفحہ کھلے گا، captcha نہیں', 'The saved page opens, no captcha')),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => OnlineCasePage(
                      q: OnlineCaseQuery(kind: 'case', rowId: c.id, portal: portalFor(courtType: c.courtType, courtName: c.courtName, province: c.province, district: c.district) ?? 'none', district: c.district, caseNo: c.caseNo, caseYear: c.caseYear,
                          firNo: c.firNo, firYear: c.firYear, title: c.title, nature: c.caseCategory, judge: c.courtName, portalUrl: c.portalId)))),
                ),
              ),
            if (portalFor(courtType: c.courtType, courtName: c.courtName, province: c.province, district: c.district) == 'lhc') LhcWatchCard(row: c.id),
            OfficialBox(
              kind: 'case', rowId: c.id, officialId: c.officialCaseId, myNext: c.next, off: c.sharedOff, canChange: isOwner,
              onCheck: isOwner && onlineCheckOn
                  ? () => portalFor(courtType: c.courtType, courtName: c.courtName, province: c.province, district: c.district) == '' && !c.portalId.startsWith(dsjHome) && (c.caseNo.isEmpty || c.caseNo.startsWith('?')) && (c.firNo.isEmpty || c.firYear.isEmpty)
                      ? toast(context, t('آن لائن تلاش کے لیے کیس نمبر، یا FIR نمبر اور سال لکھیں (ترمیم والے بٹن سے)',
                          'For the online search, add the case number, or the FIR number and year (edit button)'))
                      : Navigator.push(context, MaterialPageRoute(builder: (_) => OnlineCasePage(
                      q: OnlineCaseQuery(kind: 'case', rowId: c.id, portal: portalFor(courtType: c.courtType, courtName: c.courtName, province: c.province, district: c.district) ?? 'none', district: c.district, caseNo: c.caseNo, caseYear: c.caseYear,
                          firNo: c.firNo, firYear: c.firYear, title: [c.title, c.partyA, c.partyB].join(' '), nature: c.caseCategory,
                          judge: c.courtName,
                          portalUrl: c.portalId.isNotEmpty ? c.portalId : '${Store.I.officials[c.officialCaseId]?['portal_id'] ?? ''}'))))
                  : null,
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  row(t('کیس نمبر', 'Case No.'), caseNoText(c)),
                  row(t('ہمارا کلائنٹ', 'Our client\'s side'), caseSides[c.side] == null ? '' : t(caseSides[c.side]![0], caseSides[c.side]![1])),
                  row(t('فریقین', 'Parties'), [c.partyA, c.partyB].where((e) => e.isNotEmpty).join(t(' بنام ', ' vs '))),
                  row(t('عدالت', 'Court'), courtText(c)),
                  row(t('صوبہ', 'Province'), provinces[c.province]?[Store.I.en ? 1 : 0] ?? ''),
                  row('FIR', [c.firNo, c.firYear, c.policeStation].where((e) => e.isNotEmpty).join(' / ')),
                  row(t('دائری کی تاریخ', 'Instituted'), c.institutionDate.isEmpty ? '' : showDate(c.institutionDate)),
                  row(t('حالت', 'Status'), statusText(c.status)),
                  row(t('مرحلہ', 'Stage'), c.stage),
                  row(t('اگلی پیشی', 'Next hearing'), c.next.isEmpty ? '' : '${dayName(c.next)} ${showDate(c.next)}'),
                  row(c.moreClients.isEmpty ? t('کلائنٹ', 'Client') : t('کلائنٹ (${c.allClients.length})', 'Clients (${c.allClients.length})'),
                      c.allClients.map((k) => [k.name, if (isOwner || c.moreClients.isEmpty) k.phone].where((e) => e.isNotEmpty).join('  ')).join('\n')),
                  if (isOwner) row(t('وکیل', 'Lawyer'), lawyer?.name ?? ''),
                  if (!isOwner) row(t('وکیل', 'Lawyer'), [lawyer?.name ?? '', lawyer?.phone ?? ''].join('  ')),
                  row(t('نوٹس', 'Notes'), isOwner ? c.notes : ''),
                  if (isOwner)
                    InkWell(
                      onTap: () => editCaseLabels(context, c),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(children: [
                          const Icon(Icons.bookmark_border, size: 18, color: brand),
                          const SizedBox(width: 6),
                          Expanded(
                              child: Text(c.labels.isEmpty
                                  ? '${t('قسم', 'Type')}: ${caseClass(c) == 'other' ? t('دیگر', 'Other') : fieldName(caseClass(c))}  ·  ${t('اپنی کلاس میں ڈالیں', 'Put in your own class')}'
                                  : '${t('قسم', 'Type')}: ${caseClass(c) == 'other' ? t('دیگر', 'Other') : fieldName(caseClass(c))}  ·  ${c.labels.join('، ')}')),
                          const Icon(Icons.edit, size: 16),
                        ]),
                      ),
                    ),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    if (isOwner && c.clientPhone.isNotEmpty) ...[
                      FilledButton.icon(onPressed: () => callNumber(c.clientPhone), icon: const Icon(Icons.call), label: Text(t('کال', 'Call'))),
                      FilledButton.icon(
                          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1FA855)),
                          onPressed: () => whatsapp(c.clientPhone, msg),
                          icon: const Icon(Icons.chat),
                          label: const Text('WhatsApp')),
                      OutlinedButton.icon(onPressed: () => smsTo(c.clientPhone, msg), icon: const Icon(Icons.sms), label: const Text('SMS')),
                    ],
                    if (isOwner && c.moreClients.isNotEmpty) ...[
                      // one tap: the same message to every client of this case
                      FilledButton.tonalIcon(
                          onPressed: () => messageAllClients(context, c, defaultMsg(c, lawyer?.name ?? '', name: '')),
                          icon: const Icon(Icons.groups),
                          label: Text(t('سب کلائنٹس کو پیغام', 'Message all clients'))),
                      for (final k in c.moreClients)
                        if ((k['phone'] ?? '').isNotEmpty)
                          OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFF1FA855)),
                              onPressed: () => whatsapp(k['phone']!, defaultMsg(c, lawyer?.name ?? '', name: k['name'] ?? '')),
                              icon: const Icon(Icons.chat),
                              label: Text('WhatsApp ${k['name']}')),
                    ],
                    if (!isOwner && lawyer != null)
                      FilledButton.icon(onPressed: () => callNumber(lawyer.phone), icon: const Icon(Icons.call), label: Text(t('وکیل کو کال', 'Call lawyer'))),
                    OutlinedButton.icon(
                      onPressed: () => openUri(portal.isNotEmpty
                          ? portal
                          : 'https://www.google.com/search?q=${Uri.encodeComponent('${c.courtName} ${courtOf(c.courtType).en} case status')}'),
                      icon: const Icon(Icons.public),
                      label: Text(t('عدالت کی ویب سائٹ', 'Court website')),
                    ),
                  ]),
                ]),
              ),
            ),
            if (canRecord) ...[
              const SizedBox(height: 4),
              FilledButton.tonalIcon(
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => HearingForm(caseRec: c))),
                icon: const Icon(Icons.edit_note),
                label: Text(t('پیشی کی کاروائی درج کریں', 'Record hearing proceedings')),
              ),
            ],
            if (serverMode && !clerk) CaseMessageButtons(caseRec: c),
            if (isOwner && serverMode && !clerk) CaseFiles(caseId: c.id),
            if (isOwner && serverMode) LinkClientBox(c: c),
            if (isOwner && !clerk) CaseRecordButtons(c: c),
            if (isOwner && serverMode && !clerk)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.gavel),
                  onPressed: () => countJudgment(context, c),
                  label: Text(t('فیصلہ اسکین کر کے جیت / ہار شمار کرائیں', 'Scan judgment and count as won / lost')),
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 14, bottom: 6),
              child: Text('${t('پچھلی پیشیاں', 'Previous hearings')} (${c.history.length})',
                  style: const TextStyle(fontWeight: FontWeight.bold, color: brand)),
            ),
            if (c.history.isEmpty) Empty(t('ابھی کوئی ریکارڈ نہیں۔', 'No record yet.')),
            for (final h in c.history.reversed)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text('${dayName(h.date)} ${showDate(h.date)}', style: const TextStyle(fontWeight: FontWeight.bold))),
                      if (h.stage.isNotEmpty) Tag(h.stage),
                    ]),
                    if (h.proceedings.isNotEmpty) Text(h.proceedings),
                    if (h.judge.isNotEmpty) Text('${t('جج', 'Judge')} ${h.judge}', style: TextStyle(color: Colors.grey.shade700)),
                    if (h.by.isNotEmpty) Text('${t('درج کردہ', 'Recorded by')} ${h.by}', style: TextStyle(color: Colors.grey.shade700)),
                    Text('${t('اگلی تاریخ', 'Next date')} ${showDate(h.next)}', style: TextStyle(color: Colors.grey.shade700)),
                    if (isOwner && !clerk) HearingDocs(key: ValueKey('hd${c.id}${h.date}'), caseId: c.id, date: h.date, label: h.stage),
                  ]),
                ),
              ),
          ]),
        );
      },
    );
  }
}

// ---------------- record a hearing ----------------

class HearingForm extends StatefulWidget {
  final CaseRec caseRec;
  const HearingForm({super.key, required this.caseRec});
  @override
  State<HearingForm> createState() => _HearingFormState();
}

class _HearingFormState extends State<HearingForm> {
  late String date;
  String next = '';
  bool closed = false;
  String status = 'decided';
  final proc = TextEditingController();
  final judge = TextEditingController();
  late final TextEditingController stage;

  @override
  void initState() {
    super.initState();
    final c = widget.caseRec;
    date = c.next.isNotEmpty && c.next.compareTo(today()) <= 0 ? c.next : today();
    stage = TextEditingController(text: c.stage);
  }

  Future<void> _save() async {
    if (next.isEmpty && !closed) return toast(context, t('اگلی تاریخ لکھیں یا مقدمہ نمٹ گیا چنیں', 'Enter next date or mark the case disposed'));
    if (next.isNotEmpty && next.compareTo(date) <= 0) return toast(context, t('اگلی تاریخ پیشی کے بعد کی ہو', 'Next date must be after the hearing'));
    final c = widget.caseRec;
    if (closed) c.status = status;
    await Store.I.addHearing(
        c, Hearing(date: date, proceedings: proc.text.trim(), stage: stage.text.trim(), next: closed ? '' : next, judge: judge.text.trim()),
        closed: closed);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('پیشی کی کاروائی', 'Hearing proceedings'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        DateField(label: t('پیشی کی تاریخ', 'Hearing date'), value: date, onChanged: (v) => setState(() => date = v)),
        const SizedBox(height: 12),
        TextField(controller: proc, maxLines: 3, decoration: InputDecoration(labelText: t('حکم / کاروائی', 'Order / proceedings'))),
        const SizedBox(height: 12),
        StageField(controller: stage),
        const SizedBox(height: 12),
        TextField(controller: judge, decoration: InputDecoration(labelText: t('جج کا نام', 'Judge'))),
        const SizedBox(height: 12),
        if (!closed) DateField(label: t('اگلی تاریخ پیشی', 'Next hearing date'), value: next, onChanged: (v) => setState(() => next = v)),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(t('مقدمہ ختم ہو گیا', 'Case concluded')),
          value: closed,
          onChanged: (v) => setState(() => closed = v),
        ),
        if (closed)
          DropdownButtonFormField<String>(
            initialValue: status,
            decoration: InputDecoration(labelText: t('حالت', 'Status')),
            items: [for (final s in caseStatuses.skip(1)) DropdownMenuItem(value: s, child: Text(statusText(s)))],
            onChanged: (v) => setState(() => status = v!),
          ),
        const SizedBox(height: 16),
        FilledButton(onPressed: _save, child: Text(t('محفوظ کریں', 'Save'))),
      ]),
    );
  }
}

class DateField extends StatelessWidget {
  final String label, value;
  final ValueChanged<String> onChanged;
  const DateField({super.key, required this.label, required this.value, required this.onChanged});
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: () async {
          final d = await pickDate(context, value);
          if (d != null) onChanged(d);
        },
        child: InputDecorator(
          decoration: InputDecoration(labelText: label, suffixIcon: const Icon(Icons.calendar_month)),
          child: Text(value.isEmpty ? t('تاریخ چنیں', 'Pick a date') : '${dayName(value)} ${showDate(value)}'),
        ),
      );
}

class StageField extends StatelessWidget {
  final TextEditingController controller;
  const StageField({super.key, required this.controller});
  @override
  Widget build(BuildContext context) {
    final opts = Store.I.en ? stagesEn : stagesUr;
    return TextField(
      controller: controller,
      decoration: InputDecoration(
        labelText: t('مرحلہ / پیشی کا مقصد', 'Stage / purpose'),
        suffixIcon: PopupMenuButton<String>(
          icon: const Icon(Icons.arrow_drop_down),
          onSelected: (v) => controller.text = v,
          itemBuilder: (_) => [for (final o in opts) PopupMenuItem(value: o, child: Text(o))],
        ),
      ),
    );
  }
}

// ---------------- add / edit case ----------------

class CaseForm extends StatefulWidget {
  final CaseRec? existing;
  const CaseForm({super.key, this.existing});
  @override
  State<CaseForm> createState() => _CaseFormState();
}

class _CaseFormState extends State<CaseForm> {
  late CaseRec c;
  final ctl = <String, TextEditingController>{};
  bool allowClient = false;
  late String side = c.side;

  static const textFields = [
    'title', 'partyA', 'partyB', 'district', 'courtName', 'caseCategory', 'caseNo', 'caseYear',
    'firNo', 'firYear', 'policeStation', 'clientName', 'clientPhone', 'clientCnic', 'stage', 'notes',
  ];

  @override
  void initState() {
    super.initState();
    c = widget.existing ?? Store.I.newCase();
    final j = c.toJson();
    for (final f in textFields) {
      ctl[f] = TextEditingController(text: '${j[f] ?? ''}');
    }
    ctl['clientCnic']!.text = showCnic(c.clientCnic);
    allowClient = c.clientCnic.isNotEmpty && (c.allowedCnics.contains(c.clientCnic) || Store.I.linksOfCase(c.id).isNotEmpty);
    for (final m in c.moreClients) {
      more.add([TextEditingController(text: m['name']), TextEditingController(text: m['phone']), TextEditingController(text: showCnic(m['cnic'] ?? ''))]);
    }
  }

  final more = <List<TextEditingController>>[]; // more clients: name, phone, CNIC

  TextEditingController f(String k) => ctl[k]!;
  String linkedCourt = '';
  int _gen = 0; // rebuilds the nature field after the app fills it
  Map<String, dynamic>? official; // the court picked from the official list (has the site's court id)
  CauseListPick? found; // what the official page said, sent to the shared record after saving

  /// The case number is usually not on the file: find it on the court's cause list of one day the case was fixed.
  Future<void> _findNumber() async {
    var court = official;
    if (court == null && f('courtName').text.trim().isNotEmpty) {
      final all = await Store.I.officialCourts();
      court = all.where((x) => '${x['label']}' == f('courtName').text.trim()).firstOrNull;
    }
    if (!mounted) return;
    if (court == null || '${court['ext_id'] ?? ''}'.isEmpty) {
      return toast(context, t('پہلے اوپر "سرکاری فہرست سے عدالت اور جج چنیں" سے عدالت چنیں', 'First pick the court with "Pick court and judge from the official list" above'));
    }
    final picked = await pickCauseListDate(context, c.next);
    if (picked == null || !mounted) return;
    final r = await Navigator.push<CauseListPick>(context, MaterialPageRoute(builder: (_) => CauseListPage(
        q: CauseListQuery(district: '${court!['district'] ?? f('district').text}', courtExtId: '${court['ext_id']}', courtLabel: '${court['label']}',
            date: picked, partyA: f('partyA').text, partyB: f('partyB').text, nature: f('caseCategory').text, firNo: f('firNo').text,
            instituted: c.institutionDate))));
    if (r == null || !mounted) return;
    found = r;
    final items = [
      FillItem(t('کیس نمبر', 'Case number'), r.caseNo, f('caseNo').text),
      FillItem(t('سال', 'Year'), r.year, f('caseYear').text),
      FillItem(t('دائری کی تاریخ', 'Institution date'), r.instituted.isEmpty ? '' : showDate(r.instituted), c.institutionDate.isEmpty ? '' : showDate(c.institutionDate)),
      FillItem(t('کیس کی شکل', 'Nature of case'), r.nature, f('caseCategory').text),
      FillItem(t('مرحلہ', 'Stage'), r.stage, f('stage').text),
      FillItem(t('اگلی پیشی', 'Next hearing'), r.next.isEmpty ? '' : showDate(r.next), c.next.isEmpty ? '' : showDate(c.next)),
      FillItem(t('جج', 'Judge'), r.judge, ''),
    ];
    final how = await confirmFill(context, r, items);
    if (how == null || !mounted) return;
    bool put(String mine) => how == 'all' || mine.trim().isEmpty;
    setState(() {
      if (put(f('caseNo').text)) f('caseNo').text = r.caseNo;
      if (r.year.isNotEmpty && put(f('caseYear').text)) f('caseYear').text = r.year;
      if (r.instituted.isNotEmpty && put(c.institutionDate)) c.institutionDate = r.instituted;
      if (r.nature.isNotEmpty && put(f('caseCategory').text)) f('caseCategory').text = r.nature;
      if (r.stage.isNotEmpty && put(f('stage').text)) f('stage').text = r.stage;
      if (r.next.isNotEmpty && put(c.next)) c.next = r.next;
      for (final h in r.hearings) {
        if (!c.history.any((x) => x.date == h.date)) c.history.add(h);
      }
      c.history.sort((a, b) => a.date.compareTo(b.date));
      if (r.pageUrl.isNotEmpty) c.portalId = r.pageUrl;
      _gen++;
    });
    await _save(); // everything is filled in: save and open the case
  }

  /// Fills the court name from the official court list (Punjab case management: judge, designation, place).
  Future<void> _pickOfficial() async {
    final picked = await pickOfficialCourt(context, f('district').text);
    if (!mounted) return;
    if (picked == null) return;
    setState(() {
      official = picked;
      f('courtName').text = '${picked['label']}';
      if (f('district').text.trim().isEmpty) f('district').text = '${picked['district']}';
    });
  }

  /// Links the case to a court that uses the app, so it appears on that court's cause list.
  Future<void> _linkCourt() async {
    List<Map<String, dynamic>> all;
    try {
      all = await Store.I.listCourts();
    } catch (e) {
      if (mounted) toast(context, '$e');
      return;
    }
    if (!mounted) return;
    var q = f('district').text.trim().toLowerCase();
    final picked = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final list = all.where((x) => anyHit(['${x['name']}', '${x['district']}'], q)).take(100).toList();
          return AlertDialog(
            title: Text(t('عدالت چنیں', 'Choose court')),
            content: SizedBox(
              width: 500,
              height: 400,
              child: Column(children: [
                TextFormField(initialValue: q, onChanged: (v) => set(() => q = v.trim().toLowerCase()),
                    decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: t('عدالت یا ضلع', 'Court or district'))),
                Expanded(
                  child: list.isEmpty
                      ? Center(child: Text(t('یہ عدالت ابھی ایپ میں نہیں', 'This court is not in the app yet')))
                      : ListView(children: [
                          for (final x in list) ListTile(title: Text('${x['name']}'), subtitle: Text('${x['district']}'), onTap: () => Navigator.pop(ctx, x)),
                        ]),
                ),
              ]),
            ),
            actions: [
              if (c.courtId.isNotEmpty) TextButton(onPressed: () => Navigator.pop(ctx, <String, dynamic>{'id': ''}), child: Text(t('جوڑ ختم کریں', 'Unlink'))),
              TextButton(onPressed: () => Navigator.pop(ctx), child: Text(t('واپس', 'Back'))),
            ],
          );
        },
      ),
    );
    if (picked == null) return;
    setState(() {
      c.courtId = picked['id'] ?? '';
      linkedCourt = '${picked['name'] ?? ''}';
      if (linkedCourt.isNotEmpty && f('courtName').text.trim().isEmpty) f('courtName').text = linkedCourt;
    });
  }

  /// Before saving: the Punjab site finds a case only by its number, or by FIR number + year + police station.
  bool get _canSearchOnline => f('caseNo').text.trim().isNotEmpty || (f('firNo').text.trim().isNotEmpty && f('firYear').text.trim().isNotEmpty);

  /// One button at the end of the form: save, then find the case on the official site the best way the details allow.
  Future<void> _saveAndFind() async {
    if (f('district').text.trim().isEmpty && official != null) f('district').text = '${official!['district'] ?? ''}';
    if (_canSearchOnline) return _saveAndCheck();
    if (f('courtName').text.trim().isEmpty) {
      return toast(context, t('کیس نمبر نہ ہو تو اوپر "سرکاری فہرست سے عدالت اور جج چنیں" سے عدالت چنیں، پھر یہ بٹن دبائیں',
          'Without a case number, pick the court with "Pick court and judge from the official list" above, then press this again'));
    }
    if (f('title').text.trim().isEmpty && f('partyA').text.trim().isEmpty) {
      return toast(context, t('فریقین کے نام لکھیں تاکہ ایپ لسٹ میں آپ کا کیس پہچان سکے', 'Fill in the parties so the app can spot your case in the list'));
    }
    await _findNumber();
  }

  Future<void> _saveAndCheck() async {
    if (f('district').text.trim().isEmpty) {
      return toast(context, t('آن لائن تلاش کے لیے پہلے ضلع / تحصیل لکھیں', 'For the online search, first fill in the district / tehsil'));
    }
    if (!_canSearchOnline) {
      return toast(context, t('پنجاب کی سرکاری ویب سائٹ کیس صرف کیس نمبر سے، یا FIR نمبر، سال اور تھانے سے ڈھونڈتی ہے۔ ان میں سے ایک لکھیں۔',
          'The Punjab official site finds a case only by its case number, or by FIR number, year and police station. Fill in one of them.'));
    }
    await _save(online: true);
  }

  Future<void> _save({bool online = false}) async {
    for (final k in ['caseNo', 'caseYear', 'firNo', 'firYear', 'clientPhone']) {
      f(k).text = enDigits(f(k).text);
    }
    final title = f('title').text.trim(), no = f('caseNo').text.trim();
    if (title.isEmpty && no.isEmpty) return toast(context, t('عنوان یا کیس نمبر لکھیں', 'Enter a title or case number'));
    final cnicRaw = f('clientCnic').text.trim();
    final cnic = cleanCnic(cnicRaw);
    if (cnicRaw.isNotEmpty && cnic.isEmpty) return toast(context, t('کلائنٹ کا شناختی کارڈ 13 ہندسوں کا ہو', 'Client CNIC must be 13 digits'));
    if (allowClient && cnic.isEmpty) return toast(context, t('اجازت کے لیے کلائنٹ کا شناختی کارڈ لکھیں', 'Enter the client CNIC to give access'));
    final others = <Map<String, String>>[];
    for (final m in more) {
      final name = m[0].text.trim(), phone = enDigits(m[1].text).replaceAll(RegExp(r'[^0-9+]'), ''), raw = m[2].text.trim();
      final k = cleanCnic(raw);
      if (raw.isNotEmpty && k.isEmpty) return toast(context, t('$name کا شناختی کارڈ 13 ہندسوں کا ہو', 'CNIC of $name must be 13 digits'));
      if (name.isNotEmpty || phone.isNotEmpty) others.add({'name': name, 'phone': phone, 'cnic': k});
    }
    for (final m in c.moreClients) {
      c.allowedCnics.remove(m['cnic']);
    }
    c.moreClients = others;
    if (allowClient) {
      for (final m in others) {
        if ((m['cnic'] ?? '').isNotEmpty && !c.allowedCnics.contains(m['cnic'])) c.allowedCnics.add(m['cnic']!);
      }
    }
    final old = c.clientCnic;
    c
      ..title = title
      ..caseNo = no
      ..partyA = f('partyA').text.trim()
      ..partyB = f('partyB').text.trim()
      ..district = f('district').text.trim()
      ..courtName = f('courtName').text.trim()
      ..caseCategory = f('caseCategory').text.trim()
      ..side = side
      ..caseYear = f('caseYear').text.trim()
      ..firNo = f('firNo').text.trim()
      ..firYear = f('firYear').text.trim()
      ..policeStation = f('policeStation').text.trim()
      ..clientName = f('clientName').text.trim()
      ..clientPhone = f('clientPhone').text.replaceAll(RegExp(r'[^0-9+]'), '')
      ..clientCnic = cnic
      ..stage = f('stage').text.trim()
      ..notes = f('notes').text;
    if (c.title.isEmpty && c.partyA.isNotEmpty) c.title = '${c.partyA}${c.partyB.isNotEmpty ? t(' بنام ', ' vs ') + c.partyB : ''}';
    c.allowedCnics.remove(old);
    if (allowClient && cnic.isNotEmpty) {
      c.allowedCnics.remove(cnic);
      c.allowedCnics.add(cnic);
    }
    c.closed = c.status != 'pending';
    await Store.I.saveCase(c);
    final r = found;
    if (serverMode && r != null && r.next.isNotEmpty && c.caseNo.replaceAll(RegExp(r'[^0-9]'), '') == r.caseNo) {
      // the date read from the official page also goes to the shared record, for everyone linked to this case
      try {
        await Store.I.caseFromPortal('case', c.id,
            caseNo: r.caseNo, next: r.next, stage: r.stage, proc: r.hearings.lastOrNull?.proceedings ?? '', judge: r.judge,
            portalId: r.pageUrl, raw: 'add ${r.titleEn} ${r.caseNo} next ${r.next} ${r.stage}');
      } catch (_) {}
    }
    if (!mounted) return;
    toast(context, t('محفوظ ہو گیا', 'Saved'));
    final nav = Navigator.of(context);
    nav.pop();
    if (online) {
      nav.push(MaterialPageRoute(builder: (_) => OnlineCasePage(
          q: OnlineCaseQuery(kind: 'case', rowId: c.id, portal: portalFor(courtType: c.courtType, courtName: c.courtName, province: c.province, district: c.district) ?? 'none', district: c.district, caseNo: c.caseNo, caseYear: c.caseYear,
              firNo: c.firNo, firYear: c.firYear, title: c.title, nature: c.caseCategory, judge: c.courtName))));
    } else if (widget.existing == null) {
      openCase(context, c);
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        content: Text(t('کیا یہ مقدمہ مکمل حذف کر دیں؟', 'Delete this case completely?')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(t('نہیں', 'No'))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(t('حذف کریں', 'Delete'))),
        ],
      ),
    );
    if (ok != true) return;
    await Store.I.deleteCase(c);
    if (mounted) Navigator.popUntil(context, (r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    Widget tf(String k, String label, {String? hint, TextInputType? kb, bool ltr = false, int lines = 1}) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextField(
            controller: f(k),
            keyboardType: kb,
            maxLines: lines,
            textDirection: ltr ? TextDirection.ltr : null,
            decoration: InputDecoration(labelText: label, hintText: hint),
          ),
        );
    Widget pair(Widget a, Widget b) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 3, child: a),
          const SizedBox(width: 8),
          Expanded(flex: 2, child: b),
        ]);
    Widget section(String s) => Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 8),
        child: Text(s, style: const TextStyle(fontWeight: FontWeight.bold, color: brand)));
    final isHc = ['lhc', 'shc', 'ihc', 'phc', 'bhc', 'sc'].contains(c.courtType);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? t('نیا مقدمہ', 'New case') : t('مقدمہ میں ترمیم', 'Edit case')),
        actions: [if (widget.existing != null) IconButton(icon: const Icon(Icons.delete_outline), onPressed: _delete)],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        section(t('عدالت', 'Court')),
        if (provinces.isNotEmpty) ...[
          DropdownButtonFormField<String>(
            initialValue: provinces.containsKey(c.province) ? c.province : null,
            decoration: InputDecoration(labelText: t('صوبہ', 'Province')),
            items: [for (final e in provinces.entries) DropdownMenuItem(value: e.key, child: Text(Store.I.en ? e.value[1] : e.value[0]))],
            onChanged: (v) => setState(() => c.province = v!),
          ),
          const SizedBox(height: 12),
        ],
        DropdownButtonFormField<String>(
          initialValue: courts.any((k) => k.key == c.courtType) ? c.courtType : null,
          isExpanded: true,
          decoration: InputDecoration(labelText: t('عدالت کی قسم', 'Court type')),
          items: [for (final k in courts) DropdownMenuItem(value: k.key, child: Text(Store.I.en ? k.en : k.ur))],
          onChanged: (v) => setState(() => c.courtType = v!),
        ),
        const SizedBox(height: 12),
        tf('district', isHc ? t('بنچ', 'Bench') : t('ضلع / تحصیل', 'District / tehsil'),
            hint: isHc ? t('مثلاً لاہور، راولپنڈی، ملتان، بہاولپور', 'e.g. Lahore, Rawalpindi, Multan, Bahawalpur') : t('مثلاً لاہور', 'e.g. Lahore')),
        tf('courtName', t('عدالت / جج کا نام', 'Court / judge name'), hint: t('جیسا عدالت کی ویب سائٹ پر لکھا ہو', 'As written on the court website')),
        if (serverMode)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: OutlinedButton.icon(
              icon: const Icon(Icons.gavel),
              label: Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(t('سرکاری فہرست سے عدالت اور جج چنیں', 'Pick court and judge from the official list'))),
              onPressed: _pickOfficial,
            ),
          ),
        if (serverMode)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: OutlinedButton.icon(
              icon: Icon(c.courtId.isEmpty ? Icons.link : Icons.check_circle),
              label: Text(c.courtId.isEmpty
                  ? t('ایپ میں موجود عدالت سے جوڑیں (اختیاری)', 'Link to a court in the app (optional)')
                  : t('عدالت سے جڑا ہوا: $linkedCourt', 'Linked to court: $linkedCourt')),
              onPressed: _linkCourt,
            ),
          ),
        section(t('مقدمہ', 'Case')),
        Padding(padding: const EdgeInsets.only(bottom: 12), child: CaseNatureField(key: ValueKey('nat$_gen'), controller: f('caseCategory'))),
        Padding(padding: const EdgeInsets.only(bottom: 12), child: SideField(lawyer: true, value: side, onChanged: (v) => setState(() => side = v))),
        pair(tf('caseNo', t('کیس نمبر', 'Case number'), ltr: true), tf('caseYear', t('سال', 'Year'), kb: TextInputType.number, ltr: true)),
        tf('partyA', t('مدعی / درخواست گزار', 'Plaintiff / petitioner')),
        tf('partyB', t('مدعا علیہ / مسئول علیہ', 'Defendant / respondent')),
        tf('title', t('عنوان (خالی ہو تو فریقین سے بن جائے گا)', 'Title (built from parties if empty)')),
        pair(tf('firNo', t('FIR نمبر', 'FIR number'), ltr: true), tf('firYear', t('FIR سال', 'FIR year'), kb: TextInputType.number, ltr: true)),
        tf('policeStation', t('تھانہ', 'Police station')),
        DateField(
            label: t('دائری کی تاریخ', 'Institution date'),
            value: c.institutionDate,
            onChanged: (v) => setState(() => c.institutionDate = v)),
        const SizedBox(height: 12),
        DateField(label: t('اگلی تاریخ پیشی', 'Next hearing date'), value: c.next, onChanged: (v) => setState(() => c.next = v)),
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 12),
          child: Text(
              t('یاد نہیں تو خالی چھوڑ دیں۔ آن لائن تلاش میں کسی بھی ایک پیشی کی تاریخ (پچھلی یا اگلی) کافی ہے، اور وہاں دن بدل کر بھی دیکھ سکتے ہیں۔',
                  'Don\'t remember? Leave it empty. For the online search any one hearing date (last or next) is enough, and you can step day by day there.'),
              style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
        ),
        StageField(controller: f('stage')),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: c.status,
          decoration: InputDecoration(labelText: t('حالت', 'Status')),
          items: [for (final s in caseStatuses) DropdownMenuItem(value: s, child: Text(statusText(s)))],
          onChanged: (v) => setState(() => c.status = v!),
        ),
        section(t('کلائنٹ', 'Client')),
        tf('clientName', t('کلائنٹ کا نام', 'Client name')),
        tf('clientPhone', t('کلائنٹ کا موبائل نمبر', 'Client mobile'), hint: '03001234567', kb: TextInputType.phone, ltr: true),
        tf('clientCnic', t('کلائنٹ کا شناختی کارڈ', 'Client CNIC'), hint: '35202-1234567-1', kb: TextInputType.number, ltr: true),
        for (var i = 0; i < more.length; i++) ...[
          Row(children: [
            Expanded(child: Text(t('کلائنٹ ${i + 2}', 'Client ${i + 2}'), style: const TextStyle(fontWeight: FontWeight.bold))),
            IconButton(
                tooltip: t('ہٹائیں', 'Remove'),
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: () => setState(() => more.removeAt(i))),
          ]),
          Padding(padding: const EdgeInsets.only(bottom: 12), child: TextField(controller: more[i][0], decoration: InputDecoration(labelText: t('نام', 'Name')))),
          Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: TextField(
                  controller: more[i][1],
                  keyboardType: TextInputType.phone,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(labelText: t('موبائل نمبر', 'Mobile'), hintText: '03001234567'))),
          Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: TextField(
                  controller: more[i][2],
                  keyboardType: TextInputType.number,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(labelText: t('شناختی کارڈ', 'CNIC'), hintText: '35202-1234567-1'))),
        ],
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            icon: const Icon(Icons.person_add_alt),
            label: Text(t('اسی کیس میں ایک اور کلائنٹ', 'Another client on this case')),
            onPressed: () => setState(() => more.add([TextEditingController(), TextEditingController(), TextEditingController()])),
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(more.isEmpty
              ? t('کلائنٹ کو ایپ میں جڑنے کی درخواست بھیجیں', 'Send the client a request to link in the app')
              : t('سب کلائنٹس کو ایپ میں جڑنے کی درخواست بھیجیں', 'Send all clients a request to link in the app')),
          subtitle: Text(t('کلائنٹ ہاں کرے گا تو اسے صرف سرکاری تاریخیں اور کاروائی جائیں گی، آپ کے نوٹ اور کاغذات نہیں۔',
              'Once the client says yes, they get only official dates and proceedings, never your notes or papers.')),
          value: allowClient,
          onChanged: (v) => setState(() => allowClient = v),
        ),
        tf('notes', t('نوٹس (صرف آپ کے لیے)', 'Notes (only you see these)'), lines: 3),
        if (serverMode && onlineCheckOn && c.province.toLowerCase() == 'punjab' && c.portalId.isEmpty) ...[
          FilledButton.icon(
            onPressed: _saveAndFind,
            icon: const Icon(Icons.travel_explore),
            label: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(t('محفوظ کریں اور کیس آن لائن ڈھونڈیں', 'Save and find the case online'))),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 8),
            child: Text(
                t('کیس نمبر ہو تو ایپ سیدھا کیس کھولے گی۔ نمبر نہ ہو تو اوپر سرکاری فہرست سے عدالت چنیں اور فریقین لکھیں، ایپ اس عدالت کی کاز لسٹ میں آپ کا کیس ڈھونڈ کر نمبر، تاریخیں اور کاروائی خود بھر دے گی۔ حساب والا سوال آپ خود حل کریں گے۔',
                    'With a case number the app opens the case directly. Without it, pick the court from the official list above and fill in the parties: the app finds your case on that court\'s cause list and fills in the number, dates and proceedings. You solve the math question yourself.'),
                style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
          ),
          OutlinedButton(onPressed: _save, child: Text(t('صرف محفوظ کریں', 'Save only'))),
        ] else
          FilledButton(onPressed: _save, child: Text(t('محفوظ کریں', 'Save'))),
        const SizedBox(height: 24),
      ]),
    );
  }
}

// ---------------- client access requests ----------------

class AccessRequests extends StatelessWidget {
  const AccessRequests({super.key});
  @override
  Widget build(BuildContext context) {
    final reqs = Store.I.accessRequests();
    final granted = <(CaseRec, AppUser)>[];
    for (final c in Store.I.myCases()) {
      for (final cnic in c.allowedCnics) {
        final u = Store.I.users.where((u) => u.cnic == cnic).firstOrNull;
        if (u != null) granted.add((c, u));
      }
    }
    return ListView(padding: const EdgeInsets.all(12), children: [
      if (serverMode) const LinkRequestsCard(),
      if (serverMode) const ShareRequests(),
      Text(t('کلائنٹس کی درخواستیں', 'Client requests'), style: const TextStyle(fontWeight: FontWeight.bold, color: brand)),
      Text(t('یہ لوگ ایپ میں آپ کا مقدمہ دیکھنا چاہتے ہیں۔ اجازت دیں گے تو وہ صرف وہی مقدمہ اور اس کی پیشیاں دیکھ سکیں گے، آپ کے نوٹس نہیں۔',
          'These people want to view your case in the app. If allowed, they see only that case and its hearings, not your notes.')),
      const SizedBox(height: 8),
      if (reqs.isEmpty) Empty(t('کوئی نئی درخواست نہیں۔', 'No new requests.')),
      for (final (c, u) in reqs)
        Card(
          child: ListTile(
            title: Text('${u.name}  ·  ${u.phone}'),
            subtitle: Text('${c.title}\n${t('کیس نمبر', 'Case No.')} ${caseNoText(c)}  ·  ${t('شناختی کارڈ', 'CNIC')} ${showCnic(u.cnic)}'),
            isThreeLine: true,
            trailing: FilledButton(onPressed: () => Store.I.allowClient(c, u.cnic, true), child: Text(t('جڑنے کی درخواست', 'Ask to link'))),
          ),
        ),
      const SizedBox(height: 12),
      Text(t('جنہیں اجازت دی ہوئی ہے', 'People with access'), style: const TextStyle(fontWeight: FontWeight.bold, color: brand)),
      if (granted.isEmpty) Empty(t('ابھی کسی کو اجازت نہیں دی۔', 'No one has access yet.')),
      for (final (c, u) in granted)
        Card(
          child: ListTile(
            title: Text(u.name),
            subtitle: Text(c.title),
            trailing: TextButton(onPressed: () => Store.I.allowClient(c, u.cnic, false), child: Text(t('اجازت واپس', 'Revoke'))),
          ),
        ),
    ]);
  }
}

// ---------------- settings ----------------

class LawyerSettings extends StatelessWidget {
  const LawyerSettings({super.key});
  @override
  Widget build(BuildContext context) {
    final s = Store.I;
    return ListView(padding: const EdgeInsets.all(12), children: [
      const AccountCard(),
      if (serverMode) const LawyerClerks(),
      Card(
        child: ListTile(
          leading: const Icon(Icons.campaign_outlined),
          title: Text(t('کلائنٹس کو یاد دہانی (اپنے موبائل سے)', 'Remind clients (from my phone)')),
          subtitle: Text(t('روزانہ لسٹ، WhatsApp / SMS / کال، الارم کا وقت', 'Daily list, WhatsApp / SMS / call, alarm time')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ReminderQueuePage())),
        ),
      ),
      if (serverMode)
        Card(
          child: ListTile(
            leading: const Icon(Icons.qr_code_2),
            title: Text(t('میرا QR code', 'My QR code')),
            subtitle: Text(t('کلائنٹ اسکین کر کے آپ سے جڑ سکیں', 'Clients scan it to connect with you')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MyQrPage())),
          ),
        ),
      if (serverMode)
        Card(
          child: ListTile(
            leading: const Icon(Icons.badge_outlined),
            title: Text(t('میرا عوامی تعارف', 'My public profile')),
            subtitle: Text(t('تعارف، مہارت، وکلاء کی فہرست میں نظر آنا، جیت/ہار', 'Bio, fields, directory listing, won/lost')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MyPublicProfilePage())),
          ),
        ),
      if (serverMode)
        Card(
          child: ListTile(
            leading: const Icon(Icons.account_balance),
            title: Text(t('بار کونسل', 'Bar council')),
            subtitle: Text(s.barName(s.barById(s.me?.barId ?? '')).isEmpty ? (s.me?.barCouncil ?? '') : s.barName(s.barById(s.me!.barId))),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BarPage())),
          ),
        ),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t('پیشی کی یاد دہانی', 'Hearing reminders'), style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            DropdownButtonFormField<int>(
              initialValue: s.remindDays,
              decoration: InputDecoration(labelText: t('کتنے دن پہلے', 'How many days before')),
              items: [
                DropdownMenuItem(value: 1, child: Text(t('ایک دن پہلے', '1 day before'))),
                DropdownMenuItem(value: 2, child: Text(t('دو دن پہلے', '2 days before'))),
                DropdownMenuItem(value: 12, child: Text(t('دو دن اور ایک دن پہلے دونوں', 'Both 2 days and 1 day before'))),
              ],
              onChanged: (v) => s.setRemindDays(v!),
            ),
            const SizedBox(height: 8),
            Text(
                t('پیشی سے پہلے server کلائنٹ کو خودکار کال اور SMS کرتا ہے، چاہے آپ کا فون بند ہو۔ اس کے لیے کیس میں کلائنٹ کا موبائل نمبر لکھیں۔',
                    'Before each hearing the server calls and texts the client, even if your phone is off. Add the client mobile number in the case.'),
                style: TextStyle(color: Colors.grey.shade700)),
            if (serverMode)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  icon: const Icon(Icons.history),
                  label: Text(t('بھیجی گئی یاد دہانیاں', 'Reminders sent')),
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ReminderLog())),
                ),
              ),
          ]),
        ),
      ),
      Center(child: Text(t('کیس ڈائری ورژن 1.0 آزمائشی', 'Case Diary version 1.0 test'), style: TextStyle(color: Colors.grey.shade600))),
    ]);
  }
}

/// The last reminders the server sent (or tried) for this lawyer's clients.
class ReminderLog extends StatelessWidget {
  const ReminderLog({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('بھیجی گئی یاد دہانیاں', 'Reminders sent'))),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: Store.I.recentReminders(),
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final rows = snap.data!;
          if (rows.isEmpty) return Empty(t('ابھی کوئی یاد دہانی نہیں گئی', 'No reminders sent yet'));
          return ListView.separated(
            itemCount: rows.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final r = rows[i];
              final c = Store.I.cases.where((c) => c.id == r['case_id']).firstOrNull;
              final status = switch (r['status']) {
                'sent' => t('بھیج دی', 'Sent'),
                'failed' => t('ناکام', 'Failed'),
                'skipped' => t('کمپنی نہیں جڑی', 'No provider yet'),
                _ => t('باقی', 'Pending'),
              };
              return ListTile(
                leading: Icon(r['kind'] == 'call' ? Icons.call : Icons.sms,
                    color: r['status'] == 'sent' ? Colors.green : r['status'] == 'failed' ? Colors.red : Colors.grey),
                title: Text(c?.title.isNotEmpty == true ? c!.title : (c?.clientName ?? '')),
                subtitle: Text('${showDate(r['hearing_date'] ?? '')}  ·  ${r['to_phone']}  ·  $status'),
              );
            },
          );
        },
      ),
    );
  }
}


/// One message to every client of a case: all are ticked, the lawyer can untick anyone, edit the text, then send.
Future<void> messageAllClients(BuildContext context, CaseRec c, String text) async {
  final list = [for (final k in c.allClients) if (k.phone.isNotEmpty) k];
  final on = List<bool>.filled(list.length, true);
  final msg = TextEditingController(text: text);
  await showDialog<void>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, set) {
        final picked = [for (var i = 0; i < list.length; i++) if (on[i]) list[i]];
        return AlertDialog(
          title: Text(t('اس کیس کے سب کلائنٹس کو پیغام', 'Message to all clients of this case')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (var i = 0; i < list.length; i++)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: on[i],
                  onChanged: (v) => set(() => on[i] = v == true),
                  title: Text(list[i].name.isEmpty ? list[i].phone : list[i].name),
                  subtitle: Text(list[i].phone, textDirection: TextDirection.ltr),
                  secondary: IconButton(
                      tooltip: 'WhatsApp',
                      icon: const Icon(Icons.chat, color: Color(0xFF1FA855)),
                      onPressed: () => whatsapp(list[i].phone, msg.text)),
                ),
              const SizedBox(height: 8),
              TextField(controller: msg, maxLines: 5, decoration: InputDecoration(labelText: t('پیغام', 'Message'))),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: Text(t('واپس', 'Back'))),
            FilledButton.icon(
              onPressed: picked.isEmpty
                  ? null
                  : () {
                      Navigator.pop(d);
                      smsToMany([for (final k in picked) k.phone], msg.text);
                    },
              icon: const Icon(Icons.sms),
              label: Text(t('${picked.length} کو SMS', 'SMS to ${picked.length}')),
            ),
          ],
        );
      },
    ),
  );
}


/// Asks for a class name. null = cancelled.
Future<String?> askLabelName(BuildContext context, String old) async {
  final ctl = TextEditingController(text: old);
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(old.isEmpty ? t('نئی کلاس کا نام', 'Name of the new class') : t('کلاس کا نیا نام', 'New name of the class')),
      content: TextField(controller: ctl, autofocus: true, maxLength: 40,
          decoration: InputDecoration(hintText: t('مثلاً اہم، ملتان والے، فیس باقی', 'e.g. Important, Multan, Fee due'))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('واپس', 'Back'))),
        FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t('محفوظ کریں', 'Save'))),
      ],
    ),
  );
  final n = ctl.text.trim();
  return ok == true && n.isNotEmpty ? n : null;
}

/// Puts one case in or out of the lawyer's classes (ticks). The case itself never changes or doubles.
Future<void> editCaseLabels(BuildContext context, CaseRec c) async {
  final all = Store.I.myLabels();
  final on = {...c.labels};
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, set) => AlertDialog(
        title: Text(t('اس کیس کی کلاسیں', 'Classes of this case')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(c.title, style: const TextStyle(fontWeight: FontWeight.bold)),
            if (all.isEmpty) Text(t('ابھی کوئی کلاس نہیں بنی۔', 'No class made yet.')),
            for (final l in all)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: on.contains(l),
                title: Text(l),
                onChanged: (v) => set(() => v == true ? on.add(l) : on.remove(l)),
              ),
            TextButton.icon(
              icon: const Icon(Icons.add),
              label: Text(t('نئی کلاس', 'New class')),
              onPressed: () async {
                final n = await askLabelName(d, '');
                if (n == null) return;
                await Store.I.addLabel(n);
                set(() {
                  if (!all.contains(n)) all.add(n);
                  on.add(n);
                });
              },
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t('محفوظ کریں', 'Save'))),
        ],
      ),
    ),
  );
  if (ok != true) return;
  try {
    await Store.I.setLabels(c, on.toList());
  } catch (e) {
    if (context.mounted) {
      toast(context, '$e'.contains('labels') ? t('server پر phase46-case-labels.sql چلانا باقی ہے', 'Run phase46-case-labels.sql on the server first') : '$e');
    }
  }
}

/// The official court list (Punjab case management: judge, designation, place), searched as you type.
Future<Map<String, dynamic>?> pickOfficialCourt(BuildContext context, String start) async {
  final all = await Store.I.officialCourts();
  if (!context.mounted) return null;
  if (all.isEmpty) {
    toast(context, t('سرکاری فہرست ابھی ایپ میں نہیں آئی', 'The official list is not in the app yet'));
    return null;
  }
  var q = start.trim().toLowerCase();
  final qc = TextEditingController(text: start.trim());
  return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final words = q.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
          final list = all
              .where((x) {
                final hay = '${x['label']} ${x['district']}';
                return words.every((w) => placeHit(hay, w));
              })
              .take(150)
              .toList();
          return AlertDialog(
            title: Text(t('عدالت چنیں', 'Choose court')),
            content: SizedBox(
              width: 520,
              height: 460,
              child: Column(children: [
                TextField(
                  controller: qc,
                  decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search), hintText: t('ضلع، جگہ یا جج کا نام', 'District, place or judge name')),
                  onChanged: (v) => set(() => q = v.trim().toLowerCase()),
                ),
                Expanded(
                  child: ListView(children: [
                    for (final x in list)
                      ListTile(dense: true, title: Text('${x['label']}'), subtitle: Text('${x['district']}'), onTap: () => Navigator.pop(ctx, x)),
                  ]),
                ),
              ]),
            ),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(t('واپس', 'Back')))],
          );
        },
      ),
    );
}
