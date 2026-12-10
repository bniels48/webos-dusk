#!/usr/bin/env python3
"""Build the Dusk IPK + Homebrew Channel manifest + repo.json.

usage: scripts/build.py [--owner bniels48] [--repo webos-dusk]
Outputs go to dist/ and repo.json (repo root).
"""
import argparse, base64, gzip, hashlib, io, json, os, subprocess, sys, tarfile, time

ap = argparse.ArgumentParser()
ap.add_argument("--owner", default="bniels48")
ap.add_argument("--repo", default="webos-dusk")
a = ap.parse_args()

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
os.chdir(ROOT)
info = json.load(open("app/appinfo.json"))
APPID, VER, TITLE = info["id"], info["version"], info["title"]
SOURCE = f"https://github.com/{a.owner}/{a.repo}"
RAW = f"https://raw.githubusercontent.com/{a.owner}/{a.repo}/main"
IPK_NAME = f"{APPID}_{VER}_all.ipk"

POSTINST = f"""#!/bin/sh
APPID={APPID}
ROOT="${{IPKG_OFFLINE_ROOT:-/media/developer/apps}}"
D="$ROOT/usr/palm/applications/$APPID/daemon"
chmod 755 "$D"/*.sh 2>/dev/null
mkdir -p /var/lib/dusk /var/lib/webosbrew/init.d
ln -sf "$D/dusk-init.sh" /var/lib/webosbrew/init.d/70-dusk
sh "$D/dusk-ctl.sh" start >/dev/null 2>&1 &
exit 0
"""
PRERM = f"""#!/bin/sh
APPID={APPID}
ROOT="${{IPKG_OFFLINE_ROOT:-/media/developer/apps}}"
D="$ROOT/usr/palm/applications/$APPID/daemon"
sh "$D/dusk-ctl.sh" restore >/dev/null 2>&1
sh "$D/dusk-ctl.sh" stop >/dev/null 2>&1
rm -f /var/lib/webosbrew/init.d/70-dusk
rm -rf /var/lib/dusk
exit 0
"""

def tar_gz(entries):
    """entries: list of (arcname, bytes|None(dir), mode)"""
    buf = io.BytesIO()
    with gzip.GzipFile(fileobj=buf, mode="wb", mtime=0) as gz:
        with tarfile.open(fileobj=gz, mode="w", format=tarfile.GNU_FORMAT) as t:
            for name, data, mode in entries:
                ti = tarfile.TarInfo(name)
                ti.uid = ti.gid = 0; ti.uname = ti.gname = "root"
                ti.mtime = int(os.environ.get("SOURCE_DATE_EPOCH", time.time()))
                ti.mode = mode
                if data is None:
                    ti.type = tarfile.DIRTYPE; t.addfile(ti)
                else:
                    ti.size = len(data); t.addfile(ti, io.BytesIO(data))
    return buf.getvalue()

data = [("./usr/", None, 0o755), ("./usr/palm/", None, 0o755),
        ("./usr/palm/packages/", None, 0o755), (f"./usr/palm/packages/{APPID}/", None, 0o755),
        (f"./usr/palm/packages/{APPID}/packageinfo.json",
         json.dumps({"app": APPID, "id": APPID, "loc_name": TITLE, "package_format_version": 2,
                     "vendor": info["vendor"], "version": VER}).encode(), 0o644),
        ("./usr/palm/applications/", None, 0o755), (f"./usr/palm/applications/{APPID}/", None, 0o755)]
size = 0
for sub, base in (("app", f"./usr/palm/applications/{APPID}"), ("daemon", f"./usr/palm/applications/{APPID}/daemon")):
    if sub == "daemon":
        data.append((base + "/", None, 0o755))
    for fn in sorted(os.listdir(sub)):
        p = os.path.join(sub, fn)
        if not os.path.isfile(p): continue
        b = open(p, "rb").read(); size += len(b)
        data.append((f"{base}/{fn}", b, 0o755 if fn.endswith(".sh") else 0o644))
control = f"""Package: {APPID}
Version: {VER}
Section: misc
Priority: optional
Architecture: all
Installed-Size: {max(1, size // 1024)}
Maintainer: {a.owner}
Description: {TITLE} - warm color schedule for LG webOS TVs
webOS-Package-Format-Version: 2
webOS-Packager-Version: x.y.x
""".encode()
ctl = [("./control", control, 0o644), ("./postinst", POSTINST.encode(), 0o755), ("./prerm", PRERM.encode(), 0o755)]

os.makedirs("dist", exist_ok=True)
tmp = "dist/.build"; os.makedirs(tmp, exist_ok=True)
open(f"{tmp}/debian-binary", "wb").write(b"2.0\n")
open(f"{tmp}/control.tar.gz", "wb").write(tar_gz(ctl))
open(f"{tmp}/data.tar.gz", "wb").write(tar_gz(data))
out = f"dist/{IPK_NAME}"
if os.path.exists(out): os.remove(out)
with open(out, "wb") as fo:
    fo.write(b"!<arch>\n")
    for nm in ("debian-binary", "control.tar.gz", "data.tar.gz"):
        b = open(os.path.join(tmp, nm), "rb").read()
        fo.write(("%-16s%-12d%-6d%-6d%-8s%-10d" % (nm, 0, 0, 0, "100644", len(b))).encode() + b"`\n" + b)
        if len(b) % 2: fo.write(b"\n")
for f in os.listdir(tmp): os.remove(os.path.join(tmp, f))
os.rmdir(tmp)

ipk = open(out, "rb").read()
sha = hashlib.sha256(ipk).hexdigest()
REL = f"{SOURCE}/releases/latest/download"
icon = base64.b64encode(open("icon160.png", "rb").read()).decode()
ICON_URI = "data:image/png;base64," + icon
manifest = {"id": APPID, "version": VER, "type": "web", "title": TITLE,
            "appDescription": "Night-shift style warm color schedule for LG webOS TVs. Daytime, nighttime and bedtime levels, configured on screen.",
            "iconUri": ICON_URI, "sourceUrl": SOURCE, "rootRequired": True,
            "ipkUrl": f"{SOURCE}/releases/download/v{VER}/{IPK_NAME}", "ipkHash": {"sha256": sha}, "ipkSize": len(ipk)}
json.dump(manifest, open(f"dist/{APPID}.manifest.json", "w"), indent=2)
pkg = {"id": APPID, "title": TITLE, "iconUri": ICON_URI,
       "shortDescription": "Night-shift style warm color schedule with on-screen config",
       "manifestUrl": f"{REL}/{APPID}.manifest.json", "category": "utilities"}
json.dump({"paging": {"count": 1, "maxPage": 1}, "packages": [pkg]}, open("repo.json", "w"), indent=1)
print(f"built {out}  {len(ipk)} bytes  sha256 {sha}")
