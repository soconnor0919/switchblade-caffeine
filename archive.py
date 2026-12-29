"""Bundle an Apple silicon build with its sources, independent of local SDK paths."""
import zipfile

files = [
    "build/caffeine", "build/Action", "build/plugin.wasm", "switchblade.toml",
    "README.md", "Makefile", "test.sh", "test-ui.py", "main.blood", "package.blood",
    "power.m", "Status.h", "Action.m", "install.py", "archive.py", "release.py", "setup.rb", "test-release.py",
    "test-wasm.py", "host-test/package.blood", "host-test/test.blood",
    "inline/package.blood", "inline/plugin.blood", "duration.blood", "LICENSE",
]
with zipfile.ZipFile("build/Switchblade-Caffeine.zip", "w", zipfile.ZIP_DEFLATED) as archive:
    for name in files:
        archive.write(name)
