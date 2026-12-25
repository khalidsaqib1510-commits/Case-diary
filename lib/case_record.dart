import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import 'common.dart';
import 'local_files.dart';
import 'models.dart';
import 'scan.dart';
import 'store.dart';

// Papers per hearing, the whole case file as one zip, and a printable PDF record of all hearings.
// Everything stays on the phone (storage policy): nothing here goes to our server.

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
    _load();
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
          ListTile(leading: const Icon(Icons.share), title: Text(t('بھیجیں', 'Send')), onTap: () => Navigator.pop(c, 'share')),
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
      final ext = '${f['file']}'.split('.').last;
      await SharePlus.instance.share(ShareParams(files: [XFile(await LocalFiles.I.pathOf(f), name: '${f['name']}.$ext')]));
    } else if (what == 'delete') {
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
Future<Uint8List> casePdf(CaseRec c) async {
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
    (t('کلائنٹ', 'Client'), c.allClients.map((k) => [k.name, k.phone].where((x) => x.isNotEmpty).join(' ')).join(', ')),
    if (c.firNo.isNotEmpty) ('FIR', [c.firNo, c.firYear, c.policeStation].where((x) => x.isNotEmpty).join(' / ')),
  ].where((e) => e.$2.isNotEmpty).toList();
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(28),
    footer: (ctx) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text('${ctx.pageNumber} / ${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600))),
    build: (ctx) => [
      tx(_caseName(c), b: true, size: 16),
      pw.SizedBox(height: 4),
      tx('${t('کیس کا ریکارڈ', 'Case record')}  ·  ${_dmy(today())}', size: 9),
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
Future<void> printCaseRecord(CaseRec c) async {
  final bytes = await casePdf(c);
  await Printing.layoutPdf(name: _safe('${_caseName(c)} record'), onLayout: (_) async => bytes);
}

/// Shares the PDF record (mail, WhatsApp, Bluetooth, Zapya, Drive ...).
Future<void> shareCaseRecord(CaseRec c) async {
  final bytes = await casePdf(c);
  final dir = await getTemporaryDirectory();
  final f = File('${dir.path}/${_safe(_caseName(c))} - ${t('ریکارڈ', 'record')}.pdf');
  await f.writeAsBytes(bytes, flush: true);
  await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: 'application/pdf')], text: _caseName(c)));
}

/// One zip of the whole case: the PDF record, then a folder per hearing (in order) with its papers, then other papers.
Future<File> caseZip(CaseRec c) async {
  final a = Archive();
  a.add(ArchiveFile.bytes('00 ${t('کیس کا ریکارڈ', 'Case record')}.pdf', await casePdf(c)));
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
  toast(context, t('فائل بن رہی ہے…', 'Making the file…'));
  try {
    final f = await caseZip(c);
    await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: 'application/zip')], text: _caseName(c)));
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
                  await shareCaseRecord(c);
                } catch (e) {
                  if (context.mounted) toast(context, '$e');
                }
              },
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: Text(t('مکمل کیس ریکارڈ PDF', 'Full case record PDF'))),
          OutlinedButton.icon(
              onPressed: () async {
                try {
                  await printCaseRecord(c);
                } catch (e) {
                  if (context.mounted) toast(context, '$e');
                }
              },
              icon: const Icon(Icons.print_outlined),
              label: Text(t('پرنٹ', 'Print'))),
        ]),
      );
}
