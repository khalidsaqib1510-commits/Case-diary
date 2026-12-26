import 'dart:async';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'common.dart';
import 'countries.dart';
import 'demo.dart';
import 'community.dart';
import 'share_card.dart';
import 'models.dart' show showCnic;
import 'social.dart';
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
  final bio = TextEditingController();
  final email = TextEditingController();
  bool showAddress = false, showPhone = false, loading = true, busy = false;
  bool isPublic = false, pubPhone = false, pubEmail = false, pubAddress = false, pubPhoto = true, pubStatus = true;
  bool hasPublic = true; // phase24 run on the server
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
      hasPublic = p.containsKey('public_profile');
      isPublic = p['public_profile'] ?? false;
      bio.text = p['bio_public'] ?? '';
      email.text = p['contact_email'] ?? '';
      pubPhone = p['pub_phone'] ?? false;
      pubEmail = p['pub_email'] ?? false;
      pubAddress = p['pub_address'] ?? false;
      pubPhoto = p['pub_photo'] ?? true;
      pubStatus = p['pub_status'] ?? true;
    } catch (e) {
      error = _err(e);
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> save() async {
    setState(() => busy = true);
    try {
      await Store.I.saveMyContact(address.text.trim(), showAddress, showPhone);
      if (hasPublic) {
        await Store.I.savePublicProfile(
            public: isPublic, bio: bio.text.trim(), email: email.text.trim(), phone: pubPhone, showEmail: pubEmail,
            address: pubAddress, photo: pubPhoto, status: pubStatus);
      }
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
                if (hasPublic) ...[
                  const Divider(height: 28),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: isPublic,
                    title: Text(t('میرا پروفائل عوامی ہو', 'Make my profile public'), style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(t('آن کریں تو "لوگ" کی تلاش میں سب کو نظر آئیں گے۔ شناختی کارڈ نمبر صرف تب دکھے گا جب آپ نیچے خود چنیں، لاگ ان کی تفصیل کبھی نہیں۔',
                        'When on, everyone can find you in the "People" search. Your ID card number shows only if you tick it below; login details never.')),
                    onChanged: (v) => setState(() => isPublic = v),
                  ),
                  if (isPublic) ...[
                    TextField(controller: bio, maxLength: 500, maxLines: 3, decoration: InputDecoration(labelText: t('اپنا تعارف', 'About me'))),
                    TextField(controller: email, keyboardType: TextInputType.emailAddress, textDirection: TextDirection.ltr,
                        decoration: InputDecoration(labelText: t('رابطے کی ای میل', 'Contact email'))),
                    Text(t('سب لوگوں کو کیا دکھے:', 'What everyone can see:'), style: const TextStyle(fontWeight: FontWeight.bold)),
                    CheckboxListTile(contentPadding: EdgeInsets.zero, value: pubPhoto, title: Text(t('تصویر', 'Photo')),
                        onChanged: (v) => setState(() => pubPhoto = v ?? true)),
                    CheckboxListTile(contentPadding: EdgeInsets.zero, value: pubStatus, title: Text(t('سٹیٹس', 'Status')),
                        onChanged: (v) => setState(() => pubStatus = v ?? true)),
                    CheckboxListTile(contentPadding: EdgeInsets.zero, value: pubPhone, title: Text(t('موبائل نمبر', 'Mobile number')),
                        onChanged: (v) => setState(() => pubPhone = v ?? false)),
                    CheckboxListTile(contentPadding: EdgeInsets.zero, value: pubEmail, title: Text(t('ای میل', 'Email')),
                        onChanged: (v) => setState(() => pubEmail = v ?? false)),
                    CheckboxListTile(contentPadding: EdgeInsets.zero, value: pubAddress, title: Text(t('پتہ', 'Address')),
                        onChanged: (v) => setState(() => pubAddress = v ?? false)),
                    const PubCnicTile(),
                  ],
                ] else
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
                if (serverMode)
                  OutlinedButton.icon(
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FollowListsPage())),
                    icon: const Icon(Icons.people_outline),
                    label: Text(t('فالورز اور فالونگ', 'Followers and following')),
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
              const SizedBox(height: 8),
              PersonActions(userId: userId, name: '${p['name'] ?? ''}', canFollow: p['is_public'] == true || p['role'] == 'lawyer'),
              if ((p['bio'] ?? '').toString().isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(p['bio'])),
              if ('${p['cnic'] ?? ''}'.isNotEmpty) ListTile(leading: const Icon(Icons.badge_outlined), title: Text(showCnic('${p['cnic']}'))),
              if ((p['email'] ?? '').toString().isNotEmpty)
                ListTile(leading: const Icon(Icons.email_outlined), title: Text(p['email']), onTap: () => openUri('mailto:${p['email']}')),
              if ((p['address'] ?? '').toString().isNotEmpty) ListTile(leading: const Icon(Icons.place_outlined), title: Text(p['address'])),
              if ((p['phone'] ?? '').toString().isNotEmpty)
                ListTile(leading: const Icon(Icons.call), title: Text(p['phone']), onTap: () => callNumber(p['phone'])),
              if (p['show_status'] != false) StatusBox(userId: userId),
            ]);
          },
        ),
      );
}


/// Search everyone (public, court staff) who chose to make their profile public.
class PeopleTab extends StatefulWidget {
  const PeopleTab({super.key});
  @override
  State<PeopleTab> createState() => _PeopleTabState();
}

class _PeopleTabState extends State<PeopleTab> {
  final q = TextEditingController();
  final city = TextEditingController();
  String land = Store.I.country, role = '';
  late Future<List<Map<String, dynamic>>> rows = Store.I.peopleSearch(countryCode: land);

  Timer? _typing;

  void search() => setState(() => rows = Store.I.peopleSearch(q: q.text.trim(), countryCode: land, city: city.text.trim(), role: role));

  /// search a moment after typing stops
  void typed(String _) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 600), () => mounted ? search() : null);
  }

  @override
  void dispose() {
    _typing?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(12), children: [
        const ExactFindBox(),
        TextField(
          controller: q,
          decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: t('نام، شہر یا تعارف', 'Name, city or about')),
          onChanged: typed,
          onSubmitted: (_) => search(),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: land,
              isExpanded: true,
              decoration: InputDecoration(labelText: t('ملک', 'Country')),
              items: [
                DropdownMenuItem(value: '', child: Text(t('سب ملک', 'All countries'))),
                for (final c in sortedCountries()) DropdownMenuItem(value: c.code, child: Text(countryName(c), overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) {
                land = v ?? '';
                search();
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: role,
              isExpanded: true,
              decoration: InputDecoration(labelText: t('قسم', 'Type')),
              items: [
                DropdownMenuItem(value: '', child: Text(t('سب', 'All'))),
                DropdownMenuItem(value: 'client', child: Text(t('عوام', 'Public'))),
                DropdownMenuItem(value: 'court', child: Text(t('عدالتی عملہ', 'Court staff'))),
                DropdownMenuItem(value: 'ai', child: Text(t('اے آئی ٹیم سروس', 'AI Team Service'))),
              ],
              onChanged: (v) {
                role = v ?? '';
                search();
              },
            ),
          ),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: TextField(
              controller: city,
              decoration: InputDecoration(labelText: t('شہر', 'City')),
              onChanged: typed,
              onSubmitted: (_) => search(),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(onPressed: search, icon: const Icon(Icons.search)),
        ]),
        const SizedBox(height: 8),
        FutureBuilder<List<Map<String, dynamic>>>(
          future: rows,
          builder: (context, snap) {
            if (snap.hasError) return Empty(_err(snap.error!));
            if (!snap.hasData) return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
            final list = snap.data!;
            if (list.isEmpty) {
              return Empty(t('کوئی نہیں ملا۔ صرف وہ لوگ دکھتے ہیں جنہوں نے اپنا پروفائل عوامی کیا ہو۔',
                  'Nobody found. Only people who made their profile public show here.'));
            }
            Widget card(Map<String, dynamic> p) => Card(
                  child: ListTile(
                    leading: Avatar(path: p['photo'] ?? '', name: p['name'] ?? ''),
                    title: Text(p['name'] ?? ''),
                    subtitle: Text([
                      if (p['is_demo'] == true)
                        '${aiClassName('${p['ai_class'] ?? ''}')}${'${p['ai_sub'] ?? ''}'.isEmpty ? '' : ' (${aiSubName('${p['ai_class']}', '${p['ai_sub']}')})'}'
                      else
                        switch (p['role']) {
                          'court' => t('عدالتی عملہ', 'Court staff'),
                          'lawyer' => t('وکیل', 'Lawyer'),
                          'clerk' => t('منشی', 'Clerk'),
                          _ => t('عوام', 'Public'),
                        },
                      if (p['is_demo'] != true && (p['city'] ?? '').toString().isNotEmpty) p['city'],
                      if ((p['bio'] ?? '').toString().isNotEmpty) p['bio'],
                    ].join(' · '), maxLines: 2, overflow: TextOverflow.ellipsis),
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PersonPage(userId: p['id']))),
                  ),
                );
            final real = list.where((p) => p['is_demo'] != true).toList();
            final ai = list.where((p) => p['is_demo'] == true).toList();
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final p in real) card(p),
              if (ai.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 16, bottom: 4),
                  child: Text(t('اے آئی ٹیم سروس (تربیتی اکاؤنٹس)', 'AI Team Service (training accounts)'),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                ),
                for (final p in ai) card(p),
              ],
            ]);
          },
        ),
      ]);
}
