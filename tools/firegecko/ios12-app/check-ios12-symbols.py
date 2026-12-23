#!/usr/bin/env python3
"""Lists what the app imports from iOS that iOS 12 does not have.

Usage: check-ios12-symbols.py <FireGecko.app> <iPhoneOS12.x.sdk>

The SDK is a text-based one (.tbd files, such as theos/sdks). For every
Mach-O in the app, the symbols it imports from /usr/lib and /System are
looked up in the iOS 12 .tbd of the library they come from, re-exported
libraries included (UIKit -> UIKitCore, libSystem -> libsystem_*).

- strong: dyld refuses to start the app, or aborts at the first call
  ("Symbol not found");
- weak: the symbol is NULL (a class is nil) on iOS 12; fine only where the
  code checks the iOS version first.

Prints a report; exits 0 either way (the report is for reading).
"""

import os
import re
import subprocess
import sys
from collections import defaultdict

LIST_KEYS = ("symbols", "objc-classes", "objc-eh-types", "objc-ivars",
             "weak-def-symbols", "thread-local-symbols", "re-exports")


def run(*args):
    return subprocess.run(args, capture_output=True, text=True).stdout


def is_macho(path):
    try:
        with open(path, "rb") as f:
            magic = f.read(4)
    except OSError:
        return False
    return magic in (b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xce\xfa\xed\xfe")


def short_name(install_name):
    """The library name nm -m prints after "from"."""
    base = os.path.basename(install_name)
    if ".framework/" in install_name:
        return base
    return base.split(".")[0]


class SDK:
    def __init__(self, root):
        self.root = root
        self.cache = {}

    def tbd_path(self, install_name):
        stem, ext = os.path.splitext(install_name)
        candidates = [stem + ".tbd"] if ext == ".dylib" else [install_name + ".tbd"]
        for candidate in candidates:
            path = os.path.join(self.root, candidate.lstrip("/"))
            if os.path.exists(path):
                return path
        return None

    def exports(self, install_name, seen=None):
        """Every symbol a library exports on iOS 12, re-exports included;
        None when the library itself does not exist on iOS 12."""
        if install_name in self.cache:
            return self.cache[install_name]
        seen = seen or set()
        if install_name in seen:
            return set()
        seen.add(install_name)
        path = self.tbd_path(install_name)
        if path is None:
            self.cache[install_name] = None
            return None
        text = open(path, encoding="utf-8", errors="replace").read()
        found = defaultdict(set)
        for key in LIST_KEYS:
            for block in re.findall(re.escape(key) + r":\s*\[(.*?)\]", text, re.S):
                for item in block.split(","):
                    item = item.strip().strip("'\"")
                    if item:
                        found[key].add(item)
        symbols = set(found["symbols"]) | found["weak-def-symbols"] | found["thread-local-symbols"]
        for cls in found["objc-classes"]:
            cls = cls.lstrip("_")
            symbols |= {f"_OBJC_CLASS_$_{cls}", f"_OBJC_METACLASS_$_{cls}"}
        for eh in found["objc-eh-types"]:
            symbols.add(f"_OBJC_EHTYPE_$_{eh.lstrip('_')}")
        for ivar in found["objc-ivars"]:
            symbols.add(f"_OBJC_IVAR_$_{ivar.lstrip('_')}")
        self.cache[install_name] = symbols
        for reexport in found["re-exports"]:
            more = self.exports(reexport, seen)
            if more:
                symbols |= more
        return symbols


def main():
    app, sdk_root = sys.argv[1], sys.argv[2]
    sdk = SDK(sdk_root)
    strong, weak, missing_libs = defaultdict(list), defaultdict(list), defaultdict(set)
    # Libraries the SDK has no .tbd for (the Swift runtime, /usr/lib/swift, is
    # not in theos' iOS 12 SDK): their imported runtime functions are listed
    # for reading, unchecked.
    unchecked = defaultdict(set)
    # What the app calls in iOS's Swift overlays (Dispatch, Foundation,
    # UIKit...), which are Swift 5.0 on iOS 12: listed, demangled.
    overlay_calls = defaultdict(set)

    binaries = []
    for folder, _, files in os.walk(app):
        for name in files:
            path = os.path.join(folder, name)
            if not os.path.islink(path) and is_macho(path):
                binaries.append(path)

    for binary in sorted(binaries):
        rel = os.path.relpath(binary, app)
        libs = {}
        for line in run("xcrun", "otool", "-L", binary).splitlines()[1:]:
            install_name = line.strip().split(" (")[0]
            if install_name.startswith(("/usr/lib/", "/System/")):
                libs[short_name(install_name)] = install_name
                if sdk.tbd_path(install_name) is None and not install_name.startswith("/usr/lib/swift/"):
                    # Required (LC_LOAD_DYLIB): dyld refuses to start the app;
                    # weak (LC_LOAD_WEAK_DYLIB): its symbols are NULL.
                    kind = "optional (weak), fine" if line.rstrip().endswith(", weak)") else "REQUIRED: dyld refuses to start"
                    missing_libs[rel].add(f"{install_name}  [{kind}]")
        for line in run("xcrun", "nm", "-m", "-u", binary).splitlines():
            match = re.match(r"\s*\(undefined\) (weak )?external (\S+) \(from (\S+)\)", line)
            if not match:
                continue
            is_weak, symbol, lib = match.groups()
            install_name = libs.get(lib)
            if install_name is None:
                continue  # one of the app's own libraries
            exported = sdk.exports(install_name)
            if exported is None:
                if install_name.startswith("/usr/lib/swift/"):
                    if not symbol.startswith("_$s"):
                        unchecked[install_name].add(symbol)
                    elif not install_name.endswith("/libswiftCore.dylib"):
                        overlay_calls[install_name].add((rel, symbol))
                continue
            if symbol not in exported:
                (weak if is_weak else strong)[rel].append(f"{symbol}  ({lib})")

    print("== iOS 12 symbol check")
    for rel, libs in sorted(missing_libs.items()):
        for lib in sorted(libs):
            print(f"LIBRARY MISSING ON iOS 12  {rel}: {lib}")
    total_strong = sum(len(v) for v in strong.values())
    total_weak = sum(len(v) for v in weak.values())
    print(f"-- strong imports missing on iOS 12 (crash): {total_strong}")
    for rel, symbols in sorted(strong.items()):
        for symbol in sorted(symbols):
            print(f"STRONG  {rel}: {symbol}")
    for lib, symbols in sorted(unchecked.items()):
        print(f"-- not checked (no .tbd), runtime functions imported from {lib}:")
        print("   " + " ".join(sorted(symbols)))
    for lib, calls in sorted(overlay_calls.items()):
        names = sorted({symbol for _, symbol in calls})
        demangled = run("xcrun", "swift-demangle", "--simplified", *names).splitlines() if names else []
        print(f"-- Swift overlay entry points used from {lib}: {len(names)}")
        for name, readable in zip(names, demangled):
            users = sorted({rel for rel, symbol in calls if symbol == name})
            print(f"   {readable}   [{', '.join(users)}]")
    print(f"-- weak imports missing on iOS 12 (NULL/nil there): {total_weak}")
    for rel, symbols in sorted(weak.items()):
        for symbol in sorted(symbols):
            print(f"weak    {rel}: {symbol}")


if __name__ == "__main__":
    main()
