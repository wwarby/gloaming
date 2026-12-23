#!/usr/bin/env python3
"""Checks that the app and the website are fully translated.

  scripts/check-translations.py

Website: every language in docs/_data/languages.yml has text for every key in
en.json, with the same placeholders and tags, and its pages exist.
App: every string the code looks up is in App/Localizable.xcstrings in every
language, with the same placeholders, and the Language menu matches the site.
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DOCS = ROOT / "docs"
# In the app only: chosen from the Mac's settings, and grouped under English in the menu.
REGIONAL_ENGLISH = ["en-AU", "en-CA", "en-GB"]
errors: list[str] = []


def compare(source, target, path: str) -> None:
    if type(source) is not type(target):
        errors.append(f"{path}: missing or the wrong type")
    elif isinstance(source, dict):
        for key in source.keys() | target.keys():
            if key not in source:
                errors.append(f"{path}.{key}: not in en.json")
            else:
                compare(source[key], target.get(key), f"{path}.{key}")
    elif isinstance(source, list):
        if len(source) != len(target):
            errors.append(f"{path}: {len(target)} items, expected {len(source)}")
        for i, (a, b) in enumerate(zip(source, target)):
            compare(a, b, f"{path}[{i}]")
    else:
        tokens = lambda s: sorted(re.findall(r"\{/?\w+\}|</?\w+>", s))
        if not target.strip():
            errors.append(f"{path}: empty")
        if tokens(source) != tokens(target):
            errors.append(f"{path}: placeholders or tags differ from English")


def specifiers(text: str) -> list[str]:
    return sorted(re.findall(r"%(?:\d\$)?(?:@|lld)", text))


rows = re.findall(r'code: "?([\w-]+)"?,.*?slug: "?([\w-]*)"?,\s+name: (.*?),\s+dir', (DOCS / "_data/languages.yml").read_text())
codes = [code for code, _, _ in rows]

# Website
english = json.loads((DOCS / "_data/i18n/en.json").read_text())
for code, slug, _ in rows:
    text = DOCS / f"_data/i18n/{code}.json"
    if text.exists():
        compare(english, json.loads(text.read_text()), code)
    else:
        errors.append(f"{text.relative_to(ROOT)}: missing")
    for page in ("index.html", "privacy.html"):
        if not (DOCS / slug / page).exists():
            errors.append(f"docs/{slug}/{page}: missing")
for text in (DOCS / "_data/i18n").glob("*.json"):
    if text.stem not in codes:
        errors.append(f"{text.relative_to(ROOT)}: not in languages.yml")

# App
used = set()
for source in [*ROOT.glob("App/*.swift"), *ROOT.glob("Core/Sources/DimCore/*.swift")]:
    used |= set(re.findall(r'\btext\("((?:[^"\\]|\\.)*)"', source.read_text()))
catalog = json.loads((ROOT / "App/Localizable.xcstrings").read_text())["strings"]
for key in sorted(used ^ catalog.keys()):
    errors.append(f"app: {key!r} is {'not in the catalog' if key in used else 'in the catalog but unused'}")
info = json.loads((ROOT / "App/InfoPlist.xcstrings").read_text())["strings"]
for name, strings in (("app", catalog), ("info", info)):
    for key, entry in strings.items():
        localizations = entry["localizations"]
        source = localizations["en"]["stringUnit"]["value"]
        for code in codes + REGIONAL_ENGLISH:
            value = localizations.get(code, {}).get("stringUnit", {}).get("value", "")
            if not value:
                errors.append(f"{name} {code}: {key!r} missing")
            elif specifiers(value) != specifiers(source):
                errors.append(f"{name} {code}: {key!r} placeholders differ from English")
menu = re.findall(r'AppLanguage\(code: "([^"]+)", name: "([^"]+)"\)', (ROOT / "Core/Sources/DimCore/AppLanguage.swift").read_text())
if menu != [(code, name.strip()) for code, _, name in rows]:
    errors.append("AppLanguage.all differs from docs/_data/languages.yml")

print("\n".join(errors) or f"OK: {len(codes)} languages on the site, {len(codes) + len(REGIONAL_ENGLISH)} in the app")
sys.exit(bool(errors))
