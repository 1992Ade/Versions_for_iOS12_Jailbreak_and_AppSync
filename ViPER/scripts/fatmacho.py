#!/usr/bin/env python3
"""Join thin Mach-O slices into one fat file, and describe fat/thin files.

Standard lipo refuses two arm64e slices, but iOS needs both in one dylib:
arm64e in the old ABI (iOS 12-13) and in the new ABI (iOS 14+). The new ABI
is marked in the slice's cpusubtype (CPU_SUBTYPE_PTRAUTH_ABI, bit 31, with
the ABI version in bits 24-27), so dyld picks the right one.

  fatmacho.py create OUT IN...     (each IN must be a thin Mach-O)
  fatmacho.py info FILE...
  fatmacho.py thin FILE KIND OUT   (KIND: arm64, arm64e-old, arm64e-new)
"""
import struct
import sys

FAT_MAGIC = 0xCAFEBABE
MH_MAGIC_64 = 0xFEEDFACF
CPU_TYPE_ARM64 = 0x0100000C
PTRAUTH_ABI = 0x80000000


def describe(cputype, subtype):
    if cputype != CPU_TYPE_ARM64:
        return "cputype 0x%x" % cputype
    base = subtype & 0x00FFFFFF
    if base == 0:
        return "arm64"
    if base == 2:
        if subtype & PTRAUTH_ABI:
            return "arm64e (new ABI, iOS 14+, version %d)" % ((subtype >> 24) & 0xF)
        return "arm64e (old ABI, iOS 12-13)"
    return "arm64 subtype 0x%x" % subtype


def thin_header(data):
    magic, cputype, subtype = struct.unpack_from("<III", data, 0)
    if magic != MH_MAGIC_64:
        raise SystemExit("not a thin 64-bit Mach-O")
    return cputype, subtype


def slices(data):
    if struct.unpack_from(">I", data, 0)[0] == FAT_MAGIC:
        n = struct.unpack_from(">I", data, 4)[0]
        out = []
        for i in range(n):
            ct, st, off, size, align = struct.unpack_from(">IIIII", data, 8 + 20 * i)
            out.append((ct, st, off, size))
        return out
    ct, st = thin_header(data)
    return [(ct, st, 0, len(data))]


def create(out, inputs):
    blobs = []
    for path in inputs:
        data = open(path, "rb").read()
        ct, st = thin_header(data)
        blobs.append((ct, st, data))
    keys = [(ct, st) for ct, st, _ in blobs]
    if len(set(keys)) != len(keys):
        raise SystemExit("two slices with the same cputype/cpusubtype")
    align = 14  # 16 KiB, as lipo does for arm64
    header = struct.pack(">II", FAT_MAGIC, len(blobs))
    offset = (8 + 20 * len(blobs) + (1 << align) - 1) & ~((1 << align) - 1)
    body = b""
    arch = b""
    for ct, st, data in blobs:
        arch += struct.pack(">IIIII", ct, st, offset, len(data), align)
        pad = offset - (8 + 20 * len(blobs)) - len(body)
        body += b"\0" * pad + data
        offset = (offset + len(data) + (1 << align) - 1) & ~((1 << align) - 1)
    with open(out, "wb") as f:
        f.write(header + arch + body)


def info(paths):
    for path in paths:
        data = open(path, "rb").read()
        print(path)
        for ct, st, off, size in slices(data):
            print("  %-40s cpusubtype 0x%08x  %d bytes" % (describe(ct, st), st, size))


def kind(ct, st):
    if ct != CPU_TYPE_ARM64:
        return None
    base = st & 0x00FFFFFF
    if base == 0:
        return "arm64"
    if base == 2:
        return "arm64e-new" if st & PTRAUTH_ABI else "arm64e-old"
    return None


def thin(path, want, out):
    data = open(path, "rb").read()
    for ct, st, off, size in slices(data):
        if kind(ct, st) == want:
            with open(out, "wb") as f:
                f.write(data[off:off + size])
            return
    raise SystemExit("%s: no %s slice" % (path, want))


if __name__ == "__main__":
    if len(sys.argv) >= 4 and sys.argv[1] == "create":
        create(sys.argv[2], sys.argv[3:])
        info([sys.argv[2]])
    elif len(sys.argv) == 5 and sys.argv[1] == "thin":
        thin(sys.argv[2], sys.argv[3], sys.argv[4])
        info([sys.argv[4]])
    elif len(sys.argv) >= 3 and sys.argv[1] == "info":
        info(sys.argv[2:])
    else:
        raise SystemExit(__doc__)
