#!/bin/bash
# Makes the rootless package (Architecture: iphoneos-arm64: Dopamine, palera1n
# rootless) from the rootful one's content: make-rootless-deb.sh <package
# folder> <out.deb>. Everything is under /var/jb there.
set -euo pipefail
SRC="$1"; OUT="$2"
HERE="$(cd "$(dirname "$0")/.." && pwd)"
LDID="${LDID:-ldid}"
ID=com.1992ade.reprovisionomnisette
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
PKG="$WORK/pkg"
mkdir -p "$PKG/var/jb"
cp -R "$SRC/." "$PKG/var/jb/"
mv "$PKG/var/jb/DEBIAN" "$PKG/DEBIAN"
find "$PKG" -name .DS_Store -delete

python3 - "$PKG" "$HERE" "$WORK" "$ID" <<'PY'
import pathlib, plistlib, re, sys
pkg, here, work, ident = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3]), sys.argv[4]
control = pkg / "DEBIAN/control"
text = control.read_text()
text, n = re.subn(r"(?m)^Architecture: .*$", "Architecture: iphoneos-arm64", text); assert n == 1
text, n = re.subn(r"(?m)^Depends: .*$", "Depends: firmware (>= 15.0)", text); assert n == 1
text, n = re.subn(r"(?m)^Icon: file:///Applications/", "Icon: file:///var/jb/Applications/", text); assert n == 1
control.write_text(text.rstrip("\n") + "\n")
# The base entitlements outside the sandbox, on top of ReProvision's.
base = {"platform-application": True, "com.apple.private.security.no-sandbox": True,
        "com.apple.private.security.storage.AppBundles": True,
        "com.apple.private.security.storage.AppDataContainers": True}
for name, source in (("app", "Shared/entitlements.xml"), ("daemon", "Shared/Daemon/entitlements.plist")):
    with open(here / source, "rb") as f: entitlements = plistlib.load(f)
    entitlements.update(base)
    with open(work / f"{name}.plist", "wb") as f: plistlib.dump(entitlements, f)
# launchd runs the daemon itself, with no /usr/bin/env in between.
path = pkg / f"var/jb/Library/LaunchDaemons/{ident}d.plist"
with open(path, "rb") as f: daemon = plistlib.load(f)
daemon["ProgramArguments"] = ["/var/jb/usr/libexec/reprovisiond"]
daemon["EnvironmentVariables"] = {"_MSSafeMode": "1", "_SafeMode": "1"}
with open(path, "wb") as f: plistlib.dump(daemon, f)
PY

cat > "$PKG/DEBIAN/postinst" <<SH
#!/var/jb/bin/sh
PLIST=/var/jb/Library/LaunchDaemons/${ID}d.plist
launchctl unload "\$PLIST" 2>/dev/null
launchctl load "\$PLIST" || echo "The background daemon was not loaded."
uicache -p /var/jb/Applications/ReProvision.app
exit 0
SH
cat > "$PKG/DEBIAN/prerm" <<SH
#!/var/jb/bin/sh
launchctl unload /var/jb/Library/LaunchDaemons/${ID}d.plist 2>/dev/null
if [ "\$1" = remove ] || [ "\$1" = purge ]; then uicache -u /var/jb/Applications/ReProvision.app; fi
exit 0
SH
chmod 0755 "$PKG/DEBIAN/postinst" "$PKG/DEBIAN/prerm"

APP="$PKG/var/jb/Applications/ReProvision.app"
"$LDID" -S"$WORK/app.plist" "$APP/ReProvision"
"$LDID" -S"$WORK/app.plist" "$APP/PlugIns/Share.appex/Share"
"$LDID" -S"$WORK/daemon.plist" "$PKG/var/jb/usr/libexec/reprovisiond"
mkdir -p "$(dirname "$OUT")"
dpkg-deb --root-owner-group -Zgzip -b "$PKG" "$OUT"
dpkg-deb -I "$OUT"
