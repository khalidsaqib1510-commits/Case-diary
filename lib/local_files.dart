import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Case documents kept on the phone itself, not on our server (storage policy, Dec 15 2026).
/// Files live in the app's own folder: `<documents>/case_files/<case id>/<time>.<ext>`,
/// with a small index.json listing name, size and pages. The web version cannot keep files
/// in the browser, so there they still go to the server.
class LocalFiles {
  LocalFiles._();
  static final I = LocalFiles._();

  static bool get supported => !kIsWeb;

  Directory? _dir;
  List<Map<String, dynamic>>? _index;

  Future<Directory> _base() async {
    if (_dir != null) return _dir!;
    final docs = await getApplicationDocumentsDirectory();
    final d = Directory('${docs.path}/case_files');
    if (!await d.exists()) await d.create(recursive: true);
    return _dir = d;
  }

  Future<File> _indexFile() async => File('${(await _base()).path}/index.json');

  Future<List<Map<String, dynamic>>> _all() async {
    if (_index != null) return _index!;
    try {
      final f = await _indexFile();
      _index = await f.exists() ? List<Map<String, dynamic>>.from(jsonDecode(await f.readAsString()) as List) : [];
    } catch (_) {
      _index = [];
    }
    return _index!;
  }

  Future<void> _save() async => (await _indexFile()).writeAsString(jsonEncode(_index ?? []));

  /// Full path of a local file entry.
  Future<String> pathOf(Map<String, dynamic> f) async => '${(await _base()).path}/${f['file']}';

  Future<List<Map<String, dynamic>>> ofCase(String caseId) async {
    final list = (await _all()).where((f) => f['case_id'] == caseId).toList();
    list.sort((a, b) => '${b['created_at']}'.compareTo('${a['created_at']}'));
    return list;
  }

  Future<Map<String, dynamic>> add(String caseId, Uint8List bytes, String name, String ext,
      {int pages = 0, String kind = 'scan', String hearing = ''}) async {
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final rel = '$caseId/$id.${ext.toLowerCase()}';
    final file = File('${(await _base()).path}/$rel');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
    final f = {
      'id': id, 'case_id': caseId, 'name': name, 'file': rel, 'path': rel, 'size': bytes.length, 'pages': pages, 'kind': kind,
      'created_at': DateTime.now().toIso8601String(), 'local': true,
      if (hearing.isNotEmpty) 'hearing': hearing, // the hearing date (YYYY-MM-DD) the paper belongs to
    };
    (await _all()).add(f);
    await _save();
    return f;
  }

  Future<void> rename(String id, String name) async {
    for (final f in await _all()) {
      if (f['id'] == id) f['name'] = name;
    }
    await _save();
  }

  Future<void> delete(Map<String, dynamic> f) async {
    try {
      final file = File(await pathOf(f));
      if (await file.exists()) await file.delete();
    } catch (_) {}
    (await _all()).removeWhere((x) => x['id'] == f['id']);
    await _save();
  }

  /// Removes every file of a case (when the case itself is deleted).
  Future<void> deleteCase(String caseId) async {
    for (final f in await ofCase(caseId)) {
      await delete(f);
    }
  }

  /// Moves a paper to another hearing date ('' = not tied to a hearing).
  Future<void> setHearing(String id, String date) async {
    for (final f in await _all()) {
      if (f['id'] == id) date.isEmpty ? f.remove('hearing') : f['hearing'] = date;
    }
    await _save();
  }

  Future<Uint8List> readBytes(Map<String, dynamic> f) async => File(await pathOf(f)).readAsBytes();

  /// Every entry, for backup.
  Future<List<Map<String, dynamic>>> all() async => List.of(await _all());

  Future<int> totalBytes() async => (await _all()).fold<int>(0, (s, f) => s + ((f['size'] ?? 0) as num).toInt());
}
