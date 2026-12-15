#!/usr/bin/env python3
"""Collects every English text of the app (second argument of t('اردو', 'English')) into
assets/i18n/_template.json. Copy it to assets/i18n/<code>.json, fill in the translations, and add
"<code>": "<language name>" to assets/i18n/index.json."""
import json, os, re

texts = set()
pat = re.compile(r"""t\(\s*(?:'(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*")\s*,\s*('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*")""", re.S)
for root, _, files in os.walk('lib'):
    for f in files:
        if f.endswith('.dart'):
            for m in pat.finditer(open(os.path.join(root, f), encoding='utf-8').read()):
                s = m.group(1)[1:-1]
                if '$' not in s:  # texts with values inside are translated as they are written in code
                    texts.add(s.replace("\\'", "'"))
os.makedirs('assets/i18n', exist_ok=True)
json.dump({k: '' for k in sorted(texts)}, open('assets/i18n/_template.json', 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
print(len(texts), 'texts')
