import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'common.dart';
import 'community.dart';
import 'models.dart';
import 'share_card.dart';
import 'store.dart';

String _ago(String iso) {
  final d = DateTime.tryParse(iso);
  if (d == null) return '';
  final m = DateTime.now().difference(d.toLocal()).inMinutes;
  if (m < 60) return t('$m منٹ پہلے', '$m min ago');
  return t('${m ~/ 60} گھنٹے پہلے', '${m ~/ 60} h ago');
}

String _err(Object e) {
  final m = '$e';
  if (m.contains('daily limit')) return t('ایک دن میں 5 اسٹیٹس سے زیادہ نہیں', 'At most 5 statuses a day');
  if (m.contains('PGRST202') || m.contains('statuses_of') || m.contains('save_office')) {
    return t('server پر phase16-office-status.sql چلانا باقی ہے', 'Run phase16-office-status.sql on the server first');
  }
  return m;
}

/// Statuses of one person from the last 24 hours. On my own page I can add, delete and share them.
class StatusBox extends StatefulWidget {
  const StatusBox({super.key, required this.userId});
  final String userId;
  @override
  State<StatusBox> createState() => _StatusBoxState();
}

class _StatusBoxState extends State<StatusBox> {
  late Future<List<Map<String, dynamic>>> rows = Store.I.statusesOf(widget.userId);
  final text = TextEditingController();
  bool busy = false;
  bool get mine => widget.userId == Store.I.currentId;

  void reload() => setState(() => rows = Store.I.statusesOf(widget.userId));

  Future<void> add() async {
    if (text.text.trim().isEmpty) return;
    setState(() => busy = true);
    try {
      await Store.I.addStatus(text.text.trim());
      text.clear();
      reload();
    } catch (e) {
      if (mounted) toast(context, _err(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> action(Map<String, dynamic> s, String a) async {
    try {
      if (a == 'delete') {
        await Store.I.deleteStatus(s['id']);
        reload();
      } else if (a == 'share') {
        if (!mounted) return;
        Navigator.push(context, MaterialPageRoute(builder: (_) => ShareCardPage(postTitle: '${s['body']}')));
      } else {
        await Store.I.reportContent('status', s['id'], 'status');
        if (mounted) toast(context, t('شکایت بھیج دی گئی', 'Reported'));
      }
    } catch (e) {
      if (mounted) toast(context, _err(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: rows,
      builder: (context, snap) {
        final list = snap.data ?? [];
        if (!mine && list.isEmpty) return const SizedBox.shrink();
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Divider(height: 28),
          Text(t('اسٹیٹس (24 گھنٹے بعد خود ختم)', 'Status (disappears after 24 hours)'), style: Theme.of(context).textTheme.titleSmall),
          if (snap.hasError) Text(_err(snap.error!), style: TextStyle(color: Colors.grey.shade700)),
          if (mine)
            Row(children: [
              Expanded(
                child: TextField(
                  controller: text,
                  maxLength: 500,
                  maxLines: 2,
                  decoration: InputDecoration(hintText: t('مثلاً: آج عدالت میں چھٹی ہے', 'e.g. Court is off today')),
                ),
              ),
              IconButton.filled(onPressed: busy ? null : add, icon: const Icon(Icons.send)),
            ]),
          for (final s in list)
            Card(
              color: brand.withValues(alpha: 0.05),
              child: ListTile(
                title: Text(s['body'] ?? ''),
                subtitle: Text(_ago('${s['created_at']}')),
                trailing: PopupMenuButton<String>(
                  onSelected: (a) => action(s, a),
                  itemBuilder: (_) => [
                    if (mine) PopupMenuItem(value: 'share', child: Text(t('Facebook / WhatsApp پر شیئر', 'Share on Facebook / WhatsApp'))),
                    if (mine) PopupMenuItem(value: 'delete', child: Text(t('حذف کریں', 'Delete'))),
                    if (!mine) PopupMenuItem(value: 'report', child: Text(t('شکایت کریں', 'Report'))),
                  ],
                ),
              ),
            ),
        ]);
      },
    );
  }
}

/// Office photos in a row; tap to see one large.
class OfficePhotos extends StatelessWidget {
  const OfficePhotos({super.key, required this.paths, this.onRemove});
  final List<String> paths;
  final void Function(String path)? onRemove;
  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, runSpacing: 8, children: [
        for (final p in paths)
          Stack(children: [
            GestureDetector(
              onTap: () => showDialog(
                context: context,
                builder: (d) => Dialog(child: InteractiveViewer(child: Image.network(Store.I.photoUrl(p)))),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.network(Store.I.photoUrl(p), width: 104, height: 80, fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Container(width: 104, height: 80, color: Colors.grey.shade200)),
              ),
            ),
            if (onRemove != null)
              PositionedDirectional(
                top: 0,
                end: 0,
                child: IconButton.filledTonal(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close, size: 16),
                  onPressed: () => onRemove!(p),
                ),
              ),
          ]),
      ]);
}

/// The lawyer's office: address and up to three photos.
class OfficeEditor extends StatefulWidget {
  const OfficeEditor({super.key, required this.address, required this.photos});
  final String address;
  final List<String> photos;
  @override
  State<OfficeEditor> createState() => _OfficeEditorState();
}

class _OfficeEditorState extends State<OfficeEditor> {
  late final address = TextEditingController(text: widget.address);
  late List<String> photos = List.of(widget.photos);
  bool busy = false;

  Future<void> addPhoto() async {
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1200, maxHeight: 1200, imageQuality: 75);
      if (x == null) return;
      final bytes = await x.readAsBytes();
      if (bytes.length > 1024 * 1024) {
        if (mounted) toast(context, t('تصویر 1 MB سے بڑی ہے، کوئی اور تصویر چنیں۔', 'The photo is over 1 MB, pick another.'));
        return;
      }
      setState(() => busy = true);
      final path = await Store.I.uploadOfficePhoto(bytes, x.name.toLowerCase().endsWith('.png') ? 'png' : 'jpg');
      photos = [...photos, path];
      await Store.I.saveOffice(address.text.trim(), photos);
    } catch (e) {
      if (mounted) toast(context, _err(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> remove(String p) async {
    setState(() => busy = true);
    try {
      photos = photos.where((x) => x != p).toList();
      await Store.I.saveOffice(address.text.trim(), photos);
      await Store.I.removeAvatarFile(p);
    } catch (e) {
      if (mounted) toast(context, _err(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    setState(() => busy = true);
    try {
      await Store.I.saveOffice(address.text.trim(), photos);
      if (mounted) toast(context, t('دفتر محفوظ ہو گیا', 'Office saved'));
    } catch (e) {
      if (mounted) toast(context, _err(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Divider(height: 28),
        Text(t('میرا دفتر', 'My office'), style: Theme.of(context).textTheme.titleSmall),
        TextField(
          controller: address,
          maxLength: 300,
          maxLines: 2,
          decoration: InputDecoration(labelText: t('دفتر کا پتہ', 'Office address'), hintText: t('مثلاً: چیمبر 12، کچہری روڈ، لاہور', 'e.g. Chamber 12, Kutchery Road, Lahore')),
        ),
        OfficePhotos(paths: photos, onRemove: busy ? null : remove),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          if (photos.length < 3)
            OutlinedButton.icon(
              onPressed: busy ? null : addPhoto,
              icon: const Icon(Icons.add_a_photo_outlined),
              label: Text(t('دفتر کی تصویر (${photos.length}/3)', 'Office photo (${photos.length}/3)')),
            ),
          FilledButton.tonal(onPressed: busy ? null : save, child: Text(t('پتہ محفوظ کریں', 'Save address'))),
        ]),
      ]);
}

/// A public account's own profile: photo, address, phone (each shown only if allowed), status and share.
class MyPersonPage extends StatefulWidget {
  const MyPersonPage({super.key});
  @override
  State<MyPersonPage> createState() => _MyPersonPageState();
}

class _MyPersonPageState extends State<MyPersonPage> {
  final address = TextEditingController();
  bool showAddress = false, showPhone = false, loading = true, busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final p = await Store.I.myPublicProfile();
      address.text = p['address'] ?? '';
      showAddress = p['show_address'] ?? false;
      showPhone = p['show_phone'] ?? false;
    } catch (e) {
      error = _err(e);
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> save() async {
    setState(() => busy = true);
    try {
      await Store.I.saveMyContact(address.text.trim(), showAddress, showPhone);
      if (mounted) toast(context, t('محفوظ ہو گیا', 'Saved'));
    } catch (e) {
      if (mounted) toast(context, _err(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('میرا پروفائل', 'My profile'))),
        body: loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.all(16), children: [
                if (error != null) Text(error!, style: const TextStyle(color: Colors.red)),
                const MyPhotoEditor(),
                const SizedBox(height: 12),
                Text(Store.I.me?.name ?? '', style: Theme.of(context).textTheme.titleLarge),
                Text(Store.I.me?.phone ?? ''),
                const SizedBox(height: 8),
                TextField(controller: address, maxLength: 300, maxLines: 2, decoration: InputDecoration(labelText: t('پتہ', 'Address'))),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: showAddress,
                  title: Text(t('میرا پتہ میرے وکیل کو دکھائیں', 'Show my address to my lawyers')),
                  onChanged: (v) => setState(() => showAddress = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: showPhone,
                  title: Text(t('میرا نمبر میرے وکیل کو دکھائیں', 'Show my number to my lawyers')),
                  onChanged: (v) => setState(() => showPhone = v),
                ),
                Text(t('آپ کا پروفائل اور اسٹیٹس صرف وہ وکیل دیکھ سکتے ہیں جن سے آپ جڑے ہیں، عام لوگ نہیں۔', 'Only lawyers you are connected with see your profile and status, not the general public.'),
                    style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
                const SizedBox(height: 8),
                FilledButton(onPressed: busy ? null : save, child: Text(t('محفوظ کریں', 'Save'))),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ShareCardPage())),
                  icon: const Icon(Icons.share),
                  label: Text(t('کیس ڈائری ایپ Facebook / WhatsApp پر شیئر کریں', 'Share Case Diary on Facebook / WhatsApp')),
                ),
                StatusBox(userId: Store.I.currentId ?? ''),
              ]),
      );
}

/// Another person's card (a client, for their lawyer).
class PersonPage extends StatelessWidget {
  const PersonPage({super.key, required this.userId});
  final String userId;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('پروفائل', 'Profile'))),
        body: FutureBuilder<Map<String, dynamic>?>(
          future: Store.I.personCard(userId),
          builder: (context, snap) {
            if (snap.hasError) return Empty(_err(snap.error!));
            if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
            final p = snap.data;
            if (p == null) return Empty(t('یہ پروفائل آپ کے لیے دستیاب نہیں۔', 'This profile is not available to you.'));
            return ListView(padding: const EdgeInsets.all(16), children: [
              Center(child: Avatar(path: p['photo'] ?? '', name: p['name'] ?? '', radius: 52)),
              const SizedBox(height: 8),
              Center(child: Text(p['name'] ?? '', style: Theme.of(context).textTheme.titleLarge)),
              if ((p['city'] ?? '').toString().isNotEmpty) Center(child: Text(p['city'])),
              if ((p['address'] ?? '').toString().isNotEmpty) ListTile(leading: const Icon(Icons.place_outlined), title: Text(p['address'])),
              if ((p['phone'] ?? '').toString().isNotEmpty)
                ListTile(leading: const Icon(Icons.call), title: Text(p['phone']), onTap: () => callNumber(p['phone'])),
              if (p['role'] == Role.client.name || p['role'] == 'client') StatusBox(userId: userId),
            ]);
          },
        ),
      );
}
