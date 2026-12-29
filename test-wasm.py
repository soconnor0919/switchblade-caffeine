"""Run the packaged WASM in the Switchblade interpreter with local fixtures."""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parent
sdk = Path(sys.argv[1]).resolve()
with tempfile.TemporaryDirectory(prefix="caffeine-wasm-") as tmp:
    workspace = Path(tmp)
    for name in ["bwasm", "plugin", "plugin-host"]:
        shutil.copytree(sdk / "libs" / name, workspace / "libs" / name,
                        ignore=shutil.ignore_patterns(".blood", ".build"))
    shutil.copytree(root / "host-test", workspace / "tests")
    shutil.copy(root / "build/plugin.wasm", workspace)
    (workspace / "workspace.blood").write_text('Workspace { members: ["libs/*", "tests"] }\n')
    subprocess.run(["blood", "test", "search preview and native action agree"], cwd=workspace, check=True)
