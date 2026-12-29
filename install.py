#!/usr/bin/env python3
"""Install the already-built native and WASM components as one local pack."""
import os
from pathlib import Path
import plistlib
import secrets
import shutil
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parent
SB = "/Applications/Switchblade.app/Contents/MacOS/switchblade"
LS = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
PLACEHOLDER = b"sbcaf-00000000000000000000000000000000"
APP = "Caffeine Actions.app"


def prepare(directory, binaries, scheme):
    # Only fixed-length data strings change. Do this before Switchblade validates
    # the module, so both allowlists point at this installation's action handler.
    for name, source in [("plugin.wasm", binaries / "plugin.wasm"),
                         ("switchblade.toml", ROOT / "switchblade.toml")]:
        data = source.read_bytes()
        if PLACEHOLDER not in data or len(scheme) != len(PLACEHOLDER):
            raise ValueError(f"Invalid scheme template in {source}")
        (directory / name).write_bytes(data.replace(PLACEHOLDER, scheme.encode()))
    shutil.copy2(binaries / "caffeine", directory / "caffeine")
    app = directory / APP
    contents = app / "Contents"
    (contents / "MacOS").mkdir(parents=True)
    shutil.copy2(binaries / "Action", contents / "MacOS/Action")
    (contents / "Info.plist").write_bytes(plistlib.dumps(dict(
        CFBundleIdentifier="local.switchblade." + scheme,
        CFBundleExecutable="Action", CFBundleName="Caffeine Actions",
        CFBundlePackageType="APPL", CFBundleVersion="1", LSUIElement=True,
        CFBundleURLTypes=[dict(CFBundleURLName="Caffeine action",
                               CFBundleTypeRole="Viewer", CFBundleURLSchemes=[scheme])])))
    subprocess.run(["codesign", "--force", "--sign", "-", app], check=True)
    for file in [app, directory / "caffeine"]:
        subprocess.run(["codesign", "--verify", "--strict", file], check=True)
    subprocess.run([SB, "ext", "validate", directory, "--json"], check=True)
    with tempfile.TemporaryDirectory() as test:
        subprocess.run([SB, "ext", "install", directory, "--yes"], check=True,
                       env=dict(os.environ, SWITCHBLADE_HOME=test), stdout=subprocess.DEVNULL)


def install():
    config = Path.home() / ".config/switchblade"
    dest = config / "extensions/caffeine"
    dest.parent.mkdir(parents=True, exist_ok=True)
    if dest.is_symlink():
        raise SystemExit("The extension path is a symlink.")
    backup = None
    if dest.exists():
        manifest = (dest / "switchblade.toml").read_text()
        if 'slug = "caffeine"' not in manifest or not (dest / "caffeine").is_file():
            raise SystemExit("An unrelated extension already occupies the destination.")
        backup = config / "backups" / ("caffeine-" + time.strftime("%Y%m%d-%H%M%S"))
        backup.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=config) as temp:
        staged = Path(temp) / "caffeine"
        staged.mkdir(mode=0o700)
        prepare(staged, ROOT / "build", "sbcaf-" + secrets.token_hex(16))
        if backup:
            dest.rename(backup)
            print("Previous installation saved at", backup)
        try:
            staged.rename(dest)
            subprocess.run([LS, "-f", dest / APP], check=True)
            subprocess.run([SB, "ext", "validate", dest, "--json"], check=True)
        except BaseException:
            if dest.exists():
                dest.rename(staged)
            if backup:
                backup.rename(dest)
            raise
        if backup and (backup / APP).exists():
            subprocess.run([LS, "-u", backup / APP], check=False)
    print("Installed at", dest)


if __name__ == "__main__":
    install()
