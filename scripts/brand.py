#!/usr/bin/env python3
"""Puts our own name on a copy of the source, just before it is compiled.

The files in src/ keep Veylit's name, so that Veylit's fixes merge in without conflicts.
Run by scripts/build-island.sh on a temporary copy, never on the repository itself.

Usage: brand.py <copy of the repository> <app name> <bundle id>
"""
import pathlib
import plistlib
import re
import sys

OLD_ID = "app.veylit.mac"
KEEP = {"Fork.swift", "Updater.swift", "Stats.swift"}  # credits, and code that stays switched off


def main(root: pathlib.Path, name: str, bundle_id: str) -> None:
    if not re.fullmatch(r"[A-Za-z][A-Za-z0-9 ]{0,29}", name):
        sys.exit("APP_NAME takes letters, digits and spaces, 30 at most.")
    if not re.fullmatch(r"[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+", bundle_id):
        sys.exit("BUNDLE_ID looks like local.island.mac.")
    scheme = re.sub(r"[^a-z0-9]", "", name.lower())

    for path in sorted((root / "src").glob("*.swift")):
        if path.name in KEEP:
            continue
        text = path.read_text(encoding="utf-8")
        new = text.replace(OLD_ID, bundle_id)
        new = new.replace('url.scheme == "veylit"', f'url.scheme == "{scheme}"').replace("veylit://", f"{scheme}://")
        new = re.sub(r"\bVeylit\b", name, new)
        if new != text:
            path.write_text(new, encoding="utf-8")

    plist_path = root / "assets" / "Info.plist"
    with plist_path.open("rb") as f:
        info = plistlib.load(f)

    def rename(value):
        if isinstance(value, str):
            return re.sub(r"\bVeylit\b", name, value.replace(OLD_ID, bundle_id))
        if isinstance(value, list):
            return [rename(v) for v in value]
        if isinstance(value, dict):
            return {k: rename(v) for k, v in value.items()}
        return value

    info = rename(info)
    info["CFBundleURLTypes"][0]["CFBundleURLSchemes"] = [scheme]
    with plist_path.open("wb") as f:
        plistlib.dump(info, f)

    build = root / "scripts" / "build.sh"
    text = build.read_text(encoding="utf-8")
    for old, new in [
        ("Veylit.app", f"{name}.app"),
        ("Veylit.dmg", f"{name}.dmg"),
        ('Contents/MacOS/Veylit"', f'Contents/MacOS/{name}"'),
        ('-volname "Veylit"', f'-volname "{name}"'),
        ("Veylit Self-Signed", f"{name} Self-Signed"),
    ]:
        if old not in text:
            sys.exit(f"scripts/build.sh no longer has {old!r}. Veylit changed its build: update scripts/brand.py.")
        text = text.replace(old, new)
    build.write_text(text, encoding="utf-8")

    guide = root / "docs" / "GETTING-STARTED.md"
    guide.write_text(re.sub(r"\bVeylit\b", name, guide.read_text(encoding="utf-8"))
                     + "\n\nThis app is a modified copy of Veylit (https://github.com/code-savan/veylit), MIT licensed.\n",
                     encoding="utf-8")
    print(f"Branded as {name} ({bundle_id}), links open with {scheme}://")


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    main(pathlib.Path(sys.argv[1]).resolve(), sys.argv[2], sys.argv[3])
