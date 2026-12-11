#!/usr/bin/env python3
"""Fail when user-facing Satchel copy contains banned wording, '!', or emoji."""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

BANNED = [
    r"\boops\b",
    r"\benjoy\b",
    r"\bgreat\b",
    r"\bsorry\b",
    r"\bunfortunately\b",
    r"\bawesome\b",
    r"\bwonderful\b",
    r"\bamazing\b",
    r"\byay\b",
    r"something went wrong",
    r"\bmight\b",
    r"could potentially",
    r"\bmay\b",
    r"in many cases",
    r"\bsimply\b",
    r"\bjust\b",
    r"\beasily\b",
    r"\bexperience\b",
    r"\bsolution\b",
    r"\bseamless\b",
    r"\bpowerful\b",
    r"\brobust\b",
    r"\binsights\b",
    r"\bunlock\b",
    r"\bstreamline\b",
    r"\beffortless\b",
    r"\belevate\b",
    r"at your fingertips",
    r"all in one place",
    r"swiss army",
    r"get started",
    r"drag and drop to begin",
]
BANNED_RE = re.compile("|".join(BANNED), re.IGNORECASE)
EMOJI_RE = re.compile(r"[\U0001F300-\U0001FAFF\u2600-\u27BF]")
CALL_RE = re.compile(
    r"(?:Text|Button|TextField|Label|Toggle|sectionTitle|stat)\(\s*\"((?:\\.|[^\"\\])*)\""
    r"|title:\s*\"((?:\\.|[^\"\\])*)\""
    r"|prompt:\s*\"((?:\\.|[^\"\\])*)\""
    r"|actionTitle:\s*\"((?:\\.|[^\"\\])*)\""
    r"|help\(\s*\"((?:\\.|[^\"\\])*)\""
    r"|confirmationDialog\(\s*\"((?:\\.|[^\"\\])*)\""
    r"|message:\s*\"((?:\\.|[^\"\\])*)\""
    r"|(?:message|info)\s*=\s*\"((?:\\.|[^\"\\])*)\""
    r"|return\s*\[\s*\"((?:\\.|[^\"\\])*)\"",
)
SKIP_SWIFT = {
    "SelfTest.swift",
    "Perf.swift",
    "PDFSamples.swift",
    "Snapshot.swift",
    "Demo.swift",
    "TabHitTest.swift",
    "Logging.swift",
}


def catalog_strings(text):
    found = []
    for match in re.finditer(
        r"t\(\s*\.[A-Za-z0-9]+,\s*\"((?:\\.|[^\"\\])*)\",\s*\.[A-Za-z0-9]+,\s*\n?\s*\"((?:\\.|[^\"\\])*)\"",
        text,
    ):
        found.append(match.group(1))
        found.append(match.group(2))
    return found


def return_strings(text):
    return re.findall(r"return \"((?:\\.|[^\"\\])*)\"", text)


def reason_strings(text):
    return re.findall(r"reason:\s*\"((?:\\.|[^\"\\])*)\"", text)


def call_strings(text):
    found = []
    for match in CALL_RE.finditer(text):
        found.extend(group for group in match.groups() if group is not None)
    return found


def plist_usage(text):
    found = []
    for match in re.finditer(
        r"<key>(NS\w+UsageDescription)</key>\s*<string>([^<]*)</string>",
        text,
    ):
        found.append(match.group(2))
    return found


def collect():
    items = []
    catalog = (ROOT / "SatchelCore/Sources/SatchelCore/Catalog.swift").read_text()
    for value in catalog_strings(catalog):
        items.append(("SatchelCore/Sources/SatchelCore/Catalog.swift", value))
    models = (ROOT / "SatchelCore/Sources/SatchelCore/Models.swift").read_text()
    for value in return_strings(models):
        items.append(("SatchelCore/Sources/SatchelCore/Models.swift", value))
    permissions = (ROOT / "SatchelCore/Sources/SatchelCore/Permissions.swift").read_text()
    for value in reason_strings(permissions):
        items.append(("SatchelCore/Sources/SatchelCore/Permissions.swift", value))
    for value in return_strings(permissions):
        items.append(("SatchelCore/Sources/SatchelCore/Permissions.swift", value))
    plist = (ROOT / "Satchel/Info.plist").read_text()
    for value in plist_usage(plist):
        items.append(("Satchel/Info.plist", value))
    for path in sorted((ROOT / "Satchel").glob("*.swift")):
        if path.name in SKIP_SWIFT:
            continue
        for value in call_strings(path.read_text()):
            items.append((f"Satchel/{path.name}", value))
    readme = (ROOT / "README.md").read_text()
    items.append(("README.md", readme))
    return items


def problems(label, value):
    hits = []
    match = BANNED_RE.search(value)
    if match:
        hits.append(f"banned '{match.group(0)}'")
    if "!" in value:
        hits.append("exclamation")
    if EMOJI_RE.search(value):
        hits.append("emoji")
    if label == "README.md" and ("—" in value or "–" in value):
        hits.append("em dash")
    return hits


def main():
    items = collect()
    failures = []
    for label, value in items:
        for hit in problems(label, value):
            snippet = value.replace("\n", " ")[:140]
            failures.append(f"{label}: {hit}: {snippet}")
    print(f"copy scan {len(items)} strings, {len(failures)} hits")
    for line in failures:
        print(line)
    if failures:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
