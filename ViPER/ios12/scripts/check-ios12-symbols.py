#!/usr/bin/env python3
"""Fails if a binary of the app imports, not weakly, a symbol that iOS 12
does not export: dyld would stop the app at launch, often with no crash log.

Usage: check-ios12-symbols.py <iPhoneOS12.4.sdk> <binary>...
Checks system frameworks and /usr/lib against the SDK's .tbd stubs
(theos/sdks); Swift overlays (/usr/lib/swift) are not in those stubs."""
import os, re, subprocess, sys, glob

sdk, bins = sys.argv[1], sys.argv[2:]
cache = {}

def tbd_paths(lib):
    for p in (f"System/Library/Frameworks/{lib}.framework/{lib}.tbd", f"usr/lib/{lib}.tbd"):
        if os.path.exists(os.path.join(sdk, p)):
            return [os.path.join(sdk, p)]
    return glob.glob(os.path.join(sdk, f"usr/lib/{lib}*.tbd"))[:1]

def tokens(lib):
    if lib in cache:
        return cache[lib]
    toks = None
    for t in tbd_paths(lib):
        txt = open(t).read()
        toks = set(re.findall(r"[A-Za-z0-9_$.\-]+", txt))
        for block in re.findall(r"re-exports:\s*\[([^\]]*)\]", txt):
            for r in re.findall(r"/[^,\s']+", block):
                c = os.path.join(sdk, r.lstrip("/") + ".tbd")
                if os.path.exists(c):
                    toks |= set(re.findall(r"[A-Za-z0-9_$.\-]+", open(c).read()))
    cache[lib] = toks
    return toks

bad = []
for b in bins:
    out = subprocess.run(["xcrun", "objdump", "--macho", "--bind", "--lazy-bind", b],
                         capture_output=True, text=True).stdout
    for line in out.splitlines():
        f = line.split()
        if len(f) < 6 or "weak_import" in line:
            continue
        lib, sym = f[-2], f[-1]
        if lib.startswith("libswift") or lib in ("dylib", "this-image", "flat-namespace"):
            continue
        toks = tokens(lib)
        if toks is None:
            continue  # bundled framework
        m = re.match(r"_OBJC_(?:META)?CLASS_\$_(.+)|_OBJC_EHTYPE_\$_(.+)", sym)
        name = m and (m.group(1) or m.group(2))
        if sym in toks or (name and (name in toks or "_" + name in toks)):
            continue
        bad.append(f"{os.path.basename(b)}: {lib} {sym}")

for x in sorted(set(bad)):
    print("missing on iOS 12:", x)
print(f"{len(set(bad))} strong imports missing on iOS 12")
sys.exit(1 if bad else 0)
