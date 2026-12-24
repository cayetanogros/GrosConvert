#!/usr/bin/env python3
"""Seeds App/Resources/Localizable.xcstrings with every user-facing string in App/.

Xcode also extracts strings on build (SWIFT_EMIT_LOC_STRINGS); this keeps the catalog
complete without Xcode and adds the Spanish plural variants. Existing entries
(translations added later, e.g. English) are preserved.
"""
import glob, json, re

CATALOG = 'App/Resources/Localizable.xcstrings'
INT_EXPR = {'summary.processed', 'total', 'summary.undecided', 'summary.failed',
            'pending', 'files', 'value', 'value.wrappedValue'}
CALL = re.compile(r'(?:\b(?:Text|Button|Label|Toggle|Picker|TextField|Section|LabeledContent)\(|\.help\(|String\(localized:)\s*"((?:[^"\\]|\\.)*)"')
INTERP = re.compile(r'\\\(((?:[^()]|\([^()]*\))*)\)')

def plural(one, other):
    unit = lambda v: {"stringUnit": {"state": "translated", "value": v}}
    return {"localizations": {"es": {"variations": {"plural": {"one": unit(one), "other": unit(other)}}}}}

PLURALS = {
    "%lld archivos listos": plural("%lld archivo listo", "%lld archivos listos"),
    "%lld pesan más que el original: elige en la ventana":
        plural("%lld pesa más que el original: elige en la ventana", "%lld pesan más que el original: elige en la ventana"),
    "Estimación para %lld archivos sin procesar":
        plural("Estimación para %lld archivo sin procesar", "Estimación para %lld archivos sin procesar"),
    "%lld archivos guardados": plural("%lld archivo guardado", "%lld archivos guardados"),
    "Sobrescribir %lld archivos": plural("Sobrescribir %lld archivo", "Sobrescribir %lld archivos"),
}

keys = set()
for path in sorted(glob.glob('App/**/*.swift', recursive=True)):
    for match in CALL.finditer(open(path, encoding='utf-8').read()):
        key = INTERP.sub(lambda m: '%lld' if m.group(1).strip() in INT_EXPR else '%@', match.group(1))
        if key.strip() not in ('', '%lld', '%@'):
            keys.add(key)

try:
    existing = json.load(open(CATALOG, encoding='utf-8')).get('strings', {})
except FileNotFoundError:
    existing = {}
strings = {k: existing.get(k) or PLURALS.get(k, {}) for k in sorted(keys)}
json.dump({"sourceLanguage": "es", "strings": strings, "version": "1.0"},
          open(CATALOG, 'w', encoding='utf-8'), ensure_ascii=False, indent=2)
print(f"{len(strings)} strings; missing plural keys: {[k for k in PLURALS if k not in keys]}")
