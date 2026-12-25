import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';

import 'common.dart';
import 'local_files.dart';
import 'share.dart';
import 'store.dart';

/// A scanned or picked document, ready to upload.
class DocOut {
  DocOut(this.bytes, this.ext, this.pages, this.kind, this.name);
  final Uint8List bytes;
  final String ext;
  final int pages;
  final String kind;
  final String name;
}

const _maxBytes = 20 * 1024 * 1024;

/// Opens the phone's document scanner: it finds the paper's edges, straightens and crops each page,
/// and returns one PDF. On the web (no scanner there) it falls back to choosing a file.
Future<DocOut?> scanDocument() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return pickDocument();
  final scanner = DocumentScanner(
    options: DocumentScannerOptions(
      documentFormats: const {DocumentFormat.pdf},
      mode: ScannerMode.full,
      pageLimit: 30,
      isGalleryImport: true,
    ),
  );
  try {
    final r = await scanner.scanDocument();
    final pdf = r.pdf;
    if (pdf == null) return null;
    final bytes = await XFile(pdf.uri).readAsBytes();
    return DocOut(bytes, 'pdf', pdf.pageCount, 'scan', '');
  } on PlatformException catch (e) {
    // the person closed the scanner without saving
    if ('${e.code} ${e.message}'.toLowerCase().contains('cancel')) return null;
    rethrow;
  } finally {
    await scanner.close();
  }
}

/// Chooses a PDF or picture that is already on the phone or computer.
Future<DocOut?> pickDocument() async {
  final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png']);
  if (r.isEmpty) return null;
  final f = r.first;
  final ext = f.name.contains('.') ? f.name.split('.').last.toLowerCase() : 'pdf';
  final name = f.name.contains('.') ? f.name.substring(0, f.name.lastIndexOf('.')) : f.name;
  return DocOut(await f.readAsBytes(), ext == 'jpeg' ? 'jpg' : ext, 0, 'upload', name);
}

String sizeText(num bytes) =>
    bytes >= 1024 * 1024 ? '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB' : '${(bytes / 1024).ceil()} KB';

/// The documents part of a case page: scan, attach, open, rename and delete. Only the case's own lawyer sees it.
class CaseFiles extends StatefulWidget {
  const CaseFiles({super.key, required this.caseId});
  final String caseId;
  @override
  State<CaseFiles> createState() => _CaseFilesState();
}

class _CaseFilesState extends State<CaseFiles> {
  late Future<List<Map<String, dynamic>>> rows = _load();
  bool busy = false;

  /// Files on this phone first, then older files that were kept on the server.
  Future<List<Map<String, dynamic>>> _load() async {
    final local = LocalFiles.supported ? await LocalFiles.I.ofCase(widget.caseId) : <Map<String, dynamic>>[];
    List<Map<String, dynamic>> server = [];
    try {
      server = await Store.I.caseFiles(widget.caseId);
    } catch (_) {
      if (!LocalFiles.supported) rethrow;
    }
    return [...local, ...server];
  }

  void reload() => setState(() => rows = _load());

  Future<void> add(bool scan) async {
    setState(() => busy = true);
    try {
      final d = scan ? await scanDocument() : await pickDocument();
      if (d == null || !mounted) return;
      if (d.bytes.length > _maxBytes) {
        return toast(context, t('فائل 20 MB سے چھوٹی ہو', 'The file must be under 20 MB'));
      }
      if (LocalFiles.supported) {
        if (!mounted) return;
        final name = await _askName(d.name.isNotEmpty ? d.name : '${t('اسکین', 'Scan')} ${showDate(today())}');
        if (name == null) return;
        await LocalFiles.I.add(widget.caseId, d.bytes, name, d.ext, pages: d.pages, kind: d.kind);
        if (mounted) toast(context, t('فائل آپ کے موبائل میں محفوظ ہو گئی', 'File saved on your phone'));
        reload();
        return;
      }
      final q = await Store.I.fileQuota();
      if ((q['used'] as num) + d.bytes.length > (q['cap'] as num)) {
        if (mounted) {
          toast(context,
              t('آپ کی فائلوں کی جگہ بھر گئی ہے (${sizeText(q['cap'])})۔ پرانی فائلیں حذف کریں۔', 'Your file space is full (${sizeText(q['cap'])}). Delete old files.'));
        }
        return;
      }
      if (!mounted) return;
      final name = await _askName(d.name.isNotEmpty ? d.name : '${t('اسکین', 'Scan')} ${showDate(today())}');
      if (name == null) return;
      await Store.I.uploadCaseFile(widget.caseId, d.bytes, name, d.ext, pages: d.pages, kind: d.kind);
      if (mounted) toast(context, t('فائل محفوظ ہو گئی', 'File saved'));
      reload();
    } catch (e) {
      if (mounted) {
        toast(
            context,
            '$e'.contains('case_files') || '$e'.contains('Bucket not found') || '$e'.contains('file_quota')
                ? t('server پر phase10-files.sql چلانا باقی ہے', 'Run phase10-files.sql on the server first')
                : '${t('فائل محفوظ نہیں ہو سکی', 'Could not save the file')}\n$e');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<String?> _askName(String initial) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(t('فائل کا نام', 'File name')),
        content: TextField(controller: c, autofocus: true, decoration: InputDecoration(hintText: t('مثلاً حکم نامہ، FIR، بیان', 'e.g. Order, FIR, statement'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: Text(t('واپس', 'Back'))),
          FilledButton(
              onPressed: () => Navigator.pop(d, c.text.trim().isEmpty ? initial : c.text.trim()), child: Text(t('محفوظ کریں', 'Save'))),
        ],
      ),
    );
  }

  Future<void> open(Map<String, dynamic> f) async {
    try {
      if (f['local'] == true) {
        final r = await OpenFilex.open(await LocalFiles.I.pathOf(f));
        if (r.type != ResultType.done && mounted) toast(context, t('اس فائل کو کھولنے والی ایپ نہیں ملی', 'No app found to open this file'));
        return;
      }
      await openUri(await Store.I.caseFileUrl(f['path']));
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  /// Sends the file onward (WhatsApp, email, Drive ...) through the phone's share menu.
  Future<void> send(Map<String, dynamic> f) async {
    try {
      final ext = '${f['path']}'.split('.').last.toLowerCase();
      final mime = ext == 'pdf' ? 'application/pdf' : (ext == 'png' ? 'image/png' : 'image/jpeg');
      final XFile x;
      if (f['local'] == true) {
        x = XFile(await LocalFiles.I.pathOf(f), mimeType: mime, name: '${f['name']}.$ext');
      } else {
        final bytes = await Store.I.downloadCaseFile(f['path']);
        x = XFile.fromData(bytes, mimeType: mime, name: '${f['name']}.$ext');
      }
      await SharePlus.instance.share(ShareParams(files: [x], text: '${f['name']}'));
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  Future<void> menu(Map<String, dynamic> f, String action) async {
    if (action == 'send') return send(f);
    if (action == 'rename') {
      final n = await _askName(f['name']);
      if (n == null || n == f['name']) return;
      if (f['local'] == true) {
        await LocalFiles.I.rename(f['id'], n);
      } else {
        await Store.I.renameCaseFile(f['id'], n);
      }
      return reload();
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('فائل حذف کریں؟', 'Delete file?')),
        content: Text(t('"${f['name']}" ہمیشہ کے لیے مٹ جائے گی، واپس نہیں آئے گی۔', '"${f['name']}" will be deleted for good.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('واپس', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('حذف کریں', 'Delete'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      if (f['local'] == true) {
        await LocalFiles.I.delete(f);
      } else {
        await Store.I.deleteCaseFile(f);
      }
      reload();
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: rows,
      builder: (context, snap) {
        final list = snap.data ?? [];
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 6),
            child: Text('${t('دستاویزات', 'Documents')} (${list.length})', style: const TextStyle(fontWeight: FontWeight.bold, color: brand)),
          ),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.tonalIcon(
              onPressed: busy ? null : () => add(true),
              icon: const Icon(Icons.document_scanner_outlined),
              label: Text(t('کاغذ اسکین کریں', 'Scan paper')),
            ),
            OutlinedButton.icon(
              onPressed: busy ? null : () => add(false),
              icon: const Icon(Icons.attach_file),
              label: Text(t('فائل لگائیں', 'Attach file')),
            ),
            if (busy) const Padding(padding: EdgeInsets.all(8), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
          ]),
          if (LocalFiles.supported)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                  t('نئی فائلیں آپ کے اپنے موبائل میں رہتی ہیں، سوائے ان کاغذات کے جو آپ خود ٹیم کو دکھانا چنیں۔ موبائل بدلنے سے پہلے سیٹنگ سے Google Drive پر backup لیں۔',
                      'New files stay on your own phone, except papers you choose to share with the team. Back them up to Google Drive from settings before changing phones.'),
                  style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
            ),
          if (snap.hasError)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(t('server پر phase10-files.sql چلانا باقی ہے', 'Run phase10-files.sql on the server first'),
                  style: TextStyle(color: Colors.grey.shade700)),
            ),
          for (final f in list)
            Card(
              child: ListTile(
                leading: Icon(f['path'].toString().endsWith('.pdf') ? Icons.picture_as_pdf : Icons.image_outlined, color: Colors.red.shade700),
                title: Text(f['name'] ?? ''),
                subtitle: Text([
                  showDate('${f['created_at']}'.split('T').first),
                  if ((f['pages'] ?? 0) > 0) '${f['pages']} ${t('صفحات', 'pages')}',
                  sizeText(f['size'] ?? 0),
                  if (f['local'] == true) t('موبائل میں', 'on phone') else t('سرور پر', 'on server'),
                ].join('  ·  ')),
                onTap: () => open(f),
                trailing: PopupMenuButton<String>(
                  onSelected: (a) => menu(f, a),
                  itemBuilder: (_) => [
                    PopupMenuItem(value: 'send', child: Text(t('آگے بھیجیں (WhatsApp وغیرہ)', 'Send (WhatsApp etc.)'))),
                    PopupMenuItem(value: 'rename', child: Text(t('نام بدلیں', 'Rename'))),
                    PopupMenuItem(value: 'delete', child: Text(t('حذف کریں', 'Delete'))),
                  ],
                ),
              ),
            ),
        ]);
      },
    );
  }
}

/// Camera page that reads QR codes and barcodes. Lawyer and case codes come in the next part; for now it shows what it read.
class QrScanPage extends StatefulWidget {
  const QrScanPage({super.key});
  @override
  State<QrScanPage> createState() => _QrScanPageState();
}

class _QrScanPageState extends State<QrScanPage> {
  final controller = MobileScannerController(detectionSpeed: DetectionSpeed.noDuplicates);
  bool showing = false;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> found(BarcodeCapture cap) async {
    final code = cap.barcodes.firstOrNull;
    final text = code?.rawValue ?? '';
    if (text.isEmpty || showing) return;
    showing = true;
    final share = parseShareCode(text);
    if (share != null) {
      await controller.stop();
      if (!mounted) return;
      await handleShareCode(context, share.$1, share.$2);
      if (mounted) Navigator.pop(context);
      return;
    }
    final isLink = text.startsWith('http://') || text.startsWith('https://');
    await showModalBottomSheet(
      context: context,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(t('کوڈ میں یہ لکھا ہے', 'The code says'), style: Theme.of(c).textTheme.titleSmall),
            const SizedBox(height: 8),
            SelectableText(text, textDirection: TextDirection.ltr),
            const SizedBox(height: 16),
            Wrap(spacing: 8, children: [
              if (isLink)
                FilledButton.icon(onPressed: () => openUri(text), icon: const Icon(Icons.open_in_new), label: Text(t('کھولیں', 'Open'))),
              OutlinedButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: text));
                  toast(c, t('کاپی ہو گیا', 'Copied'));
                },
                icon: const Icon(Icons.copy),
                label: Text(t('کاپی', 'Copy')),
              ),
            ]),
          ]),
        ),
      ),
    );
    showing = false;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('QR / barcode اسکین', 'Scan QR / barcode')), actions: [
        IconButton(tooltip: t('ٹارچ', 'Torch'), icon: const Icon(Icons.flashlight_on_outlined), onPressed: () => controller.toggleTorch()),
      ]),
      body: Stack(children: [
        MobileScanner(
          controller: controller,
          onDetect: found,
          errorBuilder: (context, error) => Empty(t('کیمرہ نہیں کھل سکا۔ کیمرے کی اجازت دیں۔', 'Could not open the camera. Allow camera access.')),
        ),
        Center(
          child: Container(
            width: 240,
            height: 240,
            decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 3), borderRadius: BorderRadius.circular(16)),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: 24,
          child: Text(t('کوڈ کو چوکور خانے کے اندر رکھیں', 'Hold the code inside the square'),
              textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 16, shadows: [Shadow(blurRadius: 4)])),
        ),
      ]),
    );
  }
}
