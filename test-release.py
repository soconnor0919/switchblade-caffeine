"""Test release setup offline in a disposable Switchblade profile on macOS."""
import hashlib
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile

import install
import release


def check(home):
    env = dict(os.environ, HOME=str(home), SWITCHBLADE_HOME=str(home))
    config = home / "config"
    ext = config / "extensions"
    setup = ext / "caffeine-setup/switchblade.toml"
    pack = ext / "caffeine"
    app = pack / install.APP
    archive = release.OUT / release.ARCHIVE
    local = home / "download.zip"
    source = (release.OUT / "switchblade.toml").read_text()
    checksum = hashlib.sha256(archive.read_bytes()).hexdigest()
    assert source.endswith(f'", "{checksum}"]\n')
    assert (install.ROOT / "setup.rb").read_text() in source

    def stage():
        subprocess.run([install.SB, "ext", "install", release.OUT, "--yes"], env=env, check=True)
        assert setup.read_text() == source

    def run(error=None, fail_registration=False):
        # Keep the real curl invocation, with file transport only in the test copy.
        script = source.split("'''")[1].replace('"=https"', '"=file"')
        if fail_registration:
            script = script.replace(install.LS, "/usr/bin/false")
        result = subprocess.run(["/usr/bin/ruby", "--disable-gems", "-e", script,
                                 local.as_uri(), checksum], env=env, text=True, capture_output=True)
        print(result.stdout.strip())
        if error:
            assert result.returncode and error in result.stdout and setup.exists(), result
        else:
            assert result.returncode == 0 and not setup.exists(), result
            subprocess.run([install.SB, "ext", "validate", pack], check=True, env=env)
            assert os.access(pack / "caffeine", os.X_OK)
            assert os.access(app / "Contents/MacOS/Action", os.X_OK)
            plist = plistlib.loads((app / "Contents/Info.plist").read_bytes())
            scheme = plist["CFBundleURLTypes"][0]["CFBundleURLSchemes"][0].encode()
            assert re.fullmatch(b"sbcaf-[0-9a-f]{32}", scheme)
            for name in ["plugin.wasm", "switchblade.toml"]:
                data = (pack / name).read_bytes()
                assert scheme in data and install.PLACEHOLDER not in data
            assert str(pack / "caffeine") in (pack / "switchblade.toml").read_text()
            return scheme

    try:
        stage()
        run("Download failed")
        assert not pack.exists()
        shutil.copyfile(archive, local)
        original = run()
        stage()
        local.write_bytes(b"invalid")
        run("checksum mismatch")
        assert original in (pack / "plugin.wasm").read_bytes()
        shutil.copyfile(archive, local)
        run("Could not register", fail_registration=True)
        assert original in (pack / "plugin.wasm").read_bytes()
        assert run() != original
        backups = list((config / "backups").glob("caffeine-*/plugin.wasm"))
        assert len(backups) == 1 and original in backups[0].read_bytes()
    finally:
        if app.exists():
            subprocess.run([install.LS, "-u", app])


with tempfile.TemporaryDirectory(prefix="sbc-release-") as tmp:
    check(Path(tmp))
