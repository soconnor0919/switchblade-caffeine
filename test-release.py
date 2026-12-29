"""Test release setup offline in a disposable Switchblade profile on macOS."""
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile
import zipfile

import install
import release


def simulated_package(home, source):
    # Build the real helper with simulated power control and an isolated socket.
    mock = home / "mock"
    mock.mkdir()
    for name in ["main.blood", "duration.blood", "package.blood", "Status.h"]:
        shutil.copy(install.ROOT / name, mock)
    (mock / "power.m").write_text("#define CAFFEINE_TEST 1\n" + (install.ROOT / "power.m").read_text())
    subprocess.run(["blood", "build", "--release", "-o", "caffeine"], cwd=mock, check=True)
    helper = mock / "caffeine"
    assert "IOPMAssertion" not in subprocess.check_output(["nm", "-u", helper], text=True)
    subprocess.run(["codesign", "--force", "--sign", "-", helper], check=True)
    archive = mock / release.ARCHIVE
    with zipfile.ZipFile(source) as src, zipfile.ZipFile(archive, "w") as dest:
        for member in src.infolist():
            if member.filename != "caffeine":
                dest.writestr(member, src.read(member))
        dest.write(helper, "caffeine")
    return archive


def check(home):
    env = dict(os.environ, HOME=str(home), SWITCHBLADE_HOME=str(home),
               CAFFEINE_TEST_DIR=str(home / "session"))
    config = home / "config"
    ext = config / "extensions"
    setup = ext / "caffeine-setup/switchblade.toml"
    pack = ext / "caffeine"
    app = pack / install.APP
    archive = release.OUT / release.ARCHIVE
    local = home / "download.zip"
    source = (release.OUT / "switchblade.toml").read_text()
    checksum = hashlib.sha256(archive.read_bytes()).hexdigest()
    assert source.count(f'", "{checksum}", "') == 7
    assert 'name = "setup"' not in source
    assert 'name = "duration"' in source and 'optional = true' in source
    assert (install.ROOT / "setup.rb").read_text() in source

    def stage(directory=release.OUT):
        subprocess.run([install.SB, "ext", "install", directory, "--yes"], env=env, check=True,
                       stdout=subprocess.DEVNULL)
        assert setup.read_bytes() == (directory / "switchblade.toml").read_bytes()

    def run(error=None, fail_registration=False, action="status", duration=None, expect=None):
        # Read argv from the staged command. Only the test copy uses file transport.
        block = setup.read_text().split(f'name = "{action}"', 1)[1]
        before, script, after = block.split("'''", 2)
        args = json.loads(before.split("argv = ")[1] + '""' + after.splitlines()[0])
        args[3] = script.replace('"=https"', '"=file"')
        assert args[4].startswith(release.RELEASES + "/") and args[4].endswith("/" + release.ARCHIVE)
        args[4] = local.as_uri()
        if action.startswith("timer-"):
            assert args[6:] == ["toggle", action.split("-", 1)[1]]
            assert duration is None
        else:
            assert args[6] == action
        if fail_registration:
            args[3] = args[3].replace(install.LS, "/usr/bin/false")
        if action == "toggle":
            assert args.pop() == "{duration}"
            if duration:
                args.append(duration)
        result = subprocess.run(args, env=env, text=True, capture_output=True, timeout=15)
        if expect:
            assert expect in result.stdout, result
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

        simulated = simulated_package(home, archive)
        digest = hashlib.sha256(simulated.read_bytes()).hexdigest()
        (simulated.parent / "switchblade.toml").write_text(source.replace(checksum, digest))
        shutil.copyfile(simulated, local)
        for action, duration, expected in [
            ("toggle", None, "Until stopped"),
            ("toggle", "hf hr", "30 minutes"),
            ("status", None, "30 minutes"),
            ("toggle", "bad input", "Try 30m"),
            ("stop", None, "Caffeine off"),
            ("timer-30m", None, "30 minutes"),
            ("timer-15m", None, "15 minutes"),
            ("timer-1h", None, "1 hour"),
            ("timer-2h", None, "2 hours"),
            ("stop", None, "Caffeine off"),
        ]:
            stage(simulated.parent)
            run(action=action, duration=duration, expect=expected)
    finally:
        if (home / "session/session.sock").exists():
            subprocess.run([home / "mock/caffeine", "stop"], env=env, check=True)
        if app.exists():
            subprocess.run([install.LS, "-u", app])


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="sbc-release-") as tmp:
        check(Path(tmp))
