#!/usr/bin/env python3
"""Require the AppKit keyboard cover to match the SwiftUI reference."""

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


def compare(appkit, swiftui):
    width, height, channels, left = read_png(appkit)
    other_width, other_height, other_channels, right = read_png(swiftui)
    if (width, height, channels) != (other_width, other_height, other_channels):
        raise SystemExit(f"{appkit.name} size does not match {swiftui.name}")
    count = width * height
    total = 0
    changed = 0
    for index in range(count):
        offset = index * channels
        deltas = [abs(left[offset + channel] - right[offset + channel]) for channel in range(3)]
        total += sum(deltas)
        if max(deltas) > 12:
            changed += 1
    mean = total / (count * 3)
    fraction = changed / count
    print(f"{appkit.name} meanDelta {mean:.3f} pixelsOver12 {changed} ({100 * fraction:.4f}%)")
    # Text antialiasing between NSTextField and SwiftUI stays under half a channel.
    # A bezel that ignores appearance (white Done in dark mode) is about 1.5.
    return mean <= 0.55 and fraction <= 0.0065


def main():
    root = Path(sys.argv[1])
    pairs = [
        ("keyboard-cover-appkit-light.png", "keyboard-cover-swiftui-light.png"),
        ("keyboard-cover-appkit-dark.png", "keyboard-cover-swiftui-dark.png"),
    ]
    matched = True
    for appkit_name, swiftui_name in pairs:
        appkit = root / appkit_name
        swiftui = root / swiftui_name
        if not appkit.is_file() or not swiftui.is_file():
            raise SystemExit(f"missing keyboard cover snapshot {appkit_name}")
        matched = compare(appkit, swiftui) and matched
    if not matched:
        raise SystemExit("AppKit keyboard cover does not match the SwiftUI cover")


if __name__ == "__main__":
    main()
