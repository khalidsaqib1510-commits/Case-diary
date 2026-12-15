import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'common.dart';
import 'store.dart';

/// Phones that installed the APK by hand never update by themselves, so the app
/// asks GitHub for the newest build and offers a one-tap download.
class AppUpdate extends ChangeNotifier {
  AppUpdate._();
  static final I = AppUpdate._();
  static const repo = 'khalidsaqib1510-commits/Case-diary';
  int latest = 0;
  String url = '';
  bool hidden = false;

  int get mine => int.tryParse(appBuild) ?? 0;
  bool get available => !kIsWeb && mine > 0 && latest > mine && !hidden;

  Future<void> check() async {
    if (kIsWeb || mine == 0) return;
    try {
      final r = await http
          .get(Uri.parse('https://api.github.com/repos/$repo/releases/latest'),
              headers: {'Accept': 'application/vnd.github+json'})
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) return;
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      final n = int.tryParse('${j['tag_name']}'.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
      final assets = (j['assets'] as List? ?? []).cast<Map>();
      final named = assets.where((a) => '${a['name']}' == 'case-diary-build-$n.apk');
      final any = assets.where((a) => '${a['name']}'.endsWith('.apk'));
      final a = named.isNotEmpty ? named.first : (any.isNotEmpty ? any.first : null);
      if (a == null) return;
      latest = n;
      url = '${a['browser_download_url']}';
      notifyListeners();
    } catch (_) {}
  }

  void hide() {
    hidden = true;
    notifyListeners();
  }

  Future<void> download() async {
    if (url.isEmpty) return;
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }
}

/// A green strip at the top of every screen while a newer build exists.
class UpdateStrip extends StatelessWidget {
  const UpdateStrip({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: AppUpdate.I,
        builder: (context, _) {
          final u = AppUpdate.I;
          if (!u.available) return child;
          return Column(children: [
            Material(
              color: Colors.green.shade700,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
                  child: Row(children: [
                    const Icon(Icons.system_update, color: Colors.white),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                          t('نیا ورژن build-${u.latest} آ گیا ہے (آپ کے پاس build-${u.mine})',
                              'New version build-${u.latest} is ready (you have build-${u.mine})'),
                          style: const TextStyle(color: Colors.white)),
                    ),
                    FilledButton.tonal(onPressed: u.download, child: Text(t('ڈاؤن لوڈ', 'Download'))),
                    IconButton(
                      icon: const Icon(Icons.close, color: Colors.white),
                      onPressed: u.hide,
                    ),
                  ]),
                ),
              ),
            ),
            Expanded(child: MediaQuery.removePadding(context: context, removeTop: true, child: child)),
          ]);
        },
      );
}
