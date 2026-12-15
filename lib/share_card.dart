import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import 'common.dart';
import 'models.dart';
import 'community.dart';
import 'share.dart';
import 'store.dart';

/// A picture card a lawyer shares on Facebook, TikTok or WhatsApp: their photo, name, bar, fields,
/// optionally a post, and a QR code + link that bring people back to the lawyer's page in the app.
/// The card itself lives on the other platform's server; only the link points to us.
class ShareCardPage extends StatefulWidget {
  const ShareCardPage({super.key, this.postTitle = '', this.postBody = '', this.postId = ''});
  final String postTitle, postBody, postId;
  @override
  State<ShareCardPage> createState() => _ShareCardPageState();
}

class _ShareCardPageState extends State<ShareCardPage> {
  final boundary = GlobalKey();
  Map<String, dynamic>? profile;
  String code = '';
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final p = await Store.I.myPublicProfile();
      final c = await Store.I.myShareCode();
      if (!mounted) return;
      setState(() {
        profile = p;
        code = c;
      });
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  /// Where the card leads: the open web page when the lawyer allowed it, else the app link.
  bool get lawyer => Store.I.me?.role == Role.lawyer;

  String get link {
    final id = Store.I.currentId ?? '';
    if (!lawyer) return webBase;
    if (profile?['web_listed'] == true && profile?['listed'] != false) return lawyerWebPage(id);
    return lawyerLink(code);
  }

  Future<void> share() async {
    setState(() => busy = true);
    final text = [
      if (widget.postTitle.isNotEmpty) widget.postTitle,
      lawyer
          ? t('مجھ سے کیس ڈائری ایپ میں رابطہ کریں', 'Connect with me in the Case Diary app')
          : t('مقدمات کی تاریخیں اور وکیل، سب کیس ڈائری ایپ میں', 'Hearing dates and lawyers, all in the Case Diary app'),
      link,
    ].join('\n');
    try {
      final ro = boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await ro.toImage(pixelRatio: 2.5);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      final bytes = data!.buffer.asUint8List();
      await SharePlus.instance.share(ShareParams(
        files: [XFile.fromData(bytes, mimeType: 'image/png', name: 'case-diary-card.png')],
        fileNameOverrides: ['case-diary-card.png'],
        text: text,
      ));
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) toast(context, t('تصویر شیئر نہ ہو سکی، link کاپی ہو گیا', 'Could not share the picture, link copied'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = Store.I.me;
    final p = profile;
    return Scaffold(
      appBar: AppBar(title: Text(t('تصویری کارڈ شیئر کریں', 'Share picture card'))),
      body: error != null
          ? Empty(error!)
          : p == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(padding: const EdgeInsets.all(16), children: [
                  Text(
                      t('یہ کارڈ تصویر کی شکل میں Facebook، TikTok یا WhatsApp پر جائے گا۔ دیکھنے والے QR یا link سے آپ کے صفحے پر آ کر ایپ میں رابطہ کریں گے۔',
                          'This card goes to Facebook, TikTok or WhatsApp as a picture. Viewers scan the QR or tap the link to reach your page and connect in the app.'),
                      style: TextStyle(color: Colors.grey.shade700)),
                  const SizedBox(height: 12),
                  Center(
                    child: RepaintBoundary(
                      key: boundary,
                      child: _Card(
                        lawyer: lawyer,
                        name: me?.name ?? '',
                        photo: Store.I.myPhoto,
                        place: [
                          if ((me?.barCouncil ?? '').isNotEmpty) me!.barCouncil,
                          if ((p['city'] ?? '').toString().isNotEmpty) p['city'],
                        ].join('  ·  '),
                        fields: lawyer ? (p['fields'] as List? ?? []).cast<String>() : const [],
                        pinned: lawyer ? (p['pinned'] ?? '') : '',
                        title: widget.postTitle,
                        body: widget.postBody,
                        link: link,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: busy || (lawyer && code.isEmpty) ? null : share,
                    icon: const Icon(Icons.share),
                    label: Text(t('شیئر کریں', 'Share')),
                  ),
                  if (lawyer && profile?['web_listed'] != true)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                          t('مشورہ: "میرا عوامی تعارف" میں "میرا صفحہ Google اور Facebook پر بھی دکھائیں" آن کریں تو link کھولنے والے کو آپ کا پورا صفحہ نظر آئے گا، ایپ کے بغیر بھی۔',
                              'Tip: turn on "Show my page on Google and Facebook" in your public profile so the link shows your full page, even without the app.'),
                          style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
                    ),
                ]),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({
    required this.lawyer,
    required this.name,
    required this.photo,
    required this.place,
    required this.fields,
    required this.pinned,
    required this.title,
    required this.body,
    required this.link,
  });
  final String name, photo, place, pinned, title, body, link;
  final List<String> fields;
  final bool lawyer;

  @override
  Widget build(BuildContext context) {
    final text = body.length > 600 ? '${body.substring(0, 600)}…' : body;
    return Container(
      width: 360,
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: brand.withValues(alpha: 0.3))),
      clipBehavior: Clip.antiAlias,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          color: brand,
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Avatar(path: photo, name: name, radius: 34),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 20)),
                if (lawyer) Text(t('ایڈووکیٹ', 'Advocate'), style: const TextStyle(color: Colors.white70)),
                if (place.isNotEmpty) Text(place, style: const TextStyle(color: Colors.white, fontSize: 12)),
              ]),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (fields.isNotEmpty)
              Wrap(spacing: 6, runSpacing: 4, children: [for (final f in fields) Tag(fieldName(f))]),
            if (title.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
              const SizedBox(height: 4),
              Text(text, style: const TextStyle(fontSize: 14, height: 1.6)),
            ] else if (pinned.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('📌 $pinned', style: const TextStyle(fontWeight: FontWeight.w600, color: brand)),
            ],
          ]),
        ),
        Container(
          color: brand.withValues(alpha: 0.07),
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            QrImageView(data: link, size: 84, padding: EdgeInsets.zero, backgroundColor: Colors.white),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t('کیس ڈائری', 'Case Diary'), style: const TextStyle(fontWeight: FontWeight.bold, color: brand, fontSize: 16)),
                Text(
                    lawyer
                        ? t('QR اسکین کریں یا link کھولیں اور ایپ میں رابطہ کریں', 'Scan the QR or open the link to connect in the app')
                        : t('مقدمات کی تاریخیں، یاد دہانی اور وکیل تلاش کریں', 'Hearing dates, reminders and finding a lawyer'),
                    style: const TextStyle(fontSize: 12)),
              ]),
            ),
          ]),
        ),
      ]),
    );
  }
}
