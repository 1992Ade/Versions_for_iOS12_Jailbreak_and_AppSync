#!/usr/bin/env python3
"""Disassemble the instructions before a crash return address in a Mach-O
arm64 binary and name the Objective-C selectors they use.

usage: disasm.py <binary> <offset from the image's load address>

Selectors are found through adrp + ldr/add pairs that point into
__objc_selrefs (or straight into __objc_methname), and through the
objc_msgSend$<selector> stubs of __objc_stubs (Xcode 14+).
"""
import sys

import capstone
import lief

path, off = sys.argv[1], int(sys.argv[2], 0)
binary = lief.MachO.parse(path).at(0)
text_seg = binary.get_segment("__TEXT")
base = text_seg.virtual_address
target = base + off


def section(name):
    for s in binary.sections:
        if s.name == name:
            return s
    return None


def read(addr, size):
    for s in binary.sections:
        if s.virtual_address <= addr < s.virtual_address + s.size:
            start = addr - s.virtual_address
            return bytes(s.content[start:start + size])
    return b""


def cstring(addr):
    out = b""
    while len(out) < 256:
        chunk = read(addr + len(out), 64)
        if not chunk:
            break
        i = chunk.find(b"\0")
        if i >= 0:
            return (out + chunk[:i]).decode(errors="replace")
        out += chunk
    return out.decode(errors="replace")


methname = section("__objc_methname")
selrefs = section("__objc_selrefs")
stubs = section("__objc_stubs")
stub_helper_stubs = section("__stubs")


def in_section(s, addr):
    return s is not None and s.virtual_address <= addr < s.virtual_address + s.size


def name_of(addr):
    if in_section(methname, addr):
        return "selector " + cstring(addr)
    if in_section(selrefs, addr):
        ptr = int.from_bytes(read(addr, 8), "little") & 0x0000FFFFFFFFFFFF
        # Rebased pointer: vmaddr (or offset from base for chained fixups).
        for cand in (ptr, base + ptr, ptr & 0xFFFFFFFF):
            if in_section(methname, cand):
                return "selref -> selector " + cstring(cand)
        return "selref %#x (pointer %#x)" % (addr, ptr)
    return None


def import_stub_name(stub):
    """Name of the imported function a __stubs entry (adrp; ldr; br) jumps to."""
    got_names = {}
    try:
        for b in binary.bindings:
            if b.has_symbol:
                got_names[b.address] = b.symbol.name
    except Exception:
        return "?"
    ins = list(md.disasm(read(stub, 12), stub))
    if len(ins) >= 2 and ins[0].mnemonic == "adrp" and ins[1].mnemonic == "ldr":
        got = ins[0].operands[1].imm + ins[1].operands[1].mem.disp
        return got_names.get(got, "got %#x" % got)
    return "?"


md = capstone.Cs(capstone.CS_ARCH_ARM64, capstone.CS_MODE_ARM)
md.detail = True


def annotate(code, start, depth=0):
    pages = {}
    lines = []
    for ins in md.disasm(code, start):
        note = ""
        ops = ins.operands
        if ins.mnemonic == "adrp":
            pages[ops[0].reg] = ops[1].imm
        elif ins.mnemonic in ("ldr", "add") and len(ops) >= 2:
            if ins.mnemonic == "ldr" and ops[1].type == capstone.arm64.ARM64_OP_MEM \
                    and ops[1].mem.base in pages:
                note = name_of(pages[ops[1].mem.base] + ops[1].mem.disp) or ""
            elif ins.mnemonic == "add" and len(ops) == 3 and ops[1].reg in pages \
                    and ops[2].type == capstone.arm64.ARM64_OP_IMM:
                note = name_of(pages[ops[1].reg] + ops[2].imm) or ""
        elif ins.mnemonic == "bl" and depth == 0:
            dest = ops[0].imm
            if in_section(stubs, dest):
                inner = annotate(read(dest, 32), dest, 1)
                sels = [l.split("; ", 1)[1] for l in inner if "; " in l]
                note = "objc_msgSend stub: " + (", ".join(sels) or "?")
            elif in_section(stub_helper_stubs, dest):
                note = "import stub: " + import_stub_name(dest)
        mark = "  <== return address" if ins.address == target else ""
        line = "%#x  %-8s %s" % (ins.address, ins.mnemonic, ins.op_str)
        if note:
            line += "    ; " + note
        lines.append(line + mark)
    return lines


start = target - 0x80
print("== %s, offset %#x, address %#x" % (path, off, target))
for l in annotate(read(start, 0x90), start):
    print(l)
