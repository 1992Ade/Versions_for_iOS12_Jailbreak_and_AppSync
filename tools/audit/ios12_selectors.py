#!/usr/bin/env python3
"""Objective-C selectors that FireGecko's binaries send and that iOS 12 may
not have (an "unrecognized selector" crash on the device).

usage: ios12_selectors.py <FireGecko.app> <iPhoneOS12.x.sdk> [<newer iPhoneOS sdk>] [--sources DIR ...]

The symbol check (check-ios12-symbols.py) sees missing classes and functions,
not methods: a class that exists on iOS 12 (sometimes privately, such as
UITextInteraction) can lack a method that Gecko calls. This lists, for every
Mach-O of the app, the selectors it references (__objc_selrefs) that no header
of the iOS 12 SDK declares:
  A. declared in the newer SDK's headers: public API newer than iOS 12;
  B. declared in neither: private API, our own methods or newer than that SDK.
Each one is looked up in our sources (patches/, tools/, browser/) with a hint
of whether the call is guarded (@available, #available, respondsToSelector:).
A guarded call is fine; an unguarded one in list A is a crash to fix.
"""
import os
import re
import sys
from collections import defaultdict

import lief

lief.logging.disable()

MACRO_CALL = re.compile(r"\b[A-Z_][A-Z0-9_]*\s*\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)")
COMMENTS = re.compile(r"/\*.*?\*/|//[^\n]*", re.S)


def strip_parens(text):
    out, depth = [], 0
    for ch in text:
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth = max(depth - 1, 0)
        elif depth == 0:
            out.append(ch)
    return "".join(out)


def header_selectors(sdk):
    """Selectors declared in an SDK's headers (methods and property accessors)."""
    selectors = set()
    if not sdk or not os.path.isdir(sdk):
        return selectors, 0
    count = 0
    for root, _, names in os.walk(sdk):
        for name in names:
            if not name.endswith(".h"):
                continue
            count += 1
            try:
                text = open(os.path.join(root, name), errors="replace").read()
            except OSError:
                continue
            text = COMMENTS.sub(" ", text)
            text = MACRO_CALL.sub(" ", text)
            for match in re.finditer(r"(?m)^[ \t]*[-+][ \t]*\(", text):
                end = len(text)
                for stop in (";", "{"):
                    i = text.find(stop, match.start())
                    if i != -1:
                        end = min(end, i)
                decl = strip_parens(text[match.start() + 1:end].lstrip(" \t-+"))
                keywords = re.findall(r"(\w+)\s*:", decl)
                if keywords:
                    selectors.add("".join(k + ":" for k in keywords))
                else:
                    word = re.search(r"\w+", decl)
                    if word:
                        selectors.add(word.group(0))
            for match in re.finditer(r"@property\s*(\(([^)]*)\))?([^;]+);", text):
                attributes = match.group(2) or ""
                # The name is the last identifier that isn't a bare macro
                # (__TVOS_PROHIBITED, NS_AVAILABLE_IOS, API_UNAVAILABLE...).
                names = [n for n in re.findall(r"\w+", strip_parens(match.group(3)))
                         if not (n.startswith("__") or re.fullmatch(r"[A-Z0-9_]+", n))]
                if not names:
                    continue
                prop = names[-1]
                getter = re.search(r"getter\s*=\s*(\w+)", attributes)
                setter = re.search(r"setter\s*=\s*([\w:]+)", attributes)
                selectors.add(getter.group(1) if getter else prop)
                selectors.add(setter.group(1) if setter else "set" + prop[:1].upper() + prop[1:] + ":")
    return selectors, count


def macho_files(app):
    for root, _, names in os.walk(app):
        for name in names:
            path = os.path.join(root, name)
            if os.path.islink(path) or not os.path.isfile(path):
                continue
            with open(path, "rb") as f:
                magic = f.read(4)
            if magic in (b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe"):
                yield path


def referenced_selectors(path):
    fat = lief.MachO.parse(path)
    if fat is None:
        return set()
    binary = fat.at(0)
    sections = {s.name: s for s in binary.sections}
    methname, selrefs = sections.get("__objc_methname"), sections.get("__objc_selrefs")
    if methname is None or selrefs is None:
        return set()
    names = bytes(methname.content)
    base = methname.virtual_address
    refs = bytes(selrefs.content)
    result = set()
    text_base = binary.get_segment("__TEXT").virtual_address
    for i in range(0, len(refs) - 7, 8):
        pointer = int.from_bytes(refs[i:i + 8], "little") & 0x0000FFFFFFFFFFFF
        for address in (pointer, text_base + (pointer & 0xFFFFFFFF)):
            offset = address - base
            if 0 <= offset < len(names):
                end = names.find(b"\0", offset)
                result.add(names[offset:end].decode(errors="replace"))
                break
    return result


def implemented_selectors(path):
    """Methods the binary implements itself (classes, categories, protocols)."""
    result = set()
    try:
        binary = lief.MachO.parse(path).at(0)
        metadata = binary.objc_metadata
        if metadata is None:
            return result
        for cls in metadata.classes:
            for method in cls.methods:
                result.add(method.name)
        for protocol in metadata.protocols:
            for method in list(protocol.required_methods) + list(protocol.optional_methods):
                result.add(method.name)
    except Exception:
        pass
    return result


def source_files(roots):
    for root in roots:
        for directory, _, names in os.walk(root):
            if "/.git" in directory:
                continue
            for name in names:
                if name.endswith((".patch", ".m", ".mm", ".h", ".swift", ".cpp", ".c")):
                    yield os.path.join(directory, name)


GUARDS = ("@available", "#available", "respondsToSelector", "instancesRespondToSelector",
          "__builtin_available", "if #unavailable")


def find_in_sources(selector, files_text):
    first = selector.split(":")[0]
    swift_style = re.compile(r"\b%s\b" % re.escape(first))
    objc_style = re.compile(r"\b%s\b%s" % (re.escape(first), ":" if ":" in selector else r"(?!\w)"))
    hits = []
    for path, lines in files_text.items():
        pattern = swift_style if path.endswith(".swift") else objc_style
        for number, line in enumerate(lines):
            if not pattern.search(line):
                continue
            stripped = line.lstrip("+- ").strip()
            if stripped.startswith(("- (", "+ (", "-(", "+(", "@property", "func ", "//", "*")):
                continue  # a declaration or a comment, not a call
            context = "\n".join(lines[max(0, number - 25):number + 1])
            guarded = any(g in context for g in GUARDS)
            hits.append((path, number + 1, stripped[:140], guarded))
    return hits


def main():
    args = sys.argv[1:]
    sources = []
    if "--sources" in args:
        i = args.index("--sources")
        sources = args[i + 1:]
        args = args[:i]
    app, sdk12 = args[0], args[1]
    newer = args[2] if len(args) > 2 else None

    ios12, count12 = header_selectors(sdk12)
    ios_new, count_new = header_selectors(newer)
    print(f"iOS 12 SDK: {count12} headers, {len(ios12)} selectors")
    print(f"newer SDK ({os.path.basename(newer or '-')}): {count_new} headers, {len(ios_new)} selectors")
    if count12 == 0:
        print("No iOS 12 headers: audit not possible.")
        return

    used = defaultdict(set)
    implemented = set()
    for path in macho_files(app):
        name = os.path.relpath(path, app)
        for selector in referenced_selectors(path):
            used[selector].add(name)
        implemented |= implemented_selectors(path)
    print(f"{len(used)} selectors referenced by {len(set(b for v in used.values() for b in v))} binaries, "
          f"{len(implemented)} implemented by them")

    files_text = {}
    for path in source_files(sources):
        try:
            files_text[path] = open(path, errors="replace").read().split("\n")
        except OSError:
            pass

    newer_public, unknown = [], []
    for selector in sorted(used):
        if selector in ios12 or selector in implemented:
            continue
        (newer_public if selector in ios_new else unknown).append(selector)

    def report(title, selectors, detail):
        print(f"\n=== {title}: {len(selectors)} ===")
        for selector in selectors:
            binaries = ", ".join(sorted(used[selector]))
            if not detail:
                print(f"  {selector}   [{binaries}]")
                continue
            hits = find_in_sources(selector, files_text)
            unguarded = [h for h in hits if not h[3]]
            status = ("UNGUARDED" if unguarded else "guarded") if hits else "not in our sources (upstream Gecko?)"
            print(f"\n{selector}   [{binaries}]   -> {status}")
            for path, line, text, guarded in hits[:8]:
                print(f"    {'ok ' if guarded else '!! '}{os.path.relpath(path)}:{line}  {text}")

    report("A. public API newer than iOS 12 (check each unguarded call)", newer_public, True)
    report("B. in no SDK header (private, our own, or newer than the newer SDK)", unknown, False)


if __name__ == "__main__":
    main()
