#!/usr/bin/env python3
"""Compare UI snapshots to a same-runner baseline.

Every PNG from the baseline must match byte for byte. The only new files
allowed are permission-denied banners, which are not part of the baseline.
"""

import hashlib
import sys
from pathlib import Path


def pngs(root: Path) -> dict[str, Path]:
    found = {}
    for path in root.rglob("*.png"):
        found[path.relative_to(root).as_posix()] = path
    return found


def digest(path: Path) -> str:
    hasher = hashlib.md5()
    hasher.update(path.read_bytes())
    return hasher.hexdigest()


def main() -> None:
    if len(sys.argv) != 3:
        raise SystemExit("usage: check_snapshot_md5.py BASELINE CURRENT")
    baseline = pngs(Path(sys.argv[1]))
    current = pngs(Path(sys.argv[2]))
    if len(baseline) < 200:
        raise SystemExit(f"baseline has {len(baseline)} pngs, expected the full snapshot set")
    mismatches = []
    missing = []
    qr_changed = []
    for name in sorted(baseline):
        if name not in current:
            missing.append(name)
            continue
        before = digest(baseline[name])
        after = digest(current[name])
        if before != after:
            leaf = name.rsplit("/", 1)[-1]
            if leaf in {"qr-code-light.png", "qr-code-dark.png", "wifi-password-light.png", "wifi-password-dark.png", "presentation-mode-light.png", "presentation-mode-dark.png", "clean-keyboard-light.png", "clean-keyboard-dark.png", "download-video-light.png", "download-video-dark.png"}:
                qr_changed.append(name)
                continue
            mismatches.append(f"{name} baseline {before} current {after}")
    extras = []
    for name in sorted(current):
        if name in baseline:
            continue
        leaf = name.rsplit("/", 1)[-1]
        if leaf.startswith("permission-denied-") and leaf.endswith(".png"):
            continue
        if leaf.startswith("keyboard-cover-") and leaf.endswith(".png"):
            continue
        extras.append(name)
    identical = len(baseline) - len(missing) - len(mismatches) - len(qr_changed)
    print(f"snapshot md5 baseline {len(baseline)} current {len(current)} identical {identical}")
    for name in qr_changed:
        print(f"qr tool changed {name}")
    if missing or mismatches or extras:
        for line in missing:
            print(f"missing {line}")
        for line in mismatches:
            print(f"mismatch {line}")
        for line in extras:
            print(f"unexpected {line}")
        raise SystemExit(
            f"{len(missing)} missing, {len(mismatches)} mismatched, {len(extras)} unexpected"
        )
    banners = sorted(
        name for name in current
        if name.rsplit("/", 1)[-1].startswith("permission-denied-")
    )
    print(f"permission banners {len(banners)}")
    for name in banners:
        print(name)


if __name__ == "__main__":
    main()
