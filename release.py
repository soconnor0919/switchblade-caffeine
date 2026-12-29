"""Build the GitHub installer manifest and the corresponding prebuilt Mac pack."""
import hashlib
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
    return f"""schema = 1
slug = "caffeine-setup"
title = "Caffeine Setup"
version = "{tag[1:]}"
icon = "sun.max.fill"
tint = "amber"

[capabilities]
exec = true

[[commands]]
name = "setup"
title = "Set Up Caffeine"
subtitle = "Download and install the Mac helper and live search"
keywords = ["caf", "caffeine", "install"]
mode = "compact"
argv = ["/usr/bin/ruby", "--disable-gems", "-e", '''
{script}''', "{RELEASES}/{tag}/{ARCHIVE}", "{checksum}"]
"""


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
