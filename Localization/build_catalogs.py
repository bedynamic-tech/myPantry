"""Writes the String Catalogs from translations.py.

Usage: python3 Localization/build_catalogs.py <keys.json>
keys.json is the list of keys the compiler extracted (see Localization/README.md).
"""
import json, sys, os
sys.path.insert(0, os.path.dirname(__file__))
from translations import LANGS, T, P, SAME, INFOPLIST

def unit(v): return {"stringUnit": {"state": "translated", "value": v}}

def entry(key):
    if key in SAME:
        return {"shouldTranslate": False}
    if key in P:
        forms = P[key]
        loc = {}
        for lang, f in forms.items():
            if "%@" in key:  # mixed arguments: one form is enough
                loc[lang] = unit(f["other"])
            else:
                loc[lang] = {"variations": {"plural": {k: unit(v) for k, v in f.items()}}}
        return {"localizations": loc}
    if key not in T:
        raise SystemExit(f"Missing translation: {key!r}")
    return {"localizations": {lang: unit(v) for lang, v in zip(LANGS, T[key])}}

def write(path, keys):
    strings = {k: entry(k) for k in sorted(keys)}
    with open(path, "w") as f:
        json.dump({"sourceLanguage": "en", "strings": strings, "version": "1.0"}, f, ensure_ascii=False, indent=2)
    print(path, len(strings))

extracted = json.load(open(sys.argv[1]))
app = {e["key"] for e in extracted if "app" in e["targets"]}
widget = {e["key"] for e in extracted if "widget" in e["targets"]}
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
write(os.path.join(root, "myPantry/Resources/Localizable.xcstrings"), app)
write(os.path.join(root, "Widgets/Localizable.xcstrings"), widget)

info = {k: {"localizations": {l: unit(v) for l, v in zip(LANGS, vals)}} for k, vals in INFOPLIST.items()}
with open(os.path.join(root, "myPantry/Resources/InfoPlist.xcstrings"), "w") as f:
    json.dump({"sourceLanguage": "en", "strings": info, "version": "1.0"}, f, ensure_ascii=False, indent=2)
