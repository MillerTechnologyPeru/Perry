#!/usr/bin/env python3
"""Encode the resources declared by the pinned upstream BitPaint Rez files."""

import argparse
import re
import struct
from pathlib import Path


def pack(fmt, *values):
    return struct.pack(">" + fmt, *values)


def read_rez(path):
    text = path.read_bytes().decode("mac_roman").replace("\r\n", "\n").replace("\r", "\n")
    return re.sub(r"/\*.*?\*/", "", text, flags=re.S)


def pascal(text):
    def escape(match):
        value = match.group(1)
        if value.isdigit():
            return chr(int(value, 8)).encode("latin_1").decode("mac_roman")
        return {"n": "\n", "r": "\r", '"': '"', "\\": "\\"}[value]

    text = re.sub(r'\\([0-7]{3}|[nr"\\])', escape, text)
    data = text.encode("mac_roman")
    if len(data) > 255:
        raise ValueError("BitPaint resource string exceeds 255 bytes")
    return bytes([len(data)]) + data


def rectangle(value):
    return pack("hhhh", *map(int, re.findall(r"-?\d+", value)))


def original_resources(source):
    definitions = read_rez(source / "BitPaint.h")
    rez = read_rez(source / "BitPaint.r")
    ids = {name: int(value) for name, value in re.findall(r"#define\s+(\w+)\s+(\d+)", definitions)}
    menu_flags = {
        name: int(value, 2)
        for name, value in re.findall(r"#define\s+(\w+)\s+0b([01]+)", rez)
    }
    resources = []

    menu_bar = re.search(r"resource 'MBAR' \((\w+), preload\)\s*\{\s*\{([^}]+)\}", rez)
    menu_ids = [ids[name.strip()] for name in menu_bar[2].split(",")]
    resources.append(("MBAR", ids[menu_bar[1]], 4, pack("h", len(menu_ids)) + b"".join(pack("h", n) for n in menu_ids)))

    menus = re.findall(
        r"resource 'MENU' \((\w+), preload\)\s*\{\s*\w+,\s*textMenuProc,\s*"
        r"([^,]+),\s*enabled,\s*(apple|\"[^\"]*\"),\s*\{(.*?)\}\s*\};",
        rez, flags=re.S,
    )
    if len(menus) != 2:
        raise ValueError("Unexpected BitPaint menu declarations")
    for name, flags, title, items in menus:
        if flags.strip() == "AllItems":
            enabled = menu_flags["AllItems"]
        elif flags.strip() == "AllItems & ~MenuItem2":
            enabled = menu_flags["AllItems"] & ~menu_flags["MenuItem2"]
        else:
            raise ValueError(f"Unexpected menu enable flags: {flags}")
        title = "\x14" if title == "apple" else title[1:-1]
        data = pack("hhhhhI", ids[name], 0, 0, 0, 0, (enabled << 1) | 1) + pascal(title)
        for label, key in re.findall(
            r'\"([^\"]*)\",\s*noicon,\s*(nokey|\"[^\"]+\"),\s*nomark,\s*plain',
            items, flags=re.I,
        ):
            data += pascal(label) + bytes([0, 0 if key.lower() == "nokey" else ord(key[1]), 0, 0])
        if len(re.findall(r'\bplain\b', items, flags=re.I)) != 2:
            raise ValueError("Unexpected BitPaint menu items")
        resources.append(("MENU", ids[name], 4, data + b"\0"))

    alert = re.search(r"resource 'ALRT' \((\w+), purgeable\)\s*\{\s*\{([^}]+)\},\s*(\w+),", rez)
    stages = re.findall(r"OK,\s*visible,\s*silent", rez)
    if len(stages) != 4 or "centerMainScreen" not in rez:
        raise ValueError("Unexpected BitPaint alert stage declarations")
    resources.append(("ALRT", ids[alert[1]], 32, rectangle(alert[2]) + pack("hHH", ids[alert[3]], 0x4444, 0x280A)))

    item_list = re.search(r"resource 'DITL' \((\w+), purgeable\)", rez)
    items = re.findall(
        r"\{(\s*\d+,\s*\d+,\s*\d+,\s*\d+)\},\s*(Button|StaticText|Icon)\s*"
        r"\{\s*(enabled|disabled),\s*(\"[^\"]*\"|\d+)\s*\}",
        rez,
    )
    if len(items) != 3:
        raise ValueError("Unexpected BitPaint dialog item list")
    data = pack("h", len(items) - 1)
    for bounds, kind, enabled, value in items:
        type_code = {"Button": 4, "StaticText": 8, "Icon": 32}[kind]
        data += pack("I", 0) + rectangle(bounds) + bytes([type_code | (0x80 if enabled == "disabled" else 0)])
        if kind == "Icon":
            data += b"\0" + pack("h", int(value))
        else:
            data += pascal(value[1:-1])
            if len(data) % 2:
                data += b"\0"
    resources.append(("DITL", ids[item_list[1]], 32, data))

    version = re.search(
        r"resource 'vers' \((\d+)\)\s*\{\s*(0x\w+),\s*(0x\w+),\s*release,\s*(0x\w+),"
        r"\s*verUS,\s*\"([^\"]*)\",\s*\"([^\"]*)\"",
        rez,
    )
    resources.append(("vers", int(version[1]), 0, pack("BBBBH", int(version[2], 16), int(version[3], 16), 0x80, int(version[4], 16), 0)
                      + pascal(version[5]) + pascal(version[6])))

    size = read_rez(source / "Size.r")
    size = re.search(r"resource 'SIZE' \(-1\)\s*\{(.*?)\};", size, flags=re.S)
    flags = [value.strip() for value in size[1].split(",")]
    enabled = {"acceptSuspendResumeEvents", "canBackground", "multiFinderAware", "is32BitCompatible", "isHighLevelEventAware"}
    if len(flags) != 18:
        raise ValueError("Unexpected BitPaint SIZE resource")
    size_flags = sum(1 << (15 - index) for index, flag in enumerate(flags[:16]) if flag in enabled)
    resources.append(("SIZE", -1, 0, pack("HII", size_flags, int(flags[16]), int(flags[17]))))
    resources.append(("carb", 0, 0, b""))
    return resources


def resource_fork(resources):
    groups = {}
    data = bytearray()
    for kind, identifier, attributes, content in resources:
        offset = len(data)
        data += pack("I", len(content)) + content
        groups.setdefault(kind, []).append((identifier, attributes, offset))
    types = bytearray(pack("h", len(groups) - 1))
    references = bytearray()
    first_reference = 2 + 8 * len(groups)
    for kind, entries in groups.items():
        types += kind.encode("ascii") + pack("HH", len(entries) - 1, first_reference + len(references))
        for identifier, attributes, offset in entries:
            references += pack("hh", identifier, -1) + bytes([attributes]) + offset.to_bytes(3, "big") + pack("I", 0)
    resource_map = pack("IhHHH", 0, 0, 0, 28, 28 + len(types) + len(references)) + types + references
    header = pack("IIII", 256, 256 + len(data), len(data), 16 + len(resource_map))
    return header + bytes(256 - len(header)) + data + header + resource_map


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    args.output.write_bytes(resource_fork(original_resources(args.source)))


if __name__ == "__main__":
    main()
