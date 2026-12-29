"""Exercise real Switchblade search and macOS URL delivery with simulated sleep."""
import json
import os
from pathlib import Path
import secrets
import shutil
import subprocess
import tempfile
import time

import install

os.chdir(install.ROOT)
with tempfile.TemporaryDirectory(prefix="sbc-check-", dir=Path.home()/".config") as tmp:
    home = Path(tmp)
    os.environ["SWITCHBLADE_HOME"] = tmp
    pack = home / "config/extensions/caffeine"
    pack.mkdir(parents=True)
    scheme = "sbcaf-" + secrets.token_hex(16)
    mock = home / "mock"
    mock.mkdir()
    for file in ["main.blood", "duration.blood", "package.blood", "Status.h"]:
        shutil.copy(file, mock)
    source = Path("power.m").read_text().replace('NSProcessInfo.processInfo.environment[@"CAFFEINE_TEST_DIR"]',
                                                f'@"{tmp}/session"')
    (mock / "power.m").write_text("#define CAFFEINE_TEST 1\n" + source)
    subprocess.run(["blood", "build", "--release", "-o", "caffeine"], cwd=mock, check=True)
    assert "IOPMAssertion" not in subprocess.check_output(["nm", "-u", mock/"caffeine"], text=True)
    for name in ["Action", "plugin.wasm"]:
        shutil.copy(Path("build") / name, mock)
    install.prepare(pack, mock, scheme)
    for name in ["plugin.wasm", "switchblade.toml"]:
        f = pack / name
        data = f.read_bytes().replace(b"48671", b"48672")
        # Make only the test rows readable through Switchblade's UI inspection API.
        data = data.replace(b"sensitive = true", b"sensitive = false")
        data = data.replace(b"~/.config/switchblade/extensions/caffeine/caffeine", str(pack/"caffeine").encode())
        f.write_bytes(data)
    app = pack / install.APP
    sock = home / "control.sock"
    snap = home / "dev-session.tsv"
    (home / "empty").mkdir()

    def cli(*args):
        return subprocess.check_output([pack/"caffeine", *args], text=True).strip()

    def ctl(*args):
        data = subprocess.check_output([install.SB, "ctl", "--socket", sock, *args], timeout=6)
        return json.loads(data)["data"]

    def action(path, expect):
        subprocess.run(["open", "-g", scheme + "://" + path], check=True)
        for _ in range(70):
            result = cli("status")
            if expect in result:
                print(path, result)
                return
            time.sleep(.05)
        raise ValueError(result)

    def query(text):
        ctl(json.dumps({"op":"dev.set", "query":text, "selected":0}))

    def rows(*wanted, exclude=""):
        for _ in range(70):
            view = ctl("inspect")
            items = [e for e in view["elements"] if e.get("key","").startswith("ext:caffeine/")]
            text = " | ".join(x["label"] + " " + x["subtitle"] for x in items)
            if all(word in text for word in wanted):
                assert not exclude or exclude not in text, text
                print(text)
                return
            time.sleep(.05)
        raise ValueError((view.get("query"),view.get("mode"),text))

    def show(q):
        snap.write_text(f"v\t1\nmode\troot\nscope\troot\nquery\t{q}\nquery_cursor\t{len(q)}\nvisible\t1\npanel_h\t460\n")
        p = subprocess.Popen([install.SB, "--dev", "--dev-session", snap, "--pin-dev", "--resident",
                              "--socket", sock, "--root", home/"empty"], stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL)
        for _ in range(80):
            if sock.exists():
                break
            time.sleep(.05)
        query(q)
        return p

    def quit_test(p):
        if p.poll() is None:
            if sock.exists():
                ctl("quit")
            else:
                p.terminate()
        p.wait(timeout=5)

    subprocess.run([install.LS, "-lint", "-v", "-f", app], check=True)
    try:
        time.sleep(.35)
        action("timer?duration=half%20an%20hour", "30 minutes")
        p = show("caffeine")
        try:
            rows("Toggle Caffeine", "30m left", "Decaffeinate", "Extend by 15 Minutes")
            query("extend 1h 20m")
            rows("Extend by 1h 20m")
            query("extend hf hr")
            rows("Extend by 30 Minutes")
            query("decaf")
            rows("Decaffeinate", "30m left")
            query("caf")
            rows("Toggle Caffeine", "30m left")
            action("extend?duration=15m", "45 minutes")
            rows("45m left")
            action("timer?duration=62s", "1 minute")
            rows("2m left")
            rows("Less than a minute left")
            action("start", "Until stopped")
            rows("Until stopped", "Decaffeinate", exclude="Extend by")
            action("stop", "Caffeine off")
            rows("Caffeine Off", "Caffeinate for 15 Minutes", exclude="Decaffeinate")
        finally:
            quit_test(p)
        p = show("caf half an hour")
        try:
            rows("Caffeinate for 30 Minutes")
            query("caf three quarters of an hour")
            rows("Caffeinate for 45 Minutes")
            query("1½h")
            rows("Caffeinate for 1h 30m")
            query("hf hr")
            rows("Caffeinate for 30 Minutes")
            query("caf hf hr")
            rows("Caffeinate for 30 Minutes")
            action("timer?duration=hf%20hr", "30 minutes")
            action("stop", "Caffeine off")
            query("caffeine status")
            rows("Caffeine Off")
            query("calendar")
            time.sleep(.35)
            view = ctl("inspect")
            assert view["query"] == "calendar"
            assert not any(e.get("key","").startswith("ext:caffeine/") for e in view["elements"])
            print("Unrelated search passed")
        finally:
            quit_test(p)
    finally:
        cli("stop")
        subprocess.run([install.LS, "-u", app], check=False)
