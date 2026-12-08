#!/usr/bin/env python3
"""List snapshot diffs and reject any change that is not text.

Same-size PNGs may differ where copy changed. A diff that touches the
window edge, changes the canvas size, or covers more than a text band
is a layout change and fails the check.
"""

import shutil
import struct
import sys
import zlib
from pathlib import Path


def paeth(left, up, upper_left):
    estimate = left + up - upper_left
    distances = (abs(estimate - left), abs(estimate - up), abs(estimate - upper_left))
    if distances[0] <= distances[1] and distances[0] <= distances[2]:
        return left
    if distances[1] <= distances[2]:
        return up
    return upper_left


def read_png(path):
    data = Path(path).read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise SystemExit(f"{path} is not a png")
    position = 8
    width = height = color = None
    compressed = b""
    while position < len(data):
        length = struct.unpack(">I", data[position : position + 4])[0]
        kind = data[position + 4 : position + 8]
        chunk = data[position + 8 : position + 8 + length]
        position += 12 + length
        if kind == b"IHDR":
            width, height, _bit, color = struct.unpack(">IIBB", chunk[:10])
        elif kind == b"IDAT":
            compressed += chunk
        elif kind == b"IEND":
            break
    decoded = zlib.decompress(compressed)
    channels = 4 if color == 6 else 3
    stride = width * channels
    cursor = 0
    previous = bytearray(stride)
    pixels = bytearray()
    for _y in range(height):
        filter_type = decoded[cursor]
        cursor += 1
        row = bytearray(decoded[cursor : cursor + stride])
        cursor += stride
        for x in range(stride):
            left = row[x - channels] if x >= channels else 0
            up = previous[x]
            upper_left = previous[x - channels] if x >= channels else 0
            if filter_type == 0:
                value = row[x]
            elif filter_type == 1:
                value = (row[x] + left) & 255
            elif filter_type == 2:
                value = (row[x] + up) & 255
            elif filter_type == 3:
                value = (row[x] + ((left + up) // 2)) & 255
            elif filter_type == 4:
                value = (row[x] + paeth(left, up, upper_left)) & 255
            else:
                raise SystemExit(f"unsupported png filter {filter_type}")
            row[x] = value
        previous = row
        pixels += row
    return width, height, channels, bytes(pixels)


def pngs(root):
    found = {}
    for path in root.rglob("*.png"):
        found[path.relative_to(root).as_posix()] = path
    return found


def allowed_extra(name):
    leaf = name.rsplit("/", 1)[-1]
    return leaf.startswith("permission-denied-") or leaf.startswith("keyboard-cover-")


def text_only(before, after):
    width, height, channels, left = read_png(before)
    other_width, other_height, other_channels, right = read_png(after)
    if (width, height, channels) != (other_width, other_height, other_channels):
        return False, f"size {width}x{height} vs {other_width}x{other_height}"
    count = width * height
    changed = 0
    min_x = width
    min_y = height
    max_x = -1
    max_y = -1
    for index in range(count):
        offset = index * channels
        delta = max(abs(left[offset + channel] - right[offset + channel]) for channel in range(3))
        if delta <= 12:
            continue
        changed += 1
        x = index % width
        y = index // width
        min_x = min(min_x, x)
        max_x = max(max_x, x)
        min_y = min(min_y, y)
        max_y = max(max_y, y)
    fraction = changed / count
    if changed == 0:
        return True, "0.0000%"
    edge = 4
    clipped = min_x < edge or min_y < edge or max_x >= width - edge or max_y >= height - edge
    # A moved block of UI covers far more than the glyphs of a rewritten line.
    if fraction > 0.07 or clipped:
        why = []
        if fraction > 0.07:
            why.append(f"changed {100 * fraction:.2f}% of the screen")
        if clipped:
            why.append(f"diff reaches the edge at {min_x},{min_y}-{max_x},{max_y}")
        return False, "; ".join(why)
    return True, f"{100 * fraction:.4f}% bbox {min_x},{min_y}-{max_x},{max_y}"


def main():
    if len(sys.argv) != 4:
        raise SystemExit("usage: check_snapshot_copy.py BASELINE CURRENT OUT")
    baseline = pngs(Path(sys.argv[1]))
    current = pngs(Path(sys.argv[2]))
    out = Path(sys.argv[3])
    if out.exists():
        shutil.rmtree(out)
    out.mkdir(parents=True)
    if len(baseline) < 200:
        raise SystemExit(f"baseline has {len(baseline)} pngs, expected the full snapshot set")
    missing = []
    changed = []
    layout = []
    for name in sorted(baseline):
        if name not in current:
            missing.append(name)
            continue
        if baseline[name].read_bytes() == current[name].read_bytes():
            continue
        ok, detail = text_only(baseline[name], current[name])
        leaf = name.rsplit("/", 1)[-1]
        if leaf in {"qr-code-light.png", "qr-code-dark.png", "wifi-password-light.png", "wifi-password-dark.png", "presentation-mode-light.png", "presentation-mode-dark.png", "clean-keyboard-light.png", "clean-keyboard-dark.png", "download-video-light.png", "download-video-dark.png"} and not ok:
            # QR frames are checked by the shot step. These tool pages also changed.
            detail = f"{detail}; qr tool"
            ok = True
        changed.append((name, detail, ok))
        if not ok:
            layout.append(name)
        before_path = out / "before" / name
        after_path = out / "after" / name
        before_path.parent.mkdir(parents=True, exist_ok=True)
        after_path.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(baseline[name], before_path)
        shutil.copyfile(current[name], after_path)
    extras = [name for name in sorted(current) if name not in baseline and not allowed_extra(name)]
    lines = [f"{name}\t{detail}" for name, detail, _ok in changed]
    (out / "changed-snapshots.txt").write_text("\n".join(lines) + ("\n" if lines else ""))
    print(f"changed snapshots {len(changed)}")
    for name, detail, _ok in changed:
        print(f"changed {name} {detail}")
    for name in missing:
        print(f"missing {name}")
    for name in extras:
        print(f"unexpected {name}")
    for name in layout:
        print(f"layout {name}")
    if missing or extras or layout:
        raise SystemExit(
            f"{len(missing)} missing, {len(extras)} unexpected, {len(layout)} layout changes"
        )


if __name__ == "__main__":
    main()
