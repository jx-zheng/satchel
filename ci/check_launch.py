#!/usr/bin/env python3
"""Check a real Satchel launch: one visible window, and that window is not blank."""

import json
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


def check_windows(path, id_path):
    windows = json.loads(Path(path).read_text())
    print(f"satchel on-screen windows {len(windows)}")
    for window in windows:
        print(
            f"  id {window['id']} layer {window['layer']} alpha {window['alpha']} "
            f"{window['width']:.0f}x{window['height']:.0f} at {window['x']:.0f},{window['y']:.0f}"
        )
    visible = [window for window in windows if window["layer"] == 0 and window["alpha"] > 0]
    if len(visible) != 1 or len(windows) != len(visible):
        raise SystemExit(
            f"expected exactly one on-screen Satchel window at layer 0 with alpha > 0, saw {len(windows)}"
        )
    Path(id_path).write_text(str(visible[0]["id"]))


def check_pixels(path):
    width, height, channels, pixels = read_png(path)
    counts = {}
    total = width * height
    for index in range(total):
        offset = index * channels
        color = (pixels[offset], pixels[offset + 1], pixels[offset + 2])
        counts[color] = counts.get(color, 0) + 1
    color, count = max(counts.items(), key=lambda item: item[1])
    fraction = count / total
    print(f"{Path(path).name} {width}x{height} top color {color} covers {100 * fraction:.2f}%")
    if fraction > 0.98:
        raise SystemExit(f"{path} is blank: {100 * fraction:.2f}% of pixels are {color}")


def main():
    if sys.argv[1] == "windows":
        check_windows(sys.argv[2], sys.argv[3])
    elif sys.argv[1] == "pixels":
        check_pixels(sys.argv[2])
    else:
        raise SystemExit("usage: check_launch.py windows JSON IDFILE | pixels PNG")


if __name__ == "__main__":
    main()
