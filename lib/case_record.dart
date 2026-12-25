import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import 'common.dart';
import 'identity.dart';
import 'local_files.dart';
import 'models.dart';
import 'scan.dart';
import 'share.dart';
import 'store.dart';

// Papers per hearing, the whole case file as one zip, and a printable PDF record of all hearings.
// Everything stays on the phone (storage policy): nothing here goes to our server.

/// Changes when papers are restored, so every hearing's list reloads.
final docsVersion = ValueNotifier<int>(0);

/// Papers attached to one hearing (by its date), with an attach button. Kept by date, so a refresh of the
/// hearings from the official site does not lose or move them.
class HearingDocs extends StatefulWidget {
  const HearingDocs({super.key, required this.caseId, required this.date, this.label = ''});
  final String caseId, date, label;
  @override
  State<HearingDocs> createState() => _HearingDocsState();
}

class _HearingDocsState extends State<HearingDocs> {
  List<Map<String, dynamic>> files = [];

  @override
  void initState() {
    super.initState();
    docsVersion.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    docsVersion.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final all = await LocalFiles.I.ofCase(widget.caseId);
    if (!mounted) return;
    setState(() => files = all.where((f) => f['hearing'] == widget.date).toList()
      ..sort((a, b) => '${a['created_at']}'.compareTo('${b['created_at']}')));
  }

  Future<void> _add() async {
    final scan = await showModalBottomSheet<bool>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              leading: const Icon(Icons.document_scanner_outlined),
              title: Text(t('کاغذ اسکین کریں', 'Scan a paper')),
              onTap: () => Navigator.pop(c, true)),
          ListTile(
              leading: const Icon(Icons.attach_file),
              title: Text(t('موبائل سے فائل چنیں (PDF یا تصویر)', 'Choose a file from the phone (PDF or picture)')),
              onTap: () => Navigator.pop(c, false)),
        ]),
      ),
    );
    if (scan == null) return;
    try {
      final d = scan ? await scanDocument() : await pickDocument();
      if (d == null || !mounted) return;
      final name = TextEditingController(text: d.name.isNotEmpty ? d.name : '${widget.label.isEmpty ? t('کاغذ', 'Paper') : widget.label} ${showDate(widget.date)}');
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(t('کاغذ کا نام', 'Name of the paper')),
          content: TextField(controller: name, autofocus: true),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('واپس', 'Back'))),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('محفوظ کریں', 'Save'))),
          ],
        ),
      );
      if (ok != true) return;
      await LocalFiles.I.add(widget.caseId, d.bytes, name.text.trim().isEmpty ? t('کاغذ', 'Paper') : name.text.trim(), d.ext,
          pages: d.pages, kind: d.kind, hearing: widget.date);
      _load();
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  Future<void> _menu(Map<String, dynamic> f) async {
    final what = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.open_in_new), title: Text(t('کھولیں', 'Open')), onTap: () => Navigator.pop(c, 'open')),
          ListTile(leading: const Icon(Icons.download), title: Text(t('ڈاؤن لوڈ یا بھیجیں', 'Download or send')), onTap: () => Navigator.pop(c, 'share')),
          ListTile(leading: const Icon(Icons.drive_file_rename_outline), title: Text(t('نام بدلیں', 'Rename')), onTap: () => Navigator.pop(c, 'rename')),
          ListTile(
              leading: Icon(Icons.delete_outline, color: Colors.red.shade700),
              title: Text(t('حذف کریں', 'Delete')),
              onTap: () => Navigator.pop(c, 'delete')),
        ]),
      ),
    );
    if (what == 'open') {
      await OpenFilex.open(await LocalFiles.I.pathOf(f));
    } else if (what == 'share') {
      if (!await confirmOwner(context, t('کاغذ بھیجنے کے لیے تصدیق کریں', 'Confirm to send the paper'))) return;
      final ext = '${f['file']}'.split('.').last.toLowerCase();
      final path = await LocalFiles.I.pathOf(f);
      if (!mounted) return;
      await saveOrSend(context, '${_safe('${f['name']}')}.$ext', await File(path).readAsBytes(),
          ext == 'pdf' ? 'application/pdf' : (ext == 'png' ? 'image/png' : 'image/jpeg'), path: path);
    } else if (what == 'rename') {
      final n = TextEditingController(text: '${f['name']}');
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(t('نیا نام', 'New name')),
          content: TextField(controller: n, autofocus: true),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('واپس', 'Back'))),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('محفوظ کریں', 'Save'))),
          ],
        ),
      );
      if (ok == true && n.text.trim().isNotEmpty) {
        await LocalFiles.I.rename(f['id'], n.text.trim());
        _load();
      }
    } else if (what == 'delete') {
      if (!await confirmOwner(context, t('کاغذ حذف کرنے کے لیے تصدیق کریں', 'Confirm to delete the paper'))) return;
      await LocalFiles.I.delete(f);
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!LocalFiles.supported) return const SizedBox.shrink();
    return Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
      for (final f in files)
        ActionChip(
          avatar: Icon('${f['file']}'.endsWith('.pdf') ? Icons.picture_as_pdf : Icons.image, size: 18),
          label: Text('${f['name']}', overflow: TextOverflow.ellipsis),
          onPressed: () => _menu(f),
        ),
      TextButton.icon(onPressed: _add, icon: const Icon(Icons.attach_file, size: 18), label: Text(t('کاغذ لگائیں', 'Attach paper'))),
    ]);
  }
}

String _safe(String s) => s.replaceAll(RegExp(r'[\\/:*?"<>|\n\r\t]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

String _dmy(String ymd) {
  final p = ymd.split('-');
  return p.length == 3 ? '${p[2]}-${p[1]}-${p[0]}' : ymd;
}

String _caseName(CaseRec c) => c.title.isNotEmpty ? c.title : (c.caseNo.isNotEmpty ? c.caseNo : t('مقدمہ', 'Case'));

Future<pw.Font> _font(String name) async => pw.Font.ttf(await rootBundle.load('assets/fonts/$name'));

bool _rtl(String s) => RegExp(r'[\u0600-\u06FF]').hasMatch(s);

/// The PDF record: case details on top, then every hearing in order (oldest first), with the papers attached to each.
Future<Uint8List> casePdf(CaseRec c, {bool withClients = false}) async {
  final base = await _font('NotoSans-Regular.ttf'), bold = await _font('NotoSans-Bold.ttf');
  final ur = await _font('NotoNaskhArabic-Regular.ttf'), urBold = await _font('NotoNaskhArabic-Bold.ttf');
  var files = <Map<String, dynamic>>[];
  try {
    if (LocalFiles.supported) files = await LocalFiles.I.ofCase(c.id);
  } catch (_) {}
  final doc = pw.Document(theme: pw.ThemeData.withFont(base: base, bold: bold, fontFallback: [ur, urBold]));
  // Urdu shapes only when the Urdu font is the text's own font (not a fallback)
  pw.Widget tx(String s, {bool b = false, double size = 10}) => _rtl(s)
      ? pw.Text(s,
          textDirection: pw.TextDirection.rtl,
          style: pw.TextStyle(fontSize: size, font: b ? urBold : ur, fontFallback: [b ? bold : base]))
      : pw.Text(s, style: pw.TextStyle(fontSize: size, fontWeight: b ? pw.FontWeight.bold : pw.FontWeight.normal));
  final hearings = [...c.history]..sort((a, b) => a.date.compareTo(b.date));
  final info = <(String, String)>[
    (t('کیس نمبر', 'Case No.'), [c.caseCategory, c.caseNo, c.caseYear].where((x) => x.isNotEmpty).join(' / ')),
    (t('فریقین', 'Parties'), [c.partyA, c.partyB].where((x) => x.isNotEmpty).join(t(' بنام ', ' vs '))),
    (t('عدالت', 'Court'), courtText(c)),
    (t('دائری کی تاریخ', 'Instituted'), c.institutionDate.isEmpty ? '' : _dmy(c.institutionDate)),
    (t('حالت', 'Status'), statusText(c.status)),
    (t('مرحلہ', 'Stage'), c.stage),
    (t('اگلی پیشی', 'Next hearing'), c.next.isEmpty ? '' : _dmy(c.next)),
    if (c.lawyerLine.isNotEmpty) (t('وکیل', 'Lawyer'), c.lawyerLine),
    if (withClients) (t('کلائنٹ', 'Client'), c.allClients.map((k) => [k.name, k.phone].where((x) => x.isNotEmpty).join(' ')).join(', ')),
    if (c.firNo.isNotEmpty) ('FIR', [c.firNo, c.firYear, c.policeStation].where((x) => x.isNotEmpty).join(' / ')),
  ].where((e) => e.$2.isNotEmpty).toList();
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(28),
    footer: (ctx) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text('${ctx.pageNumber} / ${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600))),
    build: (ctx) => [
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          tx(_caseName(c), b: true, size: 16),
          pw.SizedBox(height: 4),
          tx('${t('کیس کا ریکارڈ', 'Case record')}  ·  ${_dmy(today())}', size: 9),
        ])),
        pw.Column(children: [
          pw.BarcodeWidget(barcode: pw.Barcode.qrCode(), data: myCaseLink(c.id), width: 64, height: 64),
          pw.SizedBox(width: 110, child: tx(t('ایپ میں وکیل کے اپنے اکاؤنٹ سے اسکین کریں', "Scan in the app, in the lawyer's own account"), size: 7)),
        ]),
      ]),
      pw.SizedBox(height: 10),
      pw.Table(columnWidths: {0: const pw.FixedColumnWidth(95), 1: const pw.FlexColumnWidth()}, children: [
        for (final (k, v) in info)
          pw.TableRow(children: [
            pw.Padding(padding: const pw.EdgeInsets.all(2), child: tx(k, b: true)),
            pw.Padding(padding: const pw.EdgeInsets.all(2), child: tx(v)),
          ]),
      ]),
      pw.SizedBox(height: 14),
      tx('${t('پیشیوں کا ریکارڈ', 'Hearings')} (${hearings.length})', b: true, size: 12),
      pw.SizedBox(height: 6),
      pw.Table(
        border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
        columnWidths: {
          0: const pw.FixedColumnWidth(22), 1: const pw.FixedColumnWidth(62), 2: const pw.FlexColumnWidth(2),
          3: const pw.FlexColumnWidth(3), 4: const pw.FixedColumnWidth(62), 5: const pw.FlexColumnWidth(2),
        },
        children: [
          pw.TableRow(decoration: const pw.BoxDecoration(color: PdfColors.grey200), children: [
            for (final h in ['#', t('تاریخ', 'Date'), t('مرحلہ', 'Stage'), t('کاروائی / جج', 'Proceedings / judge'), t('اگلی تاریخ', 'Next date'), t('کاغذات', 'Papers')])
              pw.Padding(padding: const pw.EdgeInsets.all(3), child: tx(h, b: true, size: 9)),
          ]),
          for (var i = 0; i < hearings.length; i++)
            pw.TableRow(children: [
              for (final cell in [
                '${i + 1}',
                _dmy(hearings[i].date),
                hearings[i].stage,
                [hearings[i].proceedings, hearings[i].judge].where((x) => x.isNotEmpty).join('\n'),
                hearings[i].next.isEmpty ? '' : _dmy(hearings[i].next),
                files.where((f) => f['hearing'] == hearings[i].date).map((f) => '${f['name']}').join('\n'),
              ])
                pw.Padding(padding: const pw.EdgeInsets.all(3), child: tx(cell, size: 9)),
            ]),
        ],
      ),
    ],
  ));
  return doc.save();
}

/// Opens the phone's print screen (it can also save as PDF).
Future<void> printCaseRecord(CaseRec c, {bool withClients = false}) async {
  final bytes = await casePdf(c, withClients: withClients);
  await Printing.layoutPdf(name: _safe('${_caseName(c)} record'), onLayout: (_) async => bytes);
}

/// Shares the PDF record (mail, WhatsApp, Bluetooth, Zapya, Drive ...).
Future<void> shareCaseRecord(BuildContext context, CaseRec c) async {
  if (!await confirmOwner(context, t('کیس ریکارڈ بھیجنے کے لیے تصدیق کریں', 'Confirm to send the case record'))) return;
  if (!context.mounted) return;
  final withClients = await askClientDetails(context, c);
  if (withClients == null) return;
  final bytes = await casePdf(c, withClients: withClients);
  final dir = await getTemporaryDirectory();
  final f = File('${dir.path}/${_safe(_caseName(c))} - ${t('ریکارڈ', 'record')}.pdf');
  await f.writeAsBytes(bytes, flush: true);
  if (!context.mounted) return;
  await saveOrSend(context, f.path.split('/').last, bytes, 'application/pdf', path: f.path);
}

/// One zip of the whole case: the PDF record, then a folder per hearing (in order) with its papers, then other papers.
Future<File> caseZip(CaseRec c, {bool withClients = false}) async {
  final a = Archive();
  a.add(ArchiveFile.bytes('00 ${t('کیس کا ریکارڈ', 'Case record')}.pdf', await casePdf(c, withClients: withClients)));
  final files = await LocalFiles.I.ofCase(c.id);
  final hearings = [...c.history]..sort((a, b) => a.date.compareTo(b.date));
  final dates = [for (final h in hearings) h.date];
  // papers tied to a date that is not (yet) in the hearings, such as the next date, get their own folder too
  for (final f in files) {
    final d = '${f['hearing'] ?? ''}';
    if (d.isNotEmpty && !dates.contains(d)) dates.add(d);
  }
  dates.sort();
  final used = <String>{};
  final manifest = <Map<String, dynamic>>[];
  Future<void> put(String folder, Map<String, dynamic> f) async {
    final file = File(await LocalFiles.I.pathOf(f));
    if (!await file.exists()) return;
    final ext = '${f['file']}'.split('.').last;
    var name = '$folder/${_safe('${f['name']}')}.$ext';
    for (var n = 2; used.contains(name); n++) {
      name = '$folder/${_safe('${f['name']}')} ($n).$ext';
    }
    used.add(name);
    a.add(ArchiveFile.bytes(name, await file.readAsBytes()));
    manifest.add({'path': name, 'name': f['name'], 'hearing': f['hearing'] ?? '', 'kind': f['kind'] ?? '', 'pages': f['pages'] ?? 0});
  }

  for (var i = 0; i < dates.length; i++) {
    final h = hearings.where((x) => x.date == dates[i]).firstOrNull;
    final folder = _safe('${(i + 1).toString().padLeft(2, '0')} ${_dmy(dates[i])} ${h?.stage ?? ''}');
    for (final f in files.where((f) => f['hearing'] == dates[i])) {
      await put(folder, f);
    }
  }
  for (final f in files.where((f) => '${f['hearing'] ?? ''}'.isEmpty)) {
    await put(t('دیگر کاغذات', 'Other papers'), f);
  }
  // a list of the papers, so the app can put each one back under its hearing (see restoreFromZip)
  a.add(ArchiveFile.string('case-diary.json', jsonEncode({'app': 'case-diary', 'case_id': c.id, 'files': manifest})));
  final bytes = ZipEncoder().encodeBytes(a);
  final dir = await getApplicationDocumentsDirectory();
  final out = Directory('${dir.path}/case_zips');
  await out.create(recursive: true);
  final f = File('${out.path}/${_safe(_caseName(c))} ${c.caseNo.isEmpty ? '' : '${_safe(c.caseNo)} '}${today()}.zip');
  await f.writeAsBytes(bytes, flush: true);
  await Store.I.prefs.setString('zipmade_${c.id}', DateTime.now().toIso8601String());
  return f;
}

/// Makes the zip and opens the share menu (save to Files or Drive, mail, Bluetooth, Zapya, WhatsApp ...).
Future<void> shareCaseZip(BuildContext context, CaseRec c) async {
  if (!await confirmOwner(context, t('کیس فائل بنانے اور بھیجنے کے لیے تصدیق کریں', 'Confirm to make and send the case file'))) return;
  if (!context.mounted) return;
  final withClients = await askClientDetails(context, c);
  if (withClients == null || !context.mounted) return;
  toast(context, t('فائل بن رہی ہے…', 'Making the file…'));
  try {
    final f = await caseZip(c, withClients: withClients);
    if (!context.mounted) return;
    await saveOrSend(context, f.path.split('/').last, await f.readAsBytes(), 'application/zip', path: f.path);
  } catch (e) {
    if (context.mounted) toast(context, '$e');
  }
}

/// True when the case has papers on the phone but no zip was made after the last paper was added.
Future<bool> needsZipBeforeDelete(CaseRec c) async {
  if (!LocalFiles.supported) return false;
  final files = await LocalFiles.I.ofCase(c.id);
  if (files.isEmpty) return false;
  final made = Store.I.prefs.getString('zipmade_${c.id}') ?? '';
  return files.any((f) => '${f['created_at']}'.compareTo(made) > 0);
}

/// The three buttons on a case page.
class CaseRecordButtons extends StatelessWidget {
  const CaseRecordButtons({super.key, required this.c});
  final CaseRec c;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          if (LocalFiles.supported)
            FilledButton.tonalIcon(
                onPressed: () => shareCaseZip(context, c),
                icon: const Icon(Icons.folder_zip_outlined),
                label: Text(t('مکمل فائل ZIP', 'Full file ZIP'))),
          FilledButton.tonalIcon(
              onPressed: () async {
                try {
                  await shareCaseRecord(context, c);
                } catch (e) {
                  if (context.mounted) toast(context, '$e');
                }
              },
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: Text(t('مکمل کیس ریکارڈ PDF', 'Full case record PDF'))),
          OutlinedButton.icon(
              onPressed: () async {
                if (!await confirmOwner(context, t('کیس ریکارڈ پرنٹ کرنے کے لیے تصدیق کریں', 'Confirm to print the case record'))) return;
                if (!context.mounted) return;
                final withClients = await askClientDetails(context, c);
                if (withClients == null) return;
                try {
                  await printCaseRecord(c, withClients: withClients);
                } catch (e) {
                  if (context.mounted) toast(context, '$e');
                }
              },
              icon: const Icon(Icons.print_outlined),
              label: Text(t('پرنٹ', 'Print'))),
          if (LocalFiles.supported)
            OutlinedButton.icon(
                onPressed: () => restoreFromZip(context, c, () => docsVersion.value++),
                icon: const Icon(Icons.unarchive_outlined),
                label: Text(t('ZIP سے کاغذات واپس لائیں', 'Restore papers from ZIP'))),
        ]),
      );
}


/// Asks: save in the phone (a folder the person picks, such as Downloads) or send (mail, Bluetooth, Zapya, WhatsApp ...).
Future<void> saveOrSend(BuildContext context, String fileName, Uint8List bytes, String mime, {String? path}) async {
  final what = await showModalBottomSheet<String>(
    context: context,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(title: Text(fileName, style: const TextStyle(fontWeight: FontWeight.bold))),
        ListTile(
            leading: const Icon(Icons.download),
            title: Text(t('موبائل میں محفوظ کریں (ڈاؤن لوڈ)', 'Save in the phone (download)')),
            onTap: () => Navigator.pop(c, 'save')),
        ListTile(
            leading: const Icon(Icons.share),
            title: Text(t('بھیجیں: ای میل، بلوٹوتھ، Zapya، WhatsApp وغیرہ', 'Send: email, Bluetooth, Zapya, WhatsApp ...')),
            onTap: () => Navigator.pop(c, 'send')),
      ]),
    ),
  );
  try {
    if (what == 'save') {
      final r = await FilePicker.saveFile(fileName: fileName, bytes: bytes, mimeType: mime);
      if (r != null && context.mounted) toast(context, t('موبائل میں محفوظ ہو گئی', 'Saved in the phone'));
    } else if (what == 'send') {
      final x = path != null ? XFile(path, mimeType: mime, name: fileName) : XFile.fromData(bytes, mimeType: mime, name: fileName);
      await SharePlus.instance.share(ShareParams(files: [x]));
    }
  } catch (e) {
    if (context.mounted) toast(context, '$e');
  }
}

/// Puts the papers of a saved case ZIP back on the phone, each under its hearing (a lost or new phone).
Future<void> restoreFromZip(BuildContext context, CaseRec c, VoidCallback done) async {
  try {
    final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['zip']);
    if (r.isEmpty) return;
    final arc = ZipDecoder().decodeBytes(await r.first.readAsBytes());
    final man = arc.findFile('case-diary.json');
    var list = <Map<String, dynamic>>[];
    var fromCase = '';
    if (man != null) {
      final j = jsonDecode(utf8.decode(man.content)) as Map;
      fromCase = '${j['case_id'] ?? ''}';
      list = [for (final e in (j['files'] as List? ?? [])) Map<String, dynamic>.from(e as Map)];
    } else {
      // an older ZIP: the folder name starts with the number and the date (dd-mm-yyyy)
      for (final f in arc.files) {
        if (!f.isFile || !f.name.contains('/')) continue;
        final m = RegExp(r'(\d{2})-(\d{2})-(\d{4})').firstMatch(f.name.split('/').first);
        final file = f.name.split('/').last;
        list.add({'path': f.name, 'name': file.contains('.') ? file.substring(0, file.lastIndexOf('.')) : file,
          'hearing': m == null ? '' : '${m[3]}-${m[2]}-${m[1]}'});
      }
    }
    if (!context.mounted) return;
    if (fromCase.isNotEmpty && fromCase != c.id) {
      final go = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          content: Text(t('یہ ZIP کسی اور کیس کی لگتی ہے۔ پھر بھی اس کے کاغذات اس کیس میں ڈالیں؟', 'This ZIP seems to be from another case. Put its papers into this case anyway?')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('نہیں', 'No'))),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t('ہاں', 'Yes'))),
          ],
        ),
      );
      if (go != true) return;
    }
    final have = await LocalFiles.I.ofCase(c.id);
    var added = 0;
    for (final e in list) {
      final f = arc.findFile('${e['path']}');
      if (f == null || !f.isFile) continue;
      final name = '${e['name'] ?? 'Paper'}', hearing = '${e['hearing'] ?? ''}';
      if (have.any((x) => x['name'] == name && '${x['hearing'] ?? ''}' == hearing)) continue; // already there
      final ext = f.name.contains('.') ? f.name.split('.').last.toLowerCase() : 'pdf';
      await LocalFiles.I.add(c.id, Uint8List.fromList(f.content), name, ext,
          pages: (e['pages'] as num?)?.toInt() ?? 0, kind: '${e['kind'] ?? 'upload'}', hearing: hearing);
      added++;
    }
    done();
    if (context.mounted) toast(context, t('$added کاغذات واپس آ گئے', '$added papers restored'));
  } catch (e) {
    if (context.mounted) toast(context, '$e');
  }
}


/// A public user's own case as a record, for the same papers, ZIP, PDF and print.
CaseRec followAsCase(Follow f) => CaseRec(
      id: f.id, lawyerId: '', title: f.title, caseNo: f.shownNo, caseYear: f.caseYear, caseCategory: f.caseNature,
      courtType: f.courtType, province: f.province, district: f.district, courtName: f.courtName, next: f.next, stage: f.stage,
      history: f.history,
    )..lawyerLine = [f.lawyerName, f.lawyerPhone].where((x) => x.isNotEmpty).join(' ');


/// Asks whether the clients' names and numbers go into the file. Starts with "no", since these files get shared.
/// null = cancelled. A case without clients is not asked.
Future<bool?> askClientDetails(BuildContext context, CaseRec c) async {
  if (c.allClients.isEmpty) return false;
  var withClients = false;
  return showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, set) => AlertDialog(
        title: Text(t('فائل میں کیا شامل ہو؟', 'What goes into the file?')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          RadioListTile<bool>(
            contentPadding: EdgeInsets.zero,
            value: false,
            groupValue: withClients,
            onChanged: (v) => set(() => withClients = v!),
            title: Text(t('صرف کیس ریکارڈ اور کاغذات', 'Only the case record and papers')),
          ),
          RadioListTile<bool>(
            contentPadding: EdgeInsets.zero,
            value: true,
            groupValue: withClients,
            onChanged: (v) => set(() => withClients = v!),
            title: Text(t('کلائنٹ کا نام اور نمبر بھی', "Also the clients' names and numbers")),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(d, withClients), child: Text(t('آگے', 'Next'))),
        ],
      ),
    ),
  );
}
