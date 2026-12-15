import 'dart:convert';

import 'package:flutter/services.dart';

/// More languages without touching the code: each language is one file, assets/i18n/<code>.json,
/// mapping the app's English text to that language ({"Case Diary": "..."}). The list of all English
/// texts to translate is assets/i18n/_template.json (made by tool/i18n_template.py). Add the code to
/// assets/i18n/index.json and the language appears in the language menu.
Map<String, String> _extra = {};
Map<String, String> _names = {'ur': 'اردو', 'en': 'English'};
const rtlLanguages = {'ur', 'ar', 'fa', 'ps', 'sd', 'he'};

String extraText(String en) => _extra[en] ?? en;

List<String> availableLanguages() => _names.keys.toList();

String languageName(String code) => _names[code] ?? code;

Future<void> loadLanguage(String code) async {
  try {
    final idx = jsonDecode(await rootBundle.loadString('assets/i18n/index.json')) as Map<String, dynamic>;
    _names = {'ur': 'اردو', 'en': 'English', for (final e in idx.entries) e.key: '${e.value}'};
  } catch (_) {}
  if (code == 'ur' || code == 'en') {
    _extra = {};
    return;
  }
  try {
    _extra = Map<String, String>.from(jsonDecode(await rootBundle.loadString('assets/i18n/$code.json')) as Map);
  } catch (_) {
    _extra = {};
  }
}
