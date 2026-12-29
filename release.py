"""Build the GitHub installer manifest and the corresponding prebuilt Mac pack."""
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import zipfile

import install

ROOT = install.ROOT
OUT = ROOT / "build/release"
ARCHIVE = "Caffeine-macos-arm64.zip"
RELEASES = "https://github.com/soconnor0919/switchblade-caffeine/releases/download"


def manifest(tag, checksum):
    script = (ROOT / "setup.rb").read_text()
    if "'''" in script:
        raise ValueError("setup.rb contains a TOML literal delimiter")

    # Switchblade can run an argv command on Return but has no install hook.
    # Keep the staging slug separate so failed updates leave live search intact.
    def command(action, title, subtitle, keyword, keywords, icon):
        duration = ', "{duration}"' if action == "toggle" else ""
        return f"""
[[commands]]
name = "{action}"
title = "{title}"
subtitle = "{subtitle}"
keyword = "{keyword}"
keywords = {json.dumps(keywords)}
icon = "{icon}"
mode = "compact"
argv = ["/usr/bin/ruby", "--disable-gems", "-e", '''
{script}''', "{RELEASES}/{tag}/{ARCHIVE}", "{checksum}", "{action}"{duration}]
"""

    header = f"""schema = 1
slug = "caffeine-setup"
title = "Caffeine"
version = "{tag[1:]}"
icon = "sun.max.fill"
tint = "amber"

[capabilities]
exec = true
sensitive = true
"""
    toggle = command("toggle", "Toggle Caffeine", "Tab for duration · Downloads helper on first use",
                     "caf", ["coffee", "stay awake", "caffeinate"], "sun.max.fill")
    status = command("status", "Check Caffeine Status", "Check without changing sleep settings",
                     "caffeine status", ["caf", "check"], "clock.badge.checkmark")
    stop = command("stop", "Decaffeinate", "Allow idle sleep",
                   "decaf", ["stop caffeine", "allow sleep"], "moon.zzz.fill")
    return header + toggle + """
[[commands.arguments]]
name = "duration"
placeholder = "30m, 1h 20m, or half an hour"
optional = true
""" + status + stop


def build(tag):
    if not re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+", tag):
        raise SystemExit("Specify a tag, e.g. make release-assets TAG=v0.1.0")
    OUT.mkdir(parents=True, exist_ok=True)
    archive = OUT / ARCHIVE
    with tempfile.TemporaryDirectory() as temp:
        pack = Path(temp)
        install.prepare(pack, ROOT / "build", install.PLACEHOLDER.decode())
        for binary in [pack / "caffeine", pack / install.APP / "Contents/MacOS/Action"]:
            subprocess.run(["lipo", binary, "-verify_arch", "arm64"], check=True)
        with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as bundle:
            for path in sorted(pack.rglob("*")):
                if path.is_file():
                    bundle.write(path, path.relative_to(pack))
            bundle.write(ROOT / "LICENSE", "LICENSE")
    checksum = hashlib.sha256(archive.read_bytes()).hexdigest()
    (OUT / "switchblade.toml").write_text(manifest(tag, checksum))
    subprocess.run([install.SB, "ext", "validate", OUT, "--json"], check=True)
    print(checksum, archive)


if __name__ == "__main__":
    build(sys.argv[1])
