#!/usr/bin/env python3
"""Makes a package source (APT repository) for Sileo, Zebra and Cydia.

make-apt-repo.py <folder of .deb files> <output folder>

Only rootful packages for iOS 12 (Architecture: iphoneos-arm): ours, and unchanged
copies of the free ones the README needs, with their authors' names. The
packages for iOS 15 and later stay in the release: they have the same name and
version, and an old package manager could pick the wrong one.
"""
import bz2, gzip, hashlib, pathlib, shutil, subprocess, sys
from email.utils import formatdate

PACKAGES = {
    "com.1992ade.reprovisionomnisette": "#reprovision-omnisette",
    # GPLv3, source: https://github.com/akemin-dayo/AppSync
    "ai.akemi.appsyncunified": "#jailbreak-tweaks-in-this-repository",
    # Free tweak: https://computershik73.github.io/repo/
    "ru.computershik.storeauthfix": "#2-add-our-repo",
}
# Not the github.io address: Sileo adds the address its Canister service sends back, in
# lower case, and GitHub Pages answers 404 to it. This one works in any case.
SOURCE = "https://raw.githubusercontent.com/1992Ade/Versions_for_iOS12_Jailbreak_and_AppSync/apt/"
PAGE = "https://github.com/1992Ade/Versions_for_iOS12_Jailbreak_and_AppSync"
source, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])


def field(deb, name):
    return subprocess.run(["dpkg-deb", "-f", str(deb), name], check=True, capture_output=True, text=True).stdout.strip()


shutil.rmtree(out, ignore_errors=True)
(out / "debs").mkdir(parents=True)
entries = []
for deb in sorted(source.glob("*.deb")):
    package, arch = field(deb, "Package"), field(deb, "Architecture")
    if package not in PACKAGES or arch != "iphoneos-arm":
        continue
    version = field(deb, "Version")
    # "~" is legal in a version but not handled alike by every web server.
    target = out / "debs" / f"{package}_{version.replace('~', '-')}_{arch}.deb"
    shutil.copyfile(deb, target)
    data = target.read_bytes()
    control = subprocess.run(["dpkg-deb", "-f", str(deb)], check=True, capture_output=True, text=True).stdout.strip()
    fields = [control]
    if not field(deb, "Depiction"):
        fields.append(f"Depiction: {PAGE}{PACKAGES[package]}")
    entries.append("\n".join(fields + [
        f"Filename: debs/{target.name}",
        f"Size: {len(data)}",
        f"MD5sum: {hashlib.md5(data).hexdigest()}",
        f"SHA256: {hashlib.sha256(data).hexdigest()}",
    ]) + "\n")
if not any(e.startswith("Package: com.1992ade.") for e in entries):
    sys.exit("no package of ours found")

packages = ("\n".join(entries) + "\n").encode()
(out / "Packages").write_bytes(packages)
(out / "Packages.gz").write_bytes(gzip.compress(packages, mtime=0))
(out / "Packages.bz2").write_bytes(bz2.compress(packages))
lines = ["Origin: 1992Ade", "Label: 1992Ade (iOS 12)", "Suite: stable", "Version: 1.0", "Codename: ios",
         "Architectures: iphoneos-arm", "Components: main", "Description: 1992Ade's packages for jailbroken iOS 12",
         f"Date: {formatdate(usegmt=True)}"]
for title, algorithm in (("MD5Sum", "md5"), ("SHA256", "sha256")):
    lines.append(f"{title}:")
    for name in ("Packages", "Packages.gz", "Packages.bz2"):
        data = (out / name).read_bytes()
        lines.append(f" {hashlib.new(algorithm, data).hexdigest()} {len(data)} {name}")
(out / "Release").write_text("\n".join(lines) + "\n")
shutil.copyfile(pathlib.Path(__file__).resolve().parents[2] / "docs/icons/trollbox.png", out / "CydiaIcon.png")
(out / ".nojekyll").write_text("")
(out / "index.html").write_text(f"""<!DOCTYPE html>
<html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width">
<title>1992Ade's source for iOS 12</title>
<body style="font-family:-apple-system,sans-serif;max-width:36em;margin:2em auto;padding:0 1em">
<h1>1992Ade's source for iOS 12</h1>
<p>ReProvision Omnisette, AppSync Unified (Karen/akemin-dayo, GPLv3) and StoreAuthFix (computershik), for rootful iOS 12.</p>
<p>On the iPhone, tap your package manager to add the source:</p>
<p><a href="sileo://source/{SOURCE}">Add to Sileo</a> &nbsp;·&nbsp; <a href="zbra://sources/add/{SOURCE}">Add to Zebra</a></p>
<p>Or add this address (not this page's own):</p>
<p><code style="word-break:break-all">{SOURCE}</code></p>
<p><a href="{PAGE}">What it contains, and how to use it</a></p>
</body></html>
""")
print(packages.decode())
