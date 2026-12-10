#!/usr/bin/env python3
"""Save the largest icon inside a Windows .exe as an image file.

Usage: python3 extract-icon.py path/to/LineLauncher.exe out-without-extension
Writes out.png (or out.ico for a bitmap-only icon) and prints the path.
Standard library only.
"""
import struct
import sys

RT_ICON, RT_GROUP_ICON = 3, 14


def main(exe, out):
    data = open(exe, "rb").read()
    pe = struct.unpack_from("<I", data, 0x3C)[0]
    sections_count = struct.unpack_from("<H", data, pe + 6)[0]
    optional_size = struct.unpack_from("<H", data, pe + 20)[0]
    optional = pe + 24
    directories = optional + (96 if struct.unpack_from("<H", data, optional)[0] == 0x10B else 112)
    resource_rva = struct.unpack_from("<I", data, directories + 2 * 8)[0]
    sections = [struct.unpack_from("<IIII", data, optional + optional_size + i * 40 + 8)
                for i in range(sections_count)]

    def offset(rva):
        for size, address, raw_size, raw in sections:
            if address <= rva < address + max(size, raw_size):
                return rva - address + raw
        raise SystemExit("bad resource address")

    base = offset(resource_rva)

    def entries(directory):
        named, ids = struct.unpack_from("<HH", data, directory + 12)
        for i in range(named + ids):
            name, target = struct.unpack_from("<II", data, directory + 16 + i * 8)
            yield name, base + (target & 0x7FFFFFFF), bool(target & 0x80000000)

    def first_leaf(node, is_directory):
        while is_directory:
            _, node, is_directory = next(entries(node))
        rva, size = struct.unpack_from("<II", data, node)
        return data[offset(rva):offset(rva) + size]

    resources = {}
    for kind, node, is_directory in entries(base):
        if kind in (RT_ICON, RT_GROUP_ICON) and is_directory:
            resources[kind] = {name: first_leaf(n, d) for name, n, d in entries(node)}
    if RT_GROUP_ICON not in resources:
        raise SystemExit("no icon in this file")

    # The first icon group is the application's icon; pick its biggest, deepest image.
    group = next(iter(resources[RT_GROUP_ICON].values()))
    count = struct.unpack_from("<H", group, 4)[0]
    images = []
    for i in range(count):
        w, h, colors, _, planes, bits, _, ident = struct.unpack_from("<BBBBHHIH", group, 6 + i * 14)
        images.append((w or 256, bits, h, colors, planes, ident))
    width, bits, height, colors, planes, ident = max(images)
    image = resources[RT_ICON][ident]

    if image.startswith(b"\x89PNG"):
        path, content = out + ".png", image
    else:
        header = struct.pack("<HHH", 0, 1, 1)
        entry = struct.pack("<BBBBHHII", width % 256, height, colors, 0, planes, bits, len(image), 22)
        path, content = out + ".ico", header + entry + image
    with open(path, "wb") as f:
        f.write(content)
    print(path)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    main(sys.argv[1], sys.argv[2])
