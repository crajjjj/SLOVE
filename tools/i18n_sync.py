#!/usr/bin/env python3
# SLO VE menu localization sync.
#
#   python tools/i18n_sync.py                 # report MISSING / ORPHANED per language
#   python tools/i18n_sync.py --write-template  # rewrite lang/template.json from the code
#   python tools/i18n_sync.py --check            # fail if template.json is out of date
#
# English is the key, so the template is every English sentence the menu can show,
# with empty values. A language file is a flat {"English sentence": "translation"}
# object; $name names it in the menu. This tool reads the schema and Menu.cpp, so
# a new setting or a new button cannot silently miss the template.
import argparse
import json
import re
import sys
import tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCHEMA = ROOT / "dist" / "SKSE" / "Plugins" / "SLOVE" / "SLOVE_Menu.toml"
MENU = ROOT / "skse" / "src" / "Menu.cpp"
LANG = ROOT / "dist" / "SKSE" / "Plugins" / "SLOVE" / "lang"
TRANSLATIONS = ROOT / "translations"
TEMPLATE = LANG / "template.json"


def cpp_unescape(text: str) -> str:
    out = []
    i = 0
    while i < len(text):
        ch = text[i]
        if ch != "\\":
            out.append(ch)
            i += 1
            continue
        i += 1
        if i >= len(text):
            break
        esc = text[i]
        i += 1
        simple = {"n": "\n", "t": "\t", "r": "\r", "\"": "\"", "\\": "\\", "'": "'", "0": "\0"}
        if esc in simple:
            out.append(simple[esc])
        elif esc == "x" and i + 2 <= len(text):
            out.append(chr(int(text[i:i + 2], 16)))
            i += 2
        elif esc == "u" and i + 4 <= len(text):
            out.append(chr(int(text[i:i + 4], 16)))
            i += 4
        else:
            out.append(esc)
    return "".join(out)


def schema_keys() -> list[str]:
    data = tomllib.loads(SCHEMA.read_text(encoding="utf-8"))
    keys: list[str] = []
    for page in data.get("page", []):
        for field in ("title", "note"):
            value = page.get(field, "")
            if value:
                keys.append(value)
    seen_groups = set()
    for setting in data.get("setting", []):
        group = setting.get("group", "")
        if group and group not in seen_groups:
            seen_groups.add(group)
            keys.append(group)
        for field in ("label", "tip"):
            value = setting.get(field, "")
            if value:
                keys.append(value)
    return keys


def menu_keys() -> list[str]:
    text = MENU.read_text(encoding="utf-8")
    pattern = r'(?:Core::I18n::)?(?:FmtTr|Tr)\(\s*"((?:[^"\\]|\\.)*)"'
    keys = [cpp_unescape(m.group(1)) for m in re.finditer(pattern, text)]
    # g_writeError holds an English sentence that is translated at draw time
    for m in re.finditer(r'g_writeError\s*=\s*"((?:[^"\\]|\\.)*)"', text):
        keys.append(cpp_unescape(m.group(1)))
    # model fallbacks shown when SLOVE_Menu.toml is missing
    keys.extend(["Settings", "Other", "General"])
    return keys


def papyrus_keys() -> list[str]:
    keys: list[str] = []
    for tree in ("papyrus/Source", "papyrus/classic/Source"):
        folder = ROOT / tree
        if not folder.is_dir():
            continue
        for path in sorted(folder.glob("*.psc")):
            text = path.read_text(encoding="utf-8", errors="replace")
            for m in re.finditer(r'SLOVE_Utils\.(?:TrInt|Tr)\(\s*"((?:[^"\\]|\\.)*)"', text):
                keys.append(cpp_unescape(m.group(1)))
    return keys


def template_keys() -> list[str]:
    keys: list[str] = []
    seen = set()
    for key in schema_keys() + menu_keys() + papyrus_keys():
        if key and key not in seen:
            seen.add(key)
            keys.append(key)
    return keys


def load_flat(path: Path) -> dict:
    try:
        data = json.loads(path.read_text(encoding="utf-8-sig"))
    except (OSError, json.JSONDecodeError) as exc:
        print(f"{path.name}: cannot be read: {exc}")
        return {}
    return {k: v for k, v in data.items() if isinstance(v, str) and not k.startswith("$")}


def translation_files(paths: list[str]) -> tuple[list[Path], bool]:
    """Every translation file named by paths; without paths, translations/.

    A path may be one JSON file or a folder (its *.json files, template.json
    excluded). This is the same tool a translator runs outside the repository,
    so a file dropped in Data\\SKSE\\Plugins\\SLOVE\\lang can be checked
    directly instead of having to live in translations/.
    """
    if paths:
        roots = [Path(p).expanduser() for p in paths]
    elif TRANSLATIONS.is_dir():
        roots = [TRANSLATIONS]
    else:
        roots = [LANG]
    files: list[Path] = []
    ok = True
    for root in roots:
        if root.is_dir():
            files.extend(p for p in sorted(root.glob("*.json")) if p.name.lower() != "template.json")
        elif root.is_file():
            if root.name.lower() == "template.json":
                print(f"{root}: template.json is not a translation", file=sys.stderr)
                ok = False
            else:
                files.append(root)
        else:
            print(f"{root}: not found", file=sys.stderr)
            ok = False
    unique: list[Path] = []
    seen = set()
    for path in files:
        key = path.resolve()
        if key not in seen:
            seen.add(key)
            unique.append(path)
    return unique, ok


def report(paths: list[str]) -> int:
    keys = template_keys()
    print(f"{len(keys)} key(s) in the menu")
    files, ok = translation_files(paths)
    failed = not ok
    for path in files:
        values = load_flat(path)
        missing = [k for k in keys if not values.get(k)]
        orphaned = [k for k in values if k not in keys]
        print(f"{path.name}: {len(values)} translation(s), {len(missing)} MISSING, {len(orphaned)} ORPHANED")
        for key in missing[:20]:
            print(f"  MISSING  {key}")
        if len(missing) > 20:
            print(f"  ... and {len(missing) - 20} more")
        for key in orphaned[:20]:
            print(f"  ORPHANED {key}")
    if not files:
        print("no language files yet")
    return 1 if failed else 0


def write_template() -> int:
    keys = template_keys()
    LANG.mkdir(parents=True, exist_ok=True)
    data = {key: "" for key in keys}
    TEMPLATE.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8", newline="\n")
    print(f"wrote {TEMPLATE} with {len(keys)} key(s)")
    return 0


def placeholders(text: str) -> list[str]:
    out = []
    for m in re.finditer(r"\{\}|%[-+ 0#]*\d*(?:\.\d+)?[a-zA-Z%]", text):
        if m.group(0) != "%%":
            out.append(m.group(0))
    return out


def check_translations(paths: list[str]) -> int:
    keys = template_keys()
    files, ok = translation_files(paths)
    failed = not ok
    if not files:
        print("no translations to check")
        return 1 if failed else 0
    for path in files:
        try:
            data = json.loads(path.read_text(encoding="utf-8-sig"))
        except (OSError, json.JSONDecodeError) as exc:
            print(f"FAIL {path.name}: {exc}")
            failed = True
            continue
        values = {k: v for k, v in data.items() if isinstance(v, str) and not k.startswith("$")}
        missing = [k for k in keys if not values.get(k)]
        orphaned = [k for k in values if k not in keys]
        bad = [k for k in keys if k in values and placeholders(k) != placeholders(values[k])]
        print(f"{path.name}: {len(values)} translation(s), {len(missing)} missing, {len(orphaned)} orphaned, {len(bad)} placeholder mismatch(es)")
        for key in (missing + orphaned + bad)[:20]:
            print(f"  {key}")
        failed = failed or bool(missing or orphaned or bad)
    return 1 if failed else 0


def check() -> int:
    keys = template_keys()
    if not TEMPLATE.is_file():
        print(f"FAIL: {TEMPLATE} is missing - run --write-template")
        return 1
    current = load_flat(TEMPLATE)
    missing = [k for k in keys if k not in current]
    orphaned = [k for k in current if k not in keys]
    filled = [k for k, v in current.items() if v.strip()]
    if missing or orphaned or filled:
        for key in missing:
            print(f"MISSING  {key}")
        for key in orphaned:
            print(f"ORPHANED {key}")
        for key in filled:
            print(f"VALUE SET {key}")
        print("FAIL: template.json is out of date or no longer an empty template - run --write-template")
        return 1
    print(f"template.json is in step ({len(keys)} key(s))")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--write-template", action="store_true")
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--check-translations", action="store_true")
    parser.add_argument(
        "paths",
        nargs="*",
        metavar="FILE_OR_FOLDER",
        help="translation file(s) or folder(s); default: translations/, else the shipped lang folder",
    )
    args = parser.parse_args()
    if args.write_template:
        return write_template()
    if args.check:
        return check()
    if args.check_translations:
        return check_translations(args.paths)
    return report(args.paths)


if __name__ == "__main__":
    sys.exit(main())
