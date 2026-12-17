#!/usr/bin/env python3
"""Rewrites an arm64e Mach-O program as arm64, which Perry's loader takes.

    Scripts/arm64e-to-arm64.py <program> <output>

The program is a universal file with an arm64e slice, or that slice alone.
Instructions that sign, check or strip pointers are replaced with plain ones,
and the arm64e chained fixups with the 64-bit offset form arm64 programs use.
The code signature no longer matches, so macOS won't run the result.

It stops at what it can't rewrite: the instructions that load through a signed
pointer or sign general data, and fixups it doesn't know. Frameworks inside an
app's bundle need the same done to each.
"""
import collections
import os
import struct
import sys

CPU_ARM64 = 0x0100000C
SUBTYPE_ARM64E = 2
LC_SEGMENT_64 = 0x19
LC_DATA_IN_CODE = 0x29
LC_DYLD_CHAINED_FIXUPS = 0x80000034
CHAINED_PTR_ARM64E_USERLAND = 9
CHAINED_PTR_ARM64E_USERLAND24 = 12
CHAINED_PTR_64_OFFSET = 6
NOP = 0xD503201F


def arm64e_slice(data):
    """The arm64e program in a universal file, or the file itself."""
    if data[:4] != b"\xca\xfe\xba\xbe":
        return data
    for index in range(struct.unpack_from(">I", data, 4)[0]):
        cpu, subtype, offset, size = struct.unpack_from(">4I", data, 8 + 20 * index)
        if cpu == CPU_ARM64 and subtype & 0xFFFFFF == SUBTYPE_ARM64E:
            return data[offset:offset + size]
    sys.exit("no arm64e slice")


def plain_instruction(word, place):
    """What an instruction becomes without pointer authentication, or None."""
    register = word >> 5 & 31
    if word in (0xD65F0BFF, 0xD65F0FFF):  # retaa, retab
        return 0xD65F03C0
    if word & 0xFFFFF800 == 0xD71F0800 or word & 0xFFFFF81F == 0xD61F081F:  # braa, braaz
        return 0xD61F0000 | register << 5
    if word & 0xFFFFF800 == 0xD73F0800 or word & 0xFFFFF81F == 0xD63F081F:  # blraa, blraaz
        return 0xD63F0000 | register << 5
    if word & 0xFFFF0000 == 0xDAC10000:  # pacia and the rest, autia, xpaci
        return NOP
    if word & 0xFFE0FC00 == 0x9AC03000:
        sys.exit("pacga at %#x" % place)
    if word & 0xFF200400 == 0xF8200400:
        sys.exit("ldraa or ldrab at %#x" % place)
    return None  # the hint forms, such as pacibsp, do nothing on older CPUs


def plain_pointer(value, form):
    """A chained arm64e pointer as DYLD_CHAINED_PTR_64_OFFSET has it."""
    following, signed, bind = value >> 51 & 0x7FF, value >> 63, value >> 62 & 1
    if bind:
        ordinal = value & (0xFFFFFF if form == CHAINED_PTR_ARM64E_USERLAND24 else 0xFFFF)
        addend = 0
        if not signed:
            addend = value >> 32 & 0x7FFFF
            addend -= (addend >> 18) << 19
        if not 0 <= addend < 256:
            sys.exit("a bind's addend of %d doesn't fit" % addend)
        plain = ordinal | addend << 24 | 1 << 63
    else:
        target = value & 0xFFFFFFFF if signed else value & ((1 << 43) - 1)
        high = 0 if signed else value >> 43 & 0xFF
        if target >= 1 << 36:
            sys.exit("a rebase's target of %#x doesn't fit" % target)
        plain = target | high << 36
    # arm64e counts the distance to the next in 8 bytes, the other form in 4.
    return plain | following * 2 << 51, following, "bind" if bind else "rebase"


def convert(data):
    data = bytearray(data)

    def read(form, offset):
        return struct.unpack_from("<" + form, data, offset)[0]

    if read("I", 0) != 0xFEEDFACF or read("I", 4) != CPU_ARM64 or read("I", 8) & 0xFFFFFF != SUBTYPE_ARM64E:
        sys.exit("not an arm64e program")
    struct.pack_into("<I", data, 8, 0)

    segments, code, tables, fixups = [], [], [], None
    offset = 32
    for _ in range(read("I", 16)):
        command, size = read("I", offset), read("I", offset + 4)
        if command == LC_SEGMENT_64:
            address, _, file_offset, file_size = struct.unpack_from("<4Q", data, offset + 24)
            segments.append((address, file_offset, file_size))
            for index in range(read("I", offset + 64)):
                section = offset + 72 + 80 * index
                if read("I", section + 64) & 0x80000400:  # holds instructions
                    code.append((read("I", section + 48), read("Q", section + 40)))
        elif command == LC_DYLD_CHAINED_FIXUPS:
            fixups = read("I", offset + 8)
        elif command == LC_DATA_IN_CODE:
            start = read("I", offset + 8)
            tables = [(read("I", entry), read("H", entry + 4)) for entry in range(start, start + read("I", offset + 12), 8)]
        offset += size
    if fixups is None:
        sys.exit("no chained fixups")

    counts = collections.Counter()
    for start, size in code:
        for place in range(start, start + size - 3, 4):
            if any(table <= place < table + length for table, length in tables):
                continue
            plain = plain_instruction(read("I", place), place)
            if plain is not None:
                struct.pack_into("<I", data, place, plain)
                counts["instructions"] += 1

    starts = fixups + read("I", fixups + 4)
    base = next(address for address, _, size in segments if size)  # not __PAGEZERO
    for index in range(read("I", starts)):
        relative = read("I", starts + 4 + 4 * index)
        if not relative:
            continue
        segment = starts + relative
        page_size, form, address = read("H", segment + 4), read("H", segment + 6), base + read("Q", segment + 8)
        if form not in (CHAINED_PTR_ARM64E_USERLAND, CHAINED_PTR_ARM64E_USERLAND24):
            sys.exit("unknown pointer format %d" % form)
        struct.pack_into("<H", data, segment + 6, CHAINED_PTR_64_OFFSET)
        file_offset = next(start for found, start, size in segments if found == address and size)
        for page in range(read("H", segment + 20)):
            first = read("H", segment + 22 + 2 * page)
            if first == 0xFFFF:  # none in this page
                continue
            if first & 0x8000:
                sys.exit("a page with several chains")
            place = file_offset + page * page_size + first
            while True:
                plain, following, kind = plain_pointer(read("Q", place), form)
                struct.pack_into("<Q", data, place, plain)
                counts[kind + "s"] += 1
                if not following:
                    break
                place += following * 8
    return data, counts


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    source, output = sys.argv[1:]
    with open(source, "rb") as file:
        data, counts = convert(arm64e_slice(file.read()))
    with open(output, "wb") as file:
        file.write(data)
    os.chmod(output, 0o755)
    print(", ".join("%d %s" % (count, kind) for kind, count in sorted(counts.items())))


if __name__ == "__main__":
    main()
