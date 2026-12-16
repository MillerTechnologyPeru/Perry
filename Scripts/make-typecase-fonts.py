#!/usr/bin/env python3
"""Writes the fonts of Tests/Fixtures/Darwin/Typecase, which are Perry's own.

    Scripts/make-typecase-fonts.py [directory]

Their letters are boxes, so every metric is a round number, and they have the
tables Core Text's font functions answer from:

    TypecaseOne.ttf   "Perry Typecase": weight and hidden test axes with named
                      instances, features with names, a ligature with a caret,
                      vertical metrics, names in English and French
    TypecaseBold.ttf  the same family's bold
    TypecaseTwo.ttc   two faces of another family in one file

And Letterpress.ttf for the fixture beside it, Letterpress, "Perry Letterpress":
at 20 points each of its boxes and advances is a whole number of pixels, so
where text is drawn can be read from the pixels.
"""
import struct
import sys
from pathlib import Path

UPEM = 1000


def pack(form, *values):
    return struct.pack(">" + form, *values)


def fixed(value):
    return int(round(value * 65536)) & 0xFFFFFFFF


def f2dot14(value):
    return int(round(value * 16384))


# Name, character, advance, box (left, bottom, right, top), height advance, top side bearing.
GLYPHS = [
    (".notdef", None, 500, (50, 0, 450, 700), 1000, 100),
    ("space", 0x20, 250, None, 1000, 0),
    ("A", 0x41, 700, (50, 0, 650, 700), 1000, 150),
    ("B", 0x42, 600, (60, 0, 560, 700), 1000, 150),
    ("a", 0x61, 500, (40, 0, 460, 500), 900, 200),
    ("f", 0x66, 300, (20, 0, 290, 720), 1000, 130),
    ("i", 0x69, 250, (50, 0, 200, 690), 1000, 160),
    ("f_i", None, 540, (20, 0, 500, 720), 1000, 130),
    ("a.alt", None, 520, (30, 0, 490, 520), 900, 180),
    ("a.sc", None, 560, (30, 0, 530, 540), 900, 160),
    ("uni4E00", 0x4E00, 1000, (50, 300, 950, 400), 1000, 450),
    ("bar", 0x7C, 200, (80, -200, 120, 800), 1200, 50),
]
INDEX = {glyph[0]: index for index, glyph in enumerate(GLYPHS)}

LETTERPRESS = [
    (".notdef", None, 500, (50, 0, 450, 700), 1000, 100),
    ("space", 0x20, 250, None, 1000, 0),
    ("A", 0x41, 700, (50, 0, 650, 700), 1000, 100),
    ("B", 0x42, 600, (50, 0, 550, 700), 1000, 100),
    ("a", 0x61, 500, (50, 0, 450, 500), 1000, 300),
    ("f", 0x66, 300, (50, 0, 250, 700), 1000, 100),
    ("i", 0x69, 250, (50, 0, 200, 700), 1000, 100),
    ("f_i", None, 500, (50, 0, 450, 750), 1000, 50),
    ("a.alt", None, 500, (50, 0, 450, 550), 1000, 250),
    ("a.sc", None, 550, (50, 0, 500, 550), 1000, 250),
    ("hyphen", 0x2D, 400, (50, 250, 350, 300), 1000, 500),
    ("ellipsis", 0x2026, 900, (50, 0, 850, 100), 1000, 700),
    ("uni4E00", 0x4E00, 1000, (50, 300, 950, 400), 1000, 400),
    ("alef", 0x5D0, 650, (50, 0, 600, 650), 1000, 150),
    ("bet", 0x5D1, 550, (50, 0, 500, 600), 1000, 200),
]


def glyf_and_loca(widen):
    data, offsets = b"", [0]
    for _, _, _, box, _, _ in GLYPHS:
        if box:
            left, bottom, right, top = box
            right += widen
            points = [(left, bottom), (left, top), (right, top), (right, bottom)]
            glyph = pack("hhhhh", 1, left, bottom, right, top) + pack("HH", 3, 0) + bytes([1] * 4)
            for axis in (0, 1):
                last = 0
                for point in points:
                    glyph += pack("h", point[axis] - last)
                    last = point[axis]
            data += glyph + b"\0" * (-len(glyph) % 4)
        offsets.append(len(data))
    return data, b"".join(pack("I", offset) for offset in offsets)


def cmap():
    characters = sorted((glyph[1], index) for index, glyph in enumerate(GLYPHS) if glyph[1])
    segments = [(code, code, index - code) for code, index in characters] + [(0xFFFF, 0xFFFF, 1)]
    count = len(segments)
    power = 1
    while power * 2 <= count:
        power *= 2
    body = pack("HHHH", count * 2, power * 2, power.bit_length() - 1, (count - power) * 2)
    body += b"".join(pack("H", end) for _, end, _ in segments) + pack("H", 0)
    body += b"".join(pack("H", start) for start, _, _ in segments)
    body += b"".join(pack("H", delta & 0xFFFF) for _, _, delta in segments) + pack("H", 0) * count
    subtable = pack("HHH", 4, len(body) + 6, 0) + body
    return pack("HH", 0, 2) + pack("HHI", 0, 3, 20) + pack("HHI", 3, 1, 20) + subtable


def name(entries):
    """entries: (language, identifier, text)"""
    records, storage = b"", b""
    for language, identifier, text in sorted(entries):
        data = text.encode("utf-16-be")
        records += pack("HHHHHH", 3, 1, language, identifier, len(data), len(storage))
        storage += data
    return pack("HHH", 0, len(entries), 6 + len(records)) + records + storage


def post(angle, fixed_pitch):
    names = b"".join(bytes([len(glyph[0])]) + glyph[0].encode() for glyph in GLYPHS)
    header = pack("IIhhIIIII", 0x00020000, fixed(angle), -100, 50, fixed_pitch, 0, 0, 0, 0)
    return header + pack("H", len(GLYPHS)) + b"".join(pack("H", 258 + i) for i in range(len(GLYPHS))) + names


def coverage(glyphs):
    glyphs = sorted(glyphs)
    return pack("HH", 1, len(glyphs)) + b"".join(pack("H", glyph) for glyph in glyphs)


def gsub():
    def single(source, target):
        return pack("HHh", 1, 6, target - source) + coverage([source])

    ligature = pack("HHH", INDEX["f_i"], 2, INDEX["i"])
    ligature_set = pack("HH", 1, 4) + ligature
    liga = pack("HHHH", 1, 8 + len(ligature_set), 1, 8) + ligature_set + coverage([INDEX["f"]])
    subtables = [
        (4, liga),
        (1, single(INDEX["a"], INDEX["a.sc"])),
        (1, single(INDEX["a"], INDEX["a.alt"])),
    ]
    # ss01 has a name (256): its parameters follow its table.
    features = [(b"liga", 0, False), (b"smcp", 1, False), (b"ss01", 2, True)]
    feature_list, tables = pack("H", len(features)), b""
    start = 2 + 6 * len(features)
    for tag, lookup, named in features:
        feature_list += tag + pack("H", start + len(tables))
        tables += pack("HHH", 6 if named else 0, 1, lookup) + (pack("HH", 0, 256) if named else b"")
    feature_list += tables
    lang_sys = pack("HHH", 0, 0xFFFF, len(features)) + b"".join(pack("H", i) for i in range(len(features)))
    script = pack("HH", 4, 0) + lang_sys
    script_list = pack("H", 2) + b"DFLT" + pack("H", 14) + b"latn" + pack("H", 14) + script
    lookups, body = pack("H", len(subtables)), b""
    start = 2 + 2 * len(subtables)
    for kind, subtable in subtables:
        lookups += pack("H", start + len(body))
        body += pack("HHHH", kind, 0, 1, 8) + subtable
    lookups += body
    features_at = 10 + len(script_list)
    return pack("HHHHH", 1, 0, 10, features_at, features_at + len(feature_list)) + script_list + feature_list + lookups


def gdef():
    caret = pack("HH", 1, 4) + pack("Hh", 1, 290)
    covered = coverage([INDEX["f_i"]])
    carets = pack("HHH", 6 + len(caret), 1, 6) + caret + covered
    classes = pack("HHH", 2, 1, INDEX["f_i"]) + pack("HH", INDEX["f_i"], 2)
    return pack("HHHHHH", 1, 0, 12, 0, 12 + len(classes), 0) + classes + carets


def fvar(axes, instances):
    data = pack("HHHHHHHH", 1, 0, 16, 2, len(axes), 20, len(instances), 4 + 4 * len(axes))
    for tag, low, default, high, flags, identifier in axes:
        data += tag + pack("III", fixed(low), fixed(default), fixed(high)) + pack("HH", flags, identifier)
    for identifier, values in instances:
        data += pack("HH", identifier, 0) + b"".join(pack("I", fixed(value)) for value in values)
    return data


def gvar(axes):
    """Full weight makes each letter, and its advance, 100 units wider."""
    def deltas(values):
        data, index = b"", 0
        while index < len(values):
            if values[index] == 0:
                end = index
                while end < len(values) and values[end] == 0 and end - index < 64:
                    end += 1
                data += bytes([0x80 | (end - index - 1)])
            else:
                end = index
                while end < len(values) and values[end] != 0 and end - index < 64:
                    end += 1
                data += bytes([0x40 | (end - index - 1)]) + b"".join(pack("h", value) for value in values[index:end])
            index = end
        return data

    glyphs, offsets = b"", [0]
    for _, _, _, box, _, _ in GLYPHS:
        points = [0, 0, 100, 100] if box else []
        serialized = b"\0" + deltas(points + [0, 100, 0, 0]) + deltas([0] * (len(points) + 4))
        peak = b"".join(pack("h", f2dot14(1 if index == 0 else 0)) for index in range(len(axes)))
        header = pack("HH", len(serialized), 0x8000 | 0x2000) + peak
        glyph = pack("HH", 1, 4 + len(header)) + header + serialized
        glyphs += glyph + b"\0" * (-len(glyph) % 4)
        offsets.append(len(glyphs))
    start = 20 + 4 * len(offsets)
    return (pack("HHHHIHHI", 1, 0, len(axes), 0, start, len(GLYPHS), 1, start)
            + b"".join(pack("I", offset) for offset in offsets) + glyphs)


def tables(family, style, postscript, weight=400, width=5, italic=False, variable=False, widen=0, mono=False):
    glyf, loca = glyf_and_loca(widen)
    bold = weight >= 600
    selection = (1 if italic else 0) | (0x20 if bold else 0) | (0 if italic or bold else 0x40)
    full = family if style == "Regular" else f"{family} {style}"
    entries = [
        (0x409, 0, "Made by Perry's tests"), (0x409, 1, family), (0x409, 2, style), (0x409, 3, f"{postscript};1"),
        (0x409, 4, full), (0x409, 5, "Version 1.5"), (0x409, 6, postscript), (0x409, 8, "Perry"),
        (0x409, 9, "A script"), (0x409, 14, "https://example.com/license"), (0x409, 19, "A fine fib"),
        (0x40C, 1, f"{family} en français"), (0x40C, 4, f"{full} en français"), (0x409, 256, "Round a"),
    ]
    if variable:
        entries += [(0x409, 257, "Weight"), (0x409, 258, "Test"), (0x409, 259, "Heavy"), (0x409, 260, "Light")]
    angle = -12 if italic else 0
    result = {
        b"OS/2": pack("HhHHHhhhhhhhhhhh", 4, 500, weight, width, 0, 650, 600, 0, 75, 650, 600, 0, 350, 50, 300, 0x0800)
        + bytes(10) + pack("IIII", 1, 0, 0, 0) + b"PRRY" + pack("HHH", selection, 0x20, 0x4E00)
        + pack("hhhHH", 800, -200, 100, 900, 300) + pack("II", 1, 0) + pack("hhHHH", 500, 700, 0, 0x20, 2),
        b"cmap": cmap(),
        b"glyf": glyf,
        b"head": pack("IIIIHHQQhhhhHHhhh", 0x00010000, fixed(1.5), 0, 0x5F0F3CF5, 0x000B, UPEM, 3600000000, 3600000000,
                      20, -200, 950 + widen, 800, (1 if bold else 0) | (2 if italic else 0), 8, 2, 1, 0),
        b"hhea": pack("IhhhHhhhhhhhhhhhH", 0x00010000, 800, -200, 100, 1000 + widen, 20, 0, 950 + widen, 1, 0, 0, 0, 0, 0, 0, 0, len(GLYPHS)),
        b"hmtx": b"".join(pack("Hh", glyph[2] + widen, glyph[3][0] if glyph[3] else 0) for glyph in GLYPHS),
        b"loca": loca,
        b"maxp": pack("IHHHHHHHHHHHHHH", 0x00010000, len(GLYPHS), 4, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0),
        b"name": name(entries),
        b"post": post(angle, 1 if mono else 0),
        b"vhea": pack("IhhhHhhhhhhhhhhhH", 0x00011000, 500, -500, 0, 1200, 0, 0, 1000, 0, 1, 0, 0, 0, 0, 0, 0, len(GLYPHS)),
        b"vmtx": b"".join(pack("Hh", glyph[4], glyph[5]) for glyph in GLYPHS),
        b"GSUB": gsub(),
        b"GDEF": gdef(),
    }
    if variable:
        axes = [(b"wght", 100, 400, 900, 0, 257), (b"TEST", -10, 0, 10, 1, 258)]
        result[b"fvar"] = fvar(axes, [(259, (900, 0)), (260, (100, 0))])
        result[b"gvar"] = gvar(axes)
    return result


def checksum(data):
    data += b"\0" * (-len(data) % 4)
    return sum(struct.unpack(f">{len(data) // 4}I", data)) & 0xFFFFFFFF


def font(tables, base=0):
    """A font file, or one face of a collection that starts at base."""
    count, power = len(tables), 1
    while power * 2 <= count:
        power *= 2
    directory = pack("IHHHH", 0x00010000, count, power * 16, power.bit_length() - 1, (count - power) * 16)
    offset, body, head = 12 + 16 * count, b"", 0
    for tag in sorted(tables):
        data = tables[tag]
        if tag == b"head":
            head = offset + len(body)
        directory += tag + pack("III", checksum(data), base + offset + len(body), len(data))
        body += data + b"\0" * (-len(data) % 4)
    file = bytearray(directory + body)
    file[head + 8:head + 12] = pack("I", (0xB1B0AFBA - checksum(bytes(file))) & 0xFFFFFFFF)
    return bytes(file)


def collection(faces):
    header, data = 12 + 4 * len(faces), b""
    offsets = []
    for face in faces:
        offsets.append(header + len(data))
        data += font(face, base=header + len(data))
    return b"ttcf" + pack("II", 0x00010000, len(faces)) + b"".join(pack("I", offset) for offset in offsets) + data


default = Path(__file__).parent.parent / "Tests/Fixtures/Darwin/Typecase"
directory = Path(sys.argv[1]) if len(sys.argv) > 1 else default
(directory / "TypecaseOne.ttf").write_bytes(font(tables("Perry Typecase", "Regular", "PerryTypecase-Regular", variable=True)))
(directory / "TypecaseBold.ttf").write_bytes(font(tables("Perry Typecase", "Bold", "PerryTypecase-Bold", weight=700, widen=80)))
(directory / "TypecaseTwo.ttc").write_bytes(collection([
    tables("Perry Pair", "Italic", "PerryPair-Italic", italic=True),
    tables("Perry Pair", "Condensed", "PerryPair-Condensed", width=3, mono=True),
]))

GLYPHS = LETTERPRESS
INDEX = {glyph[0]: index for index, glyph in enumerate(GLYPHS)}
letterpress = directory if len(sys.argv) > 1 else default.parent / "Letterpress"
(letterpress / "Letterpress.ttf").write_bytes(font(tables("Perry Letterpress", "Regular", "PerryLetterpress")))
